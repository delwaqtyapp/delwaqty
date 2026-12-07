#!/usr/bin/env bash
# 907 harness: the reassign aftermath, measured on real bodies.
#
# What it proves, in the order it proves it:
#
#   0. The defect, on the pre-907 state. An order assigned to captain A, then
#      reassigned to captain B, then settled through a handoff that still names
#      A: the release finds nothing, returns false, and B's cover stays held for
#      ever. This arm is an assertion that the leak exists, so the cases below
#      cannot pass for a reason that has nothing to do with the fix.
#
#   1. The first captain is made whole. The orders trigger releases the previous
#      holder before it reserves (749:4347-4349), so after a reassign A's
#      reserved is back to its previous value and the ledger has both a reserve
#      and a release row for A. The keeper's point about a test that only reads
#      the new captain's balance: this arm asserts A's, not B's.
#
#   2. The hold is released at settlement whoever the caller names. The same
#      stale release that leaked in arm 0 now resolves the hold by order,
#      releases B's cover, and B's reserved returns to 0.00.
#
#   3. Two reassigns do not accumulate. A to B to C leaves A and B at 0.00, C
#      holding the amount, and the ledger's net for the order equal to the
#      amount held.
#
#   4. A to B and back to A. The journal records a second reserve event for A.
#      This is the case the old unique (order_id, kind) index made
#      unrepresentable, so it is the case that shows the index had to go.
#
#   5. The capped path. A reassigned order on the capped path (the path
#      under-insured captains are routed through) now takes the reservation over
#      instead of returning 0 and covering nobody.
#
# Every arm ends with the standing reconciliation, which is the assertion that
# matters after the fact: per captain, reserved equals the sum of that captain's
# held reservations; per held order, the ledger's net equals the amount held;
# and no held reservation is left on an order whose obligations are all settled.
# The second of those is the only one that finds arm 0's defect, and nothing in
# the product runs it today, so it lives here.
#
# Nothing is re-typed: the pre-907 bodies are extracted from 749 and 877 as
# shipped, and the fix under test is the migration file itself.
#
# SAFETY: the host must be localhost, the prod and staging project refs are
# refused anywhere in the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, the
# database is created fresh with a random name, and only databases this run
# created are dropped.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./907_insurance_reassign_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_749="$HERE/../migrations/749_settlement_fix.sql"
MIG_877="$HERE/../migrations/877_insurance_release_lock_order.sql"
# Overridable so an arm can be shown red against the body it is meant to catch:
# MIG_907=/path/to/907_without_the_lock.sh ... is how arm 20 is proved to fail.
MIG_907="${MIG_907:-$HERE/../migrations/907_insurance_reassign_ledger_and_release.sql}"
MIG_909="$HERE/../migrations/909_direct_handoff_follows_order.sql"
MIG_ROLLBACK="$HERE/../rollback/907_insurance_reassign_ledger_and_release_rollback.sql"

A='aaaaaaaa-0000-0000-0000-000000000001'
B='bbbbbbbb-0000-0000-0000-000000000002'
C='cccccccc-0000-0000-0000-000000000003'
D='dddddddd-0000-0000-0000-000000000004'
M='cccccccc-0000-0000-0000-000000000003'
M_USER='cccccccc-0000-0000-0000-0000000000c3'
O1='11111111-0000-0000-0000-000000000001'
O2='22222222-0000-0000-0000-000000000002'
O3='33333333-0000-0000-0000-000000000003'
O5='55555555-0000-0000-0000-000000000005'
A_USER='aaaaaaaa-0000-0000-0000-0000000000a1'
B_USER='bbbbbbbb-0000-0000-0000-0000000000b2'
BATCH1='bbbbbbbb-0000-0000-0000-0000000000b1'
GOODS=1000

ADMIN_URL="${1:?usage: 907_insurance_reassign_harness.sh <admin-db-url>}"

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
# The header above says the host must be localhost, and until now nothing checked
# it: the first thing this script does with the URL is CREATE DATABASE on it. The
# reset comes first, because an inherited PGHOSTADDR can send a URL that names
# localhost somewhere else.
for V in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS PGCONNECT_TIMEOUT PGSSLMODE PGTARGETSESSIONATTRS; do
  unset "$V" || true
done
HOSTPORT="$(printf '%s' "$ADMIN_URL" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/@]*@)?([^/]*)/.*$#\2#')"
HOST="$(printf '%s' "$HOSTPORT" | sed -E 's/^(\[[0-9a-fA-F:]+\]|[^:]+)(:[0-9]+)?$/\1/')"
case "$HOST" in
  localhost|127.0.0.1|"[::1]") ;;
  *) fail_safety "host must be exactly localhost, 127.0.0.1 or [::1]; refusing to run against this URL";;
esac

for f in "$MIG_749" "$MIG_877" "$MIG_907" "$MIG_ROLLBACK"; do
  [ -f "$f" ] || fail_safety "missing file: $f"
done

TMP="$(mktemp -d)"
NEWDB="harness907_$RANDOM$RANDOM"
# Only a database this run created may be dropped: a name collision fails the
# CREATE below, and the trap must not then drop a database that was already there.
DB_CREATED=0
cleanup() {
  if [ "$DB_CREATED" = "1" ]; then
    # WITH (FORCE) disconnects anything still attached, so an interrupted run
    # cannot leave the database behind under a name this script no longer tracks
    psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$NEWDB\" WITH (FORCE)" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

# Never print a credential: the URL may carry a password and a CI log outlives the run.
redact_url() { printf '%s' "$1" | sed -E 's#(://[^:/@]*):[^@]*@#\1:***@#'; }
psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$NEWDB\"" >/dev/null 2>&1 \
  || fail_safety "could not create a throwaway database (needs CREATEDB on $(redact_url "$ADMIN_URL"))"
DB_CREATED=1
BASE_URL="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')"
DSN="$BASE_URL/$NEWDB"
psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

# Wait for a lock that was observed, not for a second to pass.
wait_for_advisory_shared() { # $1 = key; 0 once a session holds it
  local i
  for i in $(seq 1 400); do
    if [ "$(psql_db -c "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND objid = $1 AND granted")" != "0" ]; then
      return 0
    fi
    sleep 0.05
  done
  return 1
}

wait_for_account_lock() { # $1 = label
  local i
  for i in $(seq 1 400); do
    if [ "$(psql_db -c "SELECT count(*) FROM pg_locks
                          WHERE relation = 'public.driver_insurance_accounts'::regclass
                            AND mode = 'RowShareLock' AND granted")" != "0" ]; then
      return 0
    fi
    sleep 0.05
  done
  fail_case "$1: no session ever took an account row lock, so the case never contended"
}

extract_body() { # file fnname out
  awk -v fn="public.$2" '
    !f && index($0, "CREATE OR REPLACE FUNCTION " fn) == 1 { f = 1 }
    f { print }
    f && $0 == "$function$;" { exit }
  ' "$1" > "$3"
  [ -s "$3" ] || fail_case "could not extract $2 from $1"
  grep -q '^\$function\$;' "$3" || fail_case "extracted $2 from $1 has no terminator"
  [ "$(grep -c '^CREATE OR REPLACE FUNCTION' "$3")" = "1" ] \
    || fail_case "extracted $2 from $1 holds $(grep -c '^CREATE OR REPLACE FUNCTION' "$3") functions, not one"
}

# The pre-907 merchant_stop_remittance. 907 patches whatever four-argument body
# is installed, and this harness cannot build the chain the shipped body calls:
# _749_settle_obligation -> _749_post_remittance_commissions -> the wallet and
# rate helpers, plus the driver_obligations settlement columns. So the body 907
# works on here is this stub, and it is installed twice: with the rest of the
# stub schema, and again after arm 6b, because 907's rollback restores the body
# 749 shipped and the re-applied 907 would otherwise patch that one.
make_remittance_stub() {
  psql_db >/dev/null <<'SQL' || fail_case "stub merchant_stop_remittance creation failed"
CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $msr$
DECLARE ob public.driver_obligations%ROWTYPE; v_m uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.merchant_id <> v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.kind <> 'goods' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND'); END IF;
  IF round(p_actual_amount, 2) > ob.amount THEN RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH'); END IF;
  RETURN jsonb_build_object('ok', true, 'settled_for', ob.driver_id);
END $msr$;
SQL
  [ "$(psql_db -c "SELECT (to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text)') IS NOT NULL)::text;")" = "true" ] \
    || fail_case "the stub merchant_stop_remittance is not the four-argument form 907 expects"
  [ "$(psql_db -c "SELECT (to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NULL)::text;")" = "true" ] \
    || fail_case "a five-argument merchant_stop_remittance survived the stub install"
}

# ── stubs: the pre-907 schema the shipped bodies expect ────────────────────
make_stubs() {
  psql_db >/dev/null <<'SQL' || fail_case "stub schema creation failed"
CREATE TABLE insurance_settings (id int PRIMARY KEY, insurance_enabled boolean NOT NULL);
INSERT INTO insurance_settings VALUES (1, true);
CREATE FUNCTION public._insurance_enabled() RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(insurance_enabled, false) FROM insurance_settings WHERE id = 1 $$;
CREATE SCHEMA auth;
CREATE TABLE harness_ctx (uid uuid);
CREATE TABLE harness_barrier (name text PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT uid FROM harness_ctx LIMIT 1 $$;
CREATE TABLE drivers (id uuid PRIMARY KEY, user_id uuid);
CREATE TABLE merchants (id uuid PRIMARY KEY, owner_user_id uuid);
CREATE FUNCTION public._is_owner_uid(p_uid uuid) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
CREATE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;
CREATE TABLE orders (id uuid PRIMARY KEY, driver_id uuid, batch_id uuid, payment_method text, merchant_id uuid,
                     status text NOT NULL DEFAULT 'confirmed', subtotal numeric, delivery_code text,
                     created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE delivery_batches (id uuid PRIMARY KEY, driver_id uuid, status text NOT NULL DEFAULT 'assigned',
                               insurance_warning_accepted boolean);
CREATE TABLE driver_obligations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL, driver_id uuid NOT NULL,
  merchant_id uuid, kind text NOT NULL, status text NOT NULL, amount numeric NOT NULL,
  due_at timestamptz DEFAULT now());
CREATE UNIQUE INDEX ON driver_obligations (order_id, kind);
CREATE TABLE direct_handoffs (
  order_id uuid PRIMARY KEY, merchant_id uuid, driver_id uuid, amount numeric,
  merchant_confirmed_at timestamptz, driver_confirmed_at timestamptz,
  state text NOT NULL DEFAULT 'pending',
  complaint_reason text, complaint_at timestamptz, complaint_filed_by uuid);
CREATE TABLE users (id uuid PRIMARY KEY, role text);
CREATE TABLE notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid, title text, body text,
  type text, data jsonb, priority text, send_push boolean);
CREATE TABLE driver_insurance_accounts (
  driver_id uuid PRIMARY KEY, balance numeric NOT NULL DEFAULT 0,
  reserved numeric NOT NULL DEFAULT 0, updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (reserved <= balance));
CREATE TABLE driver_insurance_reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE, amount numeric NOT NULL,
  status text NOT NULL, released_at timestamptz, consumed_at timestamptz);
CREATE TABLE driver_insurance_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  driver_id uuid NOT NULL, kind text NOT NULL, order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL, reserved_after numeric(12,2) NOT NULL,
  reason text, actor_id uuid, created_at timestamptz NOT NULL DEFAULT now());
-- the pre-907 index this harness starts from
CREATE UNIQUE INDEX driver_insurance_ledger_order_kind_uidx
  ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE TABLE driver_insurance_shortfall_events (
  order_id uuid NOT NULL, driver_id uuid, merchant_id uuid, arm text NOT NULL,
  is_batch boolean, batch_id uuid, goods_value numeric, available_at numeric, shortfall numeric);
CREATE UNIQUE INDEX ON driver_insurance_shortfall_events (order_id, arm);
-- the goods value per order when the fixture sets one, 1000 otherwise, so the
-- arms written before this one keep their amounts
CREATE FUNCTION public._order_goods_value(p_order uuid) RETURNS numeric LANGUAGE sql STABLE
  AS $$ SELECT COALESCE((SELECT subtotal FROM orders WHERE id = p_order), 1000)::numeric $$;
CREATE FUNCTION public._driver_insurance_available(p_driver uuid)
RETURNS TABLE(o_balance numeric, o_reserved numeric, o_available numeric) LANGUAGE sql AS $$
  SELECT balance, reserved, balance - reserved FROM driver_insurance_accounts WHERE driver_id = p_driver $$;
-- confirm_handoff, cut down to the lines 894 installs: the release call it
-- inserts takes the handoff's captain, which is the stale name this harness is
-- about. The migration's part (c) rewrites exactly this line.
CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid) RETURNS jsonb LANGUAGE plpgsql AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_drv uuid; v_state text;
BEGIN
  SELECT state, driver_id INTO v_state, v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;
