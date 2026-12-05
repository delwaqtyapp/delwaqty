-- Rollback of 819.
--   1. restores the pre-819 finalize_driver_earnings body verbatim (baseline).
--      NOTE: if 817 was applied before 819, its payout-path exclusion lived inside the body 819
--      replaced. After this rollback, re-apply 817 (it is idempotent and will re-anchor on the
--      restored body) or the payout run will pay cash delivery fees again.
--   2. drops mark_settlement_paid and the payout-system delete guard.
--   3. deletes the sentinel users row only when nothing references it, and raises otherwise.
--   4. narrows the status check back to four values, and refuses if any settlement is 'paid':
--      a rollback must not silently make a completed transfer look unfinished.
DO $r0$
BEGIN
  IF EXISTS (SELECT 1 FROM public.platform_settlements WHERE status = 'paid') THEN
    RAISE EXCEPTION '819 rollback: % settlement(s) are paid; decide what happens to those transfers before rolling back',
      (SELECT count(*) FROM public.platform_settlements WHERE status = 'paid');
  END IF;
  IF EXISTS (SELECT 1 FROM public.platform_settlements WHERE admin_id = public._payout_system_uid()) THEN
    RAISE EXCEPTION '819 rollback: settlements still reference the payout system actor';
  END IF;
END $r0$;

-- 5. removes the sentinel exclusion from the seven admin surfaces BEFORE the helper function is
--    dropped, so no admin surface is left calling a function that no longer exists. Same anchors,
--    reversed: each patched text must be present exactly as often as it was written.
DO $r5$
DECLARE
  r record;
  v_def text;
  v_hits int;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.admin_list_users', 'AND u.id <> public._payout_system_uid() AND public._admin_member_scope(u.id)', 'AND public._admin_member_scope(u.id)', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 'count(*) FROM public.users u WHERE ', 3),
    ('public.admin_dashboard_metrics', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr WHERE ', 'count(*) FROM public.users WHERE ', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr)', 'count(*) FROM public.users)', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 'COUNT(*) FROM public.users WHERE ', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u)', 'COUNT(*) FROM public.users)', 1),
    ('public.platform_kpi_summary', 'count(*) FROM (SELECT * FROM users WHERE id <> public._payout_system_uid()) u WHERE ', 'count(*) FROM users u WHERE ', 13),
    ('public.admin_broadcast_notification', $q$  FROM public.users u
  WHERE u.id <> public._payout_system_uid()
    AND (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, $q$  FROM public.users u
  WHERE (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, 1),
    ('public.list_members', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, '   WHERE (p_search IS NULL', 1),
    ('public.member_ops_list', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, '   WHERE (p_search IS NULL', 1)
  ) AS t(fn, old_txt, new_txt, want)
  LOOP
    v_def := pg_get_functiondef(r.fn::regprocedure);
    IF position(r.old_txt in v_def) = 0 THEN
      CONTINUE;  -- not patched, nothing to undo
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, r.old_txt, ''))) / length(r.old_txt);
    IF v_hits <> r.want THEN
      RAISE EXCEPTION '819 rollback: % patched anchor found % times, expected %', r.fn, v_hits, r.want;
    END IF;
    EXECUTE replace(v_def, r.old_txt, r.new_txt);
  END LOOP;
END $r5$;
DROP TRIGGER IF EXISTS users_protect_payout_system ON public.users;
DROP FUNCTION IF EXISTS public._protect_payout_system_user();

DELETE FROM public.users WHERE id = public._payout_system_uid();
DROP FUNCTION IF EXISTS public._payout_system_uid();

DROP FUNCTION IF EXISTS public.mark_settlement_paid(uuid, text);

ALTER TABLE public.platform_settlements DROP CONSTRAINT IF EXISTS platform_settlements_paid_by_fkey;
ALTER TABLE public.platform_settlements DROP COLUMN IF EXISTS paid_by;
ALTER TABLE public.platform_settlements DROP COLUMN IF EXISTS paid_at;
ALTER TABLE public.platform_settlements DROP COLUMN IF EXISTS transfer_reference;
ALTER TABLE public.platform_settlements DROP CONSTRAINT IF EXISTS platform_settlements_status_check;
ALTER TABLE public.platform_settlements ADD CONSTRAINT platform_settlements_status_check
  CHECK (status = ANY (ARRAY['pending'::text, 'under_review'::text, 'approved'::text, 'rejected'::text]));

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
  IF v_uid IS NOT NULL
     AND NOT (public._is_owner_uid(v_uid) OR public.has_permission('SETTLE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_period_end IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PERIOD');
  END IF;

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
$function$;
