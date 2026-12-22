#!/usr/bin/env bash
# 908 harness: a guarantee payout charges the captain whose cover is frozen.
#
# Arm 0 asserts the defect on the pre-908 body before anything is fixed: the
# caller names the captain the obligation was created for, the hold belongs to
# someone else after a reassign, and the payout comes out of the released
# captain's balance while the current captain's hold stays held. Without that
# arm the fix below could pass for an unrelated reason.
#
# Arm 1 runs the same call against the migration: the hold resolves to its
# holder, the warning names both captains, the holder's balance pays, the hold is
# consumed and his full reservation is freed.
#
# Arm 2 is the rollback round trip: the 907 body comes back, the payer rule is
# dropped, and the callers stop naming it.
#
# Arm 3 is the no-reservation case: with no hold at all, the named captain pays
# from balance exactly as before, so the fix does not change that path.
#
# Arm 4 is the released reservation: a row that is no longer held is not a
# destination. The obligation's captain pays from balance, the captain the
# released row names is untouched, and the released row stays released.
#
# Arm 5 is the rule itself, called directly: held cover wins, a released row
# falls back to the obligation's captain, and an order with nothing at all
# answers NULL so the caller's captain pays.
#
# Arm 6 is the debit notice: the captain who pays is the captain who is told.
#
# Arm 7 is the race the fix is for: the cover moves to another captain while the
# payout waits for its row lock, and the call refuses instead of charging the
# name it read before the lock.
#
# Arm 9 is the authorization: the obligation's captain and the captain holding
# the cover are in different regions, and the approver's grant covers the
# obligation's captain only. 9a puts the pre-fix expression back on the deployed
# body and shows the defect - the check passes and the holder's balance pays.
# 9b restores the fix and shows the same call refused, with nothing charged. 9c
# moves the grant to the holder's region and shows the settlement still works,
# which is what makes 9b a refusal of the wrong approver rather than a refusal of
# everyone.
#
# The standing reconciliation after every arm: per captain, reserved equals the
# sum of that captain's held reservations, the ledger's net equals the amount
# held per held order, and no held reservation is left on an order whose
# obligations are all settled.
#
# Nothing is re-typed: the pre-908 body is extracted from 907's migration as
# shipped, and the body under test is the 908 migration file itself. The two
# callers are stand-ins with the shipped anchor line, so the migration's patch
# lands on the same text it patches in production.
#
# SAFETY: localhost only, checked before the first connection; the prod and
# staging project refs are refused; HARNESS_CONFIRM_DISPOSABLE=yes is required;
# and only a database this run created is dropped.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./908_insurance_consume_holder_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_907="$HERE/../migrations/907_insurance_reassign_ledger_and_release.sql"
MIG_908="$HERE/../migrations/908_insurance_consume_charges_holder.sql"
MIG_ROLLBACK="$HERE/../rollback/908_insurance_consume_charges_holder_rollback.sql"

A='aaaaaaaa-0000-0000-0000-000000000001'
B='bbbbbbbb-0000-0000-0000-000000000002'
C='cccccccc-0000-0000-0000-000000000003'
A_USER='aaaaaaaa-1111-0000-0000-000000000001'
B_USER='bbbbbbbb-1111-0000-0000-000000000002'
O1='11111111-0000-0000-0000-000000000001'
O2='22222222-0000-0000-0000-000000000002'
R1='dddddddd-0000-0000-0000-000000000001'
R2='dddddddd-0000-0000-0000-000000000002'

ADMIN_URL="${1:?usage: 908_insurance_consume_holder_harness.sh <admin-db-url>}"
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
# The host is checked before the first connection: a remote URL must not reach
# CREATE DATABASE, because the cleanup below would then be dropping a database on
# a server this run has no business touching.
for V in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS PGCONNECT_TIMEOUT PGSSLMODE PGTARGETSESSIONATTRS; do
  unset "$V" || true
