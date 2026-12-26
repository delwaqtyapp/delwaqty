#!/usr/bin/env bash
# 1387 harness: proves T6 (the rollback contract) against the REAL
# rollback file, on a throwaway clone of h435_template carried to the
# full chain by applying every migration above 430 in numeric order -
# the same set, in the same order, that the pgTAP job's chain builder
# applies, so the database under test is the database CI tests.
#
# Cases, in order:
#   0. chain state: registry holds 46 seed rows (29 cashier / 17
#      simple-service), merchants.type is FK-bound, the written CHECK
#      is gone, and the partition functions answer as 1207/445 did.
#   1. refusal: a merchant typed with a post-registry key exists, so
#      the rollback must FAIL and name that merchant - and the
#      merchant's type must be untouched afterwards (no silent
#      conversion to 'general').
#   2. restore: the merchant flips back to an inherited type, the
#      created type row is deleted, and the rollback succeeds: the
#      1207 CHECK returns verbatim, cashier_create_shop is the 1381
#      body again (md5), the registry tables are gone, and the 1381
#      shop_type_requests table survives.
#   3. re-apply: the 1387 migration file applies cleanly on the
#      restored database - proof the rollback returned the exact
#      pre-image the migration's guard pins, not an approximation.
#
# SAFETY: identical rules to 445_harness.sh (localhost-only URL, prod
# and staging refs refused, HARNESS_CONFIRM_DISPOSABLE=yes, CREATE-first
# with random name, only this run's database is dropped, PG* vars unset).
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./1387_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
MIG="$HERE/../migrations"
ROLLBACK="$HERE/../rollback/1387_shop_types_registry_rollback.sql"
TEMPLATE="h435_template"

ADMIN_URL="${1:?usage: 1387_harness.sh <admin-db-url>}"

fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case() { echo "CASE FAILURE: $1" >&2; exit 2; }

[ "${HARNESS_CONFIRM_DISPOSABLE:-}" = "yes" ] \
  || fail_safety "set HARNESS_CONFIRM_DISPOSABLE=yes to confirm disposable databases"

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

CREATED=()
cleanup() { for db in "${CREATED[@]:-}"; do [ -n "$db" ] && psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$db\"" >/dev/null 2>&1 || true; done; }
trap cleanup EXIT

DB="zz1387_$(date +%s)_$RANDOM"
psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$DB\" TEMPLATE \"$TEMPLATE\"" \
  || fail_case "could not clone $TEMPLATE"
CREATED+=("$DB")
URL="$(printf '%s' "$ADMIN_URL" | sed -E "s#/[a-zA-Z0-9_\"'-]+\$#/$DB#")"

q() { psql "$URL" -X -q -v ON_ERROR_STOP=1 -At -c "$1"; }
assert_eq() { # assert_eq <label> <expected> <sql>
  local got
  got="$(q "$3")" || fail_case "$1 (query failed)"
  [ "$got" = "$2" ] || fail_case "$1: expected [$2], got [$got]"
  echo "ok: $1"
}

echo "== chain apply (431..head on the template clone)"
# The template already carries every migration up to 430. Apply the
# rest by path in numeric order, the way 445_harness.sh applies its
# subset: tool/apply_migration_chain.py cannot continue a partial
# database (its own-transaction files re-apply and collide with the
# template). Each applied file is registered in schema_migrations as
# the applier registers it, because later A0 guards (1398's) read the
# registry to prove their prerequisites.
python3 - "$MIG" <<'PYEOF' > /tmp/zz1387_chain_list.txt
import re, sys
from pathlib import Path
files = []
for f in Path(sys.argv[1]).glob("*.sql"):
    m = re.match(r"^(\d+)_[^/]*\.sql$", f.name)
    if m and int(m.group(1)) > 430:
        files.append((int(m.group(1)), f.name))
for _n, name in sorted(files):
    print(name)
PYEOF
# One transaction per file, the applier's own shape: migrations are
# written for a wrapped batch (504's CREATE TEMP TABLE ... ON COMMIT
# DROP evaporates under autocommit), so a bare psql -f tests a
# database the applier would never build.
while IFS= read -r f; do
  psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$MIG/$f" >/tmp/zz1387_apply.log 2>&1 \
    || { tail -40 /tmp/zz1387_apply.log >&2; fail_case "chain apply failed at $f"; }
  v="${f%%_*}"
  psql "$URL" -X -q -v ON_ERROR_STOP=1 -c "INSERT INTO supabase_migrations.schema_migrations(version) VALUES ('$v') ON CONFLICT (version) DO NOTHING" >/dev/null \
    || fail_case "chain apply could not register $f"
done < /tmp/zz1387_chain_list.txt
echo "chain applied $(wc -l < /tmp/zz1387_chain_list.txt) migrations (431..head)"

echo "== case 0: registry state"
assert_eq "46 seed rows" "46" \
  "select count(*) from public.shop_types where created_via='seed'"
assert_eq "29 cashier" "29" \
  "select count(*) from public.shop_types where surface='cashier'"
assert_eq "17 simple-service" "17" \
  "select count(*) from public.shop_types where surface='simple_service'"
