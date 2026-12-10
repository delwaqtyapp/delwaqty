#!/usr/bin/env bash
# 904 harness: proves the LOCK ORDER of the remittance scan with two real
# sessions, and shows that the fix does not depend on the query plan.
#
# The cycle: captain_confirm_remittance_qr settles a captain's open goods
# obligations for one shop in a loop and takes the captain's
# driver_insurance_accounts row with every order it settles (through
# _driver_insurance_release, 877's body). A settlement path that holds an
# order the scan has not reached yet and then asks for the account closes the
# cycle: the scan holds the account and wants that order, the other session
# holds the order and wants the account. 40P01.
#
# Whether the window opens depends on the fetch boundary of the loop's cursor,
# which nobody documented and which differs between builds: on this fixture
# (PostgreSQL 16.2) the loop locks ten rows at a time. So the old body
# deadlocks when the order another session holds is past the first ten, and
# not when it is inside them:
#   * 2 and 10 open obligations: no deadlock, the held order is in the first
#     fetch, so the scan blocks before it takes the account;
#   * 11 and above: deadlock, the scan settles the first ten, takes the
#     account, then blocks on the eleventh.
# That is a fetch boundary being kind, not the code being safe, which is why
# the cases below are 2, 10, 11, 50 and 51 rather than a documented limit.
# The new body takes no account lock until every row is locked, so it does not
# depend on which plan it gets. That is the claim this harness proves: the old
# body's safety is a plan lottery, the new body's is not.
#
# Cases: 2, 3, 50 and 51 open obligations, insurance on (a held reservation per
# order) and off (no reservation, account row present, which is the state one
# approved top-up creates). The old body's 2 and 3 cases are printed as
# observations and are not asserted, because their outcome is the plan's, not
# the code's.
#
# Nothing is re-typed: the scan's body is the one 749 ships and the one the
# migration installs, read back with pg_get_functiondef. The confirm_handoff
# side is the lock pair 894 inserts (its v_r_lock constant) and the pair the
# migration installs, extracted from those files.
#
# SAFETY: same guards as 877_lock_order_harness.sh. The host must be exactly
# localhost / 127.0.0.1 / [::1], the prod and staging project refs are refused
# anywhere in the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, the
# database is CREATE-first with a random name, and only databases this run
# created are dropped.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./904_remittance_scan_lock_order_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_749="$HERE/../migrations/749_settlement_fix.sql"
MIG_894="$HERE/../migrations/894_handoff_settlement.sql"
MIG_896="$HERE/../migrations/896_delivery_code_settlement.sql"
MIG_NEW="$HERE/../migrations/1267_remittance_scan_lock_order.sql"
MIG_ROLLBACK="$HERE/../rollback/1267_remittance_scan_lock_order_rollback.sql"
SYNC_TIMEOUT=20 # seconds any session is given to reach the point the case needs
ADV_SETTLE=904001 # advisory key the settlement session announces its two rows with
ADV_GATE=904002   # advisory key a handoff session announces its lock point with

DRV='11111111-1111-1111-1111-111111111111'
C='66666666-6666-6666-6666-666666666666' # a captain the handoff names but the obligation does not
DRV_USER='33333333-3333-3333-3333-333333333333'
MER='44444444-4444-4444-4444-444444444444'
MER_USER='55555555-5555-5555-5555-555555555555'

ADMIN_URL="${1:?usage: NNN_remittance_scan_lock_order_harness.sh <admin-db-url>}"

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
  *) fail_safety "the target URL host must be exactly localhost, 127.0.0.1 or [::1]";;
esac

for f in "$MIG_749" "$MIG_894" "$MIG_896" "$MIG_NEW" "$MIG_ROLLBACK"; do
  [ -r "$f" ] || fail_safety "migration not readable: $f"
done

TMP="$(mktemp -d)"
CREATED=()
cleanup() {
  for db in "${CREATED[@]:-}"; do
    # WITH (FORCE) disconnects whatever is still attached. On an interrupted run the
    # sessions a case started can still be connected, and a plain DROP DATABASE is
    # refused while they are: the error is hidden below and the database is left
    # behind under a random name this script no longer tracks.
    [ -n "$db" ] && psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$db\" WITH (FORCE)" >/dev/null 2>&1 || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

newdb() {
  local db i
  for i in 1 2 3; do
    db="hnnn_$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
    if psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$db\"" >/dev/null 2>&1; then
      CREATED+=("$db"); NEWDB="$db"; return 0
    fi
  done
  return 1
}
# Never print a credential. The URL may carry a password, and a CI log outlives the
# run that wrote it.
redact_url() { printf '%s' "$1" | sed -E 's#(://[^:/@]*):[^@]*@#\1:***@#'; }
newdb || fail_safety "could not create a throwaway database (needs CREATEDB on $(redact_url "$ADMIN_URL"))"
BASE_URL="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')"
DSN="$BASE_URL/$NEWDB"
psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

# Bounded synchronization. A sleep decides the interleaving by timing, so a case can
# pass because the other session had not arrived yet, or fail because it arrived
# late. These wait for the state a case needs and give up loudly.
wait_for_advisory() { # $1 = key; 0 once a session holds it
  local i
  for i in $(seq 1 $((SYNC_TIMEOUT * 20))); do
    # pg_locks spans the whole server, so another run's lock on the same key
    # would answer this one: filter to the database the run owns
    if [ "$(psql_db -c "SELECT count(*) FROM pg_locks
                          WHERE locktype = 'advisory' AND objid = $1 AND granted
                            AND database = (SELECT oid FROM pg_database WHERE datname = current_database())")" = "1" ]; then
      return 0
    fi
    sleep 0.05
  done
  return 1
}

# ── stubs: the columns and calls the shipped bodies need, nothing else ──────
make_stubs() {
  psql_db >/dev/null <<'SQL' || fail_case "stub schema creation failed"
CREATE SCHEMA auth;
CREATE TABLE harness_ctx (uid uuid);
CREATE TABLE harness_barrier (name text PRIMARY KEY, at timestamptz NOT NULL DEFAULT now());
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT uid FROM harness_ctx LIMIT 1 $$;
CREATE TABLE insurance_settings (id int PRIMARY KEY, insurance_enabled boolean NOT NULL);
CREATE FUNCTION public._insurance_enabled() RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT COALESCE(insurance_enabled, false) FROM insurance_settings WHERE id = 1 $$;

CREATE TABLE drivers (id uuid PRIMARY KEY, user_id uuid);
CREATE TABLE merchants (id uuid PRIMARY KEY, owner_user_id uuid);
CREATE TABLE users (id uuid PRIMARY KEY, role text);
CREATE TABLE merchant_remittance_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), merchant_id uuid NOT NULL,
  token text NOT NULL UNIQUE, amount numeric NOT NULL,
  expires_at timestamptz NOT NULL, used_at timestamptz, created_by uuid);
CREATE TABLE driver_obligations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL,
  driver_id uuid NOT NULL, merchant_id uuid NOT NULL, kind text NOT NULL,
  status text NOT NULL, amount numeric NOT NULL,
  due_at timestamptz DEFAULT now(), created_at timestamptz DEFAULT now());