done
HOSTPORT="$(printf '%s' "$ADMIN_URL" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/@]*@)?([^/]*)/.*$#\2#')"
HOST="$(printf '%s' "$HOSTPORT" | sed -E 's/^(\[[0-9a-fA-F:]+\]|[^:]+)(:[0-9]+)?$/\1/')"
case "$HOST" in
  localhost|127.0.0.1|"[::1]") ;;
  *) fail_safety "host must be exactly localhost, 127.0.0.1 or [::1]; refusing to run against this URL";;
esac
for f in "$MIG_907" "$MIG_908" "$MIG_ROLLBACK"; do
  [ -f "$f" ] || fail_safety "missing file: $f"
done

TMP="$(mktemp -d)"
# Set only once this run's CREATE DATABASE has succeeded. The trap is installed
# before that call, so a cleanup that dropped $NEWDB unconditionally could drop a
# database this run did not create - a name collision, or an interrupted run.
NEWDB=""
cleanup() {
  if [ -n "$NEWDB" ]; then
    psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$NEWDB\" WITH (FORCE)" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT
CANDIDATE="harness908_$RANDOM$RANDOM"
psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$CANDIDATE\"" >/dev/null 2>&1 || fail_safety "could not create a throwaway database"
NEWDB="$CANDIDATE"
DSN="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')/$NEWDB"
psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

make_stubs() {
  psql_db >/dev/null <<'SQL' || fail_case "stub schema creation failed"
CREATE TABLE insurance_settings (id int PRIMARY KEY, insurance_enabled boolean NOT NULL);
INSERT INTO insurance_settings VALUES (1, true);
CREATE FUNCTION public._insurance_enabled() RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(insurance_enabled, false) FROM insurance_settings WHERE id = 1 $$;
CREATE TABLE drivers (id uuid PRIMARY KEY, user_id uuid, region_id uuid);
-- The region chain the settlement's authorization runs through, reduced to what
-- it decides here: which region a captain's account belongs to, and whether the
-- approver's grant covers it. Unset harness.grant_region means "covers
-- everything", which is how the arms that do not care about regions keep
-- exercising the payout itself.
CREATE FUNCTION public._driver_region(p_driver uuid) RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT region_id FROM drivers WHERE id = p_driver $$;
CREATE FUNCTION public._merchant_region(p_merchant uuid) RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT NULL::uuid $$;
CREATE FUNCTION public._ops_scope_region(p_region uuid) RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(p_region, '00000000-0000-4000-8000-000000000000'::uuid) $$;
CREATE FUNCTION public.has_permission(p_permission text, p_region uuid) RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(current_setting('harness.grant_region', true), '') = ''
            OR current_setting('harness.grant_region', true) = p_region::text $$;
CREATE FUNCTION public._749_obligation_region(p_obligation_id uuid) RETURNS uuid LANGUAGE plpgsql STABLE AS
$f$
DECLARE v uuid;
BEGIN
  SELECT COALESCE(public._driver_region(ob.driver_id), public._merchant_region(ob.merchant_id))
    INTO v FROM driver_obligations ob WHERE ob.id = p_obligation_id;
  RETURN public._ops_scope_region(v);
END $f$;
CREATE TABLE harness_barrier (name text PRIMARY KEY, at timestamptz NOT NULL DEFAULT now());
CREATE TABLE notifications (user_id uuid, title text, body text, type text, data jsonb, priority text,
  send_push boolean, idempotency_key text);
CREATE UNIQUE INDEX ON notifications (idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE TABLE driver_obligations (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL,
  driver_id uuid NOT NULL, merchant_id uuid, kind text NOT NULL, status text NOT NULL, amount numeric NOT NULL);
CREATE TABLE direct_handoffs (order_id uuid PRIMARY KEY, merchant_id uuid, driver_id uuid);
CREATE TABLE driver_insurance_accounts (driver_id uuid PRIMARY KEY, balance numeric NOT NULL DEFAULT 0,
  reserved numeric NOT NULL DEFAULT 0, updated_at timestamptz NOT NULL DEFAULT now(), CHECK (reserved <= balance));
CREATE TABLE driver_insurance_reservations (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE, amount numeric NOT NULL, status text NOT NULL, released_at timestamptz, consumed_at timestamptz);
CREATE TABLE driver_insurance_ledger (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, driver_id uuid NOT NULL,
  kind text NOT NULL, order_id uuid, amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL, reserved_after numeric(12,2) NOT NULL, reason text, actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX driver_insurance_ledger_order_kind_driver_idx ON public.driver_insurance_ledger (order_id, kind, driver_id);

-- The two callers, reduced to the anchor the migration patches and the notice it
-- is about. The anchor line is the shipped one, so the patch lands here exactly
-- as it lands on the real body.
CREATE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE ob public.driver_obligations%ROWTYPE; v_d_user uuid; v_consumed numeric := 0;
BEGIN
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id;
  IF p_mode = 'insurance' THEN
    v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, p_actual_amount);
  END IF;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'debit', 'deducted ' || v_consumed::text || ' EGP', 'stop_remittance',
          jsonb_build_object('obligation_id', ob.id, 'consumed', v_consumed), true);
  RETURN jsonb_build_object('ok', true, 'consumed', v_consumed, 'notified', v_d_user);
END $f$;

CREATE FUNCTION public.admin_settle_from_insurance(p_obligation_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE ob public.driver_obligations%ROWTYPE; v_d_user uuid; v_consumed numeric;
BEGIN
  -- The shipped authorization, verbatim from 749, so the migration's patch lands
  -- on the same two lines it patches in production.
  IF public._749_obligation_region(p_obligation_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the obligation''s captain or merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_obligation_region(p_obligation_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id;
  v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, ob.amount);
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'debit', 'deducted ' || v_consumed::text || ' EGP', 'insurance_guarantee',
          jsonb_build_object('obligation_id', ob.id, 'consumed', v_consumed), true);
  RETURN jsonb_build_object('ok', true, 'consumed', v_consumed, 'notified', v_d_user);
END $f$;
SQL
}

install_pre_908() {
  awk '/^CREATE OR REPLACE FUNCTION public._driver_insurance_consume/{f=1} f{print} f&&/^\$function\$;/{exit}' \
    "$MIG_907" > "$TMP/consume_907.sql"
  [ -s "$TMP/consume_907.sql" ] || fail_case "could not extract the 907 consume body"
  psql_db -f "$TMP/consume_907.sql" >/dev/null || fail_case "installing the pre-908 body failed"
}

reset_fixture() {
  psql_db >/dev/null <<SQL || fail_case "fixture reset failed"
TRUNCATE driver_insurance_ledger, driver_insurance_reservations, driver_insurance_accounts, notifications, driver_obligations, direct_handoffs, harness_barrier;
DELETE FROM drivers;
INSERT INTO drivers (id, user_id) VALUES ('$A','$A_USER'), ('$B','$B_USER');
INSERT INTO driver_insurance_accounts (driver_id, balance, reserved) VALUES
  ('$A', 5000, 0), ('$B', 5000, 1000);
INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$B','$O1',1000,'held');
INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount) VALUES ('$O1','$A','goods','settled',1000);
SQL
}

reset_region_fixture() {
  psql_db >/dev/null <<SQL || fail_case "region fixture reset failed"
TRUNCATE driver_insurance_ledger, driver_insurance_reservations, driver_insurance_accounts, notifications, driver_obligations, direct_handoffs, harness_barrier;
DELETE FROM drivers;
-- A was assigned the order and is the captain the obligation was created for;
-- the cover for the order is held by B, who took the order over. Different
-- regions, so a grant that covers one does not cover the other.
INSERT INTO drivers (id, user_id, region_id) VALUES ('$A','$A_USER','$R1'), ('$B','$B_USER','$R2');
INSERT INTO driver_insurance_accounts (driver_id, balance, reserved) VALUES
  ('$A', 5000, 0), ('$B', 5000, 1000);
INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$B','$O1',1000,'held');
INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount) VALUES ('$O1','$A','goods','open',300);
SQL
}

