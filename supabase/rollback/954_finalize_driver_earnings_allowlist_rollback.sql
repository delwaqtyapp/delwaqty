-- Rollback for 954: restore finalize_driver_earnings' baseline body, byte for
-- byte, so the sweep again settles every 'computed' row for the member.
--
-- Both bodies live in this file and both pins are computed from those literals
-- at apply time, so there is no hash typed in by hand that a later edit can leave
-- behind.
--
--   v_restore    the baseline body this file writes back. Asserted equal to the
--                baseline pin (86e71a325a1bb7623a40501e0a3e74f6, measured against
--                000_baseline.sql:9129) before anything is written, so a literal
--                that has drifted from the baseline fails here instead of
--                restoring something else and calling it the baseline.
--   v_installed  the exact body 954 installs. The live body must equal it, hash
--                for hash, or this file refuses.
--
-- Exact, not by pattern. An earlier draft accepted any body carrying the
-- v_driver_types allowlist, which is a marker: a later migration that re-emitted
-- the body and kept those lines would have been accepted, and the rollback would
-- have replaced a body it was never written for while reporting success. On a
-- money function that is worse than having no rollback. The refusal below names
-- the hash it found and both hashes it expected, so the operator knows what is
-- installed rather than what the file hoped for.
--
-- If v_installed ever drifts from the body in the migration file, this rollback
-- refuses. That is the safe direction: it cannot silently undo something else,
-- and the message says which hash it found.
--
-- Postcheck: the restored body's md5 must equal the baseline pin, so a rollback
-- that half-applies fails here instead of reporting success.
DO $rb$
DECLARE
  v_baseline  constant text := '86e71a325a1bb7623a40501e0a3e74f6';
  v_oid       constant oid  := 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  v_restore   text := $body$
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
$body$;
  v_installed text := $body2$
DECLARE
  v_uid       uuid := auth.uid();
  v_settlement_id uuid;
  v_drivers   int := 0;
  v_commissions int := 0;
  v_rec       record;
  -- 954: the only reference types that are driver earnings. 'order' and
  -- 'pos_sale' are merchant money, 'service_booking' is a provider leg.
  v_driver_types constant text[] := ARRAY['order_driver', 'ride'];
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
       AND pc.reference_type = ANY(v_driver_types)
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
       AND created_at < p_period_end
       AND reference_type = ANY(v_driver_types);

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
$body2$;
  v_md5_restore   text;
  v_md5_installed text;
  v_live      text;
BEGIN
  v_md5_restore   := md5(v_restore);
  v_md5_installed := md5(v_installed);

  IF v_md5_restore IS DISTINCT FROM v_baseline THEN
    RAISE EXCEPTION '954 rollback: the body this file restores is %, not the baseline body % - this file cannot restore what it claims', v_md5_restore, v_baseline;
  END IF;

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = v_oid;
  IF v_live IS NULL THEN
    RAISE EXCEPTION '954 rollback: finalize_driver_earnings is missing';
  END IF;

  IF v_live = v_baseline THEN
    RAISE NOTICE '954 rollback: already the baseline body, nothing to undo';
    RETURN;
  END IF;

  IF v_live IS DISTINCT FROM v_md5_installed THEN
    RAISE EXCEPTION '954 rollback: the installed body is %, which is neither the baseline body % nor the body 954 installs (%) - something changed finalize_driver_earnings after 954. Nothing was changed by this attempt.', v_live, v_baseline, v_md5_installed;
  END IF;

  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS %L$ddl$, v_restore);

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = v_oid;
  IF v_live IS DISTINCT FROM v_baseline THEN
    RAISE EXCEPTION '954 rollback postcheck: body is % - expected the baseline body %', v_live, v_baseline;
  END IF;

  RAISE NOTICE '954 rollback: baseline body restored (%)', v_baseline;
END
$rb$;