SQL
  make_remittance_stub
}

install_pre_907() {
  extract_body "$MIG_749" _driver_insurance_reserve "$TMP/reserve_749.sql"
  extract_body "$MIG_749" _driver_insurance_reserve_capped "$TMP/capped_749.sql"
  extract_body "$MIG_749" _driver_insurance_consume "$TMP/consume_749.sql"
  extract_body "$MIG_749" _trg_order_driver_insurance_reserve "$TMP/trg_749.sql"
  extract_body "$MIG_877" _driver_insurance_release "$TMP/release_877.sql"
  # driver_accept_batch as 749 ships it: arm 8 goes through the real loop, because
  # the loop is the caller that walks a batch with no status filter.
  extract_body "$MIG_749" driver_accept_batch "$TMP/batch_749.sql"
  for f in reserve_749 capped_749 consume_749 trg_749 release_877 batch_749; do
    psql_db -f "$TMP/$f.sql" >/dev/null || fail_case "installing the pre-907 body $f failed"
  done
  psql_db -c "CREATE TRIGGER ab_order_driver_insurance_reserve
                AFTER INSERT OR UPDATE OF driver_id ON public.orders
                FOR EACH ROW EXECUTE FUNCTION public._trg_order_driver_insurance_reserve();" >/dev/null \
    || fail_case "installing the orders trigger failed"
}

reset_fixture() {
  psql_db >/dev/null <<SQL || fail_case "fixture reset failed"
-- Children before parents. drivers used to be deleted third, before direct_handoffs and
-- driver_obligations, and the run failed on it: direct_handoffs_complaint_filed_by_fkey still
-- pointed at a driver row, so the delete raised and every case after the first one ran against a
-- half-reset fixture. The order below is the dependency order, not the order the tables were
-- written in.
DELETE FROM driver_insurance_ledger;
DELETE FROM delivery_batches;
DELETE FROM direct_handoffs;
DELETE FROM driver_obligations;
DELETE FROM driver_insurance_reservations;
DELETE FROM driver_insurance_accounts;
DELETE FROM harness_ctx;
DELETE FROM drivers;
DELETE FROM orders;
INSERT INTO driver_insurance_accounts (driver_id, balance, reserved) VALUES
  ('$A', 5000, 0), ('$B', 5000, 0), ('$C', 5000, 0), ('$D', 300, 0);
INSERT INTO orders (id, payment_method) VALUES
  ('$O1','cash'), ('$O2','cash'), ('$O3','cash'), ('$O5','cash');
INSERT INTO drivers (id, user_id) VALUES ('$A', '$A_USER'), ('$B', '$B_USER');
INSERT INTO harness_ctx VALUES ('$A_USER');
SQL
}

reserved_of() { psql_db -c "SELECT COALESCE((SELECT reserved FROM driver_insurance_accounts WHERE driver_id = '$1'), -1)::numeric(12,2)::text"; }
reservation_status() { psql_db -c "SELECT COALESCE((SELECT status FROM driver_insurance_reservations WHERE order_id = '$1'), 'none')"; }
ledger_kinds() { psql_db -c "SELECT COALESCE(string_agg(driver_id::text || ':' || kind || ':' || amount::text, ' ' ORDER BY id), 'none') FROM driver_insurance_ledger WHERE order_id = '$1'"; }

# The standing reconciliation. Asserted after every arm.
reconcile() { # label
  local label="$1" bad
  bad="$(psql_db -c "
    WITH held AS (SELECT driver_id, sum(amount) AS s FROM driver_insurance_reservations WHERE status='held' GROUP BY 1)
    SELECT count(*) FROM driver_insurance_accounts a
      LEFT JOIN held h ON h.driver_id = a.driver_id
     WHERE a.reserved <> COALESCE(h.s, 0);")"
  [ "$bad" = "0" ] || fail_case "$label: reserved does not equal the sum of that captain's held reservations on $bad captain(s)"
  bad="$(psql_db -c "
    WITH net AS (SELECT order_id, sum(amount) AS s FROM driver_insurance_ledger WHERE order_id IS NOT NULL GROUP BY 1)
    SELECT count(*) FROM driver_insurance_reservations r
      LEFT JOIN net n ON n.order_id = r.order_id
     WHERE r.status='held' AND COALESCE(n.s,0) <> r.amount;")"
  [ "$bad" = "0" ] || fail_case "$label: the ledger's net does not equal the amount held on $bad held order(s)"
  bad="$(psql_db -c "
    SELECT count(*) FROM driver_insurance_reservations r
     WHERE r.status='held'
       AND EXISTS (SELECT 1 FROM driver_obligations o WHERE o.order_id = r.order_id)
       AND NOT EXISTS (SELECT 1 FROM driver_obligations o WHERE o.order_id = r.order_id AND o.status='open');")"
  [ "$bad" = "0" ] || fail_case "$label: $bad held reservation(s) left on an order whose obligations are all settled"
  echo "  reconciliation ok: $label"
}

echo "== 907 harness: $NEWDB"
make_stubs
install_pre_907
echo "-- pre-907 state installed from 749 and 877 as shipped"

