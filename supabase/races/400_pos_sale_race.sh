#!/usr/bin/env bash
# The POS sale idempotency race (#96), as two real sessions.
#
# Session A (400_race_sale_winner.sql) creates a sale under an idempotency key
# and holds its transaction open across pg_sleep(4). Session B
# (400_race_sale.sql) starts 1.5s later, blocks on the advisory lock inside
# pos_create_sale, and after A commits must replay A's sale instead of creating a
# second one. 400_race_verify_cleanup.sql then asserts exactly one sale, stock
# down exactly once and at most one commission, and removes the fixtures.
#
# Run these files one after another in one session and the test proves nothing:
# there is no second session to block.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
race_init "${1:-}"
TESTS="$(cd "$(dirname "$0")/../tests" && pwd)"

# Cleanup is best-effort on the way out: a race that failed must not leave its
# fixtures behind for the next run to trip over.
trap 'psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_verify_cleanup.sql" >/dev/null 2>&1 || true' EXIT

if ! psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_setup.sql" > "$LOG/setup.out" 2>&1; then
  echo "  FAIL: setup"; tail -15 "$LOG/setup.out" | sed 's/^/    /'; exit 1
fi
ok "setup (fixtures committed)"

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

psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$TESTS/400_race_verify_cleanup.sql" > "$LOG/verify.out" 2>&1 \
  && ok "verify (one sale, stock -2 once, at most one commission; fixtures removed)" \
  || { fail "verify"; tail -20 "$LOG/verify.out" | sed 's/^/    /'; }

race_done
