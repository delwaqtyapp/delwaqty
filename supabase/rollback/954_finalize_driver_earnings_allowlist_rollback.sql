-- Rollback for 954: restore finalize_driver_earnings' baseline body, byte for
-- byte, so the sweep again settles every 'computed' row for the member.
--
-- Postcheck: the restored body's md5 must equal the baseline pin
-- (86e71a325a1bb7623a40501e0a3e74f6, measured against 000_baseline.sql:9129),
-- so a rollback that half-applies fails here instead of reporting success.
--
-- The body this file restores lives in one variable and its md5 is computed from
-- that variable; the file asserts it equals the baseline pin before it writes
-- anything, so a literal that has drifted from the baseline body fails loudly
-- here rather than restoring something else and calling it the baseline.
--
-- Recognising the body it is about to undo: 954's own body is not pinned by a
-- hash typed in this file. A hash typed here is the same defect this migration
-- is fixing one file over - the renumber edited 954's body and left the hash
-- behind, and this guard then refused the body 954 actually installs, which
-- blocks the rollback at the moment it is needed. Instead the guard accepts the
-- baseline body (nothing to undo) or a body that carries what 954 adds and the
-- baseline does not: the v_driver_types allowlist and its two uses. Anything
-- else is refused by name, so a body this file does not recognise is never
-- overwritten.
--
-- CI parses rollback files but does not execute them, so this guard's refusal is
-- not covered by a test. It was exercised by hand on a scratch database: with a
-- third body installed (the 954 body with 'ride' dropped from the allowlist) this
-- file raises `954 rollback: body is <md5> and does not carry the allowlist 954
-- installs` and the migration raises `954: finalize_driver_earnings body is <md5>
-- - neither the pinned baseline body <baseline> nor the body in this file
-- (<derived>)`. Neither wrote anything.
DO $rb$
DECLARE
  v_baseline constant text := '86e71a325a1bb7623a40501e0a3e74f6';
  v_oid      constant oid  := 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  v_body     text := $body$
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
  v_expected text;
  v_live     text;
  v_live_body text;
BEGIN
  v_expected := md5(v_body);
  IF v_expected IS DISTINCT FROM v_baseline THEN
    RAISE EXCEPTION '954 rollback: the body in this file is %, not the baseline body % - this file cannot restore what it claims',
      v_expected, v_baseline;
  END IF;

  SELECT md5(prosrc), prosrc INTO v_live, v_live_body FROM pg_proc WHERE oid = v_oid;
  IF v_live IS NULL THEN
    RAISE EXCEPTION '954 rollback: finalize_driver_earnings is missing';
  END IF;

  IF v_live = v_baseline THEN
    RAISE NOTICE '954 rollback: already the baseline body, nothing to undo';
    RETURN;
  END IF;

  IF v_live_body NOT LIKE '%v_driver_types constant text[] := ARRAY[''order_driver'', ''ride'']%'
     OR (SELECT count(*) FROM regexp_matches(v_live_body, 'reference_type = ANY\(v_driver_types\)', 'g')) <> 2 THEN
    RAISE EXCEPTION '954 rollback: body is % and does not carry the allowlist 954 installs - neither 954''s body nor the baseline; review by hand', v_live;
  END IF;

  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS %L$ddl$, v_body);

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = v_oid;
  IF v_live IS DISTINCT FROM v_baseline THEN
    RAISE EXCEPTION '954 rollback postcheck: body is % - expected the baseline body %', v_live, v_baseline;
  END IF;

  RAISE NOTICE '954 rollback: baseline body restored (%)', v_baseline;
END
$rb$;
