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
# FIXTURES AND RERUNS. Every row this harness creates has a fixed 1333-prefixed id, so the teardown
# can name it from a third process. That makes a rerun the interesting case: the settlement writes
# money rows (both commission legs, the merchant cash ledger, platform_commissions, notifications)
# whose ids are derived from the fixtures, and _dwallet_post and _mwallet_post insert with ON CONFLICT
# DO NOTHING and return NULL when the row is already there. A second run against a half-torn-down
# database would therefore re-post the merchant leg onto the previous balance while the driver leg
# silently no-ops - and still print PASS, because the lock order it measures is unaffected. Two things
# close that: the teardown deletes every table the settlement writes, and the setup refuses to start on
# a database where any fixture row is already present (DIRTY1333RACE) instead of measuring it.
#
# THE ACCEPTANCE CRITERION FOR THE TWO RUNS, because the easy thing to read is the exit code and it
# is not the proof. Two runs that both print PASS prove nothing on their own: _dwallet_post and
# _mwallet_post insert ON CONFLICT (order_id, kind) DO NOTHING and return NULL when the row is already
# there, so a half-torn-down database would re-post one leg onto a carried balance and the other would
# silently no-op - and the run would still print PASS, because the lock order it measures is untouched
# by any of that. The proof is a balance read, twice:
#
#   before each run:
#     select coalesce(sum(amount),0) from public.merchant_cash_balances
#      where merchant_id = '13330000-0000-0000-0000-000000000006';
#     select count(*), coalesce(sum(amount),0) from public.driver_commission_ledger
#      where driver_id = '13330000-0000-0000-0000-000000000007';
#
# The second run must start from exactly what the first run started from - the teardown left nothing
# behind, and the same settlement produced the same numbers instead of re-posting one leg. "Both runs
# printed PASS" is not that statement, and a run that reads only the exit code has not done the proof.
#
# USAGE
#   DB=postgresql://postgres:postgres@localhost:54322/postgres \
#     bash supabase/harness/1333_lock_order_race.sh
#
# EXIT CODES
#   0  the interleaving happened, the probe succeeded, the settlement completed, fixtures gone
#   1  setup failed (including DIRTY1333RACE: fixtures from an earlier run are still present)
#   2  the sessions did not interleave, or the interlock query itself failed (no blocked settler)
#   3  the probe failed: the loser held the queue row, so the obligation was not taken first
#   4  the settlement did not complete
#   5  teardown did not confirm TEARDOWN1333RACE ok (never reported as PASS)
#   6  a session outlived its deadline and was terminated
set -uo pipefail

DB="${DB:-postgresql://postgres:postgres@localhost:54322/postgres}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
tests="$root/supabase/tests"
tmp="$(mktemp -d)"

psql_run() { psql "$DB" -v ON_ERROR_STOP=1 -q -f "$1"; }

# Every session this harness starts carries a per-run application_name, and the interlock check
# matches on it. Without that, "a settler is blocked" can be satisfied by a backend that has
# nothing to do with this run - including one left over from an earlier run of this same file.
runid="$(date +%s)-$$"
torn_down=0
setup_ok=0

teardown() {
  [ "$torn_down" = 1 ] && return 0
  # A setup that failed has not created the fixtures this run owns, and the rows it would delete
  # belong to whoever left them there. Deleting them here is how one run destroys another's
  # fixtures, so teardown only ever runs for a run whose setup completed.
  if [ "$setup_ok" != 1 ]; then
    echo "1333 race: setup did not complete; not running teardown (fixtures, if any, are not this run's to delete)" >&2
    torn_down=1
    return 0
  fi
  torn_down=1
  if psql_run "$here/1333_lock_order_race_teardown.sql" 2>&1 | tee "$tmp/teardown.log" | grep -q 'TEARDOWN1333RACE ok'; then
    return 0
  fi
  echo "FAIL: teardown did not confirm TEARDOWN1333RACE ok; fixtures 13330000-* may remain" >&2
  return 1
}

cleanup() {
  teardown || true
  rm -rf "$tmp"
}
trap cleanup EXIT