CREATE UNIQUE INDEX ON driver_obligations (order_id, kind);
CREATE TABLE IF NOT EXISTS orders (id uuid PRIMARY KEY, driver_id uuid, merchant_id uuid, status text DEFAULT 'pending');
CREATE TABLE direct_handoffs (
  order_id uuid PRIMARY KEY, merchant_id uuid, driver_id uuid, amount numeric,
  merchant_confirmed_at timestamptz, driver_confirmed_at timestamptz,
  state text NOT NULL DEFAULT 'pending');
CREATE TABLE notifications (
  user_id uuid, title text, body text, type text, data jsonb, priority text,
  send_push boolean, idempotency_key text);
CREATE TABLE merchant_cash_balances (merchant_id uuid PRIMARY KEY, balance numeric);
CREATE TABLE merchant_cash_ledger (
  merchant_id uuid, kind text, order_id uuid, amount numeric, balance_after numeric,
  reason text, actor_id uuid);

CREATE TABLE driver_insurance_accounts (
  driver_id uuid PRIMARY KEY, balance numeric NOT NULL DEFAULT 0,
  reserved numeric NOT NULL DEFAULT 0, updated_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE driver_insurance_reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE, amount numeric NOT NULL,
  status text NOT NULL, released_at timestamptz, consumed_at timestamptz);
CREATE TABLE driver_insurance_ledger (
  driver_id uuid NOT NULL, kind text NOT NULL, order_id uuid,
  amount numeric NOT NULL, balance_after numeric, reserved_after numeric, reason text);
CREATE UNIQUE INDEX ON driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;

-- the calls the scan makes, stubbed to the minimum the lock order needs
CREATE TABLE harness_hook (name text PRIMARY KEY, at_call int NOT NULL);
CREATE TABLE harness_wallet (call_no serial PRIMARY KEY, at timestamptz NOT NULL DEFAULT now());
CREATE FUNCTION public._749_settle_obligation(p_id uuid, p_reason text, p_cash numeric,
                                              p_amount numeric, p_short numeric, p_fee numeric)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_call int; v_wait int;
BEGIN
  -- The wallet the scan posts. It records every call, and when a hook names one
  -- it stops the scan there until another session has looked at the account row:
  -- the arm below is about what is locked at that moment, and a sleep would let
  -- the scan finish and commit first, so the row would read free.
  -- the count, not the serial: the sequence keeps counting across fixtures, so a
  -- hook naming "the first wallet of this scan" would never match it
  INSERT INTO harness_wallet DEFAULT VALUES;
  SELECT count(*) INTO v_call FROM harness_wallet;
  SELECT at_call INTO v_wait FROM harness_hook WHERE name = 'probe';
  IF v_wait = v_call THEN
    -- an advisory lock, not a row: the wallet row this call writes is in the
    -- scan's own open transaction, so no other session can see it until the scan
    -- commits, which is after the probe has run
    PERFORM pg_advisory_lock(904010 + v_call);
    DECLARE i int; v_seen boolean := false;
    BEGIN
      FOR i IN 1..400 LOOP
        IF EXISTS (SELECT 1 FROM harness_barrier WHERE name = 'probe_done_' || v_call) THEN v_seen := true; EXIT; END IF;
        PERFORM pg_sleep(0.05);
      END LOOP;
      IF NOT v_seen THEN RAISE EXCEPTION '904 harness: the wallet probe never answered at call %', v_call; END IF;
    END;
  END IF;
  UPDATE driver_obligations SET status = 'settled' WHERE id = p_id AND status = 'open';
  RETURN jsonb_build_object('ok', true);
END $$;
CREATE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
RETURNS numeric LANGUAGE plpgsql AS $$
BEGIN
  -- full-payment fixtures never reach this; it must not lock anything here
  RETURN 0;
END $$;
CREATE FUNCTION public._merchant_cash_credit(p_merchant uuid, p_amount numeric, p_order uuid,
                                             p_kind text, p_reason text, p_actor uuid)
RETURNS void LANGUAGE sql AS $$ SELECT NULL::void $$;
CREATE FUNCTION public._749_post_remittance_commissions(p_driver uuid, p_merchant uuid,
                                                        p_order uuid, p_amount numeric)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('merchant_commission', 0, 'driver_commission', 0) $$;
CREATE FUNCTION public._driver_insurance_available(p_driver uuid)
RETURNS TABLE(o_balance numeric, o_reserved numeric, o_available numeric) LANGUAGE sql AS $$
  SELECT balance, reserved, balance - reserved FROM driver_insurance_accounts WHERE driver_id = p_driver $$;
SQL
}

# Pull one shipped body out of a migration file: from its CREATE line to the
# closing $function$; line. Nothing is re-typed, so the harness tests the file.
extract_body() { # file fnname out
  awk -v fn="public.$2" '
    !f && index($0, "CREATE OR REPLACE FUNCTION " fn) == 1 { f = 1 }
    f { print }
    f && $0 == "$function$;" { exit }
  ' "$1" > "$3"
  [ -s "$3" ] || fail_case "could not extract $2 from $1"
  grep -q '^\$function\$;' "$3" || fail_case "extracted $2 from $1 has no terminator"
}

# Pull one $q$ constant out of a migration file.
extract_const() { # file constname out
  awk -v c="  $2 constant text := \$q\$" '
    index($0, c) == 1 { f = 1; sub(/^.*\$q\$/, "") }
    f { if ($0 ~ /\$q\$;$/) { sub(/\$q\$;$/, ""); print; exit } ; print }
  ' "$1" > "$3"
  [ -s "$3" ] || fail_case "could not extract constant $2 from $1"
}

# The lock text a case runs, wrapped in the smallest function that can hold it open.
make_handoff_wrapper() { # $1 = function name, $2 = lock text file
  {
    echo "CREATE OR REPLACE FUNCTION $1(p_order_id uuid, p_pause int)"
    echo " RETURNS jsonb LANGUAGE plpgsql AS \$function\$"
    echo "DECLARE h public.direct_handoffs%ROWTYPE;"
    echo "BEGIN"
    cat "$2"
    # announced after the lock text has run: the gate arm waits for this instead of
    # sleeping and hoping the statement got that far
    echo "  PERFORM pg_advisory_lock($ADV_GATE);"
    # The probe closes this window. A sleep closes it by timing: a probe that
    # arrives late finds the rows already released and reports free, which reads
    # as "the caller took no lock" when the caller simply finished first.
    # a nested block, not a DO block: DO cannot see the function's parameters.
    # p_pause > 0 means a probe is coming and the caller holds its rows until it
    # has run; 0 means this call is not probed and must not wait for one.
    echo "  IF p_pause > 0 THEN"
    echo "  DECLARE i int; v_seen boolean := false;"
    echo "  BEGIN"
    echo "    FOR i IN 1..(GREATEST(p_pause, 1) * 20) LOOP"
    echo "      IF EXISTS (SELECT 1 FROM harness_barrier WHERE name = 'probe_done') THEN v_seen := true; EXIT; END IF;"
    echo "      PERFORM pg_sleep(0.05);"
    echo "    END LOOP;"
    echo "    IF NOT v_seen THEN"
    echo "      RAISE EXCEPTION '904 harness: the probe never signalled within % s, so this arm would decide by timing', p_pause;"
    echo "    END IF;"
    echo "  END;"
    echo "  END IF;"
    echo "  PERFORM public._driver_insurance_release(h.driver_id, p_order_id);"
    # settlement is the second confirmation: a wrapper that settled whatever state it
    # was handed made the first-confirmation control settle too, so the control proved
    # nothing. It settles only a handoff both sides have confirmed.
    echo "  IF h.driver_confirmed_at IS NOT NULL AND h.merchant_confirmed_at IS NOT NULL THEN"
    echo "    UPDATE driver_obligations SET status = 'settled' WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open';"
    echo "  END IF;"
    echo "  RETURN '\"handoff done\"'::jsonb;"
    echo "END \$function\$;"
  }
}

