#!/usr/bin/env bash
# 908 harness: a guarantee payout charges the captain who holds the cover.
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
# Arm 2 is the rollback round trip, and it asserts the restored body really is
# the pre-908 one.
#
# Arm 3 is the no-reservation case: with no hold at all, the named captain pays
# from balance exactly as before, so the fix does not change that path.
#
# The standing reconciliation after every arm: per captain, reserved equals the
# sum of that captain's held reservations, the ledger's net equals the amount
# held per held order, and no held reservation is left on an order whose
# obligations are all settled.
#
# Nothing is re-typed: the pre-908 body is extracted from 907's migration as
# shipped, and the body under test is the 908 migration file itself.
#
# SAFETY: localhost only, the prod and staging project refs are refused,
# HARNESS_CONFIRM_DISPOSABLE=yes is required, and only the database this run
# created is dropped.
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
O1='11111111-0000-0000-0000-000000000001'
O2='22222222-0000-0000-0000-000000000002'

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
for f in "$MIG_907" "$MIG_908" "$MIG_ROLLBACK"; do
  [ -f "$f" ] || fail_safety "missing file: $f"
done

TMP="$(mktemp -d)"
NEWDB="harness908_$RANDOM$RANDOM"
cleanup() { psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$NEWDB\"" >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT
psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$NEWDB\"" >/dev/null 2>&1 || fail_safety "could not create a throwaway database"
DSN="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')/$NEWDB"
psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

make_stubs() {
  psql_db >/dev/null <<'SQL' || fail_case "stub schema creation failed"
CREATE TABLE insurance_settings (id int PRIMARY KEY, insurance_enabled boolean NOT NULL);
INSERT INTO insurance_settings VALUES (1, true);
CREATE FUNCTION public._insurance_enabled() RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(insurance_enabled, false) FROM insurance_settings WHERE id = 1 $$;
CREATE TABLE drivers (id uuid PRIMARY KEY, user_id uuid);
CREATE TABLE notifications (user_id uuid, title text, body text, type text, data jsonb, priority text,
  send_push boolean, idempotency_key text);
CREATE UNIQUE INDEX ON notifications (idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE TABLE driver_obligations (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL,
  driver_id uuid NOT NULL, merchant_id uuid, kind text NOT NULL, status text NOT NULL, amount numeric NOT NULL);
CREATE TABLE driver_insurance_accounts (driver_id uuid PRIMARY KEY, balance numeric NOT NULL DEFAULT 0,
  reserved numeric NOT NULL DEFAULT 0, updated_at timestamptz NOT NULL DEFAULT now(), CHECK (reserved <= balance));
CREATE TABLE driver_insurance_reservations (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE, amount numeric NOT NULL, status text NOT NULL, released_at timestamptz, consumed_at timestamptz);
CREATE TABLE driver_insurance_ledger (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, driver_id uuid NOT NULL,
  kind text NOT NULL, order_id uuid, amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL, reserved_after numeric(12,2) NOT NULL, reason text, actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX driver_insurance_ledger_order_kind_driver_idx ON public.driver_insurance_ledger (order_id, kind, driver_id);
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
TRUNCATE driver_insurance_ledger, driver_insurance_reservations, driver_insurance_accounts, notifications, driver_obligations;
INSERT INTO driver_insurance_accounts (driver_id, balance, reserved) VALUES
  ('$A', 5000, 0), ('$B', 5000, 1000);
INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status) VALUES ('$B','$O1',1000,'held');
INSERT INTO driver_obligations (order_id, driver_id, kind, status, amount) VALUES ('$O1','$A','goods','settled',1000);
SQL
}

balance_of() { psql_db -c "SELECT COALESCE((SELECT balance FROM driver_insurance_accounts WHERE driver_id='$1'),-1)::numeric(12,2)::text"; }
reserved_of() { psql_db -c "SELECT COALESCE((SELECT reserved FROM driver_insurance_accounts WHERE driver_id='$1'),-1)::numeric(12,2)::text"; }
status_of() { psql_db -c "SELECT COALESCE((SELECT status FROM driver_insurance_reservations WHERE order_id='$1'),'none')"; }
payout_payer() { psql_db -c "SELECT COALESCE((SELECT driver_id::text FROM driver_insurance_ledger WHERE order_id='$1' AND kind='guarantee_payout'),'none')"; }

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
psql_db -f "$MIG_908" >/dev/null || fail_case "re-applying 908 after the round trip failed"
reconcile "arm 2 (re-applied)"

# ── ARM 3: no reservation at all - the named captain still pays ───────────
reset_fixture
psql_db -c "DELETE FROM driver_insurance_reservations; UPDATE driver_insurance_accounts SET reserved = 0;" >/dev/null
out="$(psql_db -c "SELECT public._driver_insurance_consume('$A','$O2',300)::text;" 2>&1)"
case "$out" in *"908: guarantee payout"*) fail_case "arm 3: warned about a mismatch when there is no hold at all: $out";; esac
[ "$(balance_of "$A")" = "4700.00" ] || fail_case "arm 3: the named captain did not pay when there is no hold, balance $(balance_of "$A")"
reconcile "arm 3"

echo "ALL 908 ARMS PASSED"
exit 0
