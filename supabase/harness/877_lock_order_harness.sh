#!/usr/bin/env bash
# 877 harness: proves the LOCK ORDER of public._driver_insurance_release with
# two real sessions. The pgTAP release test cannot do this: it proves release
# still releases, and an ordering is the whole claim.
#
# It does not re-type the function. It extracts the body exactly as each
# migration ships it — 749_settlement_fix.sql (reservation, then account) and
# 877_insurance_release_lock_order.sql (account, then reservation) — applies it
# to a throwaway database with stub driver_insurance_* tables, and runs:
#
#   case1  749 body. Session A takes the account, pauses, then asks for the
#          reservation. While A holds only the account, session B calls the
#          release: B takes the reservation first and then blocks on the
#          account, and the next request from A closes the cycle. Expected:
#          the deadlock detector fires (SQLSTATE 40P01) on exactly one of the
#          two sessions, and the row state stays consistent afterwards.
#
#   case2  877 body. Same session A. B asks for the account first, so it just
#          waits; A finishes, B proceeds, and the release returns true.
#          Expected: no deadlock, B is seen waiting on the lock A holds, then
#          succeeds. The wait is observed, never measured against a clock:
#          elapsed time measures the runner, not the lock order, and a
#          millisecond threshold flakes on a busy machine.
#
# Keep this harness with the migration. The next person to add a lock to an
# insurance helper should have something to run, not a paragraph to trust.
#
# SAFETY: the same guards as 439_harness.sh — the endpoint host must be
# exactly localhost / 127.0.0.1 / [::1], the prod and staging project refs are
# refused anywhere in the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, the
# database is CREATE-first with a random name, and only databases this run
# created are dropped.
#
# Usage:
#   HARNESS_CONFIRM_DISPOSABLE=yes ./877_lock_order_harness.sh \
#       "postgres://postgres@localhost:54322/postgres"
#
# Exit codes: 0 all pass; 1 safety refusal; 2 a case failed.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_OLD="$HERE/../migrations/749_settlement_fix.sql"
MIG_NEW="$HERE/../migrations/877_insurance_release_lock_order.sql"
PAUSE=4          # seconds session A holds the account before asking for the reservation
POLL_TENTHS=60    # case2: how long to look for B waiting on A's lock, in tenths of a second

DRV='11111111-1111-1111-1111-111111111111'
ORD='22222222-2222-2222-2222-222222222222'

ADMIN_URL="${1:?usage: 877_lock_order_harness.sh <admin-db-url>}"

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
    db="h877_$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
    if psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$db\"" >/dev/null 2>&1; then
      CREATED+=("$db")
      NEWDB="$db"
      return 0
    fi
  done
  return 1
}

newdb || fail_safety "could not create a throwaway database (needs CREATEDB on $ADMIN_URL)"
BASE_URL="$(printf '%s' "$ADMIN_URL" | sed -E 's#/[^/]*$##')"
DSN="$BASE_URL/$NEWDB"

psql_db() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

# Pull the shipped body of one revision: from the CREATE line to the closing
# $function$; line. Nothing is re-typed, so the harness tests the file.
extract_body() { # file out
  awk '
    !f && index($0, "CREATE OR REPLACE FUNCTION public._driver_insurance_release") == 1 { f = 1 }
    f { print }
    f && $0 == "$function$;" { exit }
  ' "$1" > "$2"
  [ -s "$2" ] || fail_case "could not extract _driver_insurance_release from $1"
  grep -q '^\$function\$;' "$2" || fail_case "extracted body from $1 has no terminator"
}

# Stub schema: same column names and types the shipped body expects, no
# triggers, no policies. A uuid key keeps the body's uuid parameters comparable.
make_stubs() {
  psql_db -c "
    CREATE TABLE public.driver_insurance_accounts (
      driver_id uuid PRIMARY KEY,
      balance   numeric NOT NULL DEFAULT 0,
      reserved  numeric NOT NULL DEFAULT 0,
      updated_at timestamptz DEFAULT now()
    );
    CREATE TABLE public.driver_insurance_reservations (
      order_id   uuid PRIMARY KEY,
      driver_id  uuid NOT NULL,
      amount     numeric NOT NULL DEFAULT 0,
      status     text NOT NULL DEFAULT 'held',
      released_at timestamptz
    );
    CREATE TABLE public.driver_insurance_ledger (
      driver_id uuid, kind text, order_id uuid, amount numeric,
      balance_after numeric, reserved_after numeric, reason text
    );
    CREATE UNIQUE INDEX driver_insurance_ledger_once
      ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;
  " >/dev/null || fail_case "stub schema creation failed"
}

reset_fixture() {
  psql_db -c "
    DELETE FROM public.driver_insurance_ledger;
    DELETE FROM public.driver_insurance_reservations;
    DELETE FROM public.driver_insurance_accounts;
    INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved)
      VALUES ('$DRV', 1000, 50);
    INSERT INTO public.driver_insurance_reservations (order_id, driver_id, amount, status)
      VALUES ('$ORD', '$DRV', 50, 'held');
  " >/dev/null || fail_case "fixture reset failed"
}

# Session A: the "other caller". It takes the account, holds it for PAUSE
# seconds, then asks for the reservation. Account first is the order 877
# establishes, so A is the well-behaved session in both cases.
session_a() { # out
  PGAPPNAME=h877_a psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "
    BEGIN;
    SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = '$DRV' FOR UPDATE;
    SELECT pg_sleep($PAUSE);
    SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = '$ORD' FOR UPDATE;
    COMMIT;
  " >"$1" 2>&1
}