install_bodies() { # $1 = old | new
  local scan="$TMP/scan_$1.sql" handoff="$TMP/handoff_$1.sql"
  if [ "$1" = "old" ]; then
    extract_body "$MIG_749" captain_confirm_remittance_qr "$scan.raw"
    # the real name too, so the migration has the body it will patch
    psql_db -f "$scan.raw" >/dev/null || fail_case "installing 749's scan body failed"
    extract_const "$MIG_894" v_r_lock "$TMP/hf_lock_$1.sql"
  else
    psql_db -c "SELECT pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);" > "$scan.raw"
    extract_const "$MIG_NEW" v_hf_lock_b "$TMP/hf_lock_$1.sql"
    # 904's own lock text with the participation gate cut out, so the arm below can
    # show the state before the gate rather than a retyped copy of it
    sed '/-- GATE:START/,/-- GATE:END/d' "$TMP/hf_lock_$1.sql" > "$TMP/hf_lock_gateoff.sql"
    if grep -q 'm.owner_user_id = auth.uid()' "$TMP/hf_lock_gateoff.sql"; then
      fail_case "could not cut the participation gate out of 904's lock text"
    fi
    make_handoff_wrapper harness_handoff_gateoff "$TMP/hf_lock_gateoff.sql" > "$TMP/handoff_gateoff.sql"
    psql_db -f "$TMP/handoff_gateoff.sql" >/dev/null \
      || fail_case "installing the ungated handoff sequence failed"
  fi
  sed "s/public\.captain_confirm_remittance_qr/harness_scan_$1/" "$scan.raw" > "$scan"
  make_handoff_wrapper "harness_handoff_$1" "$TMP/hf_lock_$1.sql" > "$handoff"
  psql_db -f "$scan" >/dev/null || fail_case "installing the $1 scan body failed"
  psql_db -f "$handoff" >/dev/null || fail_case "installing the $1 handoff sequence failed"
}

# the shipped 877 release body: account, then reservation
extract_body "$HERE/../migrations/877_insurance_release_lock_order.sql" \
  _driver_insurance_release "$TMP/release.sql"

reset_fixture() { # $1 = number of orders, $2 = on | off
  psql_db >/dev/null <<SQL || fail_case "fixture reset failed"
DELETE FROM notifications; DELETE FROM merchant_cash_ledger; DELETE FROM merchant_cash_balances;
DELETE FROM driver_insurance_ledger; DELETE FROM driver_insurance_reservations;
DELETE FROM driver_insurance_accounts; DELETE FROM direct_handoffs; DELETE FROM driver_obligations;
DELETE FROM insurance_settings; DELETE FROM merchant_remittance_tokens; DELETE FROM drivers; DELETE FROM merchants; DELETE FROM users;
DELETE FROM harness_ctx;
DELETE FROM harness_barrier; DELETE FROM harness_hook; DELETE FROM harness_wallet;
INSERT INTO harness_ctx VALUES ('$DRV_USER');
INSERT INTO users VALUES ('$DRV_USER', 'driver'), ('$MER_USER', 'merchant');
INSERT INTO drivers VALUES ('$DRV', '$DRV_USER');
INSERT INTO merchants VALUES ('$MER', '$MER_USER');
INSERT INTO insurance_settings VALUES (1, CASE WHEN '$2' = 'on' THEN true ELSE false END);
INSERT INTO driver_insurance_accounts (driver_id, balance, reserved) VALUES ('$DRV', 100000, 0);
INSERT INTO driver_obligations (order_id, driver_id, merchant_id, kind, status, amount, due_at, created_at)
  SELECT gen_random_uuid(), '$DRV', '$MER', 'goods', 'open', 100,
         now() + (g || ' sec')::interval, now() + (g || ' sec')::interval
    FROM generate_series(1, $1) g;
INSERT INTO direct_handoffs (order_id, merchant_id, driver_id, amount, state)
  SELECT order_id, '$MER', '$DRV', 100, 'pending' FROM driver_obligations;
INSERT INTO merchant_remittance_tokens (merchant_id, token, amount, expires_at)
  VALUES ('$MER', 'tok-$1-$2', $1 * 100, now() + interval '10 minutes');
SQL
  if [ "$2" = "on" ]; then
    psql_db -c "INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status)
                SELECT '$DRV', order_id, 100, 'held' FROM driver_obligations;" >/dev/null \
      || fail_case "fixture reservations failed"
  fi
}

run_case() { # $1 = label, $2 = body (old|new), $3 = orders, $4 = on|off
  local A="$TMP/a.out" B="$TMP/b.out"
  reset_fixture "$3" "$4"
  local blocked_order
  blocked_order=$(psql_db -c "SELECT order_id FROM driver_obligations ORDER BY due_at DESC LIMIT 1")
  # the settlement path: takes the order it is settling, then the captain's account.
  # It announces the two rows with an advisory lock, then waits until another session
  # is actually blocked on a row lock before it asks for the account. The sessions
  # meet by construction: no sleep decides the interleaving, and a scan that never
  # contends fails the case instead of passing it.
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 >"$A" 2>&1 <<SQL &
BEGIN;
SELECT 1 FROM driver_obligations WHERE order_id = '$blocked_order' FOR UPDATE;
SELECT 1 FROM direct_handoffs WHERE order_id = '$blocked_order' FOR UPDATE;
SELECT pg_advisory_lock($ADV_SETTLE);
DO \$sync\$
DECLARE i int;
BEGIN
  FOR i IN 1..$((SYNC_TIMEOUT * 20)) LOOP
    -- a row-lock wait shows up as an ungranted transactionid lock, measured on
    -- PostgreSQL 16.2 rather than assumed: a FOR UPDATE conflict on another
    -- session's row is not a tuple entry in pg_locks
    -- and it must be waiting on THIS session: a wait caused by anything else on
    -- the server would satisfy a bare "someone is blocked" test, and the case
    -- would then pass without the two sessions ever meeting
    IF EXISTS (SELECT 1 FROM pg_locks l
                WHERE NOT l.granted AND l.pid <> pg_backend_pid()
                  AND pg_backend_pid() = ANY (pg_blocking_pids(l.pid))) THEN
      RETURN;
    END IF;
    PERFORM pg_sleep(0.05);
  END LOOP;
  RAISE EXCEPTION '904 harness: no session reached a row lock within $SYNC_TIMEOUT s, so the scan never contended and this case would prove nothing';
END \$sync\$;
SELECT 1 FROM driver_insurance_accounts WHERE driver_id = '$DRV' FOR UPDATE;
COMMIT;
SQL
  local pid=$!
  if ! wait_for_advisory "$ADV_SETTLE"; then
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    fail_case "case '$1': the settlement session never took its two rows"
  fi
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_scan_$2('tok-$3-$4');" >"$B" 2>&1
  local rcB=$?
  wait $pid; local rcA=$?

  local dead=no dead_A=no dead_B=no
  grep -qi "deadlock detected" "$A" && dead_A=yes
  grep -qi "deadlock detected" "$B" && dead_B=yes
  if [ "$dead_A" = yes ] || [ "$dead_B" = yes ]; then dead=yes; fi
  echo "---- case: $1 (body=$2, orders=$3, insurance=$4)"
  echo "   settlement session rc=$rcA:"; sed 's/^/      /' "$A" | head -12
  echo "   scan session rc=$rcB:"; sed 's/^/      /' "$B" | head -8
  echo "   deadlock: $dead"
  echo "   sessions that ran to their end: settlement=$([ $rcA -eq 0 ] && echo yes || echo no) scan=$([ $rcB -eq 0 ] && echo yes || echo no)"
  # A session that did not run to its end is not evidence of anything. The one
  # allowed non-zero exit is the deadlock victim, and only when its own output
  # carries the deadlock.
  local bad=no
  if [ $rcA -ne 0 ] && [ "$dead_A" = no ]; then bad=yes; fi
  if [ $rcB -ne 0 ] && [ "$dead_B" = no ]; then bad=yes; fi
  if grep -q "ERROR" "$A" && [ "$dead_A" = no ]; then bad=yes; fi
  if grep -q "ERROR" "$B" && [ "$dead_B" = no ]; then bad=yes; fi
  if [ "$bad" = yes ]; then
    # the case detail went to the results file, which a failure makes unreadable
    { echo "---- case: $1 (body=$2, orders=$3, insurance=$4)"
      echo "   settlement session rc=$rcA:"; sed 's/^/      /' "$A" | head -20
      echo "   scan session rc=$rcB:"; sed 's/^/      /' "$B" | head -20
    } >&2
    fail_case "case '$1': a session failed for a reason other than the expected deadlock, so this case proves nothing"
  fi
  psql_db -c "SELECT 'settled=' || count(*) FILTER (WHERE status = 'settled') || '/' || count(*)
                FROM driver_obligations;" | sed 's/^/   after: /'
  echo "$2 $3 $4 $dead $rcA $rcB"
}

