#!/usr/bin/env bash
# Self-test for rollback_prestate_harness.sh: proves the harness can fail.
#
# A test that cannot go red is not a test, and this one exists to catch a class of
# defect that passes every other check in the repository - a rollback that exits 0,
# prints no ERROR, and restores the wrong body. So the harness is run three times
# against a throwaway tree built here, with no dependency on the real schema, the
# real migrations or any captured body:
#
#   case 1  a rollback that restores the exact pre-state            -> must PASS
#   case 2  a rollback that restores a body from outside the chain,
#           with its postcheck pinning that same wrong body         -> must FAIL
#           (the 913 defect: the pin check catches it before the rollback runs)
#   case 3  a rollback that restores a wrong body with no pins at
#           all, so only the comparison can catch it                -> must FAIL
#
# Usage: bash supabase/harness/rollback_prestate_selftest.sh <db-url>
# The database is dropped and recreated; pass a throwaway one.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ADMIN=${1:?usage: rollback_prestate_selftest.sh <admin-db-url>}
BASE=${ADMIN%/*}
DB=rbselftest
URL="$BASE/$DB"
T=/tmp/rbprestate-selftest

echo "== building a throwaway tree at $T"
rm -rf "$T"; mkdir -p "$T/supabase/migrations" "$T/supabase/rollback" "$T/scripts"
cp "$ROOT/supabase/harness/rollback_prestate_harness.sh" "$T/supabase/harness/" 2>/dev/null || {
  mkdir -p "$T/supabase/harness"; cp "$ROOT/supabase/harness/rollback_prestate_harness.sh" "$T/supabase/harness/"; }
cp "$ROOT/scripts/run_rollback.sh" "$T/scripts/"
# the runner checks the file before it runs it (tool/check_rollback_file.py), so the
# throwaway tree needs that checker too, or every case fails at the runner instead of
# at the thing it is testing
mkdir -p "$T/tool"
cp "$ROOT"/tool/check_rollback_file.py "$ROOT"/tool/check_rollback_sql.py "$T/tool/"

psql "$ADMIN" -X -q -c "DROP DATABASE IF EXISTS $DB" >/dev/null 2>&1
psql "$ADMIN" -X -q -c "CREATE DATABASE $DB" >/dev/null 2>&1 || { echo "cannot create $DB"; exit 1; }

# the two bodies a migration in this tree will replace
psql "$URL" -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;
SQL
PRE_A=$(psql "$URL" -X -q -At -c "SELECT md5(pg_get_functiondef('public.selftest_a()'::regprocedure))")
PRE_B=$(psql "$URL" -X -q -At -c "SELECT md5(pg_get_functiondef('public.selftest_b()'::regprocedure))")
echo "  pre-state: selftest_a ${PRE_A:0:8}, selftest_b ${PRE_B:0:8}"

# the migration both rollbacks claim to undo
cat > "$T/supabase/migrations/999_selftest.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $$ SELECT 10 $$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $$ SELECT 20 $$;
SQL

# case 1: restores the exact pre-state, and carries that body's md5 as its pin
cat > "$T/supabase/rollback/999_selftest_rollback.sql" <<SQL
-- a rollback that restores what the migration replaced, pinned to the pre-state
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS \$fn\$ SELECT 1 \$fn\$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS \$fn\$ SELECT 2 \$fn\$;
-- pin: $PRE_A
DO \$chk\$
BEGIN
  IF md5(pg_get_functiondef('public.selftest_a()'::regprocedure)) <> '$PRE_A' THEN
    RAISE EXCEPTION 'selftest rollback postcheck: selftest_a did not read back as the pre-state';
  END IF;
END \$chk\$;
SQL

# case 2: the 913 shape - restores a body this database never had, and pins that
# same wrong body, so it passes its own postcheck while undoing the wrong thing
cat > "$T/supabase/rollback/999_selftest_rollback_foreign.sql" <<SQL
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS \$fn\$ SELECT 999 \$fn\$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS \$fn\$ SELECT 2 \$fn\$;
-- pin: 00000000000000000000000000000000
DO \$chk\$
BEGIN
  IF md5(pg_get_functiondef('public.selftest_a()'::regprocedure)) <> '00000000000000000000000000000000' THEN
    RAISE EXCEPTION 'selftest rollback postcheck: not the body this file expects';
  END IF;
END \$chk\$;
SQL

# case 3: restores a wrong body with no pin at all, so only the comparison can see it
cat > "$T/supabase/rollback/999_selftest_rollback_wrong.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 1 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $fn$ SELECT 77 $fn$;
SQL

run_case() { # $1 label, $2 rollback file, $3 expected (PASS|FAIL)
  local label=$1 rb=$2 expect=$3 out rc verdict
  cp "$rb" "$T/supabase/rollback/999_selftest_rollback.sql"
  psql "$URL" -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;
SQL
  out=$(bash "$T/supabase/harness/rollback_prestate_harness.sh" "$URL" 999 --keep 2>&1); rc=$?
  if [ $rc -eq 0 ]; then verdict=PASS; else verdict=FAIL; fi
  echo
  echo "== $label"
  echo "$out" | sed 's/^/  /' | tail -6
  if [ "$verdict" = "$expect" ]; then
    echo "  -> $verdict as expected"
    return 0
  fi
  echo "  -> $verdict, but the harness had to $expect here"
  return 1
}

ok=0; bad=0
cp "$T/supabase/rollback/999_selftest_rollback.sql" /tmp/rb_case1.sql
run_case "case 1: exact restore"            /tmp/rb_case1.sql PASS && ok=$((ok+1)) || bad=$((bad+1))
run_case "case 2: foreign body, pinned"     "$T/supabase/rollback/999_selftest_rollback_foreign.sql" FAIL && ok=$((ok+1)) || bad=$((bad+1))
run_case "case 3: wrong body, no pins"      "$T/supabase/rollback/999_selftest_rollback_wrong.sql"   FAIL && ok=$((ok+1)) || bad=$((bad+1))

echo
if [ "$bad" -eq 0 ]; then
  echo "SELFTEST PASS: $ok of 3 cases behaved as expected"
else
  echo "SELFTEST FAIL: $bad of 3 cases did not"
  exit 1
fi