# Session B: the release call under test.
session_b() { # out
  PGAPPNAME=h877_b timeout 90 psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "
    SELECT public._driver_insurance_release('$DRV', '$ORD');
  " >"$1" 2>&1
}

state_summary() {
  psql_db -c "
    SELECT 'reservation=' || coalesce((SELECT status FROM public.driver_insurance_reservations WHERE order_id = '$ORD'), 'none')
        || ' ledger_release=' || (SELECT count(*) FROM public.driver_insurance_ledger WHERE order_id = '$ORD' AND kind = 'release')
        || ' reserved=' || coalesce((SELECT reserved::text FROM public.driver_insurance_accounts WHERE driver_id = '$DRV'), 'none');
  "
}

backend_of() { # application_name
  psql_db -c "select pid from pg_stat_activity where application_name = '$1'" 2>/dev/null | head -1
}

# Wait until B is seen blocked BY THE SESSION THAT HOLDS THE ACCOUNT. This is
# the lock-order claim itself: not "B was slow", but "B was waiting on A's
# lock". pg_blocking_pids resolves the holder's backend pid, so a row lock, a
# tuple lock or the holder's transactionid all answer the same question.
watch_blocked() { # a_backend b_backend
  local a_backend="$1" b_backend="$2" i blockers
  for ((i = 0; i < POLL_TENTHS; i++)); do
    blockers="$(psql_db -c "select coalesce(array_to_string(pg_blocking_pids($b_backend), ','), '')" 2>/dev/null | head -1)"
    case ",${blockers}," in
      *",${a_backend},"*) return 0;;
    esac
    sleep 0.1
  done
  return 1
}

run_case() { # label body_file
  local label="$1" body="$2"
  psql_db -f "$body" >/dev/null || fail_case "$label: applying the shipped body failed"
  reset_fixture
  session_a "$TMP/${label}_a.out" &
  local a_pid=$!
  sleep 1
  local t0 t1 b_rc a_rc a_backend b_backend i blocked=no
  for ((i = 0; i < 20; i++)); do
    a_backend="$(backend_of h877_a)"
    [ -n "$a_backend" ] && break
    sleep 0.1
  done
  t0="$(date +%s%3N)"
  session_b "$TMP/${label}_b.out" &
  local b_pid=$!
  for ((i = 0; i < 20; i++)); do
    b_backend="$(backend_of h877_b)"
    [ -n "$b_backend" ] && break
    sleep 0.1
  done
  if [ -n "$a_backend" ] && [ -n "$b_backend" ] && watch_blocked "$a_backend" "$b_backend"; then
    blocked=yes
  fi
  wait "$b_pid"
  b_rc=$?
  t1="$(date +%s%3N)"
  wait "$a_pid"
  a_rc=$?
  B_MS=$((t1 - t0))
  B_RC=$b_rc
  A_RC=$a_rc
  BLOCKED=$blocked
  B_OUT="$(cat "$TMP/${label}_b.out")"
  A_OUT="$(cat "$TMP/${label}_a.out")"
  STATE="$(state_summary)"
}

make_stubs

echo "== case1 (749 body: reservation then account)"
extract_body "$MIG_OLD" "$TMP/body_749.sql"
run_case case1 "$TMP/body_749.sql"
echo "case1-session-a: exit $A_RC $(printf '%s' "$A_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case1-session-b: exit $B_RC after ${B_MS}ms $(printf '%s' "$B_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case1-state: $STATE"

DEADLOCKS=0
printf '%s' "$A_OUT" | grep -q '40P01' && DEADLOCKS=$((DEADLOCKS + 1))
printf '%s' "$B_OUT" | grep -q '40P01' && DEADLOCKS=$((DEADLOCKS + 1))
[ "$DEADLOCKS" -eq 1 ] \
  || fail_case "case1: expected the deadlock detector to abort exactly one session, saw $DEADLOCKS deadlock(s)"

# Consistency: the reservation is released if and only if a release ledger row
# exists. A deadlock must never leave a half-release behind.
case "$STATE" in
  *'reservation=released ledger_release=1'*|*'reservation=held ledger_release=0'*) ;;
  *) fail_case "case1: inconsistent state after the deadlock: $STATE";;
esac
echo "case1-deadlock: OK (40P01 on exactly one session, state consistent)"

echo "== case2 (877 body: account then reservation)"
extract_body "$MIG_NEW" "$TMP/body_877.sql"
run_case case2 "$TMP/body_877.sql"
echo "case2-session-a: exit $A_RC $(printf '%s' "$A_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-session-b: exit $B_RC after ${B_MS}ms $(printf '%s' "$B_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-state: $STATE"
echo "case2-block: blocked_by_account_holder=$BLOCKED"

if printf '%s%s' "$A_OUT" "$B_OUT" | grep -q '40P01'; then
  fail_case "case2: the 877 body still deadlocks"
fi
[ "$B_RC" -eq 0 ] || fail_case "case2: release failed (exit $B_RC): $B_OUT"
[ "$(printf '%s' "$B_OUT" | tr -d '[:space:]')" = "t" ] \
  || fail_case "case2: release did not return true: $B_OUT"
[ "$BLOCKED" = yes ] \
  || fail_case "case2: never saw the release waiting on the account lock (pg_blocking_pids did not name the account holder; B finished in ${B_MS}ms)"
[ "$A_RC" -eq 0 ] || fail_case "case2: the account-first session failed (exit $A_RC): $A_OUT"
case "$STATE" in
  *'reservation=released ledger_release=1'*) ;;
  *) fail_case "case2: release did not commit: $STATE";;
esac
echo "case2-block-then-complete: OK (waited behind the account lock, then released, no deadlock)"

echo "877 lock order: OK"
exit 0