echo "== installing stubs and bodies"
make_stubs
# a confirm_handoff whose lock pair is exactly 894's, so the migration has the
# body it patches. The rest of that function is not what this harness measures.
extract_const "$MIG_894" v_r_lock "$TMP/hf_lock_894.sql"
{ echo "CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid) RETURNS jsonb"
  echo " LANGUAGE plpgsql AS \$function\$"
  echo "DECLARE h public.direct_handoffs%ROWTYPE; v_ob_id uuid; v_ob_amount numeric;"
  echo "BEGIN"
  cat "$TMP/hf_lock_894.sql"
  echo "  RETURN jsonb_build_object('ok', true);"
  echo "END \$function\$;"; } | psql_db -f - >/dev/null \
  || fail_case "installing the confirm_handoff stand-in failed"
psql_db -f "$TMP/release.sql" >/dev/null || fail_case "installing the 877 release body failed"
install_bodies old
# the pre-904 bodies, for the rollback round trip
psql_db -c "SELECT pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);" > "$TMP/pre_scan.sql"
psql_db -c "SELECT pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);" > "$TMP/pre_hf.sql"
psql_db -f "$MIG_NEW" >/dev/null || fail_case "the migration itself failed on the harness schema"
install_bodies new
# the rollback must restore both bodies byte for byte, then 904 goes back on
psql_db -f "$MIG_ROLLBACK" >/dev/null || fail_case "the 904 rollback failed"
psql_db -c "SELECT pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);" > "$TMP/post_scan.sql"
psql_db -c "SELECT pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);" > "$TMP/post_hf.sql"
diff -q "$TMP/pre_scan.sql" "$TMP/post_scan.sql" >/dev/null \
  || fail_case "the rollback did not restore the scan body byte for byte"
diff -q "$TMP/pre_hf.sql" "$TMP/post_hf.sql" >/dev/null || {
  echo "      the two bodies differ:"
  diff -u "$TMP/pre_hf.sql" "$TMP/post_hf.sql" | sed 's/^/      /' | head -20
  fail_case "the rollback did not restore the confirm_handoff body byte for byte"
}
echo "   rollback round trip: both bodies restored byte for byte"
psql_db -f "$MIG_NEW" >/dev/null || fail_case "re-applying 904 after the round trip failed"
install_bodies new

# ── the apply-time check: it refuses only a row a settling call can reach ────
# A mismatch the migration cannot fix, on a row no settling call can reach,
# stops a deploy for nothing - and the operator it stops turns the check off.
# It is reported there, and refused only where the lock order would be wrong.
echo
echo "== the apply-time check refuses only a mismatch a settling call can reach"
reset_fixture 2 off
hist=$(psql_db -c "SELECT order_id FROM driver_obligations ORDER BY due_at LIMIT 1")
[ -n "$hist" ] || fail_case "could not pick an order for the check arm"
psql_db -c "UPDATE direct_handoffs SET driver_id = gen_random_uuid(), state = 'resolved',
                                    driver_confirmed_at = now(), merchant_confirmed_at = now()
             WHERE order_id = '$hist';
            UPDATE driver_obligations SET status = 'settled' WHERE order_id = '$hist';" >/dev/null \
  || fail_case "could not build the historical mismatch"
psql_db -f "$MIG_ROLLBACK" >/dev/null || fail_case "the 904 rollback failed before the historical-mismatch arm"
out=$(psql_db -f "$MIG_NEW" 2>&1) \
  || fail_case "904 refused a historical mismatch that no settling call can reach: $out"
case "$out" in
  *"settling call can reach them"*) ;;
  *) fail_case "904 installed but did not report the mismatch it skipped: $out" ;;
esac
echo "   historical mismatch: reported, not refused"
# and the row a settling call can reach does block it, naming the row
psql_db -c "UPDATE direct_handoffs SET state = 'merchant_confirmed', driver_confirmed_at = NULL,
                                    merchant_confirmed_at = now()
             WHERE order_id = '$hist';
            UPDATE driver_obligations SET status = 'open' WHERE order_id = '$hist';
            INSERT INTO driver_insurance_reservations (driver_id, order_id, amount, status)
              VALUES ('$DRV', '$hist', 100, 'held')
              ON CONFLICT (order_id) DO UPDATE SET status = 'held';" >/dev/null \
  || fail_case "could not build the live mismatch"
psql_db -f "$MIG_ROLLBACK" >/dev/null || fail_case "the 904 rollback failed before the live-mismatch arm"
out=$(psql_db -f "$MIG_NEW" 2>&1) && fail_case "904 installed over a live mismatch a settling call can reach"
case "$out" in
  *"$hist"*) ;;
  *) fail_case "904 refused the live mismatch without naming the row: $out" ;;
esac
echo "   live mismatch: refused, and the message names the row"
# the refused install left the pre-904 bodies in place: clear the row, put it back
reset_fixture 2 off
psql_db -f "$MIG_NEW" >/dev/null || fail_case "could not put 904 back after the check arm"

