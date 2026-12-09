#!/usr/bin/env bash
# Prove 1264's rollback, at the bar the keeper set: the rollback returns the public schema
# to the state a chain-built database WITHOUT 1264 has, byte for byte, and its postcheck can
# fail.
#
#   PROOF_DB_URL='postgres://postgres@127.0.0.1:55432/d1264' \
#   PROOF_REFERENCE_DUMP=/path/to/pre-1264.pg_dump.sql \
#     supabase/harness/1264_rollback_proof.sh
#
# or, with a second database instead of a file:
#
#   PROOF_REFERENCE_DB_URL='postgres://postgres@host/db_without_1264'
#
# THE COMPARISON IS AGAINST A DATABASE THAT NEVER HAD 1264, NOT AGAINST THE ONE IT IS RUN
# ON. The first version of this file compared the schema after the rollback with the schema
# before it - the 1264 state - and could never pass, because a rollback that takes back a
# column, an index, a comment and a function body is *supposed* to differ from the state it
# undoes. It sat in the tree looking like proof and had never executed. A rollback that
# undoes nothing must fail this harness, and so must a rollback that undoes one thing too
# many; the only dump that answers both is the one from the database that never had it.
#
# What it proves:
#   0. the comparator is not vacuous - one character changed in the reference dump makes it
#      refuse (a compare that cannot tell two schemas apart proves nothing);
#   1. the database it was pointed at really carries the 1264 body (md5 dc033faa..., 10047
#      characters), so a green run is not a green run over the wrong state;
#   2. the schema AFTER the rollback is byte-identical to the reference;
#   3. the schema BEFORE the rollback is NOT identical to the reference, so the compare is
#      actually looking at something the rollback did;
#   4. the rollback's own postcheck passes on the rolled-back schema;
#   5. the same postcheck FAILS when the widened body is put back - the only way to show the
#      assertions at the bottom of a rollback are not decoration.
#
# The database ends with the widened body installed. Use a single-use copy.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="$ROOT/supabase/migrations/1264_pos_catalog_unit_and_sku_and_widened_pull.sql"
RB="$ROOT/supabase/rollback/1264_pos_catalog_unit_and_sku_and_widened_pull_rollback.sql"
WIDENED_MD5=dc033faa878dc507bfbea3da3738217d
WIDENED_LEN=10047

refuse() { printf '1264 proof: refused: %s\n' "$*" >&2; exit 2; }
fail()   { printf '1264 proof: FAIL: %s\n' "$*" >&2; exit 1; }

[ -n "${PROOF_DB_URL:-}" ] || refuse "set PROOF_DB_URL to a single-use database carrying the chain with 1264 applied"
[ -f "$MIG" ] || refuse "migration file not found: $MIG"
[ -f "$RB" ] || refuse "rollback file not found: $RB"
command -v pg_dump >/dev/null || refuse "pg_dump is not on PATH"
command -v psql >/dev/null || refuse "psql is not on PATH"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The dump carries two kinds of line that are not schema: the tool's own version header, and
# (pg_dump 17 and later) a per-run random \restrict token. Both differ between two dumps of
# the SAME schema, so they are dropped before comparing. Nothing else is normalised: the
# comparison is otherwise byte for byte, including comments, which is how a missing
# COMMENT ON shows up.
dump_schema() {
  local url="$1" out="$2"
  pg_dump --schema-only --schema=public --no-owner --no-privileges "$url" \
    | grep -v -E '^-- Dumped (from|by) ' \
    | grep -v -E '^\\(un)?restrict ' > "$out" || return 1
}

# --- the reference: a database that never had 1264
if [ -n "${PROOF_REFERENCE_DB_URL:-}" ]; then
  dump_schema "$PROOF_REFERENCE_DB_URL" "$WORK/reference.sql" || fail "could not dump PROOF_REFERENCE_DB_URL"
elif [ -n "${PROOF_REFERENCE_DUMP:-}" ]; then
  [ -f "$PROOF_REFERENCE_DUMP" ] || refuse "PROOF_REFERENCE_DUMP is not a file: $PROOF_REFERENCE_DUMP"
  grep -v -E '^-- Dumped (from|by) ' "$PROOF_REFERENCE_DUMP" \
    | grep -v -E '^\\(un)?restrict ' > "$WORK/reference.sql" || fail "could not read PROOF_REFERENCE_DUMP"
else
  refuse "set PROOF_REFERENCE_DUMP (a pg_dump --schema=public of the same chain built WITHOUT 1264) or PROOF_REFERENCE_DB_URL"
fi
REF_LINES=$(wc -l < "$WORK/reference.sql")
[ "$REF_LINES" -gt 100 ] || fail "the reference dump is $REF_LINES lines, which is not a schema - refusing to compare against it"
grep -q '^CREATE TABLE public.products (' "$WORK/reference.sql" || fail "the reference dump has no public.products table - is it the right schema?"
# The column this file is about, read inside the products table's own block. A grep for 'unit text'
# over the whole dump matches any table with a column called unit - this schema has one, at
# public.radar_thresholds.unit - and the first version of this guard refused a correct reference
# because of it. A block is the only place a dump can be asked this question.
if sed -n '/^CREATE TABLE public.products (/,/^);/p' "$WORK/reference.sql" | grep -q '^    unit '; then
  fail "the reference dump's products table already carries unit, so it was taken WITH 1264 - it must come from a chain built without it"