balance_of() { psql_db -c "SELECT COALESCE((SELECT balance FROM driver_insurance_accounts WHERE driver_id='$1'),-1)::numeric(12,2)::text"; }
reserved_of() { psql_db -c "SELECT COALESCE((SELECT reserved FROM driver_insurance_accounts WHERE driver_id='$1'),-1)::numeric(12,2)::text"; }
status_of() { psql_db -c "SELECT COALESCE((SELECT status FROM driver_insurance_reservations WHERE order_id='$1'),'none')"; }
payout_payer() { psql_db -c "SELECT COALESCE((SELECT driver_id::text FROM driver_insurance_ledger WHERE order_id='$1' AND kind='guarantee_payout'),'none')"; }
notice_to() { psql_db -c "SELECT COALESCE((SELECT user_id::text FROM notifications WHERE type='$1' ORDER BY user_id LIMIT 1),'none')"; }

reconcile() { # label
  local label="$1" bad
  bad="$(psql_db -c "
    WITH held AS (SELECT driver_id, sum(amount) AS s FROM driver_insurance_reservations WHERE status='held' GROUP BY 1)
    SELECT count(*) FROM driver_insurance_accounts a LEFT JOIN held h ON h.driver_id=a.driver_id
     WHERE a.reserved <> COALESCE(h.s,0);")"
  [ "$bad" = "0" ] || fail_case "$label: reserved does not equal the sum of held reservations on $bad captain(s)"
  bad="$(psql_db -c "
    WITH net AS (SELECT order_id, sum(amount) AS s FROM driver_insurance_ledger WHERE order_id IS NOT NULL GROUP BY 1)
    SELECT count(*) FROM driver_insurance_reservations r LEFT JOIN net n ON n.order_id=r.order_id
     WHERE r.status='held' AND COALESCE(n.s,0) <> r.amount;")"
  [ "$bad" = "0" ] || fail_case "$label: the ledger's net does not equal the amount held on $bad order(s)"
  bad="$(psql_db -c "
    SELECT count(*) FROM driver_insurance_reservations r
     WHERE r.status='held'
       AND EXISTS (SELECT 1 FROM driver_obligations o WHERE o.order_id=r.order_id)
       AND NOT EXISTS (SELECT 1 FROM driver_obligations o WHERE o.order_id=r.order_id AND o.status='open');")"
  [ "$bad" = "0" ] || fail_case "$label: $bad held reservation(s) left on an order whose obligations are all settled"
  echo "  reconciliation ok: $label"
}