# ── the token applies in full or it applies nothing ─────────────────────────
# The token is marked used and the amount is compared with the open set before
# the set is locked, so an obligation that leaves the set in that window leaves
# part of the token unapplied while the call reports success and a rescan answers
# 'already'. The device below is that window made deterministic: the token's own
# used_at update moves one open obligation to another captain, which is what a
# reassignment does from the other session.
echo
echo "== a token whose set shrinks before the locked loop applies nothing"
reset_fixture 2 on
psql_db -c "CREATE OR REPLACE FUNCTION harness_reassign_during_scan() RETURNS trigger LANGUAGE plpgsql AS \$\$
BEGIN
  IF NEW.used_at IS NOT NULL AND OLD.used_at IS NULL THEN
    UPDATE driver_obligations SET driver_id = gen_random_uuid()
     WHERE order_id = (SELECT order_id FROM driver_obligations
                        WHERE driver_id = '$DRV' AND kind = 'goods' AND status = 'open'
                        ORDER BY due_at DESC LIMIT 1);
  END IF;
  RETURN NEW;
END \$\$;
CREATE TRIGGER harness_reassign_during_scan_trg BEFORE UPDATE ON merchant_remittance_tokens
  FOR EACH ROW EXECUTE FUNCTION harness_reassign_during_scan();" >/dev/null \
  || fail_case "could not install the mid-scan reassignment device"
tok=$(psql_db -c "SELECT token FROM merchant_remittance_tokens LIMIT 1")
[ -n "$tok" ] || fail_case "the fixture has no remittance token"
psql_db -c "UPDATE harness_ctx SET uid = '$DRV_USER';" >/dev/null
out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.captain_confirm_remittance_qr('$tok');" 2>&1)
# The refusal of a partially applicable token is 896's patch of this same function,
# not 904's. This harness builds 749, 894 and 904 only, so it asserts the refusal
# when 896 is in the body it is testing and says so plainly when it is not: a scan
# that succeeds with part of the token unapplied here is 896's absence, and calling
# it a 904 regression would be the harness inventing a rule it does not own.
if psql "$DSN" -X -q -At -c "SELECT pg_get_functiondef(p.oid) LIKE '%applied to nothing; the scan is refused%' FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'public' AND p.proname = 'captain_confirm_remittance_qr';" | grep -qx t; then
  case "$out" in
    *"applied to nothing; the scan is refused"*|*"one of these orders changed while the token was being scanned"*) ;;
    *) fail_case "the scan reported success with part of the token unapplied: $out" ;;
  esac
  unused=$(psql_db -c "SELECT used_at IS NULL FROM merchant_remittance_tokens WHERE token = '$tok'")
  [ "$unused" = "t" ] || fail_case "the refused scan left the token marked used, so the captain cannot scan again"
  open_n=$(psql_db -c "SELECT count(*) FROM driver_obligations WHERE kind = 'goods' AND status = 'open'")
  [ "$open_n" = "2" ] || fail_case "the refused scan left $open_n open obligations instead of rolling back to 2"
  echo "   partial application: refused, nothing settled, the token still usable"
else
  echo "   partial application: 896 is not in this chain, so the refusal is not asserted here (896 owns it)"
  # the scan above was not rolled back by a refusal, so the mid-scan reassignment
  # has moved an obligation to another captain: rebuild the fixture before the
  # everyday shape below, which needs the untouched token and its two obligations
  psql_db -c "DROP TRIGGER IF EXISTS harness_reassign_during_scan_trg ON merchant_remittance_tokens;" >/dev/null
  reset_fixture 2 on
  tok=$(psql_db -c "SELECT token FROM merchant_remittance_tokens LIMIT 1")
fi
psql_db -c "DROP TRIGGER IF EXISTS harness_reassign_during_scan_trg ON merchant_remittance_tokens;
            DROP FUNCTION IF EXISTS harness_reassign_during_scan();" >/dev/null \
  || fail_case "could not remove the mid-scan reassignment device"
# the everyday shape beside it: the same token, nothing moving, applies in full
psql_db -c "UPDATE harness_ctx SET uid = '$DRV_USER';" >/dev/null
out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT public.captain_confirm_remittance_qr('$tok');" 2>&1)
case "$out" in
  *'"ok": true'*) ;;
  *) fail_case "the everyday scan did not apply: $out" ;;
esac
used=$(psql_db -c "SELECT used_at IS NOT NULL FROM merchant_remittance_tokens WHERE token = '$tok'")
[ "$used" = "t" ] || fail_case "a full application did not mark the token used"
echo "   full application: settled in full, and the token marked used"
install_bodies new

RESULTS="$TMP/results.txt"
: > "$RESULTS"
for c in "2 on" "10 on" "11 on" "11 off" "50 on" "51 on" "50 off"; do
  set -- $c
  run_case "old body, $1 orders, insurance $2" old "$1" "$2" >> "$RESULTS"
done
for c in "2 on" "10 on" "11 on" "11 off" "50 on" "51 on" "50 off"; do
  set -- $c
  run_case "new body, $1 orders, insurance $2" new "$1" "$2" >> "$RESULTS"
done

echo
echo "== verdicts (body orders insurance deadlock); old at 2 and 10 is the fetch boundary, not the code"
cat "$RESULTS"
echo

FAIL=0
expect() { # body orders insurance expected
  local got
  got=$(awk -v b="$1" -v n="$2" -v s="$3" '$1==b && $2==n && $3==s {print $4}' "$RESULTS")
  if [ "$got" != "$4" ]; then
    echo "MISMATCH: body=$1 orders=$2 insurance=$3 expected deadlock=$4 got=$got"
    FAIL=1
    return
  fi
  # a no-deadlock verdict only counts when both sessions ran to their end
  local rca rcb
  rca=$(awk -v b="$1" -v n="$2" -v s="$3" '$1==b && $2==n && $3==s {print $5}' "$RESULTS")
  rcb=$(awk -v b="$1" -v n="$2" -v s="$3" '$1==b && $2==n && $3==s {print $6}' "$RESULTS")
  if [ "$4" = no ] && { [ "$rca" != "0" ] || [ "$rcb" != "0" ]; }; then
    echo "MISMATCH: body=$1 orders=$2 insurance=$3 says no deadlock but a session did not complete (settlement rc=$rca scan rc=$rcb)"
    FAIL=1
  fi
}
# the old body: safe only while the held order sits inside the first fetch
expect old 2 on   no
expect old 10 on  no
expect old 11 on  yes
expect old 11 off yes
expect old 50 on  yes
expect old 51 on  yes
expect old 50 off yes
# the new body does not depend on the plan: no size may deadlock
expect new 2 on   no
expect new 10 on  no
expect new 11 on  no
expect new 11 off no
expect new 50 on  no
expect new 51 on  no
expect new 50 off no

# ── the mismatch guard: a handoff naming a captain its obligation does not ──
echo
echo "== mismatch: a handoff whose captain differs from its obligation's"
# reset_fixture mints new order ids, so the order is chosen after every reset and
# never carried across one: an UPDATE aimed at a stale id matches nothing and the
# mismatch is never built, which reads exactly like a rule that did not fire.
build_mismatch() {
  reset_fixture 2 on
  mismatch_order=$(psql_db -c "SELECT order_id FROM driver_obligations ORDER BY due_at LIMIT 1")
  psql_db -c "UPDATE direct_handoffs SET driver_id = '$C', state = 'driver_confirmed',
                                      driver_confirmed_at = now(), merchant_confirmed_at = NULL
               WHERE order_id = '$mismatch_order';" >/dev/null \
    || fail_case "could not build the mismatch fixture"
  psql_db -c "UPDATE harness_ctx SET uid = '$MER_USER';" >/dev/null
}
# What the captain's money looked like before a call that must refuse.
snap() { snap_acct=$(psql_db -c "SELECT balance || '/' || reserved FROM driver_insurance_accounts WHERE driver_id = '$DRV'")
         snap_held=$(psql_db -c "SELECT count(*) FROM driver_insurance_reservations WHERE status = 'held'")
         snap_open=$(psql_db -c "SELECT count(*) FROM driver_obligations WHERE kind = 'goods' AND status = 'open'"); }
