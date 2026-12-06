#!/usr/bin/env bash
# Does a migration's rollback put the database back exactly as it was?
#
#   bash supabase/harness/rollback_prestate_harness.sh <db-url> <migration-number> [--keep]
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
#   1. SNAPSHOT  every public function's md5, read from pg_get_functiondef,
#                before the migration runs. This is the pre-state by definition,
#                because it is the database that the migration is about to
#                change. Nothing here is hand-maintained.
#   2. APPLY     the migration, with ON_ERROR_STOP.
#   3. ASSERT    the migration actually changed something. A migration that
#                no-ops (an "already applied" guard taking its RETURN branch)
#                would make the whole test vacuous, so a run where no body in
#                scope moved is a failure, not a pass.
#   4. ROLLBACK  through scripts/run_rollback.sh, the only way a rollback is safe
#                to run: one transaction, ON_ERROR_STOP, and an ERROR line in the
#                output fails the run even when psql says 0.
#   5. COMPARE   every function in scope, restored md5 against snapshot md5.
#
# Before any of that it reads the rollback file's own pins: every 32-hex md5 it
# carries must be a pre-state md5 from the snapshot. That is the check that would
# have caught 913 before it ran a single statement - its pins named two bodies
# that were not in the database it was about to roll back.
#
# Scope is the functions the migration or its rollback names, so an unrelated
# object changing under the harness does not fail it. Everything the rollback
# mentions is in scope even if the migration does not mention it: a rollback that
# touches a body its migration never touched is exactly the 913 failure.
#
# Requires: psql on PATH, a database the caller owns and may destroy, and the
# repository checked out (it reads supabase/migrations and supabase/rollback).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DB=${1:?usage: rollback_prestate_harness.sh <db-url> <migration-number> [migration-file] [rollback-file]}
NUM=${2:?usage: rollback_prestate_harness.sh <db-url> <migration-number>}
# The file paths are optional and exist for CI: the stack has to be started with
# the migration under test held back, so the file is outside supabase/migrations
# at the moment the harness runs. A lookup by number is the default, because a
# caller who has to name the file can name the wrong one.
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

[ -n "$MIG" ] || MIG=$(ls "$ROOT"/supabase/migrations/"$NUM"_*.sql 2>/dev/null | head -1)
[ -n "$MIG" ] || fail "no migration numbered $NUM in supabase/migrations"
[ -n "$RB" ] || RB=$(ls "$ROOT"/supabase/rollback/"$NUM"_*_rollback.sql 2>/dev/null | head -1)
[ -n "$RB" ] || fail "no rollback for migration $NUM in supabase/rollback - a migration in the chain that cannot be undone is the defect this harness exists to find"

echo "migration: $(basename "$MIG")"
echo "rollback : $(basename "$RB")"

snapshot() { # $1 = output file
  psql "$DB" -X -q -At -v ON_ERROR_STOP=1 > "$1" <<'SQL'
SELECT p.oid::regprocedure::text || ' ' || md5(pg_get_functiondef(p.oid))
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = 'public'
 ORDER BY 1;
SQL
}

# ---- scope: every function the migration or the rollback names -------------
python3 - "$MIG" "$RB" > /tmp/rb_scope.txt <<'PY'
import re, sys
text = open(sys.argv[1]).read() + open(sys.argv[2]).read()
names = set(re.findall(r'public\.([a-z_][a-z0-9_]*)', text))
print('\n'.join(sorted(names)))
PY
[ -s /tmp/rb_scope.txt ] || fail "neither file names a public function, so there is nothing to compare"
say "functions in scope: $(tr '\n' ' ' < /tmp/rb_scope.txt)"

in_scope() { # $1 = signature text, $2 = scope file
  local base=${1%%(*}
  grep -qx "$base" "$2"
}

# ---- 1. snapshot ------------------------------------------------------------
snapshot /tmp/rb_before.txt || fail "could not snapshot the database"
BEFORE=$(wc -l < /tmp/rb_before.txt)
say "pre-state: $BEFORE public functions"

# ---- 0. the rollback's own pins must be pre-state md5s ---------------------
grep -oE '\b[0-9a-f]{32}\b' "$RB" | sort -u > /tmp/rb_pins.txt
if [ -s /tmp/rb_pins.txt ]; then
  bad=0
  while read -r pin; do
    if ! cut -d' ' -f2 /tmp/rb_before.txt | grep -qx "$pin"; then
      echo "  pin $pin is not the md5 of any function in this database"
      bad=$((bad+1))
    fi
  done < /tmp/rb_pins.txt
  say "pins: $(wc -l < /tmp/rb_pins.txt) checked, $bad not in the pre-state"
  [ "$bad" -eq 0 ] || fail "the rollback pins a body this database does not have. It would restore a generation from outside the chain, or its postcheck would fail on the body it just wrote - the 913 defect"
else
  say "pins: none in the rollback file, nothing to check here"
fi

# ---- 2. apply ---------------------------------------------------------------
psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$MIG" > /tmp/rb_apply.log 2>&1 \
  || { grep -m5 -E 'ERROR|NOTICE' /tmp/rb_apply.log | sed 's/^/  /'; fail "the migration did not apply, so the rollback has nothing to undo"; }

# ---- 3. the migration must have moved something ----------------------------
snapshot /tmp/rb_after_apply.txt
moved=0
while read -r sig md5; do
  in_scope "$sig" /tmp/rb_scope.txt || continue
  want=$(grep -F "$sig " /tmp/rb_before.txt | cut -d' ' -f2)
  [ "$want" != "$md5" ] && moved=$((moved+1))
done < /tmp/rb_after_apply.txt
say "bodies changed by the migration: $moved"
[ "$moved" -gt 0 ] || fail "the migration changed no function in scope - it took an already-applied branch, and a rollback compared against an unmoved database proves nothing"

# ---- 4. roll back ----------------------------------------------------------
ROLLBACK_DB_URL="$DB" bash "$ROOT/scripts/run_rollback.sh" "$RB" > /tmp/rb_run.log 2>&1
rc=$?
if [ $rc -ne 0 ] || grep -q '^ERROR' /tmp/rb_run.log; then
  grep -E 'ERROR|refused|rollback' /tmp/rb_run.log | head -5 | sed 's/^/  /'
  fail "the rollback did not commit cleanly (rc=$rc)"
fi
say "rollback: rc=$rc, committed"

# ---- 5. compare ------------------------------------------------------------
snapshot /tmp/rb_after_rollback.txt
bad=0
while read -r sig want; do
  in_scope "$sig" /tmp/rb_scope.txt || continue
  got=$(grep -F "$sig " /tmp/rb_after_rollback.txt | cut -d' ' -f2)
  if [ -z "$got" ]; then
    echo "  $sig: GONE after the rollback (pre-state ${want:0:8})"
    bad=$((bad+1))
  elif [ "$got" != "$want" ]; then
    echo "  $sig: restored ${got:0:8}, pre-state ${want:0:8}"
    bad=$((bad+1))
  fi
done < /tmp/rb_before.txt

[ "$KEEP" = "--keep" ] || rm -f /tmp/rb_before.txt /tmp/rb_after_apply.txt /tmp/rb_after_rollback.txt /tmp/rb_scope.txt /tmp/rb_pins.txt
if [ "$bad" -ne 0 ]; then
  fail "$bad function(s) are not what they were before the migration"
fi
echo "PASS: every function the rollback touches is byte-identical to its pre-state"
