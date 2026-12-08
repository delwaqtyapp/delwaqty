-- 1209: Delivery remittance window 2 hours + 1-hour extension (Elsayed's rule).
-- Elsayed's rule: 2-hour window, merchant extends by agreement (decided 2-3 Dec 2026, confirmed by him 22:58 EET 8 Dec 2026).
-- plus one 1-hour extension by merchant agreement.
-- Confirms the 749 fixed 2h window and the 1-hour extension step (no numeric change from 749).
-- This migration does NOT edit 749 (pinned by sha256); it patches the live
-- _record_order_settlement function and redefines the two extension
-- functions with CREATE OR REPLACE.
-- The request/grant flow is unchanged (captain requests once per Cairo day;
-- merchant grants against a pending request). The amounts are unchanged from 749 (2h window, 1h extension).

-- ---------------------------------------------------------------------------
-- 1) _record_order_settlement: stays 2h (goods leg due_at).
-- Same text-patch pattern as 749: verify each anchor appears exactly once,
-- replace, verify the new marker is present. Fails loudly on body drift.
-- No numeric change from 749: the window stays 2h per Elsayed's rule.
-- ---------------------------------------------------------------------------
DO $p_1209$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        v_due_hours := 2;$q$;
  v_r1 constant text := $q$        -- 1209: 2h remittance window (Elsayed's rule, confirmed 22:58 EET 8 Dec 2026; confirms 749 2h).
        v_due_hours := 2;$q$;
  v_a2 constant text := $q$COALESCE(o.cash_collected_at, now()) + interval '2 hours'$q$;
  v_r2 constant text := $q$COALESCE(o.cash_collected_at, now()) + interval '2 hours'$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('749: fixed 2h remittance window' in v_def) = 0 THEN
    RAISE EXCEPTION '1209: _record_order_settlement does not carry the 749 2h patch (749 not applied?)';
  END IF;
  IF position('1209: 2h remittance window' in v_def) > 0 THEN
    RAISE NOTICE '1209: _record_order_settlement already confirmed at 2h';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '1209: _record_order_settlement is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1209: _record_order_settlement anchor A1 (v_due_hours := 2) not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1209: _record_order_settlement anchor A2 (interval 2 hours) not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_new;
  IF position('1209: 2h remittance window' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1209: _record_order_settlement patch did not stick';
  END IF;
END;
$p_1209$;

-- ---------------------------------------------------------------------------
-- 2) Extension: stays 1 hour (both the request proposal and the grant).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.driver_request_remittance_extension(p_obligation_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE; v_d uuid; v_m_user uuid; v_proposed timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.due_at <= now() THEN RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OVERDUE'); END IF;
  IF EXISTS (SELECT 1 FROM public.driver_remittance_extensions
              WHERE driver_id = v_d
                AND (requested_at AT TIME ZONE 'Africa/Cairo')::date = (now() AT TIME ZONE 'Africa/Cairo')::date) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'EXTENSION_ALREADY_REQUESTED_TODAY');
  END IF;
  -- The request moves NOTHING. due_at changes only when the merchant grants.
  v_proposed := ob.due_at + interval '1 hour';
  INSERT INTO public.driver_remittance_extensions (driver_id, obligation_id, requested_at)
  VALUES (v_d, p_obligation_id, now());
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = ob.merchant_id;
  IF v_m_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_m_user, 'الكابتن طلب تمديد المهلة ساعة',
            'الكابتن طلب تمديد المهلة ساعة — الميعاد الحالي ' || to_char(ob.due_at AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI'),
            'remittance_extension_request',
            jsonb_build_object('obligation_id', p_obligation_id, 'current_due_at', ob.due_at, 'proposed_due_at', v_proposed),
            'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'requested', true, 'due_at', ob.due_at, 'proposed_due_at', v_proposed);
END;
$function$;

-- The merchant's answer. 1 hour per grant, only against a pending request,
-- only while the obligation is open and not yet overdue.
CREATE OR REPLACE FUNCTION public.merchant_grant_remittance_extension(p_obligation_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE; v_m uuid; v_req public.driver_remittance_extensions%ROWTYPE;
        v_new timestamptz; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.merchant_id IS DISTINCT FROM v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT * INTO v_req FROM public.driver_remittance_extensions
   WHERE obligation_id = p_obligation_id AND granted_at IS NULL
   ORDER BY requested_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_PENDING_REQUEST'); END IF;
  IF ob.due_at <= now() THEN RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OVERDUE'); END IF;
  v_new := ob.due_at + interval '1 hour';
  UPDATE public.driver_obligations SET due_at = v_new, updated_at = now() WHERE id = p_obligation_id;
  UPDATE public.driver_remittance_extensions SET granted_at = now(), new_due_at = v_new WHERE id = v_req.id;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  IF v_d_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_d_user, 'المحل وافق على التمديد',
            'المحل مدّد المهلة ساعة — الميعاد الجديد ' || to_char(v_new AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI'),
            'remittance_extension_granted',
            jsonb_build_object('obligation_id', p_obligation_id, 'new_due_at', v_new), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'new_due_at', v_new);
END;
$function$;
