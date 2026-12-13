-- 1029_payout_currency_grouping.sql
--
-- WHAT THIS IS
--   public.finalize_driver_earnings builds one payout per member by summing that member's unsettled
--   commission rows. It grouped by member only and took min(pc.currency) as the payout currency, so a
--   member holding rows in two currencies was paid one amount in whichever currency sorts first, and
--   every row, in every currency, was marked settled by that single payout. This file groups by
--   (member, currency) and marks only the rows of the currency the settlement was written in.
--
-- WHY IT IS A DEFECT AND NOT A TIDINESS
--   The sum across currencies is not money: it adds a dollar to a pound and calls the result pounds.
--   The rows it marks settled are then unpayable, because the settlement that paid them says it paid
--   something else. Nobody has been hurt by it, and that is the only reason this is a small file:
--   606 makes wallets EGP-only, so every commission row in the database is EGP today and the
--   grouping is a no-op on the data that exists. It stops being a no-op the day a second currency
--   exists, and it would stop silently, in the direction of a member being paid the wrong amount.
--
-- MEASURED, BEFORE AND AFTER, ON POSTGRESQL 16.2
--   Harness: the two tables from 000_baseline, drivers, and the real function body, one driver with
--   three EGP commission rows (net 10.00, 20.00, 30.00).
--     one currency, old body:  settlement 60.00 EGP, 3 rows settled, 1 settlement.
--     one currency, new body:  settlement 60.00 EGP, 3 rows settled, 1 settlement. Identical, which
--                              is the proof that this changes nothing for the data that exists.
--   Adding two USD rows (net 5.00, 7.00):
--     old body: ONE settlement of 72.00 EGP, and the USD rows (12.00) marked settled by it.
--     new body: 60.00 EGP settling the 3 EGP rows, and 12.00 USD settling the 2 USD rows.
--
-- THE GUARD
--   The body is replaced whole, with a drift guard pinned to the prosrc the tree produces: 2822
--   characters, md5 86e71a325a1bb7623a40501e0a3e74f6, measured by applying 000_baseline.sql as a
--   file to a local PostgreSQL 16.2 database (the same file the applier applies, so the stored text
--   is the file's text between the dollar quotes). If the body is anything else, this file refuses
--   rather than replacing a body it has not read. CREATE OR REPLACE resets every attribute the
--   statement does not restate, so SECURITY DEFINER, the search_path pin and the volatility are
--   restated below and re-asserted afterwards, and the ACL is asserted unchanged because CREATE OR
--   REPLACE preserves grants but a reader should not have to know that.
--
-- DEPENDENCIES
--   None declared. 000_baseline creates the function and both tables it reads; no later migration in
--   the tree replaces this body, which is why the pin above is the baseline's.

DO $guard$
DECLARE
  v_md5 text;
  v_def boolean;
  v_cfg text[];
BEGIN
  IF to_regprocedure('public.finalize_driver_earnings(timestamp with time zone)') IS NULL THEN
    RAISE EXCEPTION '1029 aborted: public.finalize_driver_earnings(timestamptz) is missing, so this file is being applied to a database it was not written against';
  END IF;
  SELECT md5(p.prosrc), p.prosecdef, p.proconfig
    INTO v_md5, v_def, v_cfg
    FROM pg_proc p
   WHERE p.oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  IF v_md5 <> '86e71a325a1bb7623a40501e0a3e74f6' THEN
    RAISE EXCEPTION '1029: finalize_driver_earnings body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
  IF NOT v_def THEN
    RAISE EXCEPTION '1029: finalize_driver_earnings is not SECURITY DEFINER, so the body this file pins is not the body it expects';
  END IF;
  IF v_cfg IS NULL OR NOT ('search_path=public, pg_temp' = ANY (v_cfg)) THEN
    RAISE EXCEPTION '1029: finalize_driver_earnings search_path pin is %', COALESCE(v_cfg::text, 'absent');
  END IF;
END
$guard$;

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
           pc.currency                 AS currency
      FROM public.platform_commissions pc
      JOIN public.drivers d ON d.user_id = pc.member_id
     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id, pc.currency
     ORDER BY pc.member_id, pc.currency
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
       AND created_at < p_period_end
       -- The payout this settlement records is the sum for one currency, so only that currency's
       -- rows may be marked settled by it. Without this the first currency's settlement swallows
       -- every other currency's rows and they read as paid.
       AND currency = v_rec.currency;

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

DO $postcheck$
DECLARE
  v_md5 text;
  v_def boolean;
  v_cfg text[];
  v_vol "char";
  v_public_grants int;
BEGIN
  SELECT md5(p.prosrc), p.prosecdef, p.proconfig, p.provolatile
    INTO v_md5, v_def, v_cfg, v_vol
    FROM pg_proc p
   WHERE p.oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  IF v_md5 <> 'cd3ab1766f3454492be2f7672ab58610' THEN
    RAISE EXCEPTION '1029: the replaced body is % - the replacement did not land as written', v_md5;
  END IF;
  IF NOT v_def THEN
    RAISE EXCEPTION '1029: the function lost SECURITY DEFINER in the replacement';
  END IF;
  IF v_cfg IS NULL OR NOT ('search_path=public, pg_temp' = ANY (v_cfg)) THEN
    RAISE EXCEPTION '1029: the function lost its search_path pin in the replacement (%)', COALESCE(v_cfg::text, 'absent');
  END IF;
  IF v_vol <> 'v' THEN
    RAISE EXCEPTION '1029: the function volatility changed to % in the replacement, expected volatile', v_vol;
  END IF;
  SELECT count(*) INTO v_public_grants
    FROM pg_proc p, aclexplode(p.proacl) a
   WHERE p.oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure
     AND a.grantee = 0;
  IF v_public_grants > 0 THEN
    RAISE EXCEPTION '1029: the function now grants % privilege(s) to PUBLIC, which it did not before', v_public_grants;
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.finalize_driver_earnings(timestamp with time zone)', 'EXECUTE') THEN
    RAISE EXCEPTION '1029: authenticated lost EXECUTE on the function, which the replacement should not touch';
  END IF;
END
$postcheck$;
