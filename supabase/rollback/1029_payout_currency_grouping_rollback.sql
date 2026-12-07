-- Rollback of 1029_payout_currency_grouping.
--
-- Puts the baseline body back, so the payout is grouped by member only and takes min(pc.currency)
-- again. That body is the defect this migration fixes, and restoring it is what a rollback is: the
-- rollback is not a fix, it is a return to the state the migration left.
--
-- It refuses if the body it finds is not the one 1029 installed, because restoring the old body over
-- a body nobody has read would silently discard whatever that body did. Refusing here is safe in a
-- way it is not for a data-dropping rollback: nothing is lost, the operator just needs to look.
--
-- Nothing is destroyed by this rollback. No row is deleted, no column dropped, no settlement
-- rewritten; the function goes back to computing a payout the way it did before. A payout already
-- written by the new grouping stays as it was written, which is correct: settlements are records of
-- money that moved and a rollback of a function does not un-pay anybody.

DO $rollback$
DECLARE
  v_md5 text;
BEGIN
  IF to_regprocedure('public.finalize_driver_earnings(timestamp with time zone)') IS NULL THEN
    RAISE NOTICE '1029 rolled back: public.finalize_driver_earnings(timestamptz) is absent, nothing to do';
    RETURN;
  END IF;
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  IF v_md5 <> 'cd3ab1766f3454492be2f7672ab58610' THEN
    RAISE EXCEPTION '1029 rollback refused: finalize_driver_earnings body is %, not the body 1029 installed (%). Restoring the old body over a body nobody has read would discard whatever that body does. Read the current body, decide, and re-pin this rollback before running it.', v_md5, 'cd3ab1766f3454492be2f7672ab58610';
  END IF;

  CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
   RETURNS jsonb
   LANGUAGE plpgsql
   SECURITY DEFINER
   SET search_path TO 'public', 'pg_temp'
  AS $function$
DECLARE
  v_uid       uuid := auth.uid();
  v_settlement_id uuid;
  v_drivers   int := 0;
  v_commissions int := 0;
  v_rec       record;
BEGIN
  -- A NULL uid is the trusted system path (service_role / pg_cron). anon is
  -- blocked outright by the REVOKE ... FROM anon grant on this function. An
  -- authenticated (non-null uid) caller must hold owner or SETTLE.
  IF v_uid IS NOT NULL
     AND NOT (public._is_owner_uid(v_uid) OR public.has_permission('SETTLE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_period_end IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PERIOD');
  END IF;

  -- Serialize: a second overlapping run (Owner UI + cron, or two SETTLE admins)
  -- blocks until the first commits, then sees settlement_id already set on the
  -- commissions and finds nothing left to finalize. This removes the race where
  -- two runs each INSERT a payout for the same unlinked commissions -> double pay.
  PERFORM pg_advisory_xact_lock(hashtext('delwaqty_finalize_driver_earnings'));

  FOR v_rec IN
    SELECT pc.member_id AS driver_uid,
           d.id        AS driver_id,
           d.user_id,
           SUM(pc.net_amount)::numeric AS payout_total,
           min(pc.currency)            AS currency
      FROM public.platform_commissions pc
      JOIN public.drivers d ON d.user_id = pc.member_id
     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id
     ORDER BY pc.member_id
  LOOP
    IF v_rec.payout_total <= 0 THEN
      CONTINUE;
    END IF;

    INSERT INTO public.platform_settlements
      (admin_id, member_id, payout_type, amount, currency, payment_method,
       reference, status, message)
    VALUES
      (v_uid, v_rec.driver_uid, 'driver', v_rec.payout_total,
       COALESCE(v_rec.currency, 'EGP'), 'bank_transfer',
       'driver-settlement', 'pending',
       'Driver earnings payout (period ends ' || p_period_end::text || ')')
    RETURNING id INTO v_settlement_id;

    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end;

    v_drivers := v_drivers + 1;
    v_commissions := v_commissions + (
      SELECT count(*) FROM public.platform_commissions
       WHERE settlement_id = v_settlement_id
    );
  END LOOP;

  RETURN jsonb_build_object(
    'ok', true,
    'reason', CASE WHEN v_drivers = 0 THEN 'NO_PENDING' ELSE 'OK' END,
    'period_end', p_period_end,
    'drivers', v_drivers,
    'commissions', v_commissions
  );
END;
$function$
  ;

  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  IF v_md5 <> '86e71a325a1bb7623a40501e0a3e74f6' THEN
    RAISE EXCEPTION '1029 rollback: the restored body is %, expected the baseline body %', v_md5, '86e71a325a1bb7623a40501e0a3e74f6';
  END IF;
  RAISE NOTICE '1029 rolled back: finalize_driver_earnings is back to the baseline body (payout grouped by member only, min(currency))';
END
$rollback$;
