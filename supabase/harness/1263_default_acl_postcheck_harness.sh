#!/usr/bin/env bash
# 1263 harness: proves the postcheck REFUSES on the harm, and does not refuse on anything else.
#
# 1263 changes nothing. It raises when a table in schema public is owned by a role whose table default
# grants anon or authenticated a write - the state the baseline's swallowed ALTER DEFAULT PRIVILEGES
# produces the moment a table is created through the Studio as supabase_admin. A check that has never
# been seen refusing is a check nobody knows the shape of, and one that has never been seen passing
# cannot be told from one that always fails. This runs both, plus the controls.
#
#   caseA  a table created under a dirty supabase_admin default, applied by a role that is NOT a
#          member of supabase_admin: must FAIL, naming the table, its owner, current_user, and the
#          membership as false.
#   caseE  the read-back, run straight after caseA: the table and the default are still there, which
#          is what "asserts and does not perform" means. This is the case that stops a future edit
#          turning the guard into a fix that hides what it found.
#   caseB  the same table, applied by a role that IS a member of supabase_admin: must FAIL too, with
#          the membership reported true. The check is about the table, not about who is asking.
#   caseD  the same table attached to an extension: must PASS while the default is still dirty. That
#          exclusion is what keeps spatial_ref_sys - the one such table in production - out of it.
#   caseC  no such table and a clean default: must PASS, and must say what it checked.
#
# The file under test is the shipped file, applied as psql input, exactly as the applier runs it.
#
# SAFETY: the endpoint host must be exactly localhost / 127.0.0.1 / [::1], the prod and staging
# project refs are refused anywhere in the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, the
# database is CREATE-first with a random name, and only databases this run created are dropped.
# The connecting role must be a superuser (or hold CREATEROLE and membership in supabase_admin) so it
# can create the roles and plant the default the check reads.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./1263_default_acl_postcheck_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG="$HERE/../migrations/1263_default_acl_client_writes_postcheck.sql"

ADMIN_URL="${1:?usage: 1263_default_acl_postcheck_harness.sh <admin-db-url>}"

fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case()   { echo "CASE FAILURE: $1" >&2; exit 2; }

[ "${HARNESS_CONFIRM_DISPOSABLE:-}" = "yes" ] \
  || fail_safety "set HARNESS_CONFIRM_DISPOSABLE=yes to confirm a disposable database"

case "$ADMIN_URL" in
  *bttnlkmwhorjamzemwda*) fail_safety "PROD project ref detected in target URL";;
  *adcgqoccrgauqdoplsgg*) fail_safety "staging project ref detected; staging is not disposable";;
esac
case "$ADMIN_URL" in
  *\?*|*'&'*|*'#'*) fail_safety "URI query parameters and fragments are not allowed";;
esac
for V in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS PGCONNECT_TIMEOUT PGSSLMODE PGTARGETSESSIONATTRS; do
  unset "$V" || true
done

HOSTPORT="$(printf '%s' "$ADMIN_URL" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/@]*@)?([^/]*)/.*$#\2#')"
HOST="$(printf '%s' "$HOSTPORT" | sed -E 's/^(\[[0-9a-fA-F:]+\]|[^:]+)(:[0-9]+)?$/\1/')"
case "$HOST" in
  localhost|127.0.0.1|"[::1]") ;;
  *) fail_safety "host must be exactly localhost, 127.0.0.1 or [::1], got: $HOST";;
esac

[ -r "$MIG" ] || fail_safety "migration not readable: $MIG"

