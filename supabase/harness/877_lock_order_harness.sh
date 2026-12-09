#!/usr/bin/env bash
# 877 harness: proves the LOCK ORDER of public._driver_insurance_release with
# two real sessions and a third connection that probes which row each session
# actually holds. The pgTAP release test cannot do this: it proves release
# still releases, and an ordering is the whole claim.
#
# It does not re-type the function. It extracts the body exactly as the tree
# ships it - 749_settlement_fix.sql (reservation, then account) as the negative
# control, and the newest migration that defines the function as the live body
# (877_insurance_release_lock_order.sql today: account, then reservation) -
# applies each to a throwaway database with stub driver_insurance_* tables, and
# runs:
#
#   case1  749 body: the deadlock. Session A takes the account and stops at a
#          gate. Session B calls the release: it takes the reservation first,
#          then blocks on the account. While B is blocked, a third connection
#          asks for the reservation row FOR UPDATE NOWAIT and is REFUSED —
#          that refusal is the proof that B holds the reservation while it
#          waits on the account, i.e. reservation first. Opening the gate lets
#          A ask for the reservation, the cycle closes, and the deadlock
#          detector fires (SQLSTATE 40P01).
#
#   case2  877 body: the fix. Same A, same B. While B is blocked, the same
#          probe is GRANTED: B waits on the account and has not touched the
#          reservation, i.e. account first. Opening the gate lets A finish, B
#          proceeds, and the release returns true.
#
# The NOWAIT probe is the assertion, and the gate replaces the old fixed
# sleep. Nothing here measures elapsed time: an earlier revision asserted that
# B had waited at least 2500ms before completing, and it failed CI at 2238ms
# on a loaded runner while the lock order was correct (a late-starting psql
# shrinks the measured window; the clock measures the runner, not the order of
# two locks). pg_locks, a gate and a NOWAIT probe measure the order.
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
MIG_DIR="$HERE/../migrations"
MIG_OLD="$MIG_DIR/749_settlement_fix.sql"
GATE_POLL_TENTHS=600   # how long to wait for an observed lock state: 60s

DRV='11111111-1111-1111-1111-111111111111'
ORD='22222222-2222-2222-2222-222222222222'

ADMIN_URL="${1:?usage: 877_lock_order_harness.sh <admin-db-url>}"

fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case()   { echo "CASE FAILURE: $1" >&2; exit 2; }

# The function's name as every match here must see it: with its opening paren.
# A prefix without it was fooled on 2026-12-09 by a migration that added a helper
# called _driver_insurance_release_zero_holds: the extractor took the helper's
# body, case2 then reported the helper's lock order as the release's, and
# Harness suites went red on two heads of a money-path migration for a reason
# that had nothing to do with the migration. The paren makes all three matches
# below - the body extraction, the newest-definer scan and the anchor-patch scan
# - exact for any helper name, and it costs nothing.
RELEASE_NAME='public._driver_insurance_release('

# Pull the shipped body of one revision: from the CREATE line to the closing
# $function$; line. Nothing is re-typed, so the harness tests the file.
extract_body() { # file out
  awk -v sig="CREATE OR REPLACE FUNCTION $RELEASE_NAME" '
    !f && index($0, sig) == 1 { f = 1 }
    f { print }
    f && $0 == "$function$;" { exit }
  ' "$1" > "$2"
  [ -s "$2" ] || fail_case "could not extract _driver_insurance_release from $1"
  grep -q '^\$function\$;' "$2" || fail_case "extracted body from $1 has no terminator"
}