untouched() { # $1 = what refused
  local acct held open_
  acct=$(psql_db -c "SELECT balance || '/' || reserved FROM driver_insurance_accounts WHERE driver_id = '$DRV'")
  held=$(psql_db -c "SELECT count(*) FROM driver_insurance_reservations WHERE status = 'held'")
  open_=$(psql_db -c "SELECT count(*) FROM driver_obligations WHERE kind = 'goods' AND status = 'open'")
  if [ "$snap_acct" != "$acct" ] || [ "$snap_held" != "$held" ] || [ "$snap_open" != "$open_" ]; then
    echo "   $1 moved money: account $snap_acct -> $acct, held $snap_held -> $held, open $snap_open -> $open_"
    FAIL=1
  fi
}
build_mismatch
old_out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_old('$mismatch_order', 0);" 2>&1)
case "$old_out" in
  *"names captain"*) echo "   old sequence: refuses" ;;
  *) echo "   old sequence: proceeds, releases the handoff's captain, and never looks" ;;
esac
build_mismatch
snap
new_out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_new('$mismatch_order', 0);" 2>&1)
case "$new_out" in
  *CAPTAIN_CHANGED*"different captain than the one who confirmed the handover"*)
    echo "   a settling confirmation: refused in words the merchant can act on" ;;
  *) echo "   a settling confirmation: unexpected output: $new_out"; FAIL=1 ;;
esac
case "$new_out" in
  *"$mismatch_order"*) echo "   the refusal puts an order id on the merchant's screen"; FAIL=1 ;;
esac
untouched "the mismatch refusal"
psql_db -c "UPDATE direct_handoffs SET state = 'complaint' WHERE order_id = '$mismatch_order';" >/dev/null
complaint_out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_new('$mismatch_order', 0);" 2>&1)
case "$complaint_out" in
  *COMPLAINT_OPEN*"open complaint"*) echo "   a handoff under complaint: the merchant is told the complaint is why" ;;
  *) echo "   a handoff under complaint: unexpected output: $complaint_out"; FAIL=1 ;;
esac
untouched "the complaint refusal"
# A first confirmation moves no money, so the same mismatch must not stop it.
psql_db -c "UPDATE direct_handoffs SET state = 'pending', driver_confirmed_at = NULL,
                                    merchant_confirmed_at = NULL
             WHERE order_id = '$mismatch_order';" >/dev/null
first_out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_new('$mismatch_order', 0);" 2>&1)
case "$first_out" in
  *CAPTAIN_CHANGED*|*COMPLAINT_OPEN*) echo "   a first confirmation: REFUSED, though it settles nothing: $first_out"; FAIL=1 ;;
  *"handoff done"*) echo "   a first confirmation: proceeds, because it moves no money" ;;
  *) echo "   a first confirmation: unexpected output: $first_out"; FAIL=1 ;;
esac
# And the refusal comes before any lock: with the handoff row held by another
# session, a settling call on a mismatch answers instead of queueing behind it.
psql_db -c "UPDATE direct_handoffs SET state = 'driver_confirmed', driver_confirmed_at = now(),
                                    merchant_confirmed_at = NULL
             WHERE order_id = '$mismatch_order';" >/dev/null
snap
psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 >"$TMP/holder.out" 2>&1 <<SQL &
BEGIN;
SELECT 1 FROM public.direct_handoffs WHERE order_id = '$mismatch_order' FOR UPDATE;
SELECT pg_advisory_lock(904003);
DO \$b\$ DECLARE i int; BEGIN
  FOR i IN 1..400 LOOP
    IF EXISTS (SELECT 1 FROM harness_barrier WHERE name = 'mismatch_holder_release') THEN RETURN; END IF;
    PERFORM pg_sleep(0.05);
  END LOOP;
  RAISE EXCEPTION '904 harness: the settling call never released the holder';
END \$b\$;
COMMIT;
SQL
holder=$!
took=0
for i in $(seq 1 200); do
  if [ "$(psql_db -c "SELECT count(*) FROM pg_locks WHERE locktype='advisory' AND objid=904003 AND granted")" != "0" ]; then took=1; break; fi
  sleep 0.05
done
[ "$took" = "1" ] || fail_case "the holder never took the handoff row"
blocked_out=$(timeout 10 psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_new('$mismatch_order', 0);" 2>&1)
# the release is a committed row, not an advisory lock taken by a session that exits
# immediately: a lock released before the holder looks is indistinguishable from one
# never taken, and the holder then times out, which is the only evidence that the
# probe read a window that had already closed
psql_db -c "INSERT INTO harness_barrier (name) VALUES ('mismatch_holder_release') ON CONFLICT (name) DO NOTHING;" >/dev/null \
  || fail_case "the holder could not be released, so this arm would decide by timing"
# the holder's own failure must not be discarded: a holder that died released the
# row, and the probe taken after that says nothing about the call being refused
# before it queued
if ! wait "$holder"; then
  sed 's/^/      /' "$TMP/holder.out" | head -6
  fail_case "the holder session failed while the refusal was checked; its output is above"
fi
case "$blocked_out" in
  *CAPTAIN_CHANGED*) echo "   handoff row held elsewhere: the refusal answered without waiting for it" ;;
  "") echo "   handoff row held elsewhere: the call WAITED for the row and was killed"; FAIL=1 ;;
  *) echo "   handoff row held elsewhere: unexpected output: $blocked_out"; FAIL=1 ;;
esac
untouched "the refusal taken while the handoff row was held"
echo "   every refusal: nothing charged, the hold and the obligation untouched"

# ── a direct order: a handoff and no goods obligation at all ───────────────
# 533's test asserts a direct order carries no obligation row at all
# (533_merchant_commission_wallet_test.sql:80) and then confirms the handoff on
# that order (213). The refusal above must tell that apart from a disagreement:
# a bare IS DISTINCT FROM against an empty subquery is NULL, so it refused the
# shape the product produces every day, which is what turned this into a pgTAP
# failure on master's own fixtures.
echo
echo "== a direct order: a handoff with no goods obligation at all"
reset_fixture 2 on
direct_order=$(psql_db -c "SELECT order_id FROM driver_obligations ORDER BY due_at LIMIT 1")
psql_db -c "DELETE FROM driver_obligations WHERE order_id = '$direct_order';" >/dev/null \
  || fail_case "could not build the direct-order fixture"
direct_out=$(psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_handoff_new('$direct_order', 0);" 2>&1)
case "$direct_out" in
  *CAPTAIN_CHANGED*|*COMPLAINT_OPEN*|*"names captain"*) echo "   new sequence: REFUSES a handoff that has no goods obligation"; FAIL=1 ;;
  *"handoff done"*) echo "   new sequence: proceeds, there is nothing to release" ;;
  *) echo "   new sequence: unexpected output: $direct_out"; FAIL=1 ;;
esac