# ── ARM 0: the defect, on the pre-907 state ────────────────────────────────
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null
psql_db -c "INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount) VALUES ('$O1','$A','goods','settled',$GOODS);" >/dev/null
out="$(psql_db -c "SELECT public._driver_insurance_release('$A', '$O1')::text;")"
[ "$out" = "false" ] || fail_case "arm 0: expected the stale release to return false on the pre-907 body, got $out"
[ "$(reservation_status "$O1")" = "held" ] || fail_case "arm 0: expected the hold to survive the stale release on the pre-907 body"
[ "$(reserved_of "$B")" = "1000.00" ] || fail_case "arm 0: expected captain B's reserved to stay 1000.00 on the pre-907 body, got $(reserved_of "$B")"
echo "  arm 0 ok: the pre-907 body leaks - stale release returns false, the hold stays held, B's cover stays at 1000.00"

# ── the fix under test ─────────────────────────────────────────────────────
psql_db -f "$MIG_907" >/dev/null || fail_case "the 907 migration failed on the harness schema"
echo "-- 907 applied"
# 909 rides on the block 907 installs. SKIP_909=1 is how arm 11 is shown red:
# the same harness, the same fixture, one migration missing.
if [ -f "$MIG_909" ] && [ "${SKIP_909:-0}" != "1" ]; then
  psql_db -f "$MIG_909" >/dev/null || fail_case "the 909 migration failed on the harness schema"
  echo "-- 909 applied"
fi

# ── ARM 1: the first captain is made whole on reassign ─────────────────────
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';" >/dev/null
[ "$(reserved_of "$A")" = "1000.00" ] || fail_case "arm 1: expected A reserved 1000.00 after assignment, got $(reserved_of "$A")"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null
[ "$(reserved_of "$A")" = "0.00" ] || fail_case "arm 1: the previous captain was not made whole - A reserved $(reserved_of "$A"), expected 0.00"
[ "$(reserved_of "$B")" = "1000.00" ] || fail_case "arm 1: the new captain is not covered - B reserved $(reserved_of "$B")"
kinds="$(ledger_kinds "$O1")"
case "$kinds" in
  *"$A:reserve:1000.00"*"$A:release:-1000.00"*) ;;
  *) fail_case "arm 1: the ledger does not carry both a reserve and a release for the first captain: $kinds";;
esac
case "$kinds" in
  *"$B:reserve:1000.00"*) ;;
  *) fail_case "arm 1: the ledger has no reserve row for the new captain: $kinds";;
esac
reconcile "arm 1"

# ── ARM 2: the hold is released whoever the caller names ───────────────────
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null
psql_db -c "INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount) VALUES ('$O1','$A','goods','settled',$GOODS);" >/dev/null
out="$(psql_db -c "SELECT public._driver_insurance_release('$A', '$O1')::text;" 2>/dev/null)"
[ "$out" = "true" ] || fail_case "arm 2: the stale release did not release the hold, returned $out"
[ "$(reservation_status "$O1")" = "released" ] || fail_case "arm 2: the hold is still $(reservation_status "$O1")"
[ "$(reserved_of "$B")" = "0.00" ] || fail_case "arm 2: B's cover was not returned - reserved $(reserved_of "$B")"
reconcile "arm 2"

# ── ARM 3: two reassigns do not accumulate ─────────────────────────────────
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O2';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O2';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$C' WHERE id = '$O2';" >/dev/null
[ "$(reserved_of "$A")" = "0.00" ] || fail_case "arm 3: A reserved $(reserved_of "$A"), expected 0.00"
[ "$(reserved_of "$B")" = "0.00" ] || fail_case "arm 3: B reserved $(reserved_of "$B"), expected 0.00"
[ "$(reserved_of "$C")" = "1000.00" ] || fail_case "arm 3: C reserved $(reserved_of "$C"), expected 1000.00"
net="$(psql_db -c "SELECT sum(amount)::text FROM driver_insurance_ledger WHERE order_id = '$O2';")"
[ "$net" = "1000.00" ] || fail_case "arm 3: the ledger's net for the twice-reassigned order is $net, expected 1000.00"
reconcile "arm 3"

# ── ARM 4: A to B and back to A (the case the old unique index forbade) ────
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O3';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O3';" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O3';" >/dev/null
[ "$(reserved_of "$A")" = "1000.00" ] || fail_case "arm 4: A reserved $(reserved_of "$A") after returning, expected 1000.00"
[ "$(reserved_of "$B")" = "0.00" ] || fail_case "arm 4: B reserved $(reserved_of "$B"), expected 0.00"
net="$(psql_db -c "SELECT sum(amount)::text FROM driver_insurance_ledger WHERE order_id = '$O3';")"
[ "$net" = "1000.00" ] || fail_case "arm 4: the ledger's net for the returning order is $net, expected 1000.00"
n_a="$(psql_db -c "SELECT count(*) FROM driver_insurance_ledger WHERE order_id = '$O3' AND driver_id = '$A' AND kind = 'reserve';")"
[ "$n_a" = "2" ] || fail_case "arm 4: the journal records $n_a reserve events for A, expected 2"
reconcile "arm 4"

# ── ARM 5: the capped path on a reassign ──────────────────────────────────
reset_fixture
out="$(psql_db -c "SELECT public._driver_insurance_reserve_capped('$D', '$O5', $GOODS)::text;")"
[ "$out" = "300" ] || fail_case "arm 5: the capped reserve for a captain with 300 of cover returned $out, expected 300"
out="$(psql_db -c "SELECT public._driver_insurance_reserve_capped('$B', '$O5', $GOODS)::text;")"
[ "$out" = "1000.00" ] || fail_case "arm 5: the capped reserve for the new captain returned $out, expected 1000.00"
[ "$(reserved_of "$D")" = "0.00" ] || fail_case "arm 5: the previous captain was not made whole on the capped path - D reserved $(reserved_of "$D")"
[ "$(reserved_of "$B")" = "1000.00" ] || fail_case "arm 5: the new captain is not covered on the capped path - B reserved $(reserved_of "$B")"
reconcile "arm 5"

# ── ARM 6a: the rollback refuses when the data has outgrown it ────────────
# Arm 5 left two reserve events on one order, which is exactly what the unique
# (order_id, kind) index cannot represent. The rollback must say so and change
# nothing, not fail on a bare unique violation after restoring half the bodies.
# the rollback restores the index before the bodies, which is only safe inside
# one transaction: it is run the way its header requires
out="$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -1 -f "$MIG_ROLLBACK" 2>&1)"
case "$out" in
  *"907 rollback refused"*) ;;
  *) fail_case "arm 6a: the rollback did not refuse a table carrying two reserve events for one order: $out";;
esac
[ "$(psql_db -c "SELECT (to_regclass('public.driver_insurance_ledger_order_kind_uidx') IS NULL)::text;")" = "true" ] \
  || fail_case "arm 6a: the refused rollback still created the unique index"
echo "  arm 6a ok: the rollback refuses rather than discarding a second reserve event"

# ── ARM 6b: the rollback round trip on a table it can rebuild ─────────────
reset_fixture
psql_db -1 -f "$MIG_ROLLBACK" >/dev/null || fail_case "the 907 rollback failed on the harness schema"
[ "$(psql_db -c "SELECT (to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text)') IS NOT NULL)::text;")" = "true" ] \
  || fail_case "arm 6b: the rollback did not restore the four-argument merchant_stop_remittance"
# 907's rollback restores the body 749 shipped, which calls the commission chain
# this schema does not build. Put the harness's own pre-907 body back before 907
# is re-applied, so both applies patch the same body.
make_remittance_stub
[ "$(psql_db -c "SELECT (to_regclass('public.driver_insurance_ledger_order_kind_uidx') IS NOT NULL)::text;")" = "true" ] \
  || fail_case "arm 6b: the rollback did not restore the unique index"
psql_db -c "INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$A','$O1',10,'held');" >/dev/null
out="$(psql_db -c "SELECT public._driver_insurance_release('$A','$O1')::text;" 2>&1)"
[ "$out" = "true" ] || fail_case "arm 6b: the restored body did not release, returned $out"
psql_db -f "$MIG_907" >/dev/null || fail_case "re-applying 907 after the round trip failed"
reconcile "arm 6b (re-applied)"

# ── ARM 7: the shipped release body keeps 877's lock order ────────────────
# 877 established that a release takes the account row before the reservation
# row, so a caller that holds the account and then asks for the reservation
# cannot deadlock with it. 907 rewrote the body, so the guarantee is re-proved
# on the body that ships now: the release waits behind the account lock and
# then completes, with no 40P01.
reset_fixture
psql_db -c "INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$A','$O1',50,'held');
            UPDATE driver_insurance_accounts SET reserved = 50 WHERE driver_id = '$A';" >/dev/null \
  || fail_case "arm 7: could not set up the lock fixture"
( psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "BEGIN;
    SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = '$A' FOR UPDATE;
    SELECT pg_sleep(3);
    SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = '$O1' FOR UPDATE;
    COMMIT;" >"$TMP/lock_a.out" 2>&1 ) &
a_pid=$!
wait_for_account_lock "arm 7"
t0="$(date +%s%3N)"
out="$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public._driver_insurance_release('$A','$O1')::text;" 2>&1)"
rc=$?
t1="$(date +%s%3N)"
wait "$a_pid"
[ "$rc" = "0" ] || fail_case "arm 7: the release failed instead of waiting: $out"
[ "$out" = "true" ] || fail_case "arm 7: the release returned $out, expected true"
ms=$((t1 - t0))
[ "$ms" -ge 1500 ] || fail_case "arm 7: the release did not wait for the account lock (${ms}ms), so the lock order changed"
reconcile "arm 7"
echo "  arm 7 ok: the shipped body waited ${ms}ms behind the account lock, then released, no deadlock"

# ── ARM 8: a cancelled order in a re-accepted batch gets no hold back ─────
# Cancellation keeps batch_id (601:582 sets status and driver_id and nothing
# else), releases the hold through the orders trigger, and leaves the batch
# assigned. driver_accept_batch then walks every cash order in the batch with no
# status filter (749:3141), so the released row of an order that can never be
# delivered is reopened - and nothing will ever release it again, because the
# only release a cancelled order had already ran. This arm goes through the real
# loop, because the loop is the caller, and the guard is in the reserve path so
# that any caller is covered.
echo
echo "-- arm 8: a cancelled order in a re-accepted batch"
reset_fixture
psql_db -c "
  INSERT INTO delivery_batches (id, driver_id, status, insurance_warning_accepted)
    VALUES ('$BATCH1', '$A', 'assigned', false);
  UPDATE orders SET batch_id = '$BATCH1', subtotal = 1000, status = 'confirmed' WHERE id = '$O1';
  UPDATE orders SET batch_id = '$BATCH1', subtotal = 1000, status = 'cancelled' WHERE id = '$O2';
  INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status, released_at)
    VALUES ('$A', '$O2', 1000, 'released', now());" >/dev/null \
  || fail_case "arm 8: could not set up the batch"