echo "== 908 harness: $NEWDB"
make_stubs
install_pre_908

# 907 rewrites merchant_stop_remittance into a five-argument body plus a
# four-argument wrapper, and 907 runs before 908 in the chain, so in CI the
# function 908 patches is the five-argument one. That is not visible here unless
# it is built, which is how a green harness sat beside a red pipeline: the patch
# anchored on the four-argument body, and on the real chain that body is a
# one-line wrapper. SIM_907_MSR=1 installs the shape 907 leaves behind, and the
# same arms then run against it.
if [ "${SIM_907_MSR:-0}" = "1" ]; then
  psql_db >/dev/null <<'SQL' || fail_case "could not build the five-argument merchant_stop_remittance 907 leaves behind"
DO $sim$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text)'::regprocedure);
  v_def := replace(v_def,
    'FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)',
    'FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text, p_expected_driver_id uuid)');
  EXECUTE v_def;
  EXECUTE 'CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
   RETURNS jsonb LANGUAGE sql SECURITY DEFINER
   SET search_path TO ''public'', ''pg_temp''
  AS $w$ SELECT public.merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid) $w$';
END $sim$;
SQL
  echo "-- merchant_stop_remittance is in the five-argument form 907 leaves behind (SIM_907_MSR=1)"
fi

