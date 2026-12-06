#!/usr/bin/env bash
# 912 cycle test on a real PostgreSQL (pgserver, harness pgharness.py). Four stages:
#  1. rollback / re-apply cycle: slices the REAL text of the migration and the rollback; seeds three
#     shops, rollback, rollback again, re-apply, re-apply the reversal block again, rollback. Asserts
#     the pinned pre-image md5 and 749's grace snapshot. 533's ledger/account DDL and 749's
#     _mwallet_post patch are the real text; _mwallet_limits is a constant stub (12h grace, 500 cap).
#  2. re-apply onto a retained customer_delivery_debts (real A0 block + real CREATE slice, one row kept).
#  3. dispute read path: real merchant_dispute_refusal_fee / admin_list_disputed_refusal_fees AND the real
#     permission and scope helpers (has_financial_permission, _admin_scope_allows, _is_active_admin_uid,
#     is_admin, _admin_covers_region, _is_owner_uid, latest definition in the migrations).
#  4. the checkout-block read (get_my_order_block) on stub tables.
# NOT covered: superuser, so no RLS, no GRANT or role gate is exercised; auth.uid() is a session setting;
# the tables in stages 3 and 4 are stubs with only the columns read; the rollback slice stops before the
# customer-debt, permission and incident sections; the whole migration file is never run, so the
# postchecks, the triggers and every other function are untested here; the md5 pin is computed from repo
# text and may not match production byte for byte. A green run is not proof of any of those.
# Usage: REPO=. tool/cycle_912/run.sh [mutate|mutate2]   (a mutate argument must FAIL: exit non-zero)
set -e
REPO=${REPO:-.}; export REPO; OUT=${OUT:-/tmp/cyc912}; export OUT; mkdir -p "$OUT"
HERE="$(cd "$(dirname "$0")" && pwd)"
# Resolved before the cd below: a relative HARNESS (or the bare default) would
# otherwise be looked up from $OUT, where the harness is not installed.
HARNESS_PATH="${HARNESS:-pgharness.py}"
case "$HARNESS_PATH" in
  /*) ;;
  */*) HARNESS_PATH="$PWD/$HARNESS_PATH" ;;
  *) HARNESS_PATH="$(command -v "$HARNESS_PATH" || echo "$HARNESS_PATH")" ;;
esac
export HARNESS_PATH
python3 "$HERE/build.py" "$1"
cp "$HERE"/p_pre.sql "$HERE"/p_chk.sql "$HERE"/p_after_rb.sql "$HERE"/d0.sql "$HERE"/d1.sql "$HERE"/d3.sql "$HERE"/d_pre.sql "$HERE"/d_seed.sql "$HERE"/d_chk.sql "$HERE"/d_block.sql "$HERE"/r_pre.sql "$HERE"/r_seed.sql "$HERE"/r_chk.sql "$HERE"/r_neg.sql "$HERE"/a_clock.sql "$HERE"/a_pre.sql "$HERE"/s_seed.sql "$HERE"/rowcount.sql "$HERE"/00_roles.sql "$OUT"/
cd "$OUT"
python3 "$HERE/mkassert.py" "0 seeded" -15 false -20 true > a0.sql
python3 "$HERE/mkassert.py" "1 after rollback" 0 false -5 true > a1.sql
python3 "$HERE/mkassert.py" "2 after rollback x2" 0 false -5 true > a2.sql
python3 "$HERE/mkassert.py" "3 after reapply" -15 false -20 true > a3.sql
python3 "$HERE/mkassert.py" "4 after reapply x2" -15 false -20 true > a4.sql
python3 "$HARNESS_PATH" --data-dir "${PGDATA_DIR:-/tmp/pgdata-cyc912}" \
 --apply 00_roles.sql --apply 01_base.sql --apply 02_up.sql --apply s_seed.sql --apply a0.sql --apply d0.sql --apply a_clock.sql \
 --apply 03_rollback.sql --apply a_pre.sql --apply a1.sql --apply d1.sql --apply 03_rollback.sql --apply a2.sql --apply d1.sql \
 --apply 02_up.sql --apply a3.sql --apply d3.sql --apply a_clock.sql --apply 04_re912.sql --apply a4.sql \
 --apply 03_rollback.sql --apply a1.sql --apply rowcount.sql
# item 9: re-apply onto a retained customer_delivery_debts. The row survives and RLS is on;
# a table that lost a column is refused (the second run must FAIL).
python3 "$HARNESS_PATH" --data-dir "${PGDATA_DIR:-/tmp/pgdata-cyc912}-r" \
 --apply r_pre.sql --apply r_tbl.sql --apply r_seed.sql --apply r_blk.sql --apply r_tbl.sql --apply r_chk.sql
if python3 "$HARNESS_PATH" --data-dir "${PGDATA_DIR:-/tmp/pgdata-cyc912}-r" \
 --apply r_pre.sql --apply r_tbl.sql --apply r_neg.sql --apply r_blk.sql; then echo "retained-table negative case PASSED: it must fail"; exit 1; fi
# items 3 and 4: dispute read path and the checkout-block read
python3 "$HARNESS_PATH" --data-dir "${PGDATA_DIR:-/tmp/pgdata-cyc912}-d" \
 --apply d_pre.sql --apply d_real.sql --apply d_fns.sql --apply d_seed.sql --apply d_chk.sql --apply d_block.sql
# 970: the real migration file, the real wallet_pay, then its rollback
python3 "$HARNESS_PATH" --data-dir "${PGDATA_DIR:-/tmp/pgdata-cyc912}-p" \
 --apply p_pre.sql --apply p_real.sql --apply p_970.sql --apply p_chk.sql --apply p_970_rb.sql --apply p_after_rb.sql