out="$(psql_db -c "SELECT public.driver_accept_batch('$BATCH1')::text;" 2>&1)"
case "$out" in *'"ok": true'*) ;; *) fail_case "arm 8: driver_accept_batch did not accept the batch: $out";; esac
o2_row="$(psql_db -c "SELECT status || ':' || amount::numeric(12,2)::text FROM driver_insurance_reservations WHERE order_id = '$O2'")"
[ "$o2_row" = "released:1000.00" ] \
  || fail_case "arm 8: the cancelled order's reservation is '$o2_row', expected released:1000.00 - a cancelled order must leave no held row, zero-valued or otherwise"
[ "$(reserved_of "$A")" = "1000.00" ] \
  || fail_case "arm 8: A reserved $(reserved_of "$A"), expected 1000.00 - only the live order in the batch"
[ "$(ledger_kinds "$O2")" = "none" ] || fail_case "arm 8: the cancelled order has a ledger event: $(ledger_kinds "$O2")"
[ "$(reservation_status "$O1")" = "held" ] || fail_case "arm 8: the live order in the same batch was not covered"
reconcile "arm 8a"
echo "  arm 8a ok: the cancelled order stays released, the live order in the same batch is covered"

# 8b: the capped path with no cover left. A hold of zero is not a hold - the
# replay guard reads it as covered, and the release that follows inserts -0 into
# a ledger whose amount has CHECK (amount <> 0), so the failure lands days later
# in a different flow, as a 23514 that names a constraint and nothing else.
reset_fixture
psql_db -c "
  INSERT INTO delivery_batches (id, driver_id, status, insurance_warning_accepted)
    VALUES ('$BATCH1', '$A', 'assigned', true);
  UPDATE orders SET batch_id = '$BATCH1', subtotal = 1000, status = 'confirmed' WHERE id = '$O1';
  UPDATE orders SET batch_id = '$BATCH1', subtotal = 1000, status = 'cancelled' WHERE id = '$O2';
  INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status, released_at)
    VALUES ('$A', '$O2', 1000, 'released', now());
  -- A has cover, and all of it is already promised to O3
  INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status)
    VALUES ('$A', '$O3', 1000, 'held');
  INSERT INTO driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES ('$A', 'reserve', '$O3', 1000, 1000, 1000, 'fixture');
  UPDATE driver_insurance_accounts SET balance = 1000, reserved = 1000 WHERE driver_id = '$A';" >/dev/null \
  || fail_case "arm 8b: could not set up the fixture"
out="$(psql_db -c "SELECT public.driver_accept_batch('$BATCH1')::text;" 2>&1)"
case "$out" in *'"ok": true'*) ;; *) fail_case "arm 8b: driver_accept_batch did not accept the batch: $out";; esac
rows="$(psql_db -c "SELECT COALESCE(string_agg(order_id::text || ':' || status || ':' || amount::text, ' ' ORDER BY order_id), 'none')
                     FROM driver_insurance_reservations WHERE order_id IN ('$O1','$O2') AND status = 'held'")"
[ "$rows" = "none" ] \
  || fail_case "arm 8b: a held row was created with no cover behind it: $rows"
[ "$(reserved_of "$A")" = "1000.00" ] || fail_case "arm 8b: A reserved $(reserved_of "$A"), expected the untouched 1000.00"
out="$(psql_db -c "SELECT public._driver_insurance_release('$A','$O2')::text;" 2>&1)"
case "$out" in
  *23514*|*ERROR*) fail_case "arm 8b: releasing the cancelled order's row failed with: $out";;
esac
reconcile "arm 8b"
echo "  arm 8b ok: no zero-value hold, nothing reserved, and the release on that order does not fail"
echo
echo "-- arm 8c: a delivered order can still hold cover"
reset_fixture
psql_db -c "UPDATE orders SET status = 'delivered', subtotal = 1000 WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 8c: could not set the order delivered"
ok="$(psql_db -c "SELECT public._driver_insurance_reserve('$A', '$O1', 1000)::text;")"
[ "$ok" = "true" ] || fail_case "arm 8c: a delivered order was refused a reservation ($ok), so the guard is a whitelist of statuses again"
[ "$(reservation_status "$O1")" = "held" ] || fail_case "arm 8c: a delivered order holds no reservation"
reconcile "arm 8c"
echo "  arm 8c ok: a delivered order still holds cover, because its obligation is open until it is remitted"

# ── ARM 9: the settle pair takes both accounts in one order ───────────────
# merchant_stop_remittance consumes against the obligation's captain (749:2271)
# and then releases the hold by its holder (749:2299). After a reassign those are
# two different accounts, so the transaction holds one and asks for the other;
# two settlements on two reassigned orders, in opposite roles, deadlocked. The
# fix resolves the holder first and takes both accounts in one canonical order by
# driver id, so the second settlement waits instead of being aborted.
echo
echo "-- arm 9: two settlements on reassigned orders, opposite roles"
reset_fixture
psql_db -c "
  INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES
    ('$B','$O1',1000,'held'), ('$A','$O2',1000,'held');
  INSERT INTO driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason) VALUES
    ('$B','reserve','$O1',1000,5000,1000,'fixture'), ('$A','reserve','$O2',1000,5000,1000,'fixture');
  UPDATE driver_insurance_accounts SET reserved = 1000 WHERE driver_id IN ('$A','$B');" >/dev/null \
  || fail_case "arm 9: could not set up the two holds"
settle() { # $1 = obligation captain, $2 = order
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 <<SQL
BEGIN;
SELECT public._driver_insurance_consume('$1','$2',500);
SELECT pg_sleep(3);
SELECT public._driver_insurance_release('$1','$2');
COMMIT;
SQL
}
PGAPPNAME=arm9_a settle "$A" "$O1" >"$TMP/settle_a.out" 2>&1 &
a_pid=$!
wait_for_account_lock "arm 9"
# B runs in the background so the arm can see it waiting on A rather than
# inferring contention from how long B took: B's own pg_sleep is inside the
# measured interval, so an elapsed-time assertion passes even when the two
# sessions never overlapped.
PGAPPNAME=arm9_b settle "$B" "$O2" >"$TMP/settle_b.out" 2>&1 &
b_pid=$!
seen_blocked=0
for i in $(seq 1 60); do
  if [ "$(psql_db -c "SELECT count(*) FROM pg_stat_activity b
                        WHERE b.application_name = 'arm9_b'
                          AND EXISTS (SELECT 1 FROM pg_stat_activity a
                                       WHERE a.application_name = 'arm9_a'
                                         AND a.pid = ANY (pg_blocking_pids(b.pid)))")" = "1" ]; then
    seen_blocked=1
    break
  fi
  sleep 0.05
done
[ "$seen_blocked" = "1" ] \
  || fail_case "arm 9: the second settlement was never seen waiting on the first, so this arm would only be measuring a sleep"
wait "$a_pid"; rca=$?
wait "$b_pid"; rcb=$?
if grep -qi "deadlock detected" "$TMP/settle_a.out" "$TMP/settle_b.out"; then
  sed 's/^/      /' "$TMP/settle_a.out" | head -10
  sed 's/^/      /' "$TMP/settle_b.out" | head -10
  fail_case "arm 9: the two settlements deadlocked - the accounts are taken in call order, not in one order"
fi
[ "$rca" = "0" ] || fail_case "arm 9: the first settlement failed: $(head -6 "$TMP/settle_a.out")"
[ "$rcb" = "0" ] || fail_case "arm 9: the second settlement failed: $(head -6 "$TMP/settle_b.out")"
# no elapsed-time assertion here: t0 and t1 belong to arm 7's scan, so a
# measurement taken now would be of that, and the overlap is already proved by
# the observed block above and by both sessions' exit statuses
reconcile "arm 9"
echo "  arm 9 ok: the second settlement was seen waiting on the first, both completed, no deadlock"