# ── ARM 0: the defect, before the fix ─────────────────────────────────────
reset_fixture
psql_db -c "SELECT public._driver_insurance_consume('$A','$O1',300);" >/dev/null
[ "$(balance_of "$A")" = "4700.00" ] || fail_case "arm 0: expected the released captain to pay on the pre-908 body, balance $(balance_of "$A")"
[ "$(balance_of "$B")" = "5000.00" ] || fail_case "arm 0: expected the holder to be untouched on the pre-908 body, balance $(balance_of "$B")"
[ "$(status_of "$O1")" = "held" ] || fail_case "arm 0: expected the hold to survive the payout on the pre-908 body"
[ "$(reserved_of "$B")" = "1000.00" ] || fail_case "arm 0: expected the holder's cover to stay frozen on the pre-908 body"
[ "$(payout_payer "$O1")" = "$A" ] || fail_case "arm 0: expected the payout row to name the released captain on the pre-908 body"
echo "  arm 0 ok: the pre-908 body charges the released captain (5000.00 -> 4700.00) and leaves the holder's 1000.00 frozen"


# ── the fix under test ────────────────────────────────────────────────────
psql_db -f "$MIG_908" >/dev/null || fail_case "the 908 migration failed on the harness schema"
echo "-- 908 applied"

# ── ARM 1: the holder pays, the hold is consumed ──────────────────────────
reset_fixture
out="$(psql_db -c "SELECT public._driver_insurance_consume('$A','$O1',300)::text;" 2>&1)"
case "$out" in *"908: guarantee payout on order"*) ;; *) fail_case "arm 1: no warning naming both captains: $out";; esac
[ "$(balance_of "$A")" = "5000.00" ] || fail_case "arm 1: the released captain was still charged, balance $(balance_of "$A")"
[ "$(balance_of "$B")" = "4700.00" ] || fail_case "arm 1: the holder was not charged, balance $(balance_of "$B")"
[ "$(status_of "$O1")" = "consumed" ] || fail_case "arm 1: the hold is $(status_of "$O1"), expected consumed"
[ "$(reserved_of "$B")" = "0.00" ] || fail_case "arm 1: the holder's full reservation was not freed, reserved $(reserved_of "$B")"
[ "$(payout_payer "$O1")" = "$B" ] || fail_case "arm 1: the payout row names $(payout_payer "$O1"), expected the holder"
reconcile "arm 1"

# ── ARM 2: the rollback round trip ────────────────────────────────────────
psql_db -f "$MIG_ROLLBACK" >/dev/null || fail_case "the 908 rollback failed on the harness schema"
# The restored body is 907's: it resolves the hold too (to take both accounts in
# one order), so the marker is who it charges, not whether it names the holder.
[ "$(psql_db -c "SELECT (position('v_holder, ''guarantee_payout''' in pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure)) = 0)::text;")" = "true" ] \
  || fail_case "arm 2: the rollback left the body that charges the hold's captain installed"
[ "$(psql_db -c "SELECT (to_regprocedure('public._driver_insurance_payer(uuid)') IS NULL)::text;")" = "true" ] \
  || fail_case "arm 2: the rollback left the payer rule installed"
psql_db -f "$MIG_908" >/dev/null || fail_case "re-applying 908 after the round trip failed"
reconcile "arm 2 (re-applied)"

# ── ARM 3: no reservation at all - the named captain still pays ───────────
reset_fixture
psql_db -c "DELETE FROM driver_insurance_reservations; UPDATE driver_insurance_accounts SET reserved = 0;" >/dev/null
out="$(psql_db -c "SELECT public._driver_insurance_consume('$A','$O2',300)::text;" 2>&1)"
case "$out" in *"908: guarantee payout"*) fail_case "arm 3: warned about a mismatch when there is no hold at all: $out";; esac
[ "$(balance_of "$A")" = "4700.00" ] || fail_case "arm 3: the named captain did not pay when there is no hold, balance $(balance_of "$A")"
reconcile "arm 3"