# `wait` on its own blocks until the child exits, so a session wedged behind a foreign lock on the
# fixture obligation hangs the harness with no output at all - the one failure mode that looks like
# CI being slow. Every wait goes through here: the session is terminated at its deadline, a flag
# file records that it was, and the driver reports a timeout as its own failure rather than as a
# probe or settlement failure it is not.
run_with_deadline() {  # pid, seconds, label
  local pid="$1" secs="$2" label="$3"
  rm -f "$tmp/$label.timedout"
  # The flag is touched BEFORE the kill, not after it. A session that exits on the TERM can be
  # waited to completion in the window between the two, and the driver would then read a session
  # that was killed at its deadline as a probe or settlement failure - the wrong diagnosis, which
  # is worse than no deadline at all because it sends the next reader to the wrong file.
  ( sleep "$secs"; touch "$tmp/$label.timedout"; kill -TERM "$pid" 2>/dev/null ) &
  local killer=$!
  wait "$pid"
  local rc=$?
  kill "$killer" 2>/dev/null
  wait "$killer" 2>/dev/null
  return $rc
}

echo "1333 race: setup"
if ! psql_run "$tests/1333_race_setup.sql" > "$tmp/setup.log" 2>&1; then
  sed -n '1,40p' "$tmp/setup.log" >&2
  if grep -q 'DIRTY1333RACE' "$tmp/setup.log"; then
    echo "FAIL: this database still carries fixtures from an earlier run. Nothing was measured." >&2
    echo "      Clean them with supabase/harness/1333_lock_order_race_teardown.sql, then run again." >&2
  else
    echo "FAIL: setup" >&2
  fi
  exit 1
fi
setup_ok=1

echo "1333 race: winner takes the obligation row and holds it"
( export PGAPPNAME="1333race_winner:$runid"; psql_run "$tests/1333_race_winner.sql" ) > "$tmp/winner.log" 2>&1 &
winner=$!

sleep 1.5
echo "1333 race: loser calls admin_settle_for_shop"
( export PGAPPNAME="1333race_loser:$runid"; psql_run "$tests/1333_race_loser.sql" ) > "$tmp/loser.log" 2>&1 &
loser=$!

sleep 1.0
blocked="$(psql "$DB" -At -v ON_ERROR_STOP=1 -v runid="$runid" -f "$tests/1333_race_interlock.sql" 2>"$tmp/interlock.err" | tr -d '[:space:]')"
echo "1333 race: blocked settlers observed = ${blocked:-<none>} (run $runid)"

# The interlock query's own failures used to be swallowed: its stderr went to a file nobody read, so
# a query that errored produced an empty count and was reported as "the sessions did not interleave",
# which is the wrong diagnosis and sends the reader to the timing instead of to the query.
if [ -s "$tmp/interlock.err" ]; then
  echo "1333 race: the interlock query reported:" >&2
  sed -n '1,20p' "$tmp/interlock.err" >&2
fi

run_with_deadline "$winner" 30 winner; winner_rc=$?
run_with_deadline "$loser"  60 loser;  loser_rc=$?

echo "--- winner ---"; sed -n '1,40p' "$tmp/winner.log"
echo "--- loser ---";  sed -n '1,40p' "$tmp/loser.log"

if [ -f "$tmp/winner.timedout" ] || [ -f "$tmp/loser.timedout" ]; then
  echo "FAIL: a session outlived its deadline and was terminated (winner=${winner_rc}, loser=${loser_rc})."
  echo "      A session blocked on a lock this harness does not own never finishes; nothing was measured."
  kill -KILL "$winner" "$loser" 2>/dev/null
  exit 6
fi

if [ -z "${blocked:-}" ]; then
  echo "FAIL: the interlock query returned nothing, so this run measured nothing. Its own output is above."
  exit 2
fi

if [ "$blocked" != "1" ]; then
  echo "FAIL: the sessions did not interleave - ${blocked} blocked settler(s) observed while the winner held the obligation."
  echo "      A pass here would have measured nothing. Check that the loser reached admin_settle_for_shop"
  echo "      and that the winner's sleep outlasted the start delay."
  exit 2
fi

if [ "$winner_rc" -ne 0 ]; then
  if grep -qE 'lock_not_available|could not obtain lock|55P03' "$tmp/winner.log"; then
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

# PASS is printed only after the fixtures are gone. A harness that reports success and then leaves
# rows behind has not finished the job it is reporting on, and the earlier version of this file
# printed PASS from the last check and let the exit trap clean up afterwards - so a teardown that
# failed still exited 0. Teardown now runs here, its own confirmation line is required, and a
# teardown that does not confirm exits 5 without ever printing PASS.
if ! teardown; then
  exit 5
fi

echo "PASS: interleaving observed, queue row free from the winner's transaction, settlement completed, fixtures gone."
