-- 954: finalize_driver_earnings settles driver earnings and nothing else.
--
-- The defect. The payout SELECT and the settling UPDATE both filtered on
-- member_id, status and settlement_id and on no reference type at all. A member
-- who has a drivers row and also owns a merchant carries merchant 'order' rows
-- and 'pos_sale' rows under his member_id, because those writers post the
-- merchant owner (000_baseline:14782, 693:231, 837:432). One payout run then
-- added the net_amount of those rows to his captain payout and marked them
-- settled, and 'settled' is read everywhere as commission collected. So the run
-- paid out money the platform never held and booked a receivable as paid.
--
-- 616 already knew: it writes direct-order rows as 'settled' at insert so this
-- sweep cannot see them (616:213-217 says so). That is a workaround around a
-- wrong sweep. The workaround stays untouched here; the sweep is what was wrong.
--
-- The fix is an ALLOWLIST, not a denylist. The sweep may touch the two
-- reference types that are driver earnings: 'order_driver' (the driver leg of a
-- delivery) and 'ride' (the driver leg of an order delivered through a ride,
-- 594:3-5). 'order' and 'pos_sale' are merchant money; 'service_booking' is a
-- provider leg (000_baseline:18447 posts v_provider_uid). A denylist would have
-- to be edited every time a reference type is added, and nothing fails when
-- somebody forgets.
--
-- Method: full-body CREATE OR REPLACE with a drift guard, per CONTRIBUTING.
--
-- The pin is DERIVED, not typed. This file used to carry the md5 of its own new
-- body as a constant, and renumbering 918 to 954 edited a comment inside that
-- body and left the constant behind: the guard then rejected the very body this
-- file installs, so a reapply failed and so did the rollback, which is to say
-- the guard blocked the only two operations anyone reaches for. The body now
-- lives in one variable, its md5 is computed from that variable at apply time,
-- and the DDL is built from the same variable, so the value the guard accepts
-- and the text that gets installed cannot drift apart. The postcheck below
-- compares the installed body to the same value, which catches a quoting
-- mistake in the DDL rather than assuming there is none.
--
-- The one constant left is the baseline body's md5 (86e71a325a1bb7623a40501e0a3e74f6,
-- measured against the body in 000_baseline.sql:9129), which cannot drift: that
-- file does not change. The guard accepts that body or this file's own body, so
-- a re-run is a no-op and a body that moved since is refused instead of
-- silently overwritten.
--
-- Rollback: supabase/rollback/954_finalize_driver_earnings_allowlist_rollback.sql
-- restores the baseline body byte for byte and postchecks its md5.
-- Test: supabase/tests/954_finalize_driver_earnings_allowlist_test.sql. Red on
-- the baseline body, green on this one.
DO $mig$
DECLARE
  -- 000_baseline.sql:9129, the body this migration starts from.
  v_baseline constant text := '86e71a325a1bb7623a40501e0a3e74f6';
  v_oid      constant oid  := 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  v_body     text := $body$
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
$body$;
  v_expected text;
  v_live     text;
BEGIN
  v_expected := md5(v_body);

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = v_oid;
  IF v_live IS NULL THEN
    RAISE EXCEPTION '954: finalize_driver_earnings is missing';
  END IF;
  IF v_live NOT IN (v_baseline, v_expected) THEN
    RAISE EXCEPTION '954: finalize_driver_earnings body is % - neither the pinned baseline body % nor the body in this file (%). Re-pin against the current body before replacing it.',
      v_live, v_baseline, v_expected;
  END IF;

  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS %L$ddl$, v_body);

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = v_oid;
  IF v_live IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION '954 postcheck: the installed body is %, not the body in this file (%)', v_live, v_expected;
  END IF;

  RAISE NOTICE '954: finalize_driver_earnings installed, body md5 %', v_expected;
END
$mig$;