# ── ARM 4: a released reservation is not a destination ────────────────────
# The assignment trigger releases the old hold first and lets a reassignment go
# through even when the new captain cannot reserve cover. A released row is not
# cover: the payout must not follow it to the captain it names.
reset_fixture
psql_db -c "UPDATE driver_insurance_reservations SET status = 'released', released_at = now() WHERE order_id = '$O1';
            UPDATE driver_insurance_accounts SET reserved = 0 WHERE driver_id = '$B';" >/dev/null \
  || fail_case "arm 4: could not build the released-reservation fixture"
out="$(psql_db -c "SELECT public._driver_insurance_consume('$A','$O1',300)::text;" 2>&1)"
[ "$(balance_of "$B")" = "5000.00" ] || fail_case "arm 4: the released captain was charged, balance $(balance_of "$B")"
[ "$(balance_of "$A")" = "4700.00" ] || fail_case "arm 4: the obligation's captain did not pay from balance, balance $(balance_of "$A")"
[ "$(status_of "$O1")" = "released" ] || fail_case "arm 4: the released row is now $(status_of "$O1")"
[ "$(payout_payer "$O1")" = "$A" ] || fail_case "arm 4: the payout row names $(payout_payer "$O1"), expected the obligation's captain"
case "$out" in *"908: guarantee payout on order"*) fail_case "arm 4: warned about a mismatch when there is no held cover: $out";; esac
echo "  arm 4 ok: a released row is not cover; the obligation's captain pays from balance and the released captain is untouched"
reconcile "arm 4"

# ── ARM 5: the rule itself ────────────────────────────────────────────────
reset_fixture
[ "$(psql_db -c "SELECT public._driver_insurance_payer('$O1')::text;")" = "$B" ] \
  || fail_case "arm 5: held cover did not name its holder"
psql_db -c "UPDATE driver_insurance_reservations SET status = 'released' WHERE order_id = '$O1';" >/dev/null
[ "$(psql_db -c "SELECT public._driver_insurance_payer('$O1')::text;")" = "$A" ] \
  || fail_case "arm 5: a released row did not fall back to the obligation's captain"
[ "$(psql_db -c "SELECT COALESCE(public._driver_insurance_payer('$O2')::text,'none');")" = "none" ] \
  || fail_case "arm 5: an order with nothing at all answered a captain"
echo "  arm 5 ok: held cover wins, a released row falls back to the obligation's captain, and nothing at all answers NULL"

# ── ARM 6: the debit notice goes to the captain who paid ──────────────────
reset_fixture
out="$(psql_db -c "SELECT public.merchant_stop_remittance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 700, 'short payment', 'insurance')::text;" 2>&1)"
case "$out" in *"$B_USER"*) ;; *) fail_case "arm 6: the debit notice did not go to the captain who paid: $out";; esac
[ "$(notice_to stop_remittance)" = "$B_USER" ] || fail_case "arm 6: the notice row names $(notice_to stop_remittance), expected the payer"
[ "$(balance_of "$B")" = "4300.00" ] || fail_case "arm 6: the payer was not charged the 700 the call settled, balance $(balance_of "$B")"
echo "  arm 6 ok: merchant_stop_remittance tells the captain who paid, not the captain the obligation was created for"
reconcile "arm 6"

reset_fixture
out="$(psql_db -c "SELECT public.admin_settle_from_insurance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 'guarantee')::text;" 2>&1)"
case "$out" in *"$B_USER"*) ;; *) fail_case "arm 6b: the guarantee notice did not go to the captain who paid: $out";; esac
[ "$(notice_to insurance_guarantee)" = "$B_USER" ] || fail_case "arm 6b: the notice row names $(notice_to insurance_guarantee), expected the payer"
echo "  arm 6b ok: admin_settle_from_insurance tells the captain who paid"
reconcile "arm 6b"

# ── ARM 7: the cover moves between the read and the lock ──────────────────
# The payer is read before the reservation is locked, so a cover that moves in
# between leaves the call holding a name that is no longer the holder. The device
# is that moment made deterministic: B holds the cover but has no account row, so
# the payout's own INSERT of that row is where the move happens - a trigger moves
# the reservation to a third captain as the account row is created. Without the
# refusal the call charges B, whose cover is gone, and leaves the cover C now
# holds frozen.
reset_fixture
psql_db -c "DELETE FROM driver_insurance_accounts WHERE driver_id = '$B';" >/dev/null \
  || fail_case "arm 7: could not remove the holder's account row"
