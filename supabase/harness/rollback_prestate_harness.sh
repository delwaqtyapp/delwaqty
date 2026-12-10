#!/usr/bin/env bash
# Does a migration's rollback put the database back exactly as it was?
#
#   bash supabase/harness/rollback_prestate_harness.sh <db-url> <migration-number> [migration-file] [rollback-file] [--keep]
#
# The question a rollback has to answer is not "did it run" but "is the database
# now exactly what it was". A rollback that exits 0, prints no ERROR and restores
# a generation from outside the chain passes every check this repository had
# before today, and one of them did exactly that: 913's rollback restored
# confirm_handoff at 7d7b3b5b and captain_confirm_remittance_qr at 300a1668,
# which are not the bodies 913 replaced (75870510 and 846158c5), and its own
# postcheck pinned those same wrong values, so it verified that it had restored
# what it intended to restore. The wrong thing, successfully.
#
# So this harness compares against a snapshot of the database taken in the same
# run, not against anything the rollback claims:
#
#   0. ELIGIBILITY  the rollback file is checked for parse and for the repository's
#                   rollback rules BEFORE the migration is applied, so a migration
#                   whose rollback is unusable is refused instead of applied.
#   1. SNAPSHOT     every public function's md5, read from pg_get_functiondef,
#                   before the migration runs. This is the pre-state by definition,
#                   because it is the database the migration is about to change.
#                   Nothing here is hand-maintained.
#   2. PINS         every 32-hex md5 the rollback file carries must be the md5 of a
#                   function this database has. A rollback written against another
#                   generation is refused here, before it runs a statement.
#   3. APPLY        the migration, with ON_ERROR_STOP.
#   4. MOVED        the migration must have changed, created or removed something in
#                   scope. A migration that no-ops (an "already applied" guard
#                   taking its RETURN branch) would otherwise make the test vacuous.
#   5. ROLLBACK     through scripts/run_rollback.sh, the only way a rollback is safe
#                   to run: one transaction, ON_ERROR_STOP, and an ERROR line in
#                   the output fails the run even when psql says 0.
#   6. COMPARE      every function in scope, restored md5 against snapshot md5, and
#                   no public function may survive that was not there before: a
#                   rollback that leaves behind a function its migration created is
#                   not a restore, and comparing only the pre-state set misses it.
#
# Scope is the functions the migration or its rollback names, so an unrelated
# object changing under the harness does not fail it. Everything the rollback
# mentions is in scope even if the migration does not mention it: a rollback that
# touches a body its migration never touched is exactly the 913 failure.
#
# Requires: psql and python3 on PATH, a database the caller owns and may change,
# and the repository checked out (it reads supabase/migrations and supabase/rollback).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DB=${1:?usage: rollback_prestate_harness.sh <db-url> <migration-number> [migration-file] [rollback-file] [--keep]}
NUM=${2:?usage: rollback_prestate_harness.sh <db-url> <migration-number>}
KEEP=""; POS=()
for a in "${@:3}"; do
  case "$a" in
    --keep) KEEP=--keep ;;
    *) POS+=("$a") ;;
  esac
done
MIG=${POS[0]:-}
RB=${POS[1]:-}

fail() { echo "FAIL: $*"; exit 1; }
say()  { echo "  $*"; }

TMP=$(mktemp -d) || fail "cannot create a scratch directory"
cleanup() { [ "$KEEP" = "--keep" ] || rm -rf "$TMP"; }
trap cleanup EXIT

[ -n "$MIG" ] || MIG=$(ls "$ROOT"/supabase/migrations/"$NUM"_*.sql 2>/dev/null | head -1)
[ -n "$MIG" ] || fail "no migration numbered $NUM in supabase/migrations"
[ -n "$RB" ] || RB=$(ls "$ROOT"/supabase/rollback/"$NUM"_*_rollback.sql 2>/dev/null | head -1)
[ -n "$RB" ] || fail "no rollback for migration $NUM in supabase/rollback - a migration in the chain that cannot be undone is the defect this harness exists to find"
[ -f "$MIG" ] || fail "migration file $MIG does not exist"
[ -f "$RB" ] || fail "rollback file $RB does not exist"

echo "migration: $(basename "$MIG")"
echo "rollback : $(basename "$RB")"

# ---- 0. eligibility, before anything is applied ----------------------------
python3 "$ROOT/tool/check_rollback_file.py" "$RB" > "$TMP/rb_file.log" 2>&1 \
  || { sed 's/^/  /' "$TMP/rb_file.log" | head -5; fail "the rollback file fails the repository's rollback rules, so the migration is not applied"; }
python3 "$ROOT/tool/check_rollback_sql.py" "$RB" > "$TMP/rb_sql.log" 2>&1 \
  || { sed 's/^/  /' "$TMP/rb_sql.log" | head -5; fail "the rollback file does not parse, so the migration is not applied"; }
say "eligibility: the rollback file passes the repository checks"

# ---- the snapshot ----------------------------------------------------------
# md5 <TAB> signature. The signature is the second field, because a signature can
# contain spaces ("double precision", "timestamp with time zone") and splitting on
# whitespace would quietly compare the wrong thing for exactly those functions.
snapshot() { # $1 = output file
  if ! psql "$DB" -X -q -At -F $'\t' -v ON_ERROR_STOP=1 > "$1" 2> "$TMP/snapshot.err" <<'SQL'
SELECT md5(pg_get_functiondef(p.oid)), p.oid::regprocedure::text
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = 'public' AND p.prokind = 'f'
 ORDER BY 2;
SQL
  then
    echo "  psql said: $(tr '\n' ' ' < "$TMP/snapshot.err")"
    return 1
  fi
}
# prokind = 'f' only: pg_get_functiondef raises on an aggregate, a window function
# or a procedure, and a Supabase database has some of those in public. The first
# CI run of this harness failed here with "could not snapshot the database" and
# nothing else, because the error went into a file nobody printed.

