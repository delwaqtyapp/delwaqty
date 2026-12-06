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
#          Expected: no deadlock, B waits at least the pause, then succeeds.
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
BLOCK_MIN_MS=2500 # case2: B must have waited at least this long to count as "blocked"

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

# 907 removed the unique (order_id, kind) index from the ledger and re-emitted
# _driver_insurance_release without the ON CONFLICT target that depended on it.
# Both bodies this file compares still carry that clause, so both arms run on
# the pre-907 schema (the legacy unique index is created for each and dropped
# afterwards). This file therefore records the 749-versus-877 lock order as it
# stood before 907; the lock order of the body that ships now is covered by
# 907_insurance_reassign_harness.sh. Measured, not assumed: running the 877 body
# on the post-907 schema raises 42P10, "there is no unique or exclusion
# constraint matching the ON CONFLICT specification", which is why the arms are
# pinned to the schema they shipped with.
# Stub schema: same column names and types the shipped body expects, no
# triggers, no policies. A uuid key keeps the body's uuid parameters comparable.
#
# 907 removed the unique (order_id, kind) index from the ledger, so this stub
# carries the plain index production now has. The 749 body still writes the
# ledger with ON CONFLICT (order_id, kind), which cannot parse without that
# unique index, so run_case creates it for that arm only and drops it again: the
# schema under test for the shipped body is the one production has, and the old
# body is measured on the schema it shipped with rather than on a stub that no
# longer exists anywhere.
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
    CREATE INDEX driver_insurance_ledger_order_kind_driver_idx
      ON public.driver_insurance_ledger (order_id, kind, driver_id);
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
  psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "
    BEGIN;
    SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = '$DRV' FOR UPDATE;
    SELECT pg_sleep($PAUSE);
    SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = '$ORD' FOR UPDATE;
    COMMIT;
  " >"$1" 2>&1
}

# Session B: the release call under test.
session_b() { # out
  timeout 90 psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "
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

run_case() { # label body_file legacy(yes|no)
  local label="$1" body="$2" legacy="${3:-no}"
  # 907: the legacy unique index exists for the pre-907 body only. Both bodies
  # write the ledger with ON CONFLICT (order_id, kind), so which schema an arm
  # needs cannot be read off the body: the caller says so.
  if [ "$legacy" = "yes" ]; then
    psql_db -c "CREATE UNIQUE INDEX IF NOT EXISTS driver_insurance_ledger_legacy_uidx
                  ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;" >/dev/null \
      || fail_case "$label: could not create the legacy unique index the pre-907 body needs"
  else
    psql_db -c "DROP INDEX IF EXISTS public.driver_insurance_ledger_legacy_uidx;" >/dev/null \
      || fail_case "$label: could not drop the legacy unique index"
  fi
  psql_db -f "$body" >/dev/null || fail_case "$label: applying the shipped body failed"
  reset_fixture
  session_a "$TMP/${label}_a.out" &
  local a_pid=$!
  sleep 1
  local t0 t1 b_rc a_rc
  t0="$(date +%s%3N)"
  session_b "$TMP/${label}_b.out"
  b_rc=$?
  t1="$(date +%s%3N)"
  wait "$a_pid"
  a_rc=$?
  B_MS=$((t1 - t0))
  B_RC=$b_rc
  A_RC=$a_rc
  B_OUT="$(cat "$TMP/${label}_b.out")"
  A_OUT="$(cat "$TMP/${label}_a.out")"
  STATE="$(state_summary)"
}

make_stubs

echo "== case1 (749 body: reservation then account)"
extract_body "$MIG_OLD" "$TMP/body_749.sql"
run_case case1 "$TMP/body_749.sql" yes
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
run_case case2 "$TMP/body_877.sql" yes
echo "case2-session-a: exit $A_RC $(printf '%s' "$A_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-session-b: exit $B_RC after ${B_MS}ms $(printf '%s' "$B_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-state: $STATE"

if printf '%s%s' "$A_OUT" "$B_OUT" | grep -q '40P01'; then
  fail_case "case2: the 877 body still deadlocks"
fi
[ "$B_RC" -eq 0 ] || fail_case "case2: release failed (exit $B_RC): $B_OUT"
[ "$(printf '%s' "$B_OUT" | tr -d '[:space:]')" = "t" ] \
  || fail_case "case2: release did not return true: $B_OUT"
[ "$B_MS" -ge "$BLOCK_MIN_MS" ] \
  || fail_case "case2: release was not blocked behind the account lock (${B_MS}ms < ${BLOCK_MIN_MS}ms)"
[ "$A_RC" -eq 0 ] || fail_case "case2: the account-first session failed (exit $A_RC): $A_OUT"
case "$STATE" in
  *'reservation=released ledger_release=1'*) ;;
  *) fail_case "case2: release did not commit: $STATE";;
esac
echo "case2-block-then-complete: OK (waited behind the account lock, then released, no deadlock)"

echo "877 lock order: OK"
exit 0