psql_db >/dev/null <<SQL || fail_case "arm 7: could not install the move device"
CREATE FUNCTION harness_move_cover() RETURNS trigger LANGUAGE plpgsql AS \$f\$
BEGIN
  IF NEW.driver_id = '$B' THEN
    UPDATE driver_insurance_reservations SET driver_id = '$C' WHERE order_id = '$O1';
  END IF;
  RETURN NEW;
END \$f\$;
CREATE TRIGGER harness_move_cover_trg BEFORE INSERT ON driver_insurance_accounts
  FOR EACH ROW EXECUTE FUNCTION harness_move_cover();
SQL
out="$(psql_db -c "SELECT public._driver_insurance_consume('$A','$O1',300)::text;" 2>&1)"
case "$out" in
  *"changed captain while this payout was being taken"*) ;;
  *) fail_case "arm 7: the payout did not refuse after the cover moved: $out";;
esac
[ "$(psql_db -c "SELECT count(*) FROM driver_insurance_ledger;")" = "0" ] \
  || fail_case "arm 7: the refused payout still wrote a ledger row"
[ "$(balance_of "$A")" = "5000.00" ] || fail_case "arm 7: the refused payout charged the obligation's captain, balance $(balance_of "$A")"
[ "$(status_of "$O1")" = "held" ] || fail_case "arm 7: the refused payout did not roll the move back, the hold is $(status_of "$O1")"
[ "$(reserved_of "$A")" = "0.00" ] || fail_case "arm 7: the refused payout left the obligation's captain's cover at $(reserved_of "$A")"
psql_db -c "DROP TRIGGER harness_move_cover_trg ON driver_insurance_accounts; DROP FUNCTION harness_move_cover();" >/dev/null \
  || fail_case "arm 7: could not remove the move device"
echo "  arm 7 ok: the cover moved under the lock, the payout refused, nothing was charged and the move rolled back"

# ── ARM 8: a debit notice only when something was debited ─────────────────
# The payer's account has no balance to give, so the payout takes nothing. The
# caller must not tell him it did.
reset_fixture
psql_db -c "UPDATE driver_insurance_accounts SET balance = 0, reserved = 0 WHERE driver_id = '$B';" >/dev/null
out="$(psql_db -c "SELECT public.merchant_stop_remittance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 700, 'short payment', 'insurance')::text;" 2>&1)"
case "$out" in *'"consumed": 0'*) ;; *) fail_case "arm 8: the payout took something from a captain with no free cover: $out";; esac
[ "$(psql_db -c "SELECT count(*) FROM notifications WHERE type = 'stop_remittance';")" = "0" ] \
  || fail_case "arm 8: a debit notice went out although nothing was deducted"
echo "  arm 8a ok: nothing taken, no debit notice"
# and when it does deduct, the notice states how much
reset_fixture
psql_db -c "SELECT public.merchant_stop_remittance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 700, 'short payment', 'insurance');" >/dev/null 2>&1
[ "$(psql_db -c "SELECT count(*) FROM notifications WHERE type = 'stop_remittance';")" = "1" ] \
  || fail_case "arm 8: expected one debit notice when 700 was taken"
[ "$(psql_db -c "SELECT (body LIKE '%700%')::text FROM notifications WHERE type = 'stop_remittance';")" = "true" ] \
  || fail_case "arm 8: the notice does not state the amount taken"
echo "  arm 8b ok: 700 taken, one notice, and it says 700"
reconcile "arm 8b"

