#!/usr/bin/env bash
# The suggestion rate-limit race (428), as two real sessions.
#
# submit_suggestion takes a per-user advisory xact lock. race_1 holds it across
# pg_sleep(4); race_2 starts 1.5s later, blocks on the same lock, and after
# race_1 commits recounts, hits the 10-per-24h limit and is rejected P0001.
# verify asserts race_2 was denied, that it waited at least 3 seconds (so it
# really waited on the lock), and that the final count is exactly 10 with exactly
# one race row - race_1's.
#
# "Staging" in the file's name means committed fixtures, not a staging server.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
FILE="$(cd "$(dirname "$0")/../tests" && pwd)/428_suggestions_concurrency_staging.sql"

trap 'section "$FILE" cleanup | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - >/dev/null 2>&1 || true' EXIT

if ! section "$FILE" setup | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - > "$LOG/setup.out" 2>&1; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; exit 1
fi
ok "setup (fixtures committed)"

start_section "$FILE" race_1 race_1 "held the per-user lock across pg_sleep"
sleep "$HEAD_START"
# race_2 is expected to FAIL: being refused with P0001 is the point of the test,
# so its exit status is not the verdict here - verify is.
section "$FILE" race_2 | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - > "$LOG/race_2.out" 2>&1 \
  || echo "  note: race_2 exited non-zero, which is expected: it is the refusal"
finish_section

run_section "$FILE" verify verify "race_2 denied after waiting on race_1's lock, count exactly 10"
run_section "$FILE" cleanup cleanup "fixtures removed"

race_done
