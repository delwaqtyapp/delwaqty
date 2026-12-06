#!/usr/bin/env bash
# The platform credit checkout race (395), as two real sessions, twice.
#
# 395_platform_credit_concurrency_staging.sql is one file of committed sections:
# setup -> race_same_1 & race_same_2 -> race_diff_1 & race_diff_2 -> verify ->
# cleanup. Each race section takes the per-customer advisory lock inside
# create_order and holds it across a pg_sleep, so the partner section blocks on
# that lock and must then answer from the committed state rather than from a
# stale read.
#
# "Staging" in that file's name means committed fixtures, not a staging server:
# every section commits, which is why it cannot run in a rollback-only suite. The
# local stack is a real database, so it runs here.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
FILE="$(cd "$(dirname "$0")/../tests" && pwd)/395_platform_credit_concurrency_staging.sql"

trap 'section "$FILE" cleanup | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - >/dev/null 2>&1 || true' EXIT

if ! section "$FILE" setup | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - > "$LOG/setup.out" 2>&1; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; exit 1
fi
ok "setup (fixtures committed)"

# Pair 1: the same customer, two checkouts. The first holds the lock, the second
# must block and then see the committed order.
start_section "$FILE" race_same_1 same_1 "held the customer's lock across pg_sleep"
sleep "$HEAD_START"
run_section "$FILE" race_same_2 same_2 "blocked on that lock, then answered from the committed order"
finish_section

# Pair 2: two different customers racing for the same limited credit.
start_section "$FILE" race_diff_1 diff_1 "held the credit's lock across pg_sleep"
sleep "$HEAD_START"
run_section "$FILE" race_diff_2 diff_2 "blocked on that lock, then saw the reduced balance"
finish_section

run_section "$FILE" verify verify "the balances and orders the race must leave"
run_section "$FILE" cleanup cleanup "fixtures removed"

race_done
