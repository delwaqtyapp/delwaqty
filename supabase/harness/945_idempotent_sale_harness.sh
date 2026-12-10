#!/usr/bin/env bash
# 945 harness: proves pos_create_sale is idempotent when two same-key calls
# actually overlap, with two real sessions and a gate rather than a sleep.
#
# Why this file exists. A pgTAP file is one session, so the case that broke is
# invisible to it: the loser cannot even reach the insert while the winner is
# uncommitted. 896 says the same thing in its header about the remittance scan,
# and 877 built the machinery - two live sessions, the function body extracted
# from the migration files so the test cannot drift from what ships, and a gate
# on observed lock state instead of an elapsed-time assertion (877's predecessor
# failed CI at 2238ms while the lock order was correct).
#
# What it proves, four cases, each in its own throwaway database. The fix is
# installed by applying the migration FILE by path rather than by pasting a copy
# of its body, so the file's own precondition, its postcheck and its md5 land in
# the same run; before that, 693's body is installed and asserted by md5 rather
# than assumed, because the precondition accepts exactly that body:
#
#   case1  693 body (the negative control, what master ships today). A commits
#          nothing until the gate opens; B calls with the same key and blocks on
#          the unique index; the gate opens, A commits, and B DIES with 23505.
#          That is the defect: a till retrying after a dropped connection gets
#          an error instead of the sale it already made. This case must fail
#          that way, and the harness asserts the failure - if it ever passes,
#          the defect is back or the extraction is wrong, and both are red.
#
#   case2  945 body (the fix). Same A, same B. The probe shows B waiting on an
#          ADVISORY lock, not on a transaction id - that is the lock being taken
#          before the replay lookup. The gate opens, A commits, B returns the
#          winner's sale with idempotent true, exactly one pos_sales row exists,
#          and the stock moved by ONE decrement.
#
#   case3  945 body with the lock stripped (the residual branch, which the lock
#          alone cannot prove). B gets past the lookup, prices the cart, blocks
#          on the index, and when A commits it takes 23505 - and the handler
#          returns the winner's sale anyway, with the loser's stock decrement
#          rolled back. This is the half 424b dropped.
#
#   case4  the business-error path, which no race case reaches: two lines, the
#          first decrements 100 -> 98, the second has stock 0 and raises
#          OUT_OF_STOCK. The first line's decrement must be gone, the error must
#          be the business one rather than 23505, and no sale row may exist.
#          This is the case that decides whether 400's sub-block earns its
#          place: set HARNESS_CASE4_VARIANT to a body built without it and the
#          assertion runs against both shapes, so "the sub-block is what rolls
#          the decrement back" is a measurement rather than a claim.
#
# SAFETY: same guards as 439/877 - the endpoint host must be exactly localhost,
# 127.0.0.1 or [::1], the prod and staging project refs are refused anywhere in
# the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, the database is
# CREATE-first with a random name, and only databases this run created are
# dropped.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./945_idempotent_sale_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_DIR="$HERE/../migrations"
MIG_OLD="$MIG_DIR/693_pos_transfer_reference.sql"
MIG_NEW="${HARNESS_MIG_NEW:-$MIG_DIR/945_pos_sale_idempotent_race_lock.sql}"
OLD_MD5='b5e4ff8cda076856a917012b48397bfd'

MERCHANT='9e450000-0000-0000-0000-000000000001'
OWNER='9e450000-0000-0000-0000-000000000002'
PRODUCT='9e450000-0000-0000-0000-000000000003'
PRODUCT2='9e450000-0000-0000-0000-000000000004'
KEY='zz-945-race-key'
GATE_A=945001
GATE_B=945002

ADMIN_URL="${1:?usage: 945_idempotent_sale_harness.sh <admin-db-url>}"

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

for f in "$MIG_OLD" "$MIG_NEW"; do
  [ -r "$f" ] || fail_safety "migration not readable: $f"
done

