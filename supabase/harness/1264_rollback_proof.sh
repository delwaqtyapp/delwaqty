#!/usr/bin/env bash
# Prove 1264's rollback, at the bar the keeper set: the rollback returns the public schema
# to the state the migration found, byte for byte, and its postcheck can fail.
#
# A rollback that has only been seen to run is not a rollback. "It ran" says the statements
# executed; it does not say the schema came back, and it does not say the postcheck at the
# bottom would have noticed if it had not.
#
#   PROOF_DB_URL='postgresql://user@host:5432/scratch' \
#     supabase/harness/1264_rollback_proof.sh
#
# The database must already carry the chain with 1264 applied - this harness does not apply
# anything forward except one function body, at the end, on purpose (see step 4). Use a
# scratch database; it ends with the widened body installed.
#
# What it proves:
#   1. the database it was pointed at really carries the 1264 body (md5 dc033faa..., 10047
#      characters), so a green run is not a green run over the wrong state;
#   2. pg_dump --schema=public is byte-identical before the rollback and after it;
#   3. the rollback's own postcheck passes on the rolled-back schema;
#   4. the same postcheck FAILS when the widened body is put back - the only way to show
#      the assertions at the bottom of a rollback are not decoration.
#
# What it does not prove: that a till behaves correctly against either payload. That is the
# client's tests, not this.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="$ROOT/supabase/migrations/1264_pos_catalog_unit_and_sku_and_widened_pull.sql"
RB="$ROOT/supabase/rollback/1264_pos_catalog_unit_and_sku_and_widened_pull_rollback.sql"
WIDENED_MD5=dc033faa878dc507bfbea3da3738217d
WIDENED_LEN=10047

refuse() { printf '1264 proof: refused: %s\n' "$*" >&2; exit 2; }
fail()   { printf '1264 proof: FAIL: %s\n' "$*" >&2; exit 1; }

[ -n "${PROOF_DB_URL:-}" ] || refuse "set PROOF_DB_URL to a scratch database that already has the chain and 1264 applied"
[ -f "$MIG" ] || refuse "migration file not found: $MIG"
[ -f "$RB" ] || refuse "rollback file not found: $RB"
command -v pg_dump >/dev/null || refuse "pg_dump is not on PATH"
command -v psql >/dev/null || refuse "psql is not on PATH"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- step 1: the database is in the state this proof is about
LIVE="$(psql "$PROOF_DB_URL" -At -v ON_ERROR_STOP=1 -c \
  "select md5(prosrc) || ' ' || length(prosrc) from pg_proc where oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)')")" \
  || fail "could not read cashier_sync_pull from the database"
[ "$LIVE" = "$WIDENED_MD5 $WIDENED_LEN" ] \
  || fail "the database does not carry the 1264 body (got '$LIVE', expected '$WIDENED_MD5 $WIDENED_LEN') - apply 1264 to this database first"
printf '1264 proof: the database carries the 1264 body (%s)\n' "$LIVE"

# --- step 2: the schema before
pg_dump --schema-only --schema=public --no-owner --no-privileges "$PROOF_DB_URL" > "$WORK/before.sql" \
  || fail "pg_dump (before) failed"
BEFORE_LINES=$(wc -l < "$WORK/before.sql")
[ "$BEFORE_LINES" -gt 100 ] || fail "the before dump is $BEFORE_LINES lines, which is not a schema - refusing to compare against it"

# --- step 3: the rollback, the only safe way to run one
ROLLBACK_DB_URL="$PROOF_DB_URL" "$ROOT/scripts/run_rollback.sh" "$RB" \
  || fail "run_rollback.sh refused or failed - its output above says which"

# --- step 4: the schema after, compared byte for byte
pg_dump --schema-only --schema=public --no-owner --no-privileges "$PROOF_DB_URL" > "$WORK/after.sql" \
  || fail "pg_dump (after) failed"
if ! cmp -s "$WORK/before.sql" "$WORK/after.sql"; then
  diff -u "$WORK/before.sql" "$WORK/after.sql" | head -120 >&2
  fail "the public schema is NOT byte-identical after the rollback (diff above, first 120 lines)"
fi
printf '1264 proof: pg_dump --schema=public is byte-identical across the rollback (%s lines)\n' "$BEFORE_LINES"

# --- step 5: the postcheck passes here, and can fail there
python3 - "$RB" "$MIG" "$WORK" <<'PY'
import re, sys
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

# Put the widened body back and run the same postcheck. It must raise: every assertion in it
# is false of this state, which is what makes it a postcheck rather than a comment.
psql "$PROOF_DB_URL" -q -v ON_ERROR_STOP=1 -f "$WORK/widened_body.sql" \
  || fail "could not install the widened body for the negative run"

NEG_OUT="$(psql "$PROOF_DB_URL" -q -v ON_ERROR_STOP=1 -f "$WORK/postcheck.sql" 2>&1)"
NEG_RC=$?
if [ "$NEG_RC" -eq 0 ]; then
  fail "the postcheck PASSED against the widened body, so it cannot detect a rollback that did nothing"
fi
printf '1264 proof: the postcheck fails against the widened body, as it must:\n'
printf '%s\n' "$NEG_OUT" | sed 's/^/    /' | head -8
printf '1264 proof: PASS - byte-identical schema, postcheck green on the rollback and red on the state it rejects\n'
