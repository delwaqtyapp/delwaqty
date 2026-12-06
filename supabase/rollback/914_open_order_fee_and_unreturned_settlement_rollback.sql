-- Rollback for 914_open_order_fee_and_unreturned_settlement.sql
--
-- Restores the captain ledger's kind list to 749's five values and drops the
-- four functions 914 adds. One DO block, restore first and drop last, no
-- BEGIN/COMMIT: run it through scripts/run_rollback.sh, which is the only
-- supported path, because plain psql prints a guard's error and keeps going.
--
-- It refuses, and changes nothing, if either of the two kinds is already on a
-- ledger row. Removing a kind from a check constraint while a row carries it
-- fails at the constraint - which after a partial restore is the wrong place to
-- find out, and leaves the tree in a state neither the old nor the new file
-- describes. A row on the ledger means the rule has already moved money on a
-- live order, and the way back from that is a reversal, not a rollback.
--
-- It also restores driver_obligations' kind list to 749's three values, and it
-- refuses if any obligation row carries 'unreturned_debt' or if the guarantee
-- pool ledger holds a row. Those are money already moved under this file's
-- rules, and the way back from money moved is a repayment or an adjustment, not
-- a rollback that drops the row it landed on.
--
-- On reversal: admin_reverse_open_order_fee appends a row of a guarded kind and
-- keeps the original debit, so a reversed, net-zero fee still blocks this
-- rollback. Reversal restores the captain's balance; it does not restore the
-- rollback's prerequisite, and nothing here pretends otherwise. Reconciling fee
-- rows for removal of the kinds is a deliberate audit-preserving step - copy the
-- rows to an archive, prove the net is zero, delete both, then roll back - and it
-- is not provided as a bypass here.
--
-- It does not undo the merchant's 'guarantee_payout' credits, and cannot: 749
-- posts that kind too, on its own path. A row 914 wrote is indistinguishable
-- from one 749 wrote, so refusing on it would refuse a rollback for a reason
-- the rollback did not cause.
--
-- The postcheck proves the PRE-state came back: the five kinds and no more, and
-- the functions gone. It does not assert some desired end state.

DO $rb914$
DECLARE
  v_con text;
  v_def text;
  v_n bigint;
BEGIN
  -- ── guard: nothing on the ledger uses the kinds this file removes ────────
  SELECT count(*) INTO v_n FROM public.driver_commission_ledger
   WHERE kind IN ('open_order_fee', 'open_order_fee_reversal', 'unreturned_debt_paid');
  IF v_n > 0 THEN
    RAISE EXCEPTION '914 rollback refused: % captain ledger row(s) already use open_order_fee/open_order_fee_reversal/unreturned_debt_paid. Nothing has been changed. Reversal appends a row of a guarded kind and keeps the original debit, so a net-zero fee still blocks this rollback: reconciling those rows for removal of the kinds is an audit-preserving step (archive, prove the net is zero, delete both), not something this file does for you.', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_obligations WHERE kind = 'unreturned_debt';
  IF v_n > 0 THEN
    RAISE EXCEPTION '914 rollback refused: % obligation row(s) carry unreturned_debt. The captain repays them (captain_repay_unreturned_debt) before this file can come back out.', v_n;
  END IF;
  IF to_regclass('public.platform_guarantee_pool_ledger') IS NOT NULL THEN
    SELECT count(*) INTO v_n FROM public.platform_guarantee_pool_ledger;
    IF v_n > 0 THEN
      RAISE EXCEPTION '914 rollback refused: % guarantee pool ledger row(s) exist. Dropping the pool would delete the record of money the platform advanced.', v_n;
    END IF;
  END IF;

  -- ── restore: 749's list, whole ───────────────────────────────────────────
  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.driver_commission_ledger'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%open_order_fee_reversal%';
  IF v_con IS NULL THEN
    RAISE EXCEPTION '914 rollback: the kind constraint carrying open_order_fee_reversal is not on driver_commission_ledger. Nothing has been changed.';
  END IF;
  EXECUTE format('ALTER TABLE public.driver_commission_ledger DROP CONSTRAINT %I', v_con);
  ALTER TABLE public.driver_commission_ledger
    ADD CONSTRAINT driver_commission_ledger_kind_check
    CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'commission_reversal'::text,
                             'adjust'::text, 'trip_start_no_scan_penalty'::text]));

  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.driver_obligations'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%unreturned_debt%';
  IF v_con IS NULL THEN
    RAISE EXCEPTION '914 rollback: the obligation kind constraint carrying unreturned_debt is not on driver_obligations. Nothing has been changed.';
  END IF;
  EXECUTE format('ALTER TABLE public.driver_obligations DROP CONSTRAINT %I', v_con);
  ALTER TABLE public.driver_obligations
    ADD CONSTRAINT driver_obligations_kind_check
    CHECK (kind = ANY (ARRAY['goods'::text, 'commission'::text, 'reversal'::text]));

  -- ── drop last ────────────────────────────────────────────────────────────
  DROP FUNCTION IF EXISTS public.captain_repay_unreturned_debt(uuid);
  DROP FUNCTION IF EXISTS public.admin_settle_unreturned_order(uuid, text);
  DROP FUNCTION IF EXISTS public.admin_reverse_open_order_fee(uuid, text);
  DROP FUNCTION IF EXISTS public.admin_charge_open_order_fee(uuid, text);
  DROP FUNCTION IF EXISTS public._captain_open_order_fee(uuid, uuid, uuid, text);
  DROP FUNCTION IF EXISTS public._platform_guarantee_pool_post(text, uuid, numeric, text, uuid);
  DROP TABLE IF EXISTS public.platform_guarantee_pool_ledger;
  DROP TABLE IF EXISTS public.platform_guarantee_pool;

  -- ── postcheck: the pre-state, read back from the catalogue ───────────────
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid = 'public.driver_commission_ledger'::regclass
     AND conname = 'driver_commission_ledger_kind_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '914 rollback postcheck: the kind constraint is missing';
  END IF;
  IF position('open_order_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '914 rollback postcheck: a kind this file added survived: %', v_def;
  END IF;
  IF position('trip_start_no_scan_penalty' in v_def) = 0
     OR position('commission_reversal' in v_def) = 0 THEN
    RAISE EXCEPTION '914 rollback postcheck: 749''s list did not come back whole: %', v_def;
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid = 'public.driver_obligations'::regclass
     AND conname = 'driver_obligations_kind_check';
  IF v_def IS NULL OR position('unreturned_debt' in v_def) > 0 THEN
    RAISE EXCEPTION '914 rollback postcheck: the obligation kind list did not come back: %', v_def;
  END IF;
  IF position('''goods''' in v_def) = 0 OR position('''commission''' in v_def) = 0
     OR position('''reversal''' in v_def) = 0 THEN
    RAISE EXCEPTION '914 rollback postcheck: 749''s obligation kinds are not all back: %', v_def;
  END IF;
  IF to_regclass('public.platform_guarantee_pool') IS NOT NULL
     OR to_regclass('public.platform_guarantee_pool_ledger') IS NOT NULL THEN
    RAISE EXCEPTION '914 rollback postcheck: the guarantee pool survived the drop';
  END IF;
  IF to_regprocedure('public._captain_open_order_fee(uuid,uuid,uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_charge_open_order_fee(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_reverse_open_order_fee(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_settle_unreturned_order(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.captain_repay_unreturned_debt(uuid)') IS NOT NULL
     OR to_regprocedure('public._platform_guarantee_pool_post(text,uuid,numeric,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '914 rollback postcheck: a function survived the drop';
  END IF;
END $rb914$;