echo
echo "-- arm 10: a reassign re-keys the open obligation and its handoff (owner decision 06:10)"
reset_fixture
psql_db -c "
  UPDATE orders SET subtotal = 1000 WHERE id IN ('$O1','$O2');
  INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount)
    VALUES ('$O1','$A','goods','open',1000), ('$O2','$A','goods','settled',1000);
  INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
    VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'pending'),
           ('$O2', gen_random_uuid(), '$A', 1000, 'both_confirmed');" >/dev/null \
  || fail_case "arm 10: could not build the fixture"
# assigned first, then reassigned: a reassign needs a previous captain to move from
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id IN ('$O1','$O2');" >/dev/null \
  || fail_case "arm 10: the first assignment failed"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id IN ('$O1','$O2');" >/dev/null \
  || fail_case "arm 10: the reassign failed"
o1_ob=$(psql_db -c "SELECT driver_id FROM driver_obligations WHERE order_id = '$O1'")
o1_hf=$(psql_db -c "SELECT driver_id FROM direct_handoffs WHERE order_id = '$O1'")
o2_ob=$(psql_db -c "SELECT driver_id FROM driver_obligations WHERE order_id = '$O2'")
o2_hf=$(psql_db -c "SELECT driver_id FROM direct_handoffs WHERE order_id = '$O2'")
[ "$o1_ob" = "$B" ] || fail_case "arm 10: the open obligation still names $o1_ob, expected the captain who now holds the order"
[ "$o1_hf" = "$B" ] || fail_case "arm 10: the handoff still names $o1_hf, so 904 would refuse the confirmation on a reassigned order"
[ "$o2_ob" = "$A" ] || fail_case "arm 10: a settled obligation moved to $o2_ob; money that has moved stays where it is"
[ "$o2_hf" = "$A" ] || fail_case "arm 10: a settled handoff moved to $o2_hf"
echo "  arm 10 ok: the open obligation and its handoff follow the order; the settled pair stays"

echo
echo "-- arm 11: a direct order's handoff follows the order (909)"
reset_fixture
# a direct order: a handoff and no goods obligation at all, which is the shape
# 533's own fixture asserts and then confirms
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 11: the first assignment failed"
psql_db -c "INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
            VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'pending');" >/dev/null \
  || fail_case "arm 11: could not build the direct-order handoff"
# the captain on it has already confirmed, so the move has something to void
psql_db -c "UPDATE direct_handoffs SET driver_confirmed_at = now(), state = 'driver_confirmed' WHERE order_id = '$O1';" >/dev/null \
  || fail_case "arm 11: could not record the first captain's confirmation"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 11: the reassign failed"
h11=$(psql_db -c "SELECT driver_id FROM direct_handoffs WHERE order_id = '$O1'")
[ "$h11" = "$B" ] \
  || fail_case "arm 11: the handoff still names $h11, so the captain now holding the order cannot confirm his own handover"
h11c=$(psql_db -c "SELECT driver_confirmed_at IS NULL FROM direct_handoffs WHERE order_id = '$O1'")
[ "$h11c" = "t" ] \
  || fail_case "arm 11: the previous captain's confirmation travelled with the handoff to $B"
h11s=$(psql_db -c "SELECT state FROM direct_handoffs WHERE order_id = '$O1'")
[ "$h11s" = "pending" ] \
  || fail_case "arm 11: the handoff is $h11s after the reassign, so a merchant confirmation would complete it without $B"
# a handover that already happened does not move
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O2';" >/dev/null
psql_db -c "INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state, merchant_confirmed_at, driver_confirmed_at)
            VALUES ('$O2', gen_random_uuid(), '$A', 1000, 'both_confirmed', now(), now());" >/dev/null
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O2';" >/dev/null \
  || fail_case "arm 11: the second reassign failed"
h11b=$(psql_db -c "SELECT driver_id FROM direct_handoffs WHERE order_id = '$O2'")
[ "$h11b" = "$A" ] || fail_case "arm 11: a handover that already happened moved to $h11b"
echo "  arm 11 ok: the direct order's handoff follows the order; the handover that already happened stays"

echo
echo "-- arm 12: a confirmation belongs to the captain who gave it (907(g))"
reset_fixture
psql_db -c "INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
            VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'driver_confirmed', now());" >/dev/null \
  || fail_case "arm 12: could not build the confirmed handoff"
# red: with the trigger dropped the move keeps the confirmation, which is the
# defect - the merchant's later confirmation completes it under $B's name
psql_db -c "DROP TRIGGER trg_direct_handoff_captain_change ON public.direct_handoffs;" >/dev/null \
  || fail_case "arm 12: could not drop the trigger for the red case"
psql_db -c "UPDATE direct_handoffs SET driver_id = '$B' WHERE order_id = '$O1';" >/dev/null
r12=$(psql_db -c "SELECT driver_confirmed_at IS NOT NULL FROM direct_handoffs WHERE order_id = '$O1'")
[ "$r12" = "t" ] \
  || fail_case "arm 12: the red case did not reproduce: without the trigger the confirmation did not survive the move"
echo "  arm 12 red: without the trigger the first captain's confirmation stands under the new captain's name"
psql_db -f "$MIG_907" >/dev/null || fail_case "arm 12: re-applying 907 to restore the trigger failed"
# green: the same move with the trigger in place voids it
psql_db -c "UPDATE direct_handoffs SET driver_id = '$A' WHERE order_id = '$O1';" >/dev/null
psql_db -c "UPDATE direct_handoffs SET driver_confirmed_at = now(), state = 'driver_confirmed' WHERE order_id = '$O1';" >/dev/null
pre12=$(psql_db -c "SELECT driver_id || '/' || (driver_confirmed_at IS NOT NULL) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$pre12" = "$A/true" ] \
  || fail_case "arm 12: the confirmation is $pre12 before the move, so this arm would pass without the trigger clearing anything"
psql_db -c "UPDATE direct_handoffs SET driver_id = '$B' WHERE order_id = '$O1';" >/dev/null
g12=$(psql_db -c "SELECT driver_confirmed_at IS NULL FROM direct_handoffs WHERE order_id = '$O1'")
[ "$g12" = "t" ] || fail_case "arm 12: the confirmation survived the change of captain"
s12=$(psql_db -c "SELECT state FROM direct_handoffs WHERE order_id = '$O1'")
[ "$s12" = "pending" ] || fail_case "arm 12: the handoff is $s12, not pending, after the captain changed"
# the merchant's own confirmation is not the captain's, and it stays
psql_db -c "UPDATE direct_handoffs SET driver_id = '$A', driver_confirmed_at = NULL, merchant_confirmed_at = now(), state = 'merchant_confirmed' WHERE order_id = '$O1';" >/dev/null
psql_db -c "UPDATE direct_handoffs SET driver_id = '$B' WHERE order_id = '$O1';" >/dev/null
m12=$(psql_db -c "SELECT state || '/' || (driver_confirmed_at IS NULL) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$m12" = "merchant_confirmed/true" ] \
  || fail_case "arm 12: after the captain changed the handoff is $m12, so the merchant's confirmation was lost or the captain's came back"
# a complaint is the filer's, and it does not move to the captain who took the order
# the captain back on it files the complaint, and then the order moves away
# the complaint is set with the captain already in place, then the order moves:
# a statement that changes the captain and sets a complaint at once is a change of
# captain first, and the trigger's own state handling would rewrite the complaint.
psql_db -c "UPDATE direct_handoffs SET driver_id = '$A' WHERE order_id = '$O1';" >/dev/null
psql_db -c "UPDATE direct_handoffs SET merchant_confirmed_at = NULL, state = 'complaint', complaint_at = now(), complaint_reason = 'not paid', complaint_filed_by = '$A' WHERE order_id = '$O1';" >/dev/null
psql_db -c "UPDATE direct_handoffs SET driver_id = '$B' WHERE order_id = '$O1';" >/dev/null 2>&1
c12=$(psql_db -c "SELECT driver_id || '/' || state || '/' || complaint_filed_by || '/' || (complaint_reason = 'not paid') || '/' || (complaint_at IS NOT NULL) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$c12" = "$B/complaint/$A/true/true" ] \
  || fail_case "arm 12: after the move the complaint is $c12; the row should name the incoming captain and keep the filer, the reason and the time"
echo "  arm 12 ok: a change of captain voids the previous captain's confirmation, keeps the merchant's, and moves a complaint with the record of who filed it"
if [ -f "$MIG_909" ] && [ "${SKIP_909:-0}" != "1" ]; then
  psql_db -f "$HERE/../rollback/909_direct_handoff_follows_order_rollback.sql" >/dev/null \
    || fail_case "arm 11: the 909 rollback failed"
  src="$(psql_db -c "SELECT pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);")"
  case "$src" in *909:START*) fail_case "arm 11: the rollback left the 909 block in the trigger" ;; esac
  case "$src" in *907:END*) ;; *) fail_case "arm 11: the rollback took the 907 block with it" ;; esac
  psql_db -f "$MIG_909" >/dev/null || fail_case "arm 11: re-applying 909 after the round trip failed"
  echo "  arm 11 ok: the rollback removes its own span and leaves 907's"
