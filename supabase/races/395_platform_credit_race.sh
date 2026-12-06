#!/usr/bin/env bash
# The platform credit checkout race (395), as two real sessions, twice.
#
# 395_platform_credit_concurrency_staging.sql is one file of committed sections:
# setup -> race_same_1 & race_same_2 -> race_diff_1 & race_diff_2 -> verify ->
# cleanup. Each winner section calls create_order and then sleeps inside the same
# transaction, so the locks the checkout took are still held when the partner
# session arrives - the same shape as the POS race - and the partner must answer
# from the committed state rather than from a stale read. The sleep is after the
# call, not before it: a sleep that is not holding a lock leaves two serial
# checkouts that pass every assertion without ever contending.
#
# "Staging" in that file's name means committed fixtures, not a staging server:
# every section commits, which is why it cannot run in a rollback-only suite. The
# local stack is a real database, so it runs here.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
FILE="$(cd "$(dirname "$0")/../tests" && pwd)/395_platform_credit_concurrency_staging.sql"
race_claim 395

# The trap is installed after setup, not before it. Installed first, a second
# invocation whose setup was refused - which is what happens when the first run's
# fixtures are still there - ran cleanup anyway and deleted the first run's rows.
on_exit() {
  local rc=$?
  race_cleanup "$FILE" cleanup cleanup-trap || rc=1
  race_release
  exit "$rc"
}

if ! psql_section "$FILE" setup setup; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; race_release; exit 1
fi
ok "setup (fixtures committed)"
trap on_exit EXIT

# Pair 1: the same customer, two checkouts. The first holds the lock, the second
# must block and then see the committed order.
start_section "$FILE" race_same_1 same_1 "held the customer's lock across pg_sleep"
sleep "$HEAD_START"
run_section "$FILE" race_same_2 same_2 "blocked on that lock, then answered from the committed order"
finish_section

# Pair 2: one customer, two keys, racing for the same 20 credit. One customer is
# the right shape: the advisory lock is keyed on the idempotency key, so these two
# sessions do not share it, and what they contend for is the per-customer balance
# row. Two customers would share neither and would not race at all.
start_section "$FILE" race_diff_1 diff_1 "held the credit's lock across pg_sleep"
sleep "$HEAD_START"
run_section "$FILE" race_diff_2 diff_2 "blocked on that lock, then saw the reduced balance"
finish_section

run_section "$FILE" verify verify "the balances and orders the race must leave"
race_cleanup "$FILE" cleanup cleanup

race_done