# ---- scope ----------------------------------------------------------------
python3 - "$MIG" "$RB" > "$TMP/scope.txt" <<'PY'
import re, sys
text = open(sys.argv[1]).read() + open(sys.argv[2]).read()
names = set(re.findall(r'public\.([a-z_][a-z0-9_]*)', text))
print('\n'.join(sorted(names)))
PY
[ -s "$TMP/scope.txt" ] || fail "neither file names a public function, so there is nothing to compare"
say "functions in scope: $(tr '\n' ' ' < "$TMP/scope.txt")"

in_scope() { # $1 = signature, $2 = scope file
  local base=${1%%(*}
  grep -qx "$base" "$2"
}
names_of() { cut -f2 "$1" | sort; }

# ---- 1. snapshot -----------------------------------------------------------
snapshot "$TMP/before.tsv" || fail "could not snapshot the database"
say "pre-state: $(wc -l < "$TMP/before.tsv") public functions"

# ---- 2. pins ---------------------------------------------------------------
grep -oE '\b[0-9a-f]{32}\b' "$RB" | sort -u > "$TMP/pins.txt"
if [ -s "$TMP/pins.txt" ]; then
  bad=0
  while read -r pin; do
    if ! cut -f1 "$TMP/before.tsv" | grep -qx "$pin"; then
      echo "  pin $pin is not the md5 of any function in this database"
      bad=$((bad+1))
    fi
  done < "$TMP/pins.txt"
  say "pins: $(wc -l < "$TMP/pins.txt") checked, $bad not in the pre-state"
  [ "$bad" -eq 0 ] || fail "the rollback pins a body this database does not have. It would restore a generation from outside the chain, or its postcheck would fail on the body it just wrote - the 913 defect"
else
  say "pins: none in the rollback file, nothing to check here"
fi

# ---- 3. apply --------------------------------------------------------------
psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$MIG" > "$TMP/apply.log" 2>&1 \
  || { grep -m5 -E 'ERROR|NOTICE' "$TMP/apply.log" | sed 's/^/  /'; fail "the migration did not apply, so the rollback has nothing to undo"; }

# ---- 4. the migration must have moved something ---------------------------
snapshot "$TMP/after_apply.tsv" || fail "could not snapshot the database after the migration"
names_of "$TMP/before.tsv" > "$TMP/names_before.txt"
names_of "$TMP/after_apply.tsv" > "$TMP/names_after_apply.txt"
moved=0
while IFS=$'\t' read -r md5 sig; do
  in_scope "$sig" "$TMP/scope.txt" || continue
  want=$(awk -F'\t' -v s="$sig" '$2 == s {print $1}' "$TMP/before.tsv")
  [ "$want" != "$md5" ] && moved=$((moved+1))
done < "$TMP/after_apply.tsv"
created=$(comm -13 "$TMP/names_before.txt" "$TMP/names_after_apply.txt" | while read -r s; do in_scope "$s" "$TMP/scope.txt" && echo "$s"; done | wc -l)
removed=$(comm -23 "$TMP/names_before.txt" "$TMP/names_after_apply.txt" | while read -r s; do in_scope "$s" "$TMP/scope.txt" && echo "$s"; done | wc -l)
say "bodies changed by the migration: $moved, created: $created, removed: $removed"
[ $((moved + created + removed)) -gt 0 ] || fail "the migration changed, created and removed nothing in scope - it took an already-applied branch, and a rollback compared against an unmoved database proves nothing"

# ---- 5. roll back ----------------------------------------------------------
ROLLBACK_DB_URL="$DB" bash "$ROOT/scripts/run_rollback.sh" "$RB" > "$TMP/run.log" 2>&1
rc=$?
if [ $rc -ne 0 ] || grep -q '^ERROR' "$TMP/run.log"; then
  grep -E 'ERROR|refused|rollback' "$TMP/run.log" | head -5 | sed 's/^/  /'
  fail "the rollback did not commit cleanly (rc=$rc)"
fi
say "rollback: rc=$rc, committed"

# ---- 6. compare ------------------------------------------------------------
snapshot "$TMP/after_rollback.tsv" || fail "could not snapshot the database after the rollback"
names_of "$TMP/after_rollback.tsv" > "$TMP/names_after_rb.txt"
bad=0
while IFS=$'\t' read -r want sig; do
  in_scope "$sig" "$TMP/scope.txt" || continue
  got=$(awk -F'\t' -v s="$sig" '$2 == s {print $1}' "$TMP/after_rollback.tsv")
  if [ -z "$got" ]; then
    echo "  $sig: GONE after the rollback (pre-state ${want:0:8})"
    bad=$((bad+1))
  elif [ "$got" != "$want" ]; then
    echo "  $sig: restored ${got:0:8}, pre-state ${want:0:8}"
    bad=$((bad+1))
  fi
done < "$TMP/before.tsv"

# a function the migration created that the rollback left behind is not a
# restore, and the loop above cannot see it because it only walks the pre-state
while read -r sig; do
  [ -z "$sig" ] && continue
  echo "  $sig: created by the migration and still there after the rollback"
  bad=$((bad+1))
done < <(comm -13 "$TMP/names_before.txt" "$TMP/names_after_rb.txt")

if [ "$bad" -ne 0 ]; then
  fail "$bad function(s) are not what they were before the migration"
fi
echo "PASS: every function the rollback touches is byte-identical to its pre-state, and nothing it created survives"