fi

echo
# arm 13: unassign then reassign. The re-key used to compare the previous order
# holder with the new one, so a move to NULL and then to the new captain ran
# neither step and left the obligation and its handoff with the captain who no
# longer holds the order. It compares the obligation's own holder now.
echo "-- arm 13: an order unassigned and then reassigned still moves the open obligation"
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 13: the first assignment failed"
psql_db -c "INSERT INTO driver_obligations (order_id, driver_id, merchant_id, kind, status, amount)
            VALUES ('$O1', '$A', gen_random_uuid(), 'goods', 'open', 1000);
            INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
            VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'pending');" >/dev/null \
  || fail_case "arm 13: could not build the open pair"
psql_db -c "UPDATE orders SET driver_id = NULL WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 13: the unassign failed"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null \
  || fail_case "arm 13: the reassign failed"
o13=$(psql_db -c "SELECT driver_id FROM driver_obligations WHERE order_id = '$O1' AND kind = 'goods'")
h13=$(psql_db -c "SELECT driver_id FROM direct_handoffs WHERE order_id = '$O1'")
[ "$o13" = "$B" ] \
  || fail_case "arm 13: the open obligation still names $o13 after an unassign and a reassign, so the commission would post to the captain who no longer holds the order"
[ "$h13" = "$B" ] \
  || fail_case "arm 13: the handoff still names $h13, so 904 would refuse the new captain's confirmation"
echo "  arm 13 ok: an unassign followed by a reassign moves the obligation and its handoff together"

echo
echo "-- arm 14: two reassignments in opposite directions between the same two captains"
# Cycle B. reserve released the previous holder's hold first and took the new
# holder's account after it, so the pair of driver_insurance_accounts rows went
# in call order, while _driver_insurance_consume takes the same pair ordered by
# driver id. Two reassignments in opposite directions between the same two
# captains are then ABBA on that pair. The window between the two locks is
# inside the call, where no second session can open it, so the release is
# wrapped: it announces itself on a shared advisory key and waits for the other
# session to arrive, or two seconds. Two things are asserted, both observed:
# at the release point the session already holds BOTH account rows (the order is
# one, and it is not call order), and the two sessions in opposite directions
# both complete with no deadlock.
# the body 907 installed, kept under its own name before the wrapper replaces it:
# 877's version still writes the ledger with an ON CONFLICT target that 907(a)
# removed, so a copy taken from the 877 file fails on the first release
psql_db -c "SELECT pg_get_functiondef('public._driver_insurance_release(uuid,uuid)'::regprocedure);" \
  | sed 's/public\._driver_insurance_release/public.harness_release_original/' | psql_db -f - >/dev/null \
  || fail_case "arm 14: could not keep a copy of the release body 907 installed"
psql_db >/dev/null <<'SQL' || fail_case "arm 14: could not install the release probe"
CREATE TABLE IF NOT EXISTS harness_probe (armed boolean NOT NULL DEFAULT false);
INSERT INTO harness_probe SELECT false WHERE NOT EXISTS (SELECT 1 FROM harness_probe);
CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE i int; holders int;
BEGIN
  IF (SELECT armed FROM harness_probe LIMIT 1) THEN
    PERFORM pg_advisory_lock_shared(907011);
    FOR i IN 1..40 LOOP
      SELECT count(*) INTO holders FROM pg_locks
       WHERE locktype = 'advisory' AND objid = 907011 AND granted;
      EXIT WHEN holders >= 2;
      EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted
                         AND relation = 'public.driver_insurance_accounts'::regclass);
      PERFORM pg_sleep(0.05);
    END LOOP;
  END IF;
  RETURN public.harness_release_original(p_driver, p_order);
END $$;
SQL
psql_db -c "UPDATE harness_probe SET armed = true;" >/dev/null
reset_fixture
psql_db -c "
  INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES
    ('$B','$O1',1000,'held'), ('$A','$O2',1000,'held');
  INSERT INTO driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason) VALUES
    ('$B','reserve','$O1',1000,5000,1000,'fixture'), ('$A','reserve','$O2',1000,5000,1000,'fixture');
  UPDATE driver_insurance_accounts SET reserved = 1000 WHERE driver_id IN ('$A','$B');" >/dev/null \
  || fail_case "arm 14: could not set up the two holds, one for each captain on the other's order"
PGAPPNAME=arm14_a psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 \
  -c "SELECT public._driver_insurance_reserve('$A','$O1',1000);" >"$TMP/a14_a.out" 2>&1 &
a14=$!
if ! wait_for_advisory_shared 907011; then
  kill "$a14" 2>/dev/null; wait "$a14" 2>/dev/null
  fail_case "arm 14: the first reassignment never reached the release point"
fi
# what the first session holds at that moment: it should be both rows already
held_a=0; held_b=0
psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "BEGIN; SELECT 1 FROM driver_insurance_accounts WHERE driver_id = '$A' FOR UPDATE NOWAIT; COMMIT;" >/dev/null 2>&1 \
  || held_a=1
psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "BEGIN; SELECT 1 FROM driver_insurance_accounts WHERE driver_id = '$B' FOR UPDATE NOWAIT; COMMIT;" >/dev/null 2>&1 \
  || held_b=1
PGAPPNAME=arm14_b psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 \
  -c "SELECT public._driver_insurance_reserve('$B','$O2',1000);" >"$TMP/a14_b.out" 2>&1 &
b14=$!
wait "$a14"; rca=$?
wait "$b14"; rcb=$?
psql_db -c "UPDATE harness_probe SET armed = false;" >/dev/null
if grep -qi "deadlock detected" "$TMP/a14_a.out" "$TMP/a14_b.out"; then
  sed 's/^/      /' "$TMP/a14_a.out" | head -8
  sed 's/^/      /' "$TMP/a14_b.out" | head -8
  fail_case "arm 14: the two reassignments deadlocked - the account pair is still taken in call order"
fi
[ "$rca" = "0" ] || fail_case "arm 14: the first reassignment failed: $(head -4 "$TMP/a14_a.out")"
[ "$rcb" = "0" ] || fail_case "arm 14: the second reassignment failed: $(head -4 "$TMP/a14_b.out")"
[ "$held_a" = "1" ] && [ "$held_b" = "1" ] \
  || fail_case "arm 14: at the release point the first session held the rows (A=$held_a B=$held_b); the pair is not taken as one ordered step"
o1_holder=$(psql_db -c "SELECT driver_id FROM driver_insurance_reservations WHERE order_id = '$O1'")
o2_holder=$(psql_db -c "SELECT driver_id FROM driver_insurance_reservations WHERE order_id = '$O2'")
[ "$o1_holder" = "$A" ] || fail_case "arm 14: order 1's hold ended with $o1_holder, expected the captain who took it over"
[ "$o2_holder" = "$B" ] || fail_case "arm 14: order 2's hold ended with $o2_holder, expected the captain who took it over"
reconcile "arm 14"
echo "  arm 14 ok: both account rows are held before the release, and two reassignments in opposite directions both completed"

echo
echo "-- arm 15: the release request answers against the order as it is, and says what it did"
held_fixture() {
  reset_fixture
  psql_db -c "
    DELETE FROM driver_insurance_reservations WHERE order_id = '$O1';
    UPDATE orders SET driver_id = '$A' WHERE id = '$O1';
    INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$A','$O1',1000,'held')
      ON CONFLICT (order_id) DO UPDATE SET driver_id = EXCLUDED.driver_id, amount = EXCLUDED.amount, status = 'held', released_at = NULL;
    INSERT INTO driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
      VALUES ('$A','reserve','$O1',1000,5000,1000,'fixture');
    UPDATE driver_insurance_accounts SET reserved = 1000 WHERE driver_id = '$A';
    UPDATE harness_ctx SET uid = '$A_USER';" >/dev/null \
    || fail_case "arm 15: could not set up a held cover for the captain on the order"
}
held_fixture
pos15=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.driver_release_insurance_for_order('$O1');" 2>&1)
case "$pos15" in
  *'"released": true'*) ;;
  *) fail_case "arm 15: the captain's own release did not report what it did: $pos15" ;;
esac
case "$pos15" in
  *UNAUTHENTICATED*) fail_case "arm 15: the release call never authenticated; the uid stub is shorting the arm before it reaches the lock" ;;
esac
st15=$(psql_db -c "SELECT status FROM driver_insurance_reservations WHERE order_id = '$O1'")
[ "$st15" = "released" ] || fail_case "arm 15: the hold is $st15 after the captain released it"
# nothing held: on an order with no cover, the answer says so instead of ok.
# (O1 is not usable here: the reassignment arm above legitimately reserves for the
# incoming captain, so a release there does release something.)
o2drv=$(psql_db -c "SELECT driver_id FROM orders WHERE id = '$O2'")
case "$o2drv" in
  "$A") u2=$A_USER ;;
  "")   # an unassigned order is refused outright now, which is arm 19's subject, so
        # this case needs an order that has a captain and no cover
        psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O2';" >/dev/null; u2=$B_USER ;;
  *) u2=$B_USER ;;