# The extractor's own case, run before any database work because the bug it
# catches is a name, and a name is visible without a database. The decoy extends
# the target's name AND sits before the real definition - the shape that fooled
# the prefix match. A decoy placed after the real body would have passed even
# then, so it would prove nothing. This case was run red against the prefix
# match before the exact match replaced it, and it re-runs that prefix match
# against the same decoy on every execution, so the case fails loudly if it ever
# stops being able to fail.
self_test_extractor() {
  local dir first
  dir="$(mktemp -d)"
  cat > "$dir/both.sql" <<'SQL'
CREATE OR REPLACE FUNCTION public._driver_insurance_release_zero_holds()
 RETURNS integer LANGUAGE plpgsql
AS $function$
BEGIN
  -- decoy body: an extractor that starts here is testing this, not the release
  RETURN 0;
END;
$function$;

CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql
AS $function$
BEGIN
  RETURN true;
END;
$function$;
SQL
  extract_body "$dir/both.sql" "$dir/out.sql"
  first="$(head -1 "$dir/out.sql")"
  case "$first" in
    *"$RELEASE_NAME"*"zero_holds"*)
      echo "harness self-test: the extractor started at '$first' instead of the release definition" >&2
      rm -rf "$dir"; exit 2 ;;
    *"$RELEASE_NAME"*) ;;
    *)
      echo "harness self-test: the extractor started at '$first' instead of the release definition" >&2
      rm -rf "$dir"; exit 2 ;;
  esac
  if grep -q 'decoy body' "$dir/out.sql"; then
    echo "harness self-test: the extractor followed a decoy whose name extends the target's" >&2
    rm -rf "$dir"; exit 2
  fi
  # The case above is worth only what it would catch. Rebuild the extractor it
  # replaced - the name with no paren - and require it to take the decoy. If this
  # stops being true the decoy no longer has the shape that fooled the old code,
  # and the case above has quietly become decorative. Run on every execution, so
  # a change back to a prefix match is caught here rather than on a pull request
  # that touches money.
  RELEASE_NAME_BARE="${RELEASE_NAME%(}"
  awk -v sig="CREATE OR REPLACE FUNCTION $RELEASE_NAME_BARE" '
    !f && index($0, sig) == 1 { f = 1 }
    f { print }
    f && $0 == "$function$;" { exit }
  ' "$dir/both.sql" > "$dir/prefix.sql"
  if ! grep -q 'decoy body' "$dir/prefix.sql"; then
    echo "harness self-test: the decoy no longer fools a prefix match, so the case above proves nothing" >&2
    rm -rf "$dir"; exit 2
  fi
  rm -rf "$dir"
  echo "harness self-test: the extractor takes the exact signature and skips a decoy placed before it"
  echo "harness self-test: the decoy is caught by a prefix match, so that case can fail"
}
self_test_extractor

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

for f in "$MIG_OLD"; do
  [ -r "$f" ] || fail_safety "migration not readable: $f"
done

