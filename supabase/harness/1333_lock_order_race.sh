#!/usr/bin/env bash
# 1333 lock-order race. Two real sessions against a real database, no dblink, no second connection
# opened from inside SQL, and therefore no probe role to create or tear down: the probe runs inside
# the winner's own still-open transaction, which is the only place it means anything.
#
# WHAT IT PROVES, in the order it proves it:
#   1  the loser is genuinely blocked inside admin_settle_for_shop while the winner holds the
#      obligation row - asserted from pg_stat_activity, not inferred from timing. A harness whose
#      sessions never interleaved reports a pass and measures nothing, and that is the failure this
#      check exists to catch.
#   2  the loser has not taken the queue row, because the winner locks it FOR UPDATE NOWAIT from its
#      own transaction and succeeds. Under queue-first order that probe raises 55P03
#      lock_not_available.
#   3  the settlement then completes and returns ok, so the new order does not deadlock either.
#
# NEITHER OBSERVATION ALONE PROVES THE ORDER, AND THE TWO TOGETHER DO. "Blocked settlers observed = 1"
# says a settler waited on a lock. On its own that is satisfied by a settler blocked on anything - the
# wallet row, the merchant row, an advisory lock - so it does not locate the wait. "The probe could
# not lock the queue row" / "the queue row free from the winner's transaction" is the observation that
# locates it: if the loser took the obligation first and then blocked there, the queue row is untouched
# and the winner's FOR UPDATE NOWAIT succeeds; if the loser took the queue row first, the probe fails
# exactly as it does on a database without 1333. So the pass is "blocked AND queue row free", the
# failure is "blocked AND queue row held", and only running both directions on the same database
# distinguishes a fix from a coincidence. Do not read the blocked-settler line as the assertion; it is
# the half that would pass while measuring nothing.
#
# There is no probe role and no probe password, deliberately. The probe runs inside the winner's own
# open transaction, so no second connection is opened from inside SQL and the
# ALTER DATABASE ... SET test.probe_password mechanism that a dblink design needs has nothing to carry
# here. A role nothing uses is worse than its absence; do not add one back.
#
# USAGE
#   DB=postgresql://postgres:postgres@localhost:54322/postgres \
#     bash supabase/harness/1333_lock_order_race.sh
#
# EXIT CODES
#   0  the interleaving happened, the probe succeeded, the settlement completed
#   1  setup or teardown failed
#   2  the sessions did not interleave (no blocked settler was observed)
#   3  the probe failed: the loser held the queue row, so the obligation was not taken first
#   4  the settlement did not complete
set -uo pipefail

DB="${DB:-postgresql://postgres:postgres@localhost:54322/postgres}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
tests="$root/supabase/tests"
tmp="$(mktemp -d)"

psql_run() { psql "$DB" -v ON_ERROR_STOP=1 -q -f "$1"; }

cleanup() {
  psql_run "$here/1333_lock_order_race_teardown.sql" >/dev/null 2>&1 || \
    echo "WARNING: teardown failed; fixtures 13330000-* may remain" >&2
  rm -rf "$tmp"
}
trap cleanup EXIT

echo "1333 race: setup"
psql_run "$tests/1333_race_setup.sql" || { echo "FAIL: setup"; exit 1; }

echo "1333 race: winner takes the obligation row and holds it"
psql_run "$tests/1333_race_winner.sql" > "$tmp/winner.log" 2>&1 &
winner=$!

sleep 1.5
echo "1333 race: loser calls admin_settle_for_shop"
psql_run "$tests/1333_race_loser.sql" > "$tmp/loser.log" 2>&1 &
loser=$!

sleep 1.0
blocked="$(psql "$DB" -At -v ON_ERROR_STOP=1 -f "$tests/1333_race_interlock.sql" 2>"$tmp/interlock.err" | tr -d '[:space:]')"
echo "1333 race: blocked settlers observed = ${blocked:-<none>}"

wait "$winner"; winner_rc=$?
wait "$loser";  loser_rc=$?

echo "--- winner ---"; sed -n '1,40p' "$tmp/winner.log"
echo "--- loser ---";  sed -n '1,40p' "$tmp/loser.log"

if [ "${blocked:-0}" != "1" ]; then
  echo "FAIL: the sessions did not interleave - ${blocked:-0} blocked settler(s) observed while the winner held the obligation."
  echo "      A pass here would have measured nothing. Check that the loser reached admin_settle_for_shop"
  echo "      and that the winner's sleep outlasted the start delay."
  exit 2
fi

if [ "$winner_rc" -ne 0 ]; then
  if grep -q 'lock_not_available' "$tmp/winner.log"; then
    echo "FAIL: the probe could not lock the queue row - the loser held it. The obligation row was NOT taken first."
  else
    echo "FAIL: the winner session failed for another reason (rc=$winner_rc)."
  fi
  exit 3
fi

if ! grep -q 'PROBE ok' "$tmp/winner.log"; then
  echo "FAIL: the winner never printed PROBE ok."
  exit 3
fi

if [ "$loser_rc" -ne 0 ] || ! grep -q '"ok": *true' "$tmp/loser.log"; then
  echo "FAIL: the settlement did not complete (loser rc=$loser_rc)."
  exit 4
fi

echo "PASS: interleaving observed, queue row free from the winner's transaction, settlement completed."