assert_eq "FK bound" "1" \
  "select count(*) from pg_constraint where conname='merchants_type_fkey' and conrelid='public.merchants'::regclass and contype='f'"
assert_eq "CHECK gone" "0" \
  "select count(*) from pg_constraint where conname='merchants_type_check' and conrelid='public.merchants'::regclass"
assert_eq "petShop cashier" "t" "select public.is_cashier_type('petShop')"
assert_eq "petshop not cashier" "f" "select public.is_cashier_type('petshop')"
assert_eq "other simple" "t" "select public.is_simple_service_type('other')"

# 1427 spliced the two bodies this rollback pins, so its rollback runs
# first - undoing in reverse order is the only order either file
# accepts. It is re-applied after case 3, on the restored registry.
echo "== undo 1427 first (it spliced the bodies 1387's rollback pins)"
psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$HERE/../rollback/1427_pharmacy_shop_type_server_gate_rollback.sql" >/tmp/zz1387_rb1427.log 2>&1 \
  || { cat /tmp/zz1387_rb1427.log >&2; fail_case "1427 rollback failed before the 1387 cases"; }
echo "ok: 1427 undone"

echo "== case 1: rollback refuses over a post-registry shop"
OWNER="$(q "select gen_random_uuid()")"
SHOP="$(q "select gen_random_uuid()")"
q "insert into auth.users(id, email) values ('$OWNER', 'zz1387.harness@example.invalid')" >/dev/null
q "update public.users set account_status='active' where id='$OWNER'" >/dev/null
q "insert into public.shop_types(key, surface, name_ar, name_en, created_via) values ('zz1387_new', 'cashier', 'جديد', 'New', 'admin_request')" >/dev/null
q "insert into public.merchants(id, owner_user_id, name, type, status) values ('$SHOP', '$OWNER', 'zz1387 harness shop', 'zz1387_new', 'active')" >/dev/null

if psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$ROLLBACK" >/tmp/zz1387_rb1.log 2>&1; then
  fail_case "rollback succeeded over a post-registry shop; the refusal did not fire"
fi
grep -q "$SHOP" /tmp/zz1387_rb1.log \
  || { cat /tmp/zz1387_rb1.log >&2; fail_case "rollback refused but did not name the merchant"; }
echo "ok: refusal names the merchant"
assert_eq "type untouched by refused rollback" "zz1387_new" \
  "select type from public.merchants where id='$SHOP'"
assert_eq "registry intact after refused rollback" "47" \
  "select count(*) from public.shop_types"

echo "== case 2: rollback restores the pre-1387 state"
q "update public.merchants set type='general' where id='$SHOP'" >/dev/null
q "delete from public.shop_types where key='zz1387_new'" >/dev/null
psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$ROLLBACK" >/tmp/zz1387_rb2.log 2>&1 \
  || { cat /tmp/zz1387_rb2.log >&2; fail_case "rollback failed on a clean database"; }
echo "ok: rollback applied"
assert_eq "CHECK restored" "1" \
  "select count(*) from pg_constraint where conname='merchants_type_check' and conrelid='public.merchants'::regclass"
assert_eq "FK gone" "0" \
  "select count(*) from pg_constraint where conname='merchants_type_fkey' and conrelid='public.merchants'::regclass"
assert_eq "registry dropped" "" \
  "select coalesce(to_regclass('public.shop_types')::text, '')"
# Boolean, not the regclass text: its rendering follows search_path
# ('shop_type_requests' here), so the text form is not the fact.
assert_eq "requests table survives" "t" \
  "select to_regclass('public.shop_type_requests') is not null"
assert_eq "create_shop back to 1381 body" "98e08ceaa4d48c3b686351beda95acc4" \
  "select md5(prosrc) from pg_proc where oid='public.cashier_create_shop(text, text)'::regprocedure"
assert_eq "petShop still cashier" "t" "select public.is_cashier_type('petShop')"
assert_eq "SHOP_TYPES_MANAGE gone" "f" "select public._valid_permission('SHOP_TYPES_MANAGE')"

echo "== case 3: 1387 re-applies on the restored pre-image"
psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$MIG/1387_shop_types_registry.sql" >/tmp/zz1387_reapply.log 2>&1 \
  || { cat /tmp/zz1387_reapply.log >&2; fail_case "1387 did not re-apply after rollback"; }
echo "ok: re-applied"
assert_eq "registry back" "46" "select count(*) from public.shop_types"
assert_eq "FK back" "1" \
  "select count(*) from pg_constraint where conname='merchants_type_fkey' and conrelid='public.merchants'::regclass and contype='f'"

echo "== case 4: 1427 re-applies on the restored registry"
psql "$URL" -X -q -1 -v ON_ERROR_STOP=1 -f "$MIG/1427_pharmacy_shop_type_server_gate.sql" >/tmp/zz1387_reapply1427.log 2>&1 \
  || { cat /tmp/zz1387_reapply1427.log >&2; fail_case "1427 did not re-apply after the 1387 rollback cycle"; }
assert_eq "pharmacy gate back" "t" \
  "select exists (select 1 from pg_trigger where tgname='trg_guard_merchants_pharmacy_type' and not tgisinternal)"
echo "ok: 1427 re-applied"

echo "1387 harness: all cases pass"