esac
psql_db -c "DELETE FROM driver_insurance_reservations WHERE order_id = '$O2'; UPDATE harness_ctx SET uid = '$u2';" >/dev/null
none15=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.driver_release_insurance_for_order('$O2');" 2>&1)
case "$none15" in
  *NOTHING_HELD*) ;;
  *) fail_case "arm 15: a release with nothing held answered '$none15' instead of saying nothing was held" ;;
esac
# contended: the reassignment holds the order row, the outgoing captain's request
# waits on it, and then answers FORBIDDEN with the incoming captain's hold intact
held_fixture
# The reassignment holds the order row while the release request is made: the
# request must wait on that row, then answer FORBIDDEN, and leave the incoming
# captain's hold alone. The wait is observed from a third session, not inferred
# from elapsed time.
psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "BEGIN; SELECT 1 FROM public.orders WHERE id = '$O1' FOR UPDATE; SELECT pg_sleep(8); UPDATE public.orders SET driver_id = '$B' WHERE id = '$O1'; COMMIT;" >"$TMP/a15_hold.out" 2>&1 &
h15=$!
# wait until the holder is actually inside its sleep, which is proof the row is
# held: starting the request first makes the arm depend on which psql started
# sooner, and a request that arrives before the lock is taken waits for nothing
held15=no
for i in $(seq 1 200); do
  if [ "$(psql_db -c "SELECT count(*) FROM pg_stat_activity WHERE query LIKE '%pg_sleep(8)%' AND wait_event = 'PgSleep'")" != "0" ]; then
    held15=yes; break
  fi
  if ! kill -0 "$h15" 2>/dev/null; then
    sed 's/^/      /' "$TMP/a15_hold.out" | head -4
    fail_case "arm 15: the reassignment session ended before it held the row; its output is above"
  fi
  sleep 0.05
done
[ "$held15" = yes ] || { kill "$h15" 2>/dev/null; wait "$h15" 2>/dev/null; fail_case "arm 15: the reassignment never reached its hold on the order row"; }
psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.driver_release_insurance_for_order('$O1');" >"$TMP/a15_call.out" 2>&1 &
c15=$!
waited15=no
for i in $(seq 1 200); do
  if [ "$(psql_db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event_type = 'Lock' AND query LIKE '%driver_release_insurance_for_order%'")" != "0" ]; then
waited15=yes; break
  fi
  # a holder that has already ended released the row, and the request then has
  # nothing to wait for: report that rather than reading it as "the request never
  # waits"
  if ! kill -0 "$h15" 2>/dev/null; then
    sed 's/^/      /' "$TMP/a15_hold.out" | head -4
    fail_case "arm 15: the reassignment session ended before the request arrived; its output is above"
  fi
  sleep 0.05
done
[ "$waited15" = yes ] || fail_case "arm 15: the release request never waited on the order row the reassignment held"
if ! wait "$h15"; then sed 's/^/      /' "$TMP/a15_hold.out" | head -4; fail_case "arm 15: the reassignment session failed; its output is above"; fi
wait "$c15" 2>/dev/null
blocked15=$(cat "$TMP/a15_call.out")
case "$blocked15" in
  *FORBIDDEN*) ;;
  *) fail_case "arm 15: the outgoing captain's request answered '$blocked15' instead of FORBIDDEN after the reassignment" ;;
esac
holder15=$(psql_db -c "SELECT driver_id || '/' || status FROM driver_insurance_reservations WHERE order_id = '$O1'")
[ "$holder15" = "$B/held" ] || fail_case "arm 15: the incoming captain's hold is $holder15; the outgoing captain's request touched it"
# The fixture above writes the reservation and its ledger row by hand, and the
# reassignment writes its own. This arm asserts the lock and the answer, not the
# ledger, so its rows come back out before the reconciliation the other arms rely
# on, and the accounts are re-derived from what is actually held.
psql_db -c "DELETE FROM driver_insurance_reservations WHERE order_id IN ('$O1','$O2');
            DELETE FROM driver_insurance_ledger WHERE order_id IN ('$O1','$O2');
            UPDATE driver_insurance_accounts a SET reserved = COALESCE((SELECT sum(r.amount) FROM driver_insurance_reservations r WHERE r.driver_id = a.driver_id AND r.status = 'held'), 0);" >/dev/null
reconcile "arm 15"
echo "  arm 15 ok: the request waited on the order row, answered FORBIDDEN, and the incoming captain's hold was untouched"

echo
echo "-- arm 16: filing a complaint records the filer, and a later move keeps it"
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';
            DELETE FROM direct_handoffs WHERE order_id = '$O1';
            DELETE FROM driver_obligations WHERE order_id = '$O1';
            INSERT INTO driver_obligations (order_id, driver_id, merchant_id, kind, status, amount)
            VALUES ('$O1', '$A', gen_random_uuid(), 'goods', 'open', 1000);
            INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
            VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'pending');
            UPDATE harness_ctx SET uid = '$A_USER';" >/dev/null \
  || fail_case "arm 16: could not build a pending handoff for the captain to complain about"
f16=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.driver_file_handoff_complaint('$O1','لم أستلم الأجرة');" 2>&1)
case "$f16" in
  *'"ok": true'*) ;;
  *) fail_case "arm 16: filing the complaint answered $f16" ;;
esac
r16=$(psql_db -c "SELECT state || '/' || complaint_filed_by || '/' || (char_length(complaint_reason) > 0) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$r16" = "complaint/$A/true" ] \
  || fail_case "arm 16: after filing, the row is $r16; it should be a complaint filed by $A with a reason on it"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >/dev/null 2>&1
m16=$(psql_db -c "SELECT driver_id || '/' || state || '/' || complaint_filed_by || '/' || (char_length(complaint_reason) > 0) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$m16" = "$B/complaint/$A/true" ] \
  || fail_case "arm 16: after the move the row is $m16; the complaint should resolve for the order, name the incoming captain, and keep the filer and the reason"
n16=$(psql_db -c "SELECT count(*) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$n16" = "1" ] || fail_case "arm 16: the order has $n16 handoff rows; the complaint should be one row that moved"
reconcile "arm 16"
echo "  arm 16 ok: the complaint records who filed it, moves with the order, and keeps the record"

echo
echo "-- arm 17: a complaint filed in the same statement as a change of captain survives"
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';
            DELETE FROM direct_handoffs WHERE order_id = '$O1';
            INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
            VALUES ('$O1', gen_random_uuid(), '$A', 1000, 'pending');" >/dev/null \
  || fail_case "arm 17: could not build a pending handoff"
# one statement: the captain changes and the complaint is filed with it
psql_db -c "UPDATE direct_handoffs SET driver_id = '$B', state = 'complaint',
                   complaint_reason = 'not paid', complaint_at = now(), complaint_filed_by = '$A',
                   driver_confirmed_at = now()
             WHERE order_id = '$O1';" >/dev/null \
  || fail_case "arm 17: the statement that files a complaint and moves the row failed"
q17=$(psql_db -c "SELECT driver_id || '/' || state || '/' || complaint_filed_by || '/' || (complaint_reason = 'not paid') || '/' || (complaint_at IS NOT NULL) || '/' || (driver_confirmed_at IS NULL) FROM direct_handoffs WHERE order_id = '$O1'")
[ "$q17" = "$B/complaint/$A/true/true/true" ] \
  || fail_case "arm 17: the row is $q17; a complaint filed in the same statement as a change of captain was lost"
reconcile "arm 17"
echo "  arm 17 ok: the complaint and its record survive a change of captain made in the same statement"

echo
echo "-- arm 18: merchant_stop_remittance enforces the captain it is given, and the wrapper keeps today's behaviour"
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';
            DELETE FROM driver_obligations WHERE order_id = '$O1';
            INSERT INTO driver_obligations (order_id, driver_id, merchant_id, kind, status, amount)
            VALUES ('$O1', '$A', '$M', 'goods', 'open', 1000);
            INSERT INTO merchants (id, owner_user_id) VALUES ('$M', '$M_USER') ON CONFLICT (id) DO NOTHING;
            UPDATE harness_ctx SET uid = '$M_USER';" >/dev/null \
  || fail_case "arm 18: could not build an open obligation for the merchant"
ob18=$(psql_db -c "SELECT id FROM driver_obligations WHERE order_id = '$O1' AND kind = 'goods'")
[ -n "$ob18" ] || fail_case "arm 18: the obligation row has no id"
g18=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.merchant_stop_remittance('$ob18', 900, 'short delivery', 'cash', '$A');" 2>&1)
case "$g18" in
  *"$A"*) ;;
  *) fail_case "arm 18: naming the captain the obligation holds answered $g18" ;;
esac
w18=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.merchant_stop_remittance('$ob18', 900, 'short delivery', 'cash', '$B');" 2>&1)
case "$w18" in
  *CAPTAIN_CHANGED*) ;;
  *) fail_case "arm 18: naming another captain answered $w18 instead of CAPTAIN_CHANGED" ;;
esac
# the four-argument call is the one today's builds make. With a defaulted fifth
# parameter present, a call whose arguments are untyped literals is ambiguous
# between the two forms, so the arm passes the types the app's client sends.
o18=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.merchant_stop_remittance('$ob18'::uuid, 900::numeric, 'short delivery'::text, 'cash'::text);" 2>&1)
case "$o18" in
  *'"ok": true'*) ;;
  *) fail_case "arm 18: the four-argument wrapper answered $o18" ;;