# ── ARM 9: the permission is checked against the captain who pays ─────────
# The take-over again, read through the permission this time. The obligation's
# captain is A in region R1, the cover is held by B in region R2, and the
# approver's grant covers R1 only.
#
# 9a takes the authorization back to the pre-fix expression on the deployed body
# (the obligation's captain) and makes the same call: it passes, and B's balance
# pays. That is the defect, reproduced on the code without the fix, so 9b cannot
# pass for an unrelated reason.
# 9b puts the authorization back and calls again: refused, and nobody is charged.
# 9c moves the grant to the payer's region: the same call settles, which is what
# shows the fix authorizes the payer rather than refusing everyone.
psql_db >/dev/null <<'SQL' || fail_case "arm 9: could not take the authorization back to the pre-fix expression"
DO $do$
DECLARE
  v_def text;
  v_old text := 'public._749_obligation_payer_region(p_obligation_id)';
  v_new text := 'public._749_obligation_region(p_obligation_id)';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION 'arm 9: the payer-region check appears % times, expected 2', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $do$;
SQL
reset_region_fixture
out="$(psql_db -c "SET harness.grant_region = '$R1'; SELECT public.admin_settle_from_insurance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 'guarantee')::text;" 2>&1)"
case "$out" in *FORBIDDEN*) fail_case "arm 9a: the pre-fix authorization refused, so this arm cannot show the defect: $out";; esac
[ "$(balance_of "$B")" = "4700.00" ] || fail_case "arm 9a: expected the pre-fix authorization to let the settlement charge the holder B, whose region was never authorized, balance $(balance_of "$B")"
[ "$(balance_of "$A")" = "5000.00" ] || fail_case "arm 9a: the obligation's captain was charged on the pre-fix authorization, balance $(balance_of "$A")"
[ "$(payout_payer "$O1")" = "$B" ] || fail_case "arm 9a: the payout row names $(payout_payer "$O1"), expected the holder"
echo "  arm 9a ok: the pre-fix authorization approved A's region and charged B (5000.00 -> 4700.00)"

psql_db >/dev/null <<'SQL' || fail_case "arm 9: could not put the payer-region authorization back"
DO $do$
DECLARE
  v_def text;
  v_old text := 'public._749_obligation_region(p_obligation_id)';
  v_new text := 'public._749_obligation_payer_region(p_obligation_id)';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION 'arm 9: the obligation-region check appears % times, expected 2', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $do$;
SQL
reset_region_fixture
out="$(psql_db -c "SET harness.grant_region = '$R1'; SELECT public.admin_settle_from_insurance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 'guarantee')::text;" 2>&1)"
case "$out" in *FORBIDDEN*) ;; *) fail_case "arm 9b: an approver whose grant covers only the obligation captain's region settled anyway: $out";; esac
[ "$(balance_of "$B")" = "5000.00" ] || fail_case "arm 9b: the holder was charged by a refused settlement, balance $(balance_of "$B")"
[ "$(status_of "$O1")" = "held" ] || fail_case "arm 9b: the refusal left the hold $(status_of "$O1")"
[ "$(payout_payer "$O1")" = "none" ] || fail_case "arm 9b: the refusal wrote a payout row naming $(payout_payer "$O1")"
echo "  arm 9b ok: the grant that covers the obligation captain is refused, nothing charged"
out="$(psql_db -c "SET harness.grant_region = '$R2'; SELECT public.admin_settle_from_insurance((SELECT id FROM driver_obligations WHERE order_id='$O1'), 'guarantee')::text;" 2>&1)"
case "$out" in *FORBIDDEN*) fail_case "arm 9c: the approver whose grant covers the payer's region was refused: $out";; esac
[ "$(balance_of "$B")" = "4700.00" ] || fail_case "arm 9c: the holder was not charged by the authorized settlement, balance $(balance_of "$B")"
[ "$(balance_of "$A")" = "5000.00" ] || fail_case "arm 9c: the obligation's captain was charged, balance $(balance_of "$A")"
[ "$(payout_payer "$O1")" = "$B" ] || fail_case "arm 9c: the payout row names $(payout_payer "$O1"), expected the holder"
echo "  arm 9c ok: the grant that covers the payer settles, and the payer pays"
reconcile "arm 9c"

echo "ALL 908 ARMS PASSED"
exit 0