TMP="$(mktemp -d)"
CREATED=()
cleanup() {
  for db in "${CREATED[@]:-}"; do
    [ -n "$db" ] && psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$db\"" >/dev/null 2>&1 || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

newdb() {
  local db i
  for i in 1 2 3; do
    db="h1263_$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
    if psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$db\"" >/dev/null 2>&1; then
      CREATED+=("$db"); NEWDB="$db"; return 0
    fi
  done
  return 1
}
newdb || fail_safety "could not create a throwaway database (needs CREATEDB on $ADMIN_URL)"
BASE_URL="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')"
DSN="$BASE_URL/$NEWDB"
psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

# Roles are cluster-wide, so each is created only if absent: a real disposable target already has
# anon, authenticated, service_role and postgres, and a second run must not die on "already exists".
make_roles() {
  psql_db -c "
    DO \$roles\$
    DECLARE r text;
    BEGIN
      FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','supabase_admin','postgres'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
          EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
      END LOOP;
      FOREACH r IN ARRAY ARRAY['h1263_outsider','h1263_member'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
          EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
      END LOOP;
    END
    \$roles\$;
    CREATE SCHEMA IF NOT EXISTS public;
    GRANT USAGE, CREATE ON SCHEMA public TO anon, authenticated, supabase_admin, postgres, h1263_outsider, h1263_member;
    GRANT supabase_admin TO h1263_member;
  " >/dev/null || fail_case "could not create the roles the check names"
}

run_migration_as() { # role
  MIG_OUT="$({ echo "SET ROLE $1;"; cat "$MIG"; } | psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 2>&1)"
  MIG_RC=$?
}

plant_default() {
  psql_db -c "ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT INSERT, UPDATE, DELETE, TRUNCATE ON TABLES TO anon, authenticated;" >/dev/null \
    || fail_case "could not plant the default"
}
clear_default() {
  psql_db -c "ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM anon, authenticated;" >/dev/null \
    || fail_case "could not revoke the default"
}
make_table_as() { # role table
  psql_db -c "SET ROLE $1; CREATE TABLE public.$2 (id int); RESET ROLE;" >/dev/null \
    || fail_case "could not create public.$2 as $1"
}
expect_refusal() { # label role must_contain...
  local label="$1" role="$2"; shift 2
  echo "$label: exit $MIG_RC :: $(printf '%s' "$MIG_OUT" | tr '\n' ' ' | cut -c1-500)"
  [ "$MIG_RC" -ne 0 ] || fail_case "$label: the postcheck PASSED over a table that arrived client-writable, which is the one thing it exists to refuse"
  printf '%s' "$MIG_OUT" | grep -q '1263:' \
    || fail_case "$label: it failed, but not with 1263's own message - a failure for another reason proves nothing"
  printf '%s' "$MIG_OUT" | grep -q "current_user is $role" \
    || fail_case "$label: the message does not name current_user as $role"
  local want
  for want in "$@"; do
    printf '%s' "$MIG_OUT" | grep -q "$want" \
      || fail_case "$label: the message does not contain '$want'"
  done
}
expect_pass() { # label
  echo "$1: exit $MIG_RC :: $(printf '%s' "$MIG_OUT" | tr '\n' ' ' | cut -c1-300)"
  [ "$MIG_RC" -eq 0 ] || fail_case "$1: the postcheck refused a database with no client-writable table: $MIG_OUT"
  printf '%s' "$MIG_OUT" | grep -q 'no table in schema public is owned by a role whose table default' \
    || fail_case "$1: it passed without saying what it checked - a silent pass is indistinguishable from a check that never ran"
}

make_roles

echo "== caseA (a table created under a dirty supabase_admin default, applier not a member)"
plant_default
make_table_as supabase_admin h1263_t
run_migration_as h1263_outsider
expect_refusal caseA h1263_outsider 'h1263_t' 'owned by supabase_admin' "'MEMBER') is false"

echo "== caseE (read-back: the refusal changed nothing)"
T_AFTER="$(psql_db -c "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='h1263_t'")"
D_AFTER="$(psql_db -c "select count(*) from pg_default_acl d cross join lateral aclexplode(d.defaclacl) a where d.defaclobjtype='r' and pg_get_userbyid(a.grantee) in ('anon','authenticated') and a.privilege_type='INSERT'")"
echo "   after the refusal: h1263_t present=$T_AFTER, anon/authenticated INSERT default rows=$D_AFTER"
[ "$T_AFTER" = "1" ] || fail_case "caseE: the table is gone after a run that raised - the file performed the fix instead of asserting the invariant"
[ "$D_AFTER" != "0" ] || fail_case "caseE: the default is gone after a run that raised - the file performed the fix instead of asserting the invariant"
echo "   the table and the default are both unchanged: the file asserts and does not perform"

echo "== caseB (the same table, applier IS a member of supabase_admin)"
run_migration_as h1263_member
expect_refusal caseB h1263_member 'h1263_t' "'MEMBER') is true"

echo "== caseD (the same table attached to an extension, default still dirty)"
psql_db -c "ALTER EXTENSION plpgsql ADD TABLE public.h1263_t;" >/dev/null \
  || fail_case "caseD: could not attach the table to an extension"
run_migration_as h1263_outsider
expect_pass caseD

echo "== caseC (no such table, clean default)"
psql_db -c "ALTER EXTENSION plpgsql DROP TABLE public.h1263_t;" >/dev/null \
  || fail_case "caseC: could not detach the table from the extension"
psql_db -c "DROP TABLE public.h1263_t;" >/dev/null || fail_case "caseC: could not drop the table"
clear_default
run_migration_as h1263_outsider
expect_pass caseC

echo "1263 postcheck: OK (refuses a table that arrived client-writable, for any creating role and whoever is asking, changes nothing, excludes extension tables, and passes once no such table exists)"
exit 0