esac
reconcile "arm 18"
echo "  arm 18 ok: the expected captain is enforced when supplied, refused when it disagrees, and absent it behaves as before"

echo
echo "-- arm 19: an order with no captain cannot have its hold released"
reset_fixture
# the order is never assigned: orders.driver_id stays NULL, and a hold is put on it
# directly, which is the state the authorization has to refuse rather than fall
# through. The caller is a driver unrelated to the order.
psql_db -c "DELETE FROM driver_insurance_reservations WHERE order_id = '$O2';
            UPDATE orders SET driver_id = NULL WHERE id = '$O2';
            INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status)
            VALUES ('$B', '$O2', 1000, 'held');
            INSERT INTO driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
            VALUES ('$B', 'reserve', '$O2', 1000, 5000, 1000, 'fixture');
            UPDATE driver_insurance_accounts SET reserved = 1000 WHERE driver_id = '$B';
            UPDATE harness_ctx SET uid = '$B_USER';" >/dev/null \
  || fail_case "arm 19: could not put a hold on an order with no captain"
n19=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.driver_release_insurance_for_order('$O2');" 2>&1)
case "$n19" in
  *NO_CAPTAIN*|*FORBIDDEN*) ;;
  *) fail_case "arm 19: a release on an order with no captain answered $n19 instead of refusing" ;;
esac
s19=$(psql_db -c "SELECT status FROM driver_insurance_reservations WHERE order_id = '$O2'")
[ "$s19" = "held" ] || fail_case "arm 19: the hold is $s19; a refused release freed it"
psql_db -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O2';" >/dev/null
# the fixture's own rows come back out before the reconciliation the other arms rely on
psql_db -c "DELETE FROM driver_insurance_reservations WHERE order_id = '$O2';
            DELETE FROM driver_insurance_ledger WHERE order_id = '$O2';
            UPDATE driver_insurance_accounts a SET reserved = COALESCE((SELECT sum(r.amount) FROM driver_insurance_reservations r WHERE r.driver_id = a.driver_id AND r.status = 'held'), 0);" >/dev/null
reconcile "arm 19"
echo "  arm 19 ok: an order with no captain refuses the release and the hold stays held"

echo
echo "-- arm 20: two reassignments in opposite directions between the same two captains"
# The dispatch path deadlocked here. A-to-B released A's hold and then reserved
# for B; B-to-A released B's and reserved for A. Run at the same moment, each
# transaction held one account and asked for the other, and one of them died with
# 40P01 - a reassignment failing on a pair of rows taken in two opposite orders.
#
# The gate below is what makes the race deterministic instead of hoping for it.
# It fires on the first account UPDATE a session makes, which in the unfixed body
# is the release of the previous captain's hold - after that account's row lock is
# taken and before the reserve asks for the other one. Both sessions arrive there
# holding one account each, and the gate lets them go together: the deadlock
# follows from the order, not from luck. With the fix both accounts are taken at
# the top of the trigger, so the second session never reaches the gate and the
# wait times out after two seconds, which is why the gate has a deadline.
reset_fixture
psql_db -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O1';
            UPDATE orders SET driver_id = '$B' WHERE id = '$O2';" >/dev/null \
  || fail_case "arm 20: could not put the two orders on the two captains"
psql_db >/dev/null <<'SQL' || fail_case "arm 20: could not install the cycle B gate"
CREATE TABLE harness_cycleb_arrivals (pid int);
CREATE TABLE harness_cycleb_passed (pid int);
CREATE FUNCTION harness_cycleb_gate() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE i int;
BEGIN
  IF EXISTS (SELECT 1 FROM harness_cycleb_passed WHERE pid = pg_backend_pid()) THEN RETURN NEW; END IF;
  INSERT INTO harness_cycleb_arrivals(pid) VALUES (pg_backend_pid());
  FOR i IN 1..200 LOOP
    EXIT WHEN (SELECT count(*) FROM harness_cycleb_arrivals) >= 2;
    PERFORM pg_sleep(0.01);
  END LOOP;
  INSERT INTO harness_cycleb_passed(pid) VALUES (pg_backend_pid());
  RETURN NEW;
END $$;
CREATE TRIGGER aa_cycleb_gate BEFORE UPDATE ON driver_insurance_accounts
  FOR EACH ROW EXECUTE FUNCTION harness_cycleb_gate();
SQL
( PGAPPNAME=cycleb_ab psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 \
    -c "UPDATE orders SET driver_id = '$B' WHERE id = '$O1';" >"$TMP/cycleb_ab.out" 2>&1 ) &
ab_pid=$!
( PGAPPNAME=cycleb_ba psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 \
    -c "UPDATE orders SET driver_id = '$A' WHERE id = '$O2';" >"$TMP/cycleb_ba.out" 2>&1 ) &
ba_pid=$!
wait "$ab_pid"; rc_ab=$?
wait "$ba_pid"; rc_ba=$?
psql_db -c "DROP TRIGGER aa_cycleb_gate ON driver_insurance_accounts;
            DROP FUNCTION harness_cycleb_gate();
            DROP TABLE harness_cycleb_arrivals;
            DROP TABLE harness_cycleb_passed;" >/dev/null
if grep -qi 'deadlock detected' "$TMP/cycleb_ab.out" "$TMP/cycleb_ba.out"; then
  sed 's/^/      /' "$TMP/cycleb_ab.out" | head -8
  sed 's/^/      /' "$TMP/cycleb_ba.out" | head -8
  fail_case "arm 20: the two opposite-direction reassignments deadlocked - the accounts are taken in the order of the release, not in one order by driver id"
fi
[ "$rc_ab" = "0" ] || fail_case "arm 20: the A-to-B reassignment failed: $(head -6 "$TMP/cycleb_ab.out")"
[ "$rc_ba" = "0" ] || fail_case "arm 20: the B-to-A reassignment failed: $(head -6 "$TMP/cycleb_ba.out")"
d1=$(psql_db -c "SELECT driver_id FROM orders WHERE id = '$O1'")
d2=$(psql_db -c "SELECT driver_id FROM orders WHERE id = '$O2'")
[ "$d1" = "$B" ] || fail_case "arm 20: O1 ended on $d1, expected B"
[ "$d2" = "$A" ] || fail_case "arm 20: O2 ended on $d2, expected A"
[ "$(reserved_of "$A")" = "1000.00" ] || fail_case "arm 20: A reserved $(reserved_of "$A") after taking O2, expected 1000.00"
[ "$(reserved_of "$B")" = "1000.00" ] || fail_case "arm 20: B reserved $(reserved_of "$B") after taking O1, expected 1000.00"
reconcile "arm 20"
echo "  arm 20 ok: both reassignments completed, no deadlock, and each captain's cover followed the order"

echo
echo "-- arm 21: the confirm_handoff splice cannot skip a body it did not write"
# 913 replaces confirm_handoff whole and locks the reservation inside it. The old
# skip test was "does the body mention driver_insurance_reservations", which 913's
# body does, so 907 returned without splicing and its own postcheck passed on a
# body it had never touched. The skip now tests the text 907 itself writes, and
# this arm builds a 913-shaped body to prove it.
awk '/^DO \$handoff907\$/{f=1} f{print} f&&/^\$handoff907\$;/{exit}' "$MIG_907" > "$TMP/handoff907.sql"
[ -s "$TMP/handoff907.sql" ] || fail_case "arm 21: could not extract the confirm_handoff splice from 907"
grep -q 'rr.driver_id FROM public.driver_insurance_reservations rr' "$TMP/handoff907.sql" \
  || fail_case "arm 21: the extracted splice does not carry the text it is supposed to write"
psql_db >/dev/null <<'SQL' || fail_case "arm 21: could not install the 913-shaped confirm_handoff"
CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid) RETURNS jsonb LANGUAGE plpgsql AS $function$
DECLARE v_drv uuid;
BEGIN
  PERFORM 1 FROM public.driver_insurance_reservations WHERE order_id = p_order_id FOR UPDATE;
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
  RETURN jsonb_build_object('ok', true);
END $function$;
SQL
out21="$(psql_db -f "$TMP/handoff907.sql" 2>&1)"
case "$out21" in
  *"already resolves the hold"*) fail_case "arm 21: the splice skipped a body it did not write: $out21" ;;
esac
body21="$(psql_db -c "SELECT pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);")"
case "$body21" in
  *"rr.driver_id FROM public.driver_insurance_reservations rr"*) ;;
  *) fail_case "arm 21: the release line was not resolved to the hold's captain" ;;
esac
# and the reverse: on the body it has already written, it must skip rather than double-apply
out21b="$(psql_db -f "$TMP/handoff907.sql" 2>&1)"
case "$out21b" in
  *"already resolves the hold"*) ;;
  *) fail_case "arm 21: a second run did not recognise its own text: $out21b" ;;
esac
echo "  arm 21 ok: a body that mentions the reservation table but not 907's text is spliced, and 907's own text is recognised on the second run"

echo "ALL 907 ARMS PASSED"
exit 0