# Which body is live? The highest-numbered migration that defines the function.
# Pinning 877's file would keep passing after a later migration re-emits the
# release, and a test that keeps passing against a superseded body is the
# failure mode this harness exists to catch. Migrations apply in number order,
# so the newest number that defines the function is the body that runs.
newest_release_migration() {
  local f base num best="" bestn=-1
  for f in "$MIG_DIR"/*.sql; do
    base="$(basename "$f")"
    num="${base%%_*}"
    case "$num" in ''|*[!0-9]*) continue;; esac
    grep -q '^CREATE OR REPLACE FUNCTION public\._driver_insurance_release(' "$f" || continue
    if [ "$num" -gt "$bestn" ]; then bestn="$num"; best="$f"; fi
  done
  [ -n "$best" ] || return 1
  printf '%s\n' "$best"
}

# A migration can also replace a body through pg_get_functiondef + replace +
# EXECUTE (an anchor patch). This harness reads a CREATE body and cannot see a
# body written that way, so it refuses instead of testing one that is no longer
# the deployed one. Only a patch of THIS function counts: other migrations read
# their own bodies that way and merely call the release.
anchor_patch_after() { # migration number
  local f base num
  for f in "$MIG_DIR"/*.sql; do
    base="$(basename "$f")"; num="${base%%_*}"
    case "$num" in ''|*[!0-9]*) continue;; esac
    [ "$num" -gt "$1" ] || continue
    grep -q "pg_get_functiondef('public\._driver_insurance_release(" "$f" || continue
    # A read is not a patch. 1262 itself reads this body in its postcheck, and so
    # will the next migration that checks the guard is still installed; treating
    # a read as a rewrite made the harness refuse on a migration that only
    # looked. A rewrite cannot install a body without EXECUTE, and a check does
    # not EXECUTE what it read, so that is the marker that separates them.
    grep -q 'EXECUTE' "$f" || continue
    printf '%s\n' "$f"; return 0
  done
  return 1
}

TMP="$(mktemp -d)"
CREATED=()
LIVE_PIDS=()
cleanup() {
  for pid in "${LIVE_PIDS[@]:-}"; do
    [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1 || true
  done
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


# Stub schema: same column names and types the shipped body expects, no
# triggers, no policies. A uuid key keeps the body's uuid parameters comparable.
# harness_gate is the harness's own handshake: session A polls it while it holds
# the account row, so the harness decides when A asks for the reservation.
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
    CREATE TABLE public.harness_gate (go boolean NOT NULL);
    INSERT INTO public.harness_gate (go) VALUES (false);
  " >/dev/null || fail_case "stub schema creation failed"
}

reset_fixture() {
  psql_db -c "
    DELETE FROM public.driver_insurance_ledger;
    DELETE FROM public.driver_insurance_reservations;
    DELETE FROM public.driver_insurance_accounts;
    UPDATE public.harness_gate SET go = false;
    INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved)
      VALUES ('$DRV', 1000, 50);
    INSERT INTO public.driver_insurance_reservations (order_id, driver_id, amount, status)
      VALUES ('$ORD', '$DRV', 50, 'held');
  " >/dev/null || fail_case "fixture reset failed"
}

# Session A: the "other caller". It takes the account, announces that it holds
# it with a session advisory lock (visible in pg_locks from any connection),
# waits at the gate, then asks for the reservation. Account first is the order
# 877 establishes, so A is the well-behaved session in both cases.
write_session_a() { # file adv_key
  cat > "$1" <<SQL
BEGIN;
SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = :'drv' FOR UPDATE;
SELECT pg_advisory_lock(:adv);
DO \$gate\$
BEGIN
  WHILE NOT (SELECT go FROM public.harness_gate) LOOP
    PERFORM pg_sleep(0.02);
  END LOOP;
END
\$gate\$;
SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = :'ord' FOR UPDATE;
COMMIT;
SQL
}

# Session B: the release call under test.
session_b() { # out
  timeout 120 psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "
    SELECT public._driver_insurance_release('$DRV', '$ORD');
  " >"$1" 2>&1
}

# Wait until a counting query returns 1, or give up. Polling, not sleeping: the
# wait ends when the state the harness needs is observed, so a slow runner
# changes how long it takes, never what is asserted.
wait_for() { # description sql
  local desc="$1" sql="$2" i=0 got
  while [ "$i" -lt "$GATE_POLL_TENTHS" ]; do
    got="$(psql_db -c "$sql" 2>/dev/null || true)"
    [ "$got" = "1" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  echo "timed out waiting for: $desc" >&2
  return 1
}

# The order probe. GRANTED means the reservation row is free, so the blocked
# release has not taken it; REFUSED means the blocked release holds it.
probe_reservation() { # exit 0 granted, non-zero refused
  psql_db -c "BEGIN; SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = '$ORD' FOR UPDATE NOWAIT; ROLLBACK;" >/dev/null 2>&1
}

state_summary() {
  psql_db -c "
    SELECT 'reservation=' || coalesce((SELECT status FROM public.driver_insurance_reservations WHERE order_id = '$ORD'), 'none')
        || ' ledger_release=' || (SELECT count(*) FROM public.driver_insurance_ledger WHERE order_id = '$ORD' AND kind = 'release')
        || ' reserved=' || coalesce((SELECT reserved::text FROM public.driver_insurance_accounts WHERE driver_id = '$DRV'), 'none');
  "
}

run_case() { # label body_file adv_key
  # 907 removed the ledger's unique (order_id, kind) index, so the stub above
  # carries the plain index production now has. The 749 negative control still
  # writes the ledger with ON CONFLICT (order_id, kind), which cannot parse
  # without that unique index, so the index exists for that arm only: the live
  # body is measured on the schema production has.
  if grep -q 'ON CONFLICT (order_id, kind)' "$2"; then
    psql_db -c "CREATE UNIQUE INDEX IF NOT EXISTS driver_insurance_ledger_legacy_uidx
                  ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;" >/dev/null \
      || fail_case "$1: could not create the legacy unique index the 749 body needs"
  else
    psql_db -c "DROP INDEX IF EXISTS public.driver_insurance_ledger_legacy_uidx;" >/dev/null \
      || fail_case "$1: could not drop the legacy unique index"
  fi
  local label="$1" body="$2" adv="$3"
  psql_db -f "$body" >/dev/null || fail_case "$label: applying the shipped body failed"
  reset_fixture
  write_session_a "$TMP/${label}_a.sql" "$adv"
  timeout 120 psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose \
    -v drv="$DRV" -v ord="$ORD" -v adv="$adv" -f "$TMP/${label}_a.sql" \
    >"$TMP/${label}_a.out" 2>&1 &
  local a_pid=$!
  LIVE_PIDS+=("$a_pid")
  wait_for "session A to hold the account row" \
    "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND classid = 0 AND objid = $adv AND objsubid = 1 AND granted" \
    || fail_case "$label: session A never reached the account lock"
  session_b "$TMP/${label}_b.out" &
  local b_pid=$!
  LIVE_PIDS+=("$b_pid")
  wait_for "the release to be waiting on a lock" \
    "SELECT count(*) FROM pg_stat_activity WHERE wait_event_type = 'Lock' AND query LIKE '%_driver_insurance_release%' AND pid <> pg_backend_pid()" \
    || fail_case "$label: the release never blocked, so it never met the account lock"
  if probe_reservation; then PROBE=free; else PROBE=held; fi
  psql_db -c "UPDATE public.harness_gate SET go = true" >/dev/null || fail_case "$label: gate update failed"
  wait "$a_pid"; A_RC=$?
  wait "$b_pid"; B_RC=$?
  B_OUT="$(cat "$TMP/${label}_b.out")"
  A_OUT="$(cat "$TMP/${label}_a.out")"
  STATE="$(state_summary)"
}

make_stubs

MIG_NEW="$(newest_release_migration)" \
  || fail_case "no migration defines public._driver_insurance_release"
NEW_NUM="$(basename "$MIG_NEW")"; NEW_NUM="${NEW_NUM%%_*}"
if patched="$(anchor_patch_after "$NEW_NUM")"; then
  fail_case "an anchor patch after migration $NEW_NUM touches _driver_insurance_release ($patched); this harness reads a CREATE body and would test a stale one"
fi
echo "release body under test: ${MIG_NEW#"$HERE/../"}"

echo "== case1 (749 body: reservation then account)"
extract_body "$MIG_OLD" "$TMP/body_749.sql"
run_case case1 "$TMP/body_749.sql" 4242
echo "case1-session-a: exit $A_RC $(printf '%s' "$A_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case1-session-b: exit $B_RC $(printf '%s' "$B_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case1-wait: release blocked while holding the reservation (probe $PROBE)"
echo "case1-state: $STATE"

[ "$PROBE" = "held" ] \
  || fail_case "case1: the blocked release did not hold the reservation (probe $PROBE), so the 749 body is not reservation-first"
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
echo "case1-deadlock: OK (release held the reservation, A closed the cycle, 40P01 on exactly one session, state consistent)"

echo "== case2 ($NEW_NUM body: account then reservation)"
extract_body "$MIG_NEW" "$TMP/body_877.sql"
run_case case2 "$TMP/body_877.sql" 4243
echo "case2-session-a: exit $A_RC $(printf '%s' "$A_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-session-b: exit $B_RC $(printf '%s' "$B_OUT" | tr '\n' ' ' | cut -c1-160)"
echo "case2-wait: release blocked without touching the reservation (probe $PROBE)"
echo "case2-state: $STATE"

[ "$PROBE" = "free" ] \
  || fail_case "case2: the blocked release already held the reservation (probe $PROBE), so the live body is not account-first"
if printf '%s%s' "$A_OUT" "$B_OUT" | grep -q '40P01'; then
  fail_case "case2: the 877 body still deadlocks"
fi
[ "$B_RC" -eq 0 ] || fail_case "case2: release failed (exit $B_RC): $B_OUT"
[ "$(printf '%s' "$B_OUT" | tr -d '[:space:]')" = "t" ] \
  || fail_case "case2: release did not return true: $B_OUT"
[ "$A_RC" -eq 0 ] || fail_case "case2: the account-first session failed (exit $A_RC): $A_OUT"
case "$STATE" in
  *'reservation=released ledger_release=1'*) ;;
  *) fail_case "case2: release did not commit: $STATE";;
esac
echo "case2-block-then-complete: OK (release waited on the account first, then released, no deadlock)"

echo "877 lock order: OK"
exit 0