fi
printf '1264 proof: reference dump is %s lines and has no products.unit\n' "$REF_LINES"

# --- step 0: the comparator can see one character
cp "$WORK/reference.sql" "$WORK/drift.sql"
python3 - "$WORK/drift.sql" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
i = s.index('CREATE TABLE public.products')
j = s.index(';', i)
s = s[:j - 1] + ('X' if s[j - 1] != 'X' else 'Y') + s[j:]
open(p, 'w', encoding='utf-8').write(s)
PY
if cmp -s "$WORK/reference.sql" "$WORK/drift.sql"; then
  fail "the drift check changed nothing, so it proves nothing about the comparator"
fi
printf '1264 proof: one character of drift in the products DDL is detected\n'

# --- step 1: the database is in the state this proof is about
LIVE="$(psql "$PROOF_DB_URL" -At -v ON_ERROR_STOP=1 -c \
  "select md5(prosrc) || ' ' || length(prosrc) from pg_proc where oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)')")" \
  || fail "could not read cashier_sync_pull from the database"
[ "$LIVE" = "$WIDENED_MD5 $WIDENED_LEN" ] \
  || fail "the database does not carry the 1264 body (got '$LIVE', expected '$WIDENED_MD5 $WIDENED_LEN') - apply 1264 to this database first"
printf '1264 proof: the database carries the 1264 body (%s)\n' "$LIVE"

# --- step 2: the schema before the rollback, which must NOT match the reference
dump_schema "$PROOF_DB_URL" "$WORK/before.sql" || fail "pg_dump (before) failed"
if cmp -s "$WORK/before.sql" "$WORK/reference.sql"; then
  fail "the 1264 schema is identical to the reference, so the database does not carry 1264's columns and this run proves nothing"
fi

# --- step 3: the rollback, the only safe way to run one
ROLLBACK_DB_URL="$PROOF_DB_URL" "$ROOT/scripts/run_rollback.sh" "$RB" \
  || fail "run_rollback.sh refused or failed - its output above says which"

# --- step 4: the schema after, byte for byte against the reference
dump_schema "$PROOF_DB_URL" "$WORK/after.sql" || fail "pg_dump (after) failed"
if ! cmp -s "$WORK/after.sql" "$WORK/reference.sql"; then
  diff -u "$WORK/reference.sql" "$WORK/after.sql" | head -120 >&2
  fail "the public schema after the rollback is NOT byte-identical to the chain without 1264 (diff above: reference first, rolled back second)"
fi
printf '1264 proof: the rolled-back schema is byte-identical to the chain without 1264 (%s lines)\n' "$REF_LINES"

# --- step 5 and 6: the postcheck passes here, and can fail there
python3 - "$RB" "$MIG" "$WORK" <<'PY'
import sys
rb, mig, work = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(rb, encoding='utf-8').read()
i = s.index('DO $post$')
j = s.index('$post$;', i) + len('$post$;')
open(work + '/postcheck.sql', 'w', encoding='utf-8').write(s[i:j] + '\n')
m = open(mig, encoding='utf-8').read()
a = m.index('CREATE OR REPLACE FUNCTION public.cashier_sync_pull')
b = m.index('$function$;', a) + len('$function$;')
open(work + '/widened_body.sql', 'w', encoding='utf-8').write(m[a:b] + '\n')
PY
[ -s "$WORK/postcheck.sql" ] || fail "could not extract the rollback's postcheck block"
[ -s "$WORK/widened_body.sql" ] || fail "could not extract the widened function body"

psql "$PROOF_DB_URL" -q -v ON_ERROR_STOP=1 -f "$WORK/postcheck.sql" \
  || fail "the rollback's postcheck does not pass on the rolled-back schema"
printf '1264 proof: the postcheck passes on the rolled-back schema\n'

psql "$PROOF_DB_URL" -q -v ON_ERROR_STOP=1 -f "$WORK/widened_body.sql" \
  || fail "could not install the widened body for the negative run"

NEG_OUT="$(psql "$PROOF_DB_URL" -q -v ON_ERROR_STOP=1 -f "$WORK/postcheck.sql" 2>&1)"
NEG_RC=$?
if [ "$NEG_RC" -eq 0 ]; then
  fail "the postcheck PASSED against the widened body, so it cannot detect a rollback that did nothing"
fi
printf '1264 proof: the postcheck fails against the widened body, as it must:\n'
printf '%s\n' "$NEG_OUT" | sed 's/^/    /' | head -8
printf '1264 proof: PASS - byte-identical to the chain without 1264, postcheck green on the rollback and red on the state it rejects\n'
