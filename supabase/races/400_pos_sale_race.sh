#!/usr/bin/env bash
# The POS sale idempotency race (#96), as two real sessions.
#
# Session A (400_race_sale_winner.sql) creates a sale under an idempotency key
# and holds its transaction open across pg_sleep(4). Session B
# (400_race_sale.sql) starts 1.5s later, blocks on the advisory lock inside
# pos_create_sale, and after A commits must replay A's sale instead of creating a
# second one. 400_race_verify.sql then asserts exactly one sale, stock down
# exactly once and at most one commission.
#
# Cleanup is separate from verification on purpose. It used to be the same file,
# which meant a failed assertion deleted nothing: the assert aborted the block,
# the trap ran the same file and aborted at the same line, and the fixed-ID
# fixture user was left behind to fail the next run's setup. Cleanup must not be
# able to fail on a verdict, so it lives here, it has no assertions, and it runs
# on the way out whatever happened.
#
# Run these files one after another in one session and the test proves nothing:
# there is no second session to block.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
TESTS="$(cd "$(dirname "$0")/../tests" && pwd)"

# Deletes the fixture rows in dependency order and asserts nothing: the same
# statement list runs whether the race passed, failed or died in setup, so a
# failed run cannot leave the fixed-ID user behind to block the next one. Every
# delete is by fixture identity (the race key, the fixture owner), never by
# "everything that looks like a test".
cleanup_fixtures() {
  # One transaction (-1) and a status that is read: a failure halfway used to leave
  # the earlier deletes committed, the later ones not, and the runner reporting
  # success. Every delete is scoped to this fixture's merchant as well as its key,
  # so it cannot reach a row another shop created with the same key.
  local out rc
  out="$(psql "$DB" -X -q -1 -v ON_ERROR_STOP=1 -f - 2>&1 <<'SQL'
delete from public.platform_commissions
 where reference_type='pos_sale'
   and reference_id in (select id from public.pos_sales
                         where idempotency_key='zz-400-race-key'
                           and merchant_id in (select id from public.merchants
                                                where owner_user_id='40000000-0000-0000-0000-0000000000a1'));
delete from public.pos_sales
 where idempotency_key='zz-400-race-key'
   and merchant_id in (select id from public.merchants
                        where owner_user_id='40000000-0000-0000-0000-0000000000a1');
delete from public.products
 where merchant_id in (select id from public.merchants
                        where owner_user_id='40000000-0000-0000-0000-0000000000a1');
delete from public.cashier_licenses
 where merchant_id in (select id from public.merchants
                        where owner_user_id='40000000-0000-0000-0000-0000000000a1');
delete from public.merchants where owner_user_id='40000000-0000-0000-0000-0000000000a1';
delete from auth.users where id='40000000-0000-0000-0000-0000000000a1';
SQL
)"
  rc=$?
  printf '%s\n' "$out" > "$LOG/cleanup.out"
  if [ "$rc" -ne 0 ]; then
    echo "  CLEANUP FAILED: the POS fixtures were not removed; the database is not in the state this run started from"
    printf '%s\n' "$out" | tail -15 | sed 's/^/    /'
    FAILED=$((FAILED + 1))
    return 1
  fi
  ok "cleanup (fixtures removed)"
}

# The claim is taken before anything is written, and the trap is installed only
# after setup succeeds: a second invocation whose setup is refused has no fixtures
# of its own and must not remove the first run's.
race_claim 400
on_exit() {
  local rc=$?
  cleanup_fixtures || rc=1
  race_release
  exit "$rc"
}

if ! psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_setup.sql" > "$LOG/setup.out" 2>&1; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; race_release; exit 1
fi
ok "setup (fixtures committed)"
trap on_exit EXIT

psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_sale_winner.sql" > "$LOG/winner.out" 2>&1 &
winner=$!
sleep "$HEAD_START"
psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_sale.sql" > "$LOG/loser.out" 2>&1
loser_rc=$?
wait "$winner"; winner_rc=$?

[ "$winner_rc" -eq 0 ] && ok "winner (created the sale and held the transaction)" \
  || { fail "winner"; tail -15 "$LOG/winner.out" | sed 's/^/    /'; }
[ "$loser_rc" -eq 0 ] && ok "loser (blocked, then replayed the winner's sale)" \
  || { fail "loser"; tail -15 "$LOG/loser.out" | sed 's/^/    /'; }

# The loser's own output must name the winner's sale: a loser that created a
# second sale would also have exited 0.
winner_sale=$(grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' "$LOG/winner.out" | tail -1)
loser_sale=$(grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' "$LOG/loser.out" | tail -1)
if [ -n "$winner_sale" ] && [ "$winner_sale" = "$loser_sale" ]; then
  ok "both sessions returned the same sale ($winner_sale)"
else
  fail "the sessions did not return the same sale (winner ${winner_sale:-none}, loser ${loser_sale:-none})"
fi

# The overlap has to be shown, not assumed. A loser that started after the winner
# committed returns the same id and leaves the same stock, so the two assertions
# above would pass over two serial checkouts that contended over nothing. The
# loser measures its own call, and a call that blocked is the evidence.
loser_wait=$(grep -oE 'RACE_ELAPSED_MS=[0-9]+' "$LOG/loser.out" | tail -1 | cut -d= -f2)
if [ -n "$loser_wait" ] && [ "$loser_wait" -ge 500 ]; then
  ok "loser overlapped the winner (its call took ${loser_wait}ms, so it waited)"
elif [ -z "$loser_wait" ]; then
  fail "the loser did not report how long its call took, so overlap is unproven"
else
  fail "the loser's call took ${loser_wait}ms: it did not wait, so the sessions may have been serial"
fi

psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_verify.sql" > "$LOG/verify.out" 2>&1 \
  && ok "verify (one sale, stock -2 once, at most one commission)" \
  || { fail "verify"; tail -20 "$LOG/verify.out" | sed 's/^/    /'; }

race_done
