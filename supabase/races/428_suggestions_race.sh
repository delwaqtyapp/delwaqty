#!/usr/bin/env bash
# The suggestion rate-limit race (428), as two real sessions.
#
# submit_suggestion takes a per-user advisory xact lock. race_1 holds it across
# pg_sleep(8); race_2 starts 1.5s later, blocks on the same lock, and after
# race_1 commits recounts, hits the 10-per-24h limit and is rejected P0001.
# verify asserts race_2 was denied, that it waited at least 3 seconds (so it
# really waited on the lock), and that the final count is exactly 10 with exactly
# one race row - race_1's.
#
# The hold is 8s because race_2 waits HOLD - HEAD_START: at the 4s hold this used
# to have, that was ~2.5s and verify failed the correct outcome. See the header of
# the SQL file for the arithmetic.
#
# RUN_ID makes the fixture table this run's. Cleanup asserts a marker row carrying
# this id before it deletes or drops anything, so a second invocation against the
# same database - whose setup is refused because the first run's fixtures exist -
# cannot delete the first run's rows on its way out.
#
# "Staging" in the file's name means committed fixtures, not a staging server.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
FILE="$(cd "$(dirname "$0")/../tests" && pwd)/428_suggestions_concurrency_staging.sql"

race_claim 428

# The trap goes in with the claim, so a runner killed during setup still releases
# it. Cleanup is gated on setup having succeeded: a run whose setup was refused has
# no fixtures of its own to remove, and the ones already there belong to somebody
# else's run. It is also skipped when the explicit cleanup already succeeded -
# running it twice drops a table that is already gone, and the second attempt fails
# the step over a race that passed.
on_exit() {
  local rc=$?
  if [ "$SETUP_OK" -eq 1 ] && [ "$CLEANUP_OK" -eq 0 ]; then
    race_cleanup "$FILE" cleanup cleanup-trap || rc=1
  fi
  race_release
  exit "$rc"
}
trap on_exit EXIT

if ! psql_section "$FILE" setup setup; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; exit 1
fi
SETUP_OK=1
ok "setup (fixtures committed)"

start_section "$FILE" race_1 race_1 "held the per-user lock across pg_sleep"
sleep "$HEAD_START"
# race_2 is expected to FAIL: being refused with P0001 is the point of the test,
# so its exit status is not the verdict here - verify is.
psql_section "$FILE" race_2 race_2 \
  || echo "  note: race_2 exited non-zero, which is expected: it is the refusal"
finish_section

run_section "$FILE" verify verify "race_2 denied after waiting on race_1's lock, count exactly 10"
race_cleanup "$FILE" cleanup cleanup

race_done
