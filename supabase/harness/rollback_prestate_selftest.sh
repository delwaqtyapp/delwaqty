#!/usr/bin/env bash
# Self-test for rollback_prestate_harness.sh: proves the harness can fail, and
# fails for the right reason.
#
# A test that cannot go red is not a test, and this one exists to catch a class of
# defect that passes every other check in the repository - a rollback that exits 0,
# prints no ERROR, and restores the wrong body. So the harness is run three times
# against a throwaway tree built here, with no dependency on the real schema, the
# real migrations or any captured body:
#
#   case 1  a rollback that restores the exact pre-state            -> must PASS
#   case 2  a rollback that restores a body from outside the chain,
#           with its postcheck pinning that same wrong body         -> must FAIL at
#           the pin check, before the migration is even applied
#   case 3  a rollback that restores a wrong body with no pins at
#           all, so only the comparison can catch it                -> must FAIL at
#           the comparison, after the rollback committed
#
# Each case asserts the stage it failed at, not merely that the exit code was
# non-zero: a harness that fails for the wrong reason looks identical to one that
# fails for the right reason, which is how the first CI run of this harness managed
# to say "could not snapshot the database" and nothing else. Each case also asserts
# the database state around the run - before the migration, and after a refusal -
# so a case cannot pass by failing early on something unrelated.
#
# Usage: bash supabase/harness/rollback_prestate_selftest.sh <admin-db-url>
# The database it creates is uniquely named, it refuses to run if that name already
# exists, and it drops only the database it created.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ADMIN=${1:?usage: rollback_prestate_selftest.sh <admin-db-url>}
BASE=${ADMIN%/*}
DB="rbselftest_$$_${RANDOM}"
URL="$BASE/$DB"
T=$(mktemp -d) || { echo "cannot create a scratch directory"; exit 1; }

created=0
cleanup() {
  if [ "$created" = 1 ]; then
    psql "$ADMIN" -X -q -c "DROP DATABASE IF EXISTS \"$DB\"" >/dev/null 2>&1 || true
  fi
  rm -rf "$T"
}
trap cleanup EXIT

exists=$(psql "$ADMIN" -X -q -At -c "SELECT 1 FROM pg_database WHERE datname = '$DB'")
if [ -n "$exists" ]; then
  echo "refusing: a database named $DB already exists on this server and this test did not create it"
  exit 1
fi

echo "== building a throwaway tree at $T"
mkdir -p "$T/supabase/migrations" "$T/supabase/rollback" "$T/supabase/harness" "$T/scripts" "$T/tool"
cp "$ROOT/supabase/harness/rollback_prestate_harness.sh" "$T/supabase/harness/"
cp "$ROOT/scripts/run_rollback.sh" "$T/scripts/"
cp "$ROOT"/tool/check_rollback_file.py "$ROOT"/tool/check_rollback_sql.py "$T/tool/"

psql "$ADMIN" -X -q -c "CREATE DATABASE \"$DB\"" >/dev/null 2>&1 || { echo "cannot create $DB"; exit 1; }
created=1

reset_to_pre() {
  psql "$URL" -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 1 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $fn$ SELECT 2 $fn$;
SQL
}
pre_md5() { psql "$URL" -X -q -At -c "SELECT md5(pg_get_functiondef('public.$1()'::regprocedure))"; }

reset_to_pre || { echo "fixture creation failed"; exit 1; }
PRE_A=$(pre_md5 selftest_a); PRE_B=$(pre_md5 selftest_b)
echo "  pre-state: selftest_a ${PRE_A:0:8}, selftest_b ${PRE_B:0:8}"

cat > "$T/supabase/migrations/999_selftest.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 10 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $fn$ SELECT 20 $fn$;
SQL

# case 1: restores the exact pre-state, and carries that body's md5 as its pin
cat > "$T/supabase/rollback/999_selftest_rollback.sql" <<SQL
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
cat > "$T/supabase/rollback/999_selftest_rollback_foreign.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 999 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $fn$ SELECT 2 $fn$;
-- pin: 00000000000000000000000000000000
DO $chk$
BEGIN
  IF md5(pg_get_functiondef('public.selftest_a()'::regprocedure)) <> '00000000000000000000000000000000' THEN
    RAISE EXCEPTION 'selftest rollback postcheck: not the body this file expects';
  END IF;
END $chk$;
SQL

# case 3: restores a wrong body with no pin at all, so only the comparison can see it
cat > "$T/supabase/rollback/999_selftest_rollback_wrong.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 1 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_b() RETURNS int LANGUAGE sql AS $fn$ SELECT 77 $fn$;
SQL

# case 4: leaves behind a function its migration created
cat > "$T/supabase/migrations/998_selftest_creates.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS $fn$ SELECT 10 $fn$;
CREATE OR REPLACE FUNCTION public.selftest_orphan() RETURNS int LANGUAGE sql AS $fn$ SELECT 1 $fn$;
SQL
cat > "$T/supabase/rollback/998_selftest_creates_rollback.sql" <<SQL
CREATE OR REPLACE FUNCTION public.selftest_a() RETURNS int LANGUAGE sql AS \$fn\$ SELECT 1 \$fn\$;
-- pin: $PRE_A
SQL

run_case() { # $1 label, $2 rollback file, $3 expected verdict, $4 expected phrase, $5 migration number
  local label=$1 rb=$2 expect=$3 phrase=$4 num=$5 out rc verdict
  cp "$rb" "$T/supabase/rollback/${num}_selftest_rollback.sql"
  reset_to_pre
  local a0 b0; a0=$(pre_md5 selftest_a); b0=$(pre_md5 selftest_b)
  if [ "$a0" != "$PRE_A" ] || [ "$b0" != "$PRE_B" ]; then
    echo "  $label: the fixture was not reset to the pre-state before the run"; return 1
  fi
  out=$(bash "$T/supabase/harness/rollback_prestate_harness.sh" "$URL" "$num" --keep 2>&1); rc=$?
  verdict=PASS; [ $rc -ne 0 ] && verdict=FAIL
  echo
  echo "== $label"
  echo "$out" | sed 's/^/  /' | tail -8
  if [ "$verdict" != "$expect" ]; then
    echo "  -> $verdict, but the harness had to $expect here"; return 1
  fi
  if [ -n "$phrase" ] && ! grep -qF "$phrase" <<<"$out"; then
    echo "  -> failed, but not at the expected stage: no \"$phrase\" in the output"; return 1
  fi
  echo "  -> $verdict as expected${phrase:+ at \"$phrase\"}"
  return 0
}

cp "$T/supabase/rollback/999_selftest_rollback.sql" "$T/case1_rollback.sql"
ok=0; bad=0
run_case "case 1: exact restore"          "$T/case1_rollback.sql" PASS "PASS: every function the rollback touches" 999 && ok=$((ok+1)) || bad=$((bad+1))

# case 2 must fail at the pin check and must leave the database untouched
run_case "case 2: foreign body, pinned"   "$T/supabase/rollback/999_selftest_rollback_foreign.sql" FAIL "pins a body this database does not have" 999 && ok=$((ok+1)) || bad=$((bad+1))
if [ "$(pre_md5 selftest_a)" != "$PRE_A" ] || [ "$(pre_md5 selftest_b)" != "$PRE_B" ]; then
  echo "  case 2 left the database changed, and it refuses before applying anything"; bad=$((bad+1))
fi

run_case "case 3: wrong body, no pins"    "$T/supabase/rollback/999_selftest_rollback_wrong.sql" FAIL "are not what they were before the migration" 999 && ok=$((ok+1)) || bad=$((bad+1))

run_case "case 4: created function left behind" "$T/supabase/rollback/998_selftest_creates_rollback.sql" FAIL "created by the migration and still there after the rollback" 998 && ok=$((ok+1)) || bad=$((bad+1))

echo
if [ "$bad" -eq 0 ]; then
  echo "SELFTEST PASS: $ok of 4 cases behaved as expected"
else
  echo "SELFTEST FAIL: $bad of 4 cases did not"
  exit 1
fi