# ── the account lock is gated on participation ─────────────────────────────
# driver_insurance_accounts is one row per captain, shared by every order and every
# shop he works, so a caller who is not a party to the handoff must not be able to
# hold it. Each run opens the shipped lock text in a transaction, waits until it has
# run, and probes the account from a second session: locked means the caller took it.
echo
echo "== a caller who is not a party to the handoff does not take the captain's account lock"
probe_account() { # prints free | locked, then releases the caller waiting on it
  local verdict
  if psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c \
       "BEGIN; SELECT 1 FROM driver_insurance_accounts WHERE driver_id = '$DRV' FOR UPDATE NOWAIT; COMMIT;" >/dev/null 2>&1; then
    verdict=free
  else
    verdict=locked
  fi
  # The caller is waiting for this signal. If it does not land, the caller times
  # out, and the arm would read a probe taken outside the lock window as the
  # answer. Report the failure instead of swallowing it.
  if ! psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c \
       "INSERT INTO harness_barrier (name) VALUES ('probe_done') ON CONFLICT (name) DO NOTHING;" >/dev/null; then
    echo signal_failed
    return 1
  fi
  echo "$verdict"
}
GATE_RESULT=unset
run_gate() { # $1 = function, $2 = uid, $3 = label, $4 = settling | first | retry | settled
  reset_fixture 2 on
  local order
  order=$(psql_db -c "SELECT order_id FROM driver_obligations ORDER BY due_at LIMIT 1")
  # what the caller walks into: nothing confirmed, one side confirmed so this call
  # settles, or both confirmed with the obligation already settled
  case "$4" in
    settling) psql_db -c "UPDATE direct_handoffs SET driver_confirmed_at = now(), state = 'driver_confirmed' WHERE order_id = '$order';" >/dev/null ;;
    first)    : ;;
    retry)    psql_db -c "UPDATE direct_handoffs SET merchant_confirmed_at = now(), state = 'merchant_confirmed' WHERE order_id = '$order';" >/dev/null ;;
    settled)  psql_db -c "UPDATE direct_handoffs SET driver_confirmed_at = now(), merchant_confirmed_at = now(), state = 'both_confirmed' WHERE order_id = '$order';
                          UPDATE driver_obligations SET status = 'settled' WHERE order_id = '$order' AND kind = 'goods';" >/dev/null ;;
    *) fail_case "run_gate: unknown fixture '$4'" ;;
  esac
  psql_db -c "UPDATE harness_ctx SET uid = '$2';" >/dev/null
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 >"$TMP/gate_$3.out" 2>&1 <<SQL &
BEGIN;
SELECT $1('$order', 3);
COMMIT;
SQL
  local gp=$!
  if ! wait_for_advisory "$ADV_GATE"; then
    kill "$gp" 2>/dev/null; wait "$gp" 2>/dev/null
    sed 's/^/      /' "$TMP/gate_$3.out" | head -8
    fail_case "the $3 handoff never reached its lock point"
  fi
  GATE_RESULT=$(probe_account) \
    || fail_case "the $3 handoff: the probe could not signal the caller, so this arm would decide by timing"
  case "$GATE_RESULT" in
    free|locked) ;;
    *) fail_case "the $3 handoff: the probe answered '$GATE_RESULT', not free or locked" ;;
  esac
  # A session that failed released its locks on the way out, so the probe would
  # report free for a call that never got to the point this arm is about.
  if ! wait "$gp"; then
    sed 's/^/      /' "$TMP/gate_$3.out" | head -8
    fail_case "the $3 handoff session failed; its output is above"
  fi
}
party_uid=$(psql_db -c "SELECT user_id FROM drivers WHERE id = '$DRV'")
[ -n "$party_uid" ] || fail_case "could not read the driver's user_id; the party arms would run as whoever the fixture left"
# the fixture's column is owner_user_id; reading user_id here silently failed and
# left the merchant arms running as the driver, which is how a retry could pass
# for the settling call this arm is meant to watch
merchant_uid=$(psql_db -c "SELECT owner_user_id FROM merchants WHERE id = '$MER'")
[ -n "$merchant_uid" ] || fail_case "could not read the merchant's owner_user_id; the merchant arms would run as the driver"
stranger_uid=$(psql_db -c "SELECT gen_random_uuid()")
# the merchant is the side that has not confirmed in the settling fixture, so the
# merchant's call is the one that settles and releases the captain's hold
run_gate harness_handoff_new "$merchant_uid" party      settling; gate_party=$GATE_RESULT
run_gate harness_handoff_new "$stranger_uid" stranger   settling; gate_stranger=$GATE_RESULT
run_gate harness_handoff_gateoff "$stranger_uid" ungated settling; gate_ungated=$GATE_RESULT
run_gate harness_handoff_new "$party_uid" first          first;    gate_first=$GATE_RESULT
run_gate harness_handoff_new "$merchant_uid" retry      retry;    gate_retry=$GATE_RESULT
run_gate harness_handoff_new "$merchant_uid" settled     settled;  gate_settled=$GATE_RESULT
psql_db -c "UPDATE harness_ctx SET uid = '$DRV_USER';" >/dev/null
echo "   party caller, settling:             account $gate_party (must be locked)"
echo "   stranger caller, settling:          account $gate_stranger (must be free)"
echo "   stranger caller, gate removed:      account $gate_ungated (must be locked: that is the state before this change)"
echo "   party caller, first confirmation:   account $gate_first (must be free: nothing moves)"
echo "   merchant retry, captain pending:    account $gate_retry (must be free: the merchant already confirmed, so this call settles nothing)"
echo "   party caller, retry after settling: account $gate_settled (must be free: nothing moves)"
[ "$gate_party" = locked ] \
  || { echo "GATE FAILURE: a party caller whose call settles no longer takes the account lock, so the gate is not what keeps a stranger out"; FAIL=1; }
[ "$gate_stranger" = free ] \
  || { echo "GATE FAILURE: a caller who is not a party took the captain's account lock"; FAIL=1; }
[ "$gate_ungated" = locked ] \
  || { echo "GATE FAILURE: the ungated text did not take the account lock, so this arm proves nothing about the gate"; FAIL=1; }
[ "$gate_first" = free ] \
  || { echo "GATE FAILURE: a first confirmation took the captain's account lock, so a retry or a half-confirmation queues the captain's whole workload"; FAIL=1; }
[ "$gate_retry" = free ] \
  || { echo "GATE FAILURE: a retry by the side that already confirmed took the captain's account lock while the other side is still pending, so a busy captain's day stops for a call that settles nothing"; FAIL=1; }
[ "$gate_settled" = free ] \
  || { echo "GATE FAILURE: a retry of an already-settled handoff took the captain's account lock"; FAIL=1; }

