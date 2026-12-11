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

-- ── restore: 830's suspension branch, whole ────────────────────────────────
-- 914 re-emits public._settlement_escalation_sweep() to require an ops complaint
-- before the suspension branch fires, so the rollback has to put 830's body
-- back. It is written out here rather than inside the guarded block above
-- because a function body cannot be written inside plpgsql without quoting it as
-- a string, and a quoted copy of 830 rots silently the first time anyone
-- reindents it. It sits AFTER the guards on purpose: a refused rollback raises
-- before reaching this statement, and scripts/run_rollback.sh stops on error, so
-- nothing is restored on a refusal.
--
-- This is 830:81's body verbatim, with no edits.
CREATE OR REPLACE FUNCTION public._settlement_escalation_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  ob RECORD;
  v_count integer := 0;
  v_driver RECORD;
  v_amount numeric;
  v_days integer;
BEGIN
  PERFORM set_config('app.escalation_rpc', 'true', true);
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  -- 1) Overdue individual obligations -> ops complaint (unchanged behavior)
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.owed_to = 'platform'
       AND o.escalated_at IS NULL
       AND o.due_at + make_interval(hours => COALESCE(v_cfg.settlement_escalation_hours, 24)) < now()
  LOOP
    INSERT INTO public.complaints
      (order_id, ride_id, complainant_id, respondent_id, reporter_id,
       complaint_type, category, subject, description, status, priority)
    VALUES
      (ob.order_id, ob.ride_id, ob.driver_uid, ob.driver_uid, ob.driver_uid,
       'driver', 'settlement_overdue',
       'مديونية كاش متأخرة',
       'الكابتن متأخر عن توريد ' || ob.amount::text || ' ' || ob.currency ||
         ' (نوع: ' || ob.kind || '، مستحق لـ ' || ob.owed_to || ') منذ ' ||
         ob.due_at::date::text || '.',
       'pending', 'high');
    UPDATE public.driver_obligations SET escalated_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- 1b) Early cash warning (SPEC-17) lives in _cash_warning_sweep() so it can also run alone.
  v_count := v_count + public._cash_warning_sweep();

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status IN ('open','disputed')
       AND o.owed_to = 'platform'
     GROUP BY o.driver_id, d.user_id
    HAVING sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) > v_amount
  LOOP
    -- Skip if already suspended for settlement and still within the window
    IF EXISTS (
      SELECT 1 FROM public.drivers d
      WHERE d.id = v_driver.driver_id
        AND d.settlement_suspended_until IS NOT NULL
        AND d.settlement_suspended_until > now()
    ) THEN
      CONTINUE;
    END IF;

    UPDATE public.drivers
       SET settlement_suspended_until = now() + make_interval(days => v_days),
           is_online = false
     WHERE id = v_driver.driver_id;
    UPDATE public.users
       SET account_status = 'suspended'
     WHERE id = v_driver.driver_uid
       AND account_status = 'active';

    INSERT INTO public.notifications (user_id, title, body, type, data, priority)
    VALUES (
      v_driver.driver_uid,
      'إيقاف مؤقت لمدة ' || v_days || ' أيام',
      'تم إيقاف حسابك ' || v_days || ' أيام لأن المديونية غير الموردة تجاوزت ' ||
        v_amount::text || ' جنيه. الإجمالي القائم: ' ||
        COALESCE(v_driver.outstanding,0)::text || ' جنيه. قم بالتوريد لاستعادة حسابك.',
      'settlement_suspension',
      jsonb_build_object('driver_id', v_driver.driver_id,
                         'outstanding', v_driver.outstanding,
                         'suspended_days', v_days),
      'high');
    v_count := v_count + 1;

    -- Ops audit trail (kept from previous behavior)
    IF NOT EXISTS (
      SELECT 1 FROM public.complaints c
       WHERE c.respondent_id = v_driver.driver_uid
         AND c.category = 'settlement_suspension_review'
         AND c.status IN ('pending','investigating','escalated','open')
    ) THEN
      INSERT INTO public.complaints
        (complainant_id, respondent_id, reporter_id, complaint_type, category,
         subject, description, status, priority)
      VALUES
        (v_driver.driver_uid, v_driver.driver_uid, v_driver.driver_uid,
         'driver', 'settlement_suspension_review',
         'إيقاف كابتن لتجاوز حد التسوية',
         'تم إيقاف الكابتن ' || v_days || ' أيام: مديونية غير موردة ' ||
           COALESCE(v_driver.outstanding,0)::text || ' جنيه (الحد: ' || v_amount::text || ').',
         'pending', 'urgent');
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- 3) Reactivate drivers whose suspension expired and balance is back in limit.
  --    If still over the limit at expiry, extend the suspension another window.
  FOR v_driver IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.settlement_suspended_until,
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'), 0) AS outstanding
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
  LOOP
    IF v_driver.outstanding > v_amount THEN
      UPDATE public.drivers
         SET settlement_suspended_until = now() + make_interval(days => v_days)
       WHERE id = v_driver.driver_id;
      v_count := v_count + 1;
    ELSE
      UPDATE public.drivers SET settlement_suspended_until = NULL WHERE id = v_driver.driver_id;
      -- Do not revive a user suspended by ops for a different reason.
      UPDATE public.users
         SET account_status = 'active'
       WHERE id = v_driver.driver_uid
         AND account_status = 'suspended'
         AND NOT EXISTS (
           SELECT 1 FROM public.sanctions s
            WHERE s.target_user_id = v_driver.driver_uid
              AND s.is_active);
      INSERT INTO public.notifications (user_id, title, body, type, data, priority)
      VALUES (
        v_driver.driver_uid,
        'تمت استعادة حسابك',
        'انتهت فترة الإيقاف ومديونيتك الحالية ' || v_driver.outstanding::text ||
          ' جنيه ضمن الحد المسموح. يمكنك استقبال الطلبات من جديد.',
        'settlement_reactivation',
        jsonb_build_object('driver_id', v_driver.driver_id,
                           'outstanding', v_driver.outstanding),
        'high');
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- 4) Direct payments: a customer-marked transfer the merchant has not answered inside the
  --    window becomes a dispute for the owner (owner decision 2026-11-30).
  v_count := v_count + public._direct_payment_sweep();

  RETURN v_count;
END;
$function$
;