WORK="$(mktemp -d)"
DB="h945_$(date +%s)_$RANDOM"
CREATED=0
cleanup() {
  if [ "$CREATED" = 1 ]; then
    psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$DB\" WITH (FORCE)" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# ── bodies, extracted from the files that ship ──────────────────────────────
python3 - "$MIG_OLD" "$MIG_NEW" "$WORK" <<'PY' || fail_safety "could not extract the function bodies"
import sys
old_p, new_p, out = sys.argv[1], sys.argv[2], sys.argv[3]

old_src = open(old_p).read()
i = old_src.index('AS $body$') + len('AS $body$')
j = old_src.index('$body$;$fn$;')
open(out + '/body_693.sql', 'w').write(old_src[i:j])

new_src = open(new_p).read()
i = new_src.index('AS $body$') + len('AS $body$')
j = new_src.index('$body$;\n')
new_body = new_src[i:j]
open(out + '/body_945.sql', 'w').write(new_body)

# the residual branch: the 945 body with the lock taken out. This is a
# deliberate mutation, not a shipped variant - it exists so the handler is
# proved rather than assumed, and it is never applied to a real database.
lock = """  IF p_idempotency_key IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(
      hashtext(p_merchant_id::text || ':' || p_idempotency_key));
  END IF;
"""
assert new_body.count(lock) == 1, 'the lock block is not exactly once in the 945 body'
open(out + '/body_945_nolock.sql', 'w').write(new_body.replace(lock, ''))
PY

DB_URL="$(printf '%s' "$ADMIN_URL" | sed -E "s#/[^/]*\$#/$DB#")"

q() { psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -At "$@"; }
qq() { psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 "$@"; }

psql "$ADMIN_URL" -X -q -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"$DB\"" >/dev/null \
  || fail_case "could not create the throwaway database"
CREATED=1

# ── stubs: only what the function touches, with the index that matters ──────
qq >/dev/null <<'SQL'
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

CREATE TABLE public.users (
  id uuid PRIMARY KEY,
  account_status text
);
CREATE TABLE public.merchants (
  id uuid PRIMARY KEY,
  owner_user_id uuid,
  name text,
  type text,
  status text DEFAULT 'active'
);
CREATE TABLE public.products (
  id uuid PRIMARY KEY,
  merchant_id uuid,
  name text,
  price numeric DEFAULT 10,
  is_available boolean DEFAULT true
);
-- what _price_order_line decrements: the harness's stand-in for product stock
CREATE TABLE public.stock (
  product_id uuid PRIMARY KEY,
  qty int NOT NULL
);
CREATE TABLE public.pos_sales (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  cashier_user_id uuid NOT NULL,
  items jsonb NOT NULL,
  subtotal numeric NOT NULL,
  discount numeric DEFAULT 0 NOT NULL,
  total_amount numeric NOT NULL,
  payment_method text DEFAULT 'cash' NOT NULL,
  customer_name text,
  notes text,
  status text DEFAULT 'completed' NOT NULL,
  idempotency_key text,
  cash_tendered numeric,
  cash_change numeric,
  transfer_ref text,
  created_at timestamptz DEFAULT now() NOT NULL
);
-- 400's index, by the name 945's precondition looks for
CREATE UNIQUE INDEX pos_sales_merchant_idempotency_uq
  ON public.pos_sales (merchant_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;
CREATE TABLE public.platform_commissions (
  member_id uuid,
  reference_type text,
  reference_id uuid,
  gross_amount numeric,
  commission_rate numeric,
  commission_amount numeric,
  net_amount numeric,
  currency text,
  status text,
  UNIQUE (reference_type, reference_id)
);

CREATE FUNCTION public._is_merchant_owner_only(p_merchant_id uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid());
$$;
CREATE FUNCTION public._cashier_entitlement_ok(p_merchant_id uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$ SELECT true; $$;
CREATE FUNCTION public.get_commission_rate(p_kind text, p_type text, p_owner uuid) RETURNS numeric
LANGUAGE sql STABLE AS $$ SELECT 0::numeric; $$;
CREATE FUNCTION public.calculate_commission(p_amount numeric, p_rate numeric) RETURNS numeric
LANGUAGE sql STABLE AS $$ SELECT round(p_amount * p_rate / 100.0, 2); $$;
-- pricing: one line, one decrement. The decrement is the side effect case3
-- proves gets rolled back.
CREATE FUNCTION public._price_order_line(p_merchant_id uuid, p_item jsonb, p_check boolean)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_pid uuid := (p_item->>'product_id')::uuid; v_qty int := (p_item->>'quantity')::int;
        v_price numeric; v_left int;
BEGIN
  SELECT price INTO v_price FROM public.products WHERE id = v_pid AND merchant_id = p_merchant_id;
  IF v_price IS NULL THEN RAISE EXCEPTION 'PRODUCT_NOT_FOUND'; END IF;
  UPDATE public.stock SET qty = qty - v_qty WHERE product_id = v_pid RETURNING qty INTO v_left;
  IF v_left IS NULL OR v_left < 0 THEN RAISE EXCEPTION 'OUT_OF_STOCK'; END IF;
  RETURN jsonb_build_object(
    'product_id', v_pid, 'name', 'race item', 'name_ar', 'صنف',
    'unit_price', v_price, 'total_price', v_price * v_qty, 'modifiers', '[]'::jsonb);
END $$;

SQL

# the fixture rows, with the ids the rest of the script uses
qq >/dev/null <<SQL
INSERT INTO public.users(id, account_status) VALUES ('$OWNER', 'active');
INSERT INTO public.merchants(id, owner_user_id, name, type, status)
  VALUES ('$MERCHANT', '$OWNER', '945 race fixture', 'shop', 'active');
INSERT INTO public.products(id, merchant_id, name, price)
  VALUES ('$PRODUCT', '$MERCHANT', 'race item', 10);
INSERT INTO public.products(id, merchant_id, name, price)
  VALUES ('$PRODUCT2', '$MERCHANT', 'sold out item', 10);
INSERT INTO public.stock(product_id, qty) VALUES ('$PRODUCT', 100);
INSERT INTO public.stock(product_id, qty) VALUES ('$PRODUCT2', 0);
SQL

reset_fixture() {
  qq >/dev/null <<SQL
  TRUNCATE public.pos_sales, public.platform_commissions;
  UPDATE public.stock SET qty = 100 WHERE product_id = '$PRODUCT';
  UPDATE public.stock SET qty = 0 WHERE product_id = '$PRODUCT2';
SQL
}

install_body() { # $1 = body file
  qq >/dev/null <<SQL
  DROP FUNCTION IF EXISTS public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text);
SQL
  python3 - "$1" "$WORK/fn.sql" <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write(
"""CREATE OR REPLACE FUNCTION public.pos_create_sale(
  p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0,
  p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text,
  p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text,
  p_cash_tendered numeric DEFAULT NULL, p_transfer_ref text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $body$""" + body + "$body$;\n"
 + "REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM PUBLIC;\n"
 + "GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO authenticated, service_role;\n")
PY
  qq -f "$WORK/fn.sql" >/dev/null || fail_case "could not install the body from $1"
}

body_md5() { # $1 = body file
  python3 -c 'import hashlib,sys;print(hashlib.md5(open(sys.argv[1]).read().encode()).hexdigest())' "$1"
}

assert_body_md5() { # $1 = expected md5, $2 = what failed
  local got
  got=$(q -c "SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)'::regprocedure")
  [ "$got" = "$1" ] || fail_case "$2 (installed prosrc md5 $got, expected $1)"
}

install_case() { # $1 = migration|body, $2 = body file
  if [ "$1" = "migration" ]; then
    install_body "$WORK/body_693.sql"
    assert_body_md5 "$OLD_MD5" "693's body did not install, so the migration's precondition is not the one being tested"
    psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$MIG_NEW" >/dev/null \
      || fail_case "could not apply $MIG_NEW by path"
    assert_body_md5 "$(body_md5 "$WORK/body_945.sql")" "the migration did not install the body it ships"
  else
    install_body "$2"
  fi
}

sale_sql() { # $1 = out file, $2 = key
  cat > "$1" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub', '$OWNER', true);
SELECT public.pos_create_sale(
  '$MERCHANT'::uuid,
  jsonb_build_array(jsonb_build_object('product_id', '$PRODUCT', 'qty', 2)),
  0, 'cash', NULL, NULL, '$2') AS result;
\\echo __SALE_DONE__
COMMIT;
SQL
}

# A shell background job's pid is the psql client, not the server backend, so
# every session names itself and the probes look the backend up by that name.
# Both pg_stat_activity lookups are scoped to this run's database: the harness
# may share a cluster with another database, and an application_name is not
# unique across a cluster, so an unscoped lookup could read a session that is
# not this run's and every probe below would be measuring the wrong backend.
backend_pid() { # $1 = application_name
  q -c "SELECT pid FROM pg_stat_activity WHERE application_name = '$1' AND datname = current_database() LIMIT 1" 2>/dev/null
}

wait_for() { # $1 = application_name, $2 = locktype, $3 = timeout tenths
  local i=0 pid
  while [ "$i" -lt "${3:-100}" ]; do
    pid=$(backend_pid "$1")
    if [ -n "$pid" ]; then
      local n
      n=$(q -c "SELECT count(*) FROM pg_locks WHERE pid = $pid AND locktype = '$2' AND NOT granted" 2>/dev/null || echo 0)
      [ "$n" != "0" ] && return 0
    fi
    sleep 0.1; i=$((i+1))
  done
  return 1
}

not_waiting_on() { # $1 = application_name, $2 = locktype
  local pid n
  pid=$(backend_pid "$1"); [ -z "$pid" ] && return 0
  n=$(q -c "SELECT count(*) FROM pg_locks WHERE pid = $pid AND locktype = '$2' AND NOT granted" 2>/dev/null || echo 0)
  [ "$n" = "0" ]
}

wait_gone() { # $1 = application_name, $2 = timeout tenths
  local i=0
  while [ "$i" -lt "${2:-300}" ]; do
    [ -z "$(backend_pid "$1")" ] && return 0
    sleep 0.1; i=$((i+1))
  done
  return 1
}

run_case() { # $1 = migration|body, $2 = body file, $3 = case name, $4 = expect (dies|replays), $5 = expect wait locktype
  local mode="$1" body="$2" name="$3" expect="$4" wantlock="$5"
  install_case "$mode" "$body"
  reset_fixture
  rm -f "$WORK/a.out" "$WORK/b.out"
  sale_sql "$WORK/a.sql" "$KEY"
  sale_sql "$WORK/b.sql" "$KEY"

  # the gate: this session holds GATE_A, and session A blocks on it AFTER its
  # sale, so A's transaction is open and its row is uncommitted when B starts.
  rm -f "$WORK/holder.ready"
  PGAPPNAME=h945_hold psql "$DB_URL" -X -q -c "SELECT pg_advisory_lock($GATE_A);" \
       -c "\\! touch $WORK/holder.ready" -c "SELECT pg_sleep(600);" >/dev/null 2>&1 &
  local HOLDER=$!
  local w=0
  while [ ! -f "$WORK/holder.ready" ]; do
    sleep 0.1; w=$((w+1))
    [ "$w" -gt 100 ] && { kill "$HOLDER" 2>/dev/null; fail_case "$name: the gate holder never took its lock"; }
  done

  sed -i "s#^\\\\echo __SALE_DONE__#SELECT pg_advisory_lock($GATE_A); -- gate: blocks until the holder releases\n\\\\echo __SALE_DONE__#" "$WORK/a.sql"
  # ON_ERROR_STOP=0 on purpose, and stated here rather than inside the generated file: these two
  # sessions are judged by what the sale DID, and a case whose sale is expected to fail still has to
  # reach its own \echo marker and COMMIT/ROLLBACK. The flag belongs to whoever reads this call -
  # a `\set ON_ERROR_STOP 0` in the file overrode the caller's value silently, so a `-v` passed here
  # was not a guard at all.
  PGAPPNAME=h945_a psql "$DB_URL" -X -q -At -v ON_ERROR_STOP=0 -f "$WORK/a.sql" > "$WORK/a.out" 2>&1 &
  local A=$!
  # A must now be holding its open transaction, waiting on the gate
  wait_for h945_a advisory 100 || { echo "--- A said:"; cat "$WORK/a.out"; kill "$A" "$HOLDER" 2>/dev/null; fail_case "$name: session A never reached the gate"; }

  PGAPPNAME=h945_b psql "$DB_URL" -X -q -At -v ON_ERROR_STOP=0 -f "$WORK/b.sql" > "$WORK/b.out" 2>&1 &
  local B=$!

  if [ -n "$wantlock" ]; then
    wait_for h945_b "$wantlock" 100 || { echo "--- B said:"; cat "$WORK/b.out"; kill "$A" "$B" "$HOLDER" 2>/dev/null; fail_case "$name: session B never waited on $wantlock"; }
    # and it must NOT be waiting on a transaction id: that would mean it got
    # past the lookup and reached the insert, which is the defect.
    if [ "$wantlock" = "advisory" ]; then
      not_waiting_on h945_b transactionid \
        || { kill "$A" "$B" "$HOLDER" 2>/dev/null; fail_case "$name: session B waited on a transaction id, so it reached the insert"; }
    fi
  fi

  # open the gate. Killing the psql client is not enough: a backend inside
  # pg_sleep only notices a dead socket when it next writes, so it would hold
  # GATE_A for the whole sleep and this harness would hang instead of failing.
  # Terminate the backend, which drops its locks immediately.
  q -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'h945_hold' AND datname = current_database()" >/dev/null
  wait "$HOLDER" 2>/dev/null
  wait "$A" 2>/dev/null
  wait_gone h945_a 300 || { kill "$A" "$B" 2>/dev/null; fail_case "$name: session A never committed"; }
  wait "$B" 2>/dev/null
  wait_gone h945_b 300 || { kill "$B" 2>/dev/null; fail_case "$name: session B never finished"; }

  local rows qty
  rows=$(q -c "SELECT count(*) FROM public.pos_sales WHERE idempotency_key = '$KEY'")
  qty=$(q -c "SELECT qty FROM public.stock WHERE product_id = '$PRODUCT'")

  if [ "$expect" = "dies" ]; then
    grep -q '23505\|duplicate key value' "$WORK/b.out" \
      || { echo "--- B said:"; cat "$WORK/b.out"; fail_case "$name: expected the loser to fail with 23505 and it did not"; }
    [ "$rows" = "1" ] || fail_case "$name: expected 1 row, found $rows"
    [ "$qty" = "98" ] || fail_case "$name: stock is $qty, expected 98 (one decrement of 2)"
    echo "  $name: the loser dies with 23505, one row, stock 98 - the defect, reproduced"
    return 0
  fi

  grep -q '"idempotent": true' "$WORK/b.out" \
    || { echo "--- B said:"; cat "$WORK/b.out"; fail_case "$name: the loser did not replay the winner's sale"; }
  local sid_a sid_b
  sid_a=$(grep -o '"sale_id": "[0-9a-f-]*"' "$WORK/a.out" | head -1)
  sid_b=$(grep -o '"sale_id": "[0-9a-f-]*"' "$WORK/b.out" | head -1)
  [ -n "$sid_a" ] && [ "$sid_a" = "$sid_b" ] \
    || fail_case "$name: the two sessions returned different sales ($sid_a vs $sid_b)"
  [ "$rows" = "1" ] || fail_case "$name: expected 1 row, found $rows"
  [ "$qty" = "98" ] || fail_case "$name: stock is $qty, expected 98 (one decrement of 2, not two)"
  echo "  $name: the loser replays $sid_a, one row, stock 98 - stock moved once"
}

case4() { # $1 = migration|body, $2 = body file, $3 = case name
  install_case "$1" "$2"
  reset_fixture
  cat > "$WORK/c4.sql" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub', '$OWNER', true);
SELECT public.pos_create_sale(
  '$MERCHANT'::uuid,
  jsonb_build_array(
    jsonb_build_object('product_id', '$PRODUCT',  'qty', 2),
    jsonb_build_object('product_id', '$PRODUCT2', 'qty', 1)),
  0, 'cash', NULL, NULL, '$KEY-c4') AS result;
\echo __C4_DONE__
ROLLBACK;
SQL
  # Same reason as the two sessions above: this case EXPECTS OUT_OF_STOCK, so the file has to survive
  # it and reach \echo __C4_DONE__ and ROLLBACK. The refusal is judged by the greps below, not by
  # psql's status.
  psql "$DB_URL" -X -q -At -v ON_ERROR_STOP=0 -f "$WORK/c4.sql" > "$WORK/c4.out" 2>&1
  grep -q 'OUT_OF_STOCK' "$WORK/c4.out" \
    || { echo "--- the call said:"; cat "$WORK/c4.out"; fail_case "$3: expected OUT_OF_STOCK"; }
  if grep -q '23505\|duplicate key' "$WORK/c4.out"; then
    echo "--- the call said:"; cat "$WORK/c4.out"
    fail_case "$3: the business error came back as a duplicate-key error"
  fi
  local q1 q2 rows
  q1=$(q -c "SELECT qty FROM public.stock WHERE product_id = '$PRODUCT'")
  q2=$(q -c "SELECT qty FROM public.stock WHERE product_id = '$PRODUCT2'")
  rows=$(q -c "SELECT count(*) FROM public.pos_sales")
  [ "$q1" = "100" ] || fail_case "$3: the first line's decrement survived (stock $q1, expected 100)"
  [ "$q2" = "0" ] || fail_case "$3: the second line's stock moved (stock $q2, expected 0)"
  [ "$rows" = "0" ] || fail_case "$3: a sale row exists after a business error"
  echo "  $3: OUT_OF_STOCK, the first line's decrement is gone, no sale row"
}

echo "== 945 idempotent sale race"
run_case body      "$WORK/body_693.sql"        "case1 693 body (negative control)"         dies    transactionid
run_case migration "$WORK/body_945.sql"        "case2 945 file applied by path (the fix)"  replays advisory
run_case body      "$WORK/body_945_nolock.sql" "case3 945 body, lock stripped (residual)"  replays transactionid
case4    migration "$WORK/body_945.sql"        "case4 business error after a partial decrement"

if [ -n "${HARNESS_CASE4_VARIANT:-}" ]; then
  case4 body "$HARNESS_CASE4_VARIANT" "case4 variant, same assertion, different body shape"
fi

echo "945 harness: every case behaved as required"