# ── the scan takes the captain's account before its first wallet ───────────
# 894's header states the rule: the captain's insurance account is taken before
# any wallet, once per transaction. The scan was the one path that broke it - it
# posted the wallet for an order, then took the account inside the same
# iteration, and then held it across every later one. Two orders, one shop, one
# captain, both holds in place: the wallet is stopped at the call the hook names
# and another session reads the account row there. The old body is run too, so
# the arm shows what the change did rather than only that the new body agrees
# with itself.
echo
echo "== the scan takes the captain's account before its first wallet"
wallet_probe() { # $1 = body, $2 = which wallet call to stop at, $3 = label
  reset_fixture 2 on
  # the fixture has to hold the shape the arm is about: two open obligations with
  # a hold each, joined on the order, which is the column a reservation names
  held_n=$(psql_db -c "SELECT count(*) FROM driver_insurance_reservations r JOIN driver_obligations o ON o.order_id = r.order_id WHERE r.status = 'held' AND o.status = 'open'")
  [ "$held_n" = "2" ] || fail_case "the fixture holds $held_n reservations against an open obligation instead of 2, so the arm would read a scan that has nothing to lock"
  psql_db -c "INSERT INTO harness_hook VALUES ('probe', $2);" >/dev/null
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 >"$TMP/w_$3.out" 2>&1 <<SQL &
SELECT harness_scan_$1('tok-2-on');
SQL
  local wp=$!
  if ! wait_for_advisory $((904010 + $2)); then
    kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
    sed 's/^/      /' "$TMP/w_$3.out" | head -8
    fail_case "the $3 scan never reached wallet call $2, so this arm has nothing to read"
  fi
  local verdict
  if psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c        "BEGIN; SELECT 1 FROM driver_insurance_accounts WHERE driver_id = '$DRV' FOR UPDATE NOWAIT; COMMIT;" >/dev/null 2>&1; then
    verdict=free
  else
    verdict=locked
  fi
  psql_db -c "INSERT INTO harness_barrier (name) VALUES ('probe_done_$2') ON CONFLICT (name) DO NOTHING;" >/dev/null     || fail_case "the $3 scan: the probe could not release the wallet call, so the scan would hang"
  if ! wait "$wp"; then
    sed 's/^/      /' "$TMP/w_$3.out" | head -8
    fail_case "the $3 scan failed after the probe released it; its output is above"
  fi
  case "$(cat "$TMP/w_$3.out")" in
    *'"ok": true'*) ;;
    *) sed 's/^/      /' "$TMP/w_$3.out" | head -8
       fail_case "the $3 scan did not report ok" ;;
  esac
  WALLET_RESULT="$verdict"
  WALLET_SETTLED=$(psql_db -c "SELECT count(*) FILTER (WHERE status = 'settled') || '/' || count(*) FROM driver_obligations")
}
wallet_probe new 1 new_first;  w_new_first=$WALLET_RESULT;  s_new_first=$WALLET_SETTLED
wallet_probe old 1 old_first;  w_old_first=$WALLET_RESULT;  s_old_first=$WALLET_SETTLED
wallet_probe new 2 new_second; w_new_second=$WALLET_RESULT; s_new_second=$WALLET_SETTLED
echo "   new body, wallet for order 1:       account $w_new_first (must be locked: taken before the loop)"
echo "   old body, wallet for order 1:       account $w_old_first (must be free: that is the state before this change)"
echo "   new body, wallet for order 2:       account $w_new_second (must be locked: nothing new is asked for after it)"
echo "   settled after each run:             new $s_new_first, old $s_old_first, new at the second call $s_new_second"
[ "$w_new_first" = locked ]   || { echo "WALLET FAILURE: the scan posts a wallet before it takes the captain's account, which is the order 894's header forbids"; FAIL=1; }
[ "$w_old_first" = free ]   || { echo "WALLET FAILURE: the pre-904 body already held the account at its first wallet, so this arm does not show the change"; FAIL=1; }
[ "$w_new_second" = locked ]   || { echo "WALLET FAILURE: the second iteration reached a wallet without the account held, so it is still asking for it per order"; FAIL=1; }
[ "$s_new_first" = "2/2" ] || { echo "WALLET FAILURE: the probed scan settled $s_new_first obligations instead of 2/2"; FAIL=1; }

# ── the orders rows of the set come before the account ─────────────────────
# Settling a direct-payment order confirms its order_direct_payments row, which
# fires a trigger that locks the orders row, while admin_settle_customer_refusal
# takes an orders row first and the captain's account second. A scan that holds the
# account and then asks for an orders row meets that refusal head on, so the scan
# takes the orders rows of its captured set before the account. The arm stops the
# scan at its first wallet call - the point where the old body had already taken
# the account - and asks whether the orders row is held yet.
echo
echo "== the scan takes the orders rows of its set before the captain's account"
orders_probe() { # $1 = body, $2 = label
  reset_fixture 2 on
  psql_db -c "INSERT INTO orders (id, driver_id, merchant_id, status)
              SELECT DISTINCT o.order_id, o.driver_id, o.merchant_id, 'confirmed'
                FROM driver_obligations o WHERE o.order_id IS NOT NULL
              ON CONFLICT (id) DO NOTHING;" >/dev/null \
    || fail_case "the $2 scan: the fixture's orders rows could not be created"
  psql_db -c "INSERT INTO harness_hook VALUES ('probe', 1);" >/dev/null
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 >"$TMP/o_$2.out" 2>&1 <<SQL &
SELECT harness_scan_$1('tok-2-on');
SQL
  local op=$!
  if ! wait_for_advisory $((904010 + 1)); then
    kill "$op" 2>/dev/null; wait "$op" 2>/dev/null
    sed 's/^/      /' "$TMP/o_$2.out" | head -8
    fail_case "the $2 scan never reached its first wallet call"
  fi
  local verdict
  if psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c \
       "BEGIN; SELECT 1 FROM orders WHERE id IN (SELECT order_id FROM driver_obligations) FOR UPDATE NOWAIT; COMMIT;" >/dev/null 2>&1; then
    verdict=free
  else
    verdict=locked
  fi
  psql_db -c "INSERT INTO harness_barrier (name) VALUES ('probe_done_1') ON CONFLICT (name) DO NOTHING;" >/dev/null \
    || fail_case "the $2 scan: the probe could not release the wallet call"
  wait "$op" 2>/dev/null
  ORDERS_RESULT="$verdict"
}
orders_probe new new; o_new=$ORDERS_RESULT
orders_probe old old; o_old=$ORDERS_RESULT
echo "   new body: orders row $o_new at the first wallet (must be locked: taken before the account)"
echo "   old body: orders row $o_old at the first wallet (must be free: that is the state before this change)"
[ "$o_new" = locked ] || { echo "ORDERS FAILURE: the scan reaches its first wallet without holding its orders rows, so a refusal of one of those orders can deadlock against it"; FAIL=1; }
[ "$o_old" = free ] || { echo "ORDERS FAILURE: the pre-904 body already held an orders row, so this arm does not show the change"; FAIL=1; }

# ── what the fixed scan costs: 200 open orders, no contention ──────────────
echo
  echo "== scan duration at 200 open obligations, no other session (seconds)"
for body in old new; do
  reset_fixture 200 on
  t0=$(date +%s%N)
  if ! psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -c "SELECT harness_scan_$body('tok-200-on');" >"$TMP/t_$body.out" 2>&1; then
    sed 's/^/      /' "$TMP/t_$body.out" | head -8
    fail_case "the $body scan failed at 200 obligations, so its duration measures nothing"
  fi
  t1=$(date +%s%N)
  echo "   $body body: $(( (t1 - t0) / 1000000 )) ms"
done

if [ $FAIL -ne 0 ]; then
  echo "RESULT: FAIL"
  exit 2
fi
echo "RESULT: PASS - the old body deadlocks past its first fetch (11 and up here) and not inside it (2, 10); the new body never does, at any size the harness runs"
