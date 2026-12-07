-- Rollback for 529. Restores _settlement_escalation_sweep to its pre-529 live definition (inlined below), drops the dues ledger, the direct payment sweep and the SPEC-17
-- columns. Dropping the ledger discards dues rows; export first if any are open.
CREATE OR REPLACE FUNCTION public._settlement_escalation_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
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

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status IN ('open','disputed')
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
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')), 0) AS outstanding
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

  RETURN v_count;
END;
$function$;
-- 550 hardened this function to search_path = public, pg_temp with ALTER FUNCTION.
-- That is config, not body: CREATE OR REPLACE above writes proconfig from the SET clause
-- of the statement it is given, so restoring the body would reset the hardening and undo
-- 550 on this function. The ALTER below puts the config back and leaves the body exactly as
-- it is. The body is the reversal of the migration this file is for; the ALTER is the
-- restoration of a hardening this file was never meant to reverse.
ALTER FUNCTION public._settlement_escalation_sweep() SET search_path TO 'public', 'pg_temp';

-- restore the 528 definition of owner_resolve_direct_dispute
CREATE OR REPLACE FUNCTION public.owner_resolve_direct_dispute(p_order_id uuid, p_outcome text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  d public.order_direct_payments%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_outcome IS NULL OR p_outcome NOT IN ('confirmed', 'closed_unpaid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OUTCOME');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR d.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  UPDATE public.order_direct_payments
     SET state = p_outcome, resolved_by = auth.uid(), resolved_at = now(),
         confirmed_at = CASE WHEN p_outcome = 'confirmed' THEN now() ELSE confirmed_at END,
         updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, d.merchant_id, 'owner_resolved', jsonb_build_object('outcome', p_outcome));
  RETURN jsonb_build_object('ok', true, 'state', p_outcome);
END;
$function$;
DROP TRIGGER IF EXISTS drivers_guard_cash_warn ON public.drivers;
DROP FUNCTION IF EXISTS public._trg_drivers_guard_cash_warn();
DROP FUNCTION IF EXISTS public._cash_warning_sweep();
DROP TRIGGER IF EXISTS direct_dues_after_delivered ON public.orders;
DROP TRIGGER IF EXISTS direct_dues_after_confirmed ON public.order_direct_payments;
DROP FUNCTION IF EXISTS public._trg_direct_dues_order();
DROP FUNCTION IF EXISTS public._trg_direct_dues_payment();
DROP FUNCTION IF EXISTS public._direct_dues_ensure(uuid);
DROP FUNCTION IF EXISTS public._direct_payment_sweep();
DROP FUNCTION IF EXISTS public.merchant_list_fee_dues(uuid);
DROP FUNCTION IF EXISTS public.owner_resolve_fee_due(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_mark_fee_due_paid(uuid);
DROP TABLE IF EXISTS public.merchant_fee_dues;
ALTER TABLE public.drivers DROP COLUMN IF EXISTS cash_warn_at;
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS settlement_warn_percent;

-- Postcheck: a rollback that resets search_path is not a rollback. Every function
-- this file restores must end with pg_temp in proconfig. It refuses rather than
-- reporting success, so a restore that silently dropped the hardening is visible.
DO $post$
DECLARE
  v_sigs text[] := ARRAY['public._settlement_escalation_sweep()'];
  v_sig  text;
  v_bad  text;
BEGIN
  -- The subject is the signature this file restored, not every routine that
  -- carries its name: another overload can hold a different config, and a
  -- name-wide match refuses this rollback over a function it never touched.
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE EXCEPTION '529 rollback: % is not in the database after the restore', v_sig;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
       WHERE p.oid = to_regprocedure(v_sig)
         AND c LIKE 'search_path=%'
         AND c ~ '^search_path=.*public.*pg_temp$') THEN
      v_bad := concat_ws(', ', v_bad, v_sig);
    END IF;
  END LOOP;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '529 rollback: search_path hardening missing on %', v_bad;
  END IF;
END $post$;
