-- 529: merchant <-> driver dues for direct transfers, the confirmation-timeout sweep and the
-- SPEC-17 early cash warning. Needs 528.
-- Owner decisions (2026-11-30), netting option B: the platform keeps crediting the driver exactly
-- as today (driver_earnings untouched, no edit to the settlement functions). On a direct-pay order
-- the MERCHANT owes the PLATFORM the full delivery fee (driver credit + commission), one due per
-- order, settled monthly: the merchant marks it paid and the owner confirms or resolves it; no merchant answer inside the window -> dispute for the
-- owner; platform commission settles monthly under the existing rules (nothing here moves it).
-- This file replaces _settlement_escalation_sweep with its LIVE definition plus block 1b and the
-- call to the direct payment sweep. Pre-image md5s are in the PR.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS settlement_warn_percent numeric NOT NULL DEFAULT 80
    CHECK (settlement_warn_percent BETWEEN 10 AND 100);
ALTER TABLE public.drivers ADD COLUMN IF NOT EXISTS cash_warn_at timestamptz;

CREATE TABLE IF NOT EXISTS public.merchant_fee_dues (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  amount numeric NOT NULL CHECK (amount > 0),
  currency text NOT NULL DEFAULT 'EGP',
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'merchant_marked_paid', 'settled', 'disputed', 'waived')),
  due_at timestamptz NOT NULL,
  overdue_notified_at timestamptz,
  merchant_marked_at timestamptz,
  settled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_fee_dues_merchant_idx ON public.merchant_fee_dues (merchant_id, status);
CREATE INDEX IF NOT EXISTS merchant_fee_dues_driver_idx ON public.merchant_fee_dues (driver_id, status);
ALTER TABLE public.merchant_fee_dues ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.merchant_fee_dues FROM PUBLIC, anon, authenticated;

-- One due per order, created once the order is delivered AND the merchant (or the owner) has
-- confirmed the transfer. Either event can come first.
CREATE OR REPLACE FUNCTION public._direct_dues_ensure(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_due timestamptz := ((date_trunc('month', now() AT TIME ZONE 'Africa/Cairo') + interval '1 month') AT TIME ZONE 'Africa/Cairo');
BEGIN
  -- Serialize with delivery and with the owner/merchant confirmation: both paths take the orders row
  -- lock before reading the other side, so a delivery and a confirm that commit together cannot each
  -- miss the other and leave no due.
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.driver_id IS NULL OR COALESCE(o.delivery_fee, 0) <= 0 THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id = p_order_id AND state = 'confirmed') THEN
    RETURN;
  END IF;
  INSERT INTO public.merchant_fee_dues (order_id, merchant_id, driver_id, amount, due_at)
  VALUES (p_order_id, o.merchant_id, o.driver_id, o.delivery_fee, v_due)
  ON CONFLICT (order_id) DO NOTHING;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_dues_ensure(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._trg_direct_dues_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._direct_dues_ensure(NEW.id);
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public._trg_direct_dues_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._direct_dues_ensure(NEW.order_id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_dues_order() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._trg_direct_dues_payment() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS direct_dues_after_delivered ON public.orders;
CREATE TRIGGER direct_dues_after_delivered AFTER UPDATE OF status ON public.orders
  FOR EACH ROW WHEN (NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM 'delivered')
  EXECUTE FUNCTION public._trg_direct_dues_order();
DROP TRIGGER IF EXISTS direct_dues_after_confirmed ON public.order_direct_payments;
CREATE TRIGGER direct_dues_after_confirmed AFTER UPDATE OF state ON public.order_direct_payments
  FOR EACH ROW WHEN (NEW.state = 'confirmed' AND OLD.state IS DISTINCT FROM 'confirmed')
  EXECUTE FUNCTION public._trg_direct_dues_payment();

CREATE OR REPLACE FUNCTION public.merchant_mark_fee_due_paid(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  x public.merchant_fee_dues%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO x FROM public.merchant_fee_dues WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = x.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF x.status = 'merchant_marked_paid' THEN RETURN jsonb_build_object('ok', true, 'status', x.status, 'already', true); END IF;
  IF x.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_fee_dues SET status = 'merchant_marked_paid', merchant_marked_at = now(), updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, x.merchant_id, 'due_marked_paid', jsonb_build_object('amount', x.amount));
  RETURN jsonb_build_object('ok', true, 'status', 'merchant_marked_paid');
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_resolve_fee_due(p_order_id uuid, p_outcome text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  x public.merchant_fee_dues%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_outcome IS NULL OR p_outcome NOT IN ('settled', 'waived') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OUTCOME');
  END IF;
  SELECT * INTO x FROM public.merchant_fee_dues WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR x.status NOT IN ('open', 'merchant_marked_paid', 'disputed') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_fee_dues
     SET status = p_outcome, settled_at = CASE WHEN p_outcome = 'settled' THEN now() ELSE settled_at END, updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, x.merchant_id, 'due_owner_resolved', jsonb_build_object('outcome', p_outcome));
  RETURN jsonb_build_object('ok', true, 'status', p_outcome);
END;
$function$;

-- Read-only statements. Amounts and statuses only: no payee, no customer data.
CREATE OR REPLACE FUNCTION public.merchant_list_fee_dues(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_code text;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  RETURN jsonb_build_object('ok', true, 'dues', COALESCE((SELECT jsonb_agg(jsonb_build_object(
    'order_ref', left(order_id::text, 8), 'order_id', order_id, 'amount', amount, 'currency', currency,
    'status', status, 'due_at', due_at) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_fee_dues WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 200) t), '[]'::jsonb));
END;
$function$;

-- #774: owner_resolve_direct_dispute (528) now takes the orders row lock before the direct row, the
-- same order cancel and delivery use. Pre-image is the 528 definition; the rollback restores it.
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
  -- Lock order everywhere: orders row first, then the direct row (cancel and delivery do the same).
  PERFORM 1 FROM public.orders WHERE id = p_order_id FOR UPDATE;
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

-- Timeout sweep: no merchant answer inside the owner-set window -> dispute for the owner.
CREATE OR REPLACE FUNCTION public._direct_payment_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r RECORD;
  v_count integer := 0;
BEGIN
  -- Reconcile: a delivered order whose transfer is confirmed always has its due.
  FOR r IN
    SELECT p.order_id FROM public.order_direct_payments p JOIN public.orders o ON o.id = p.order_id
     WHERE p.state = 'confirmed' AND o.status = 'delivered'
       AND NOT EXISTS (SELECT 1 FROM public.merchant_fee_dues x WHERE x.order_id = p.order_id)
  LOOP
    PERFORM public._direct_dues_ensure(r.order_id);
  END LOOP;
  -- Overdue dues (end of the month): tell the owner once.
  FOR r IN
    SELECT order_id, merchant_id FROM public.merchant_fee_dues
     WHERE status IN ('open', 'merchant_marked_paid', 'disputed') AND due_at < now() AND overdue_notified_at IS NULL FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.merchant_fee_dues SET overdue_notified_at = now(), updated_at = now() WHERE order_id = r.order_id;
    INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
    VALUES (r.order_id, r.merchant_id, NULL, 'due_overdue', '{}'::jsonb);
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'مستحقات توصيل متأخرة من تاجر',
           'مستحقات الطلب ' || left(r.order_id::text, 8) || ' عدّى ميعاد التسوية الشهرية.',
           'fee_due_overdue', jsonb_build_object('order_id', r.order_id), 'normal', true
      FROM public.users u WHERE u.role = 'owner';
  END LOOP;
  FOR r IN
    SELECT order_id, merchant_id FROM public.order_direct_payments
     WHERE state = 'paid_marked' AND confirm_deadline < now() FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.order_direct_payments
       SET state = 'disputed', dispute_reason = 'timeout', updated_at = now()
     WHERE order_id = r.order_id AND state = 'paid_marked';
    INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
    VALUES (r.order_id, r.merchant_id, NULL, 'timeout_disputed', '{}'::jsonb);
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'تحويل مباشر بدون رد من التاجر',
           'الطلب ' || left(r.order_id::text, 8) || ' اتحول لنزاع بعد انتهاء مهلة تأكيد التاجر.',
           'direct_payment_dispute', jsonb_build_object('order_id', r.order_id), 'normal', true
      FROM public.users u WHERE u.role = 'owner';
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_payment_sweep() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.merchant_mark_fee_due_paid(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.owner_resolve_fee_due(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_list_fee_dues(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_mark_fee_due_paid(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.owner_resolve_fee_due(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_list_fee_dues(uuid) TO authenticated, service_role;

-- SPEC-17 early cash warning on its own, so it can run on a timer without the suspension logic.
CREATE OR REPLACE FUNCTION public._cash_warning_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  v_count integer := 0;
  v_ceiling numeric;
  v_warn_level numeric;
  w RECORD;
  v_claimed uuid;
BEGIN
  SELECT * INTO v_cfg FROM public._settlement_settings();
  -- 1b) Early cash warning (SPEC-17): a driver whose weighted open cash (open 1x, disputed 0.5x,
  --     same formula as the dispatch gate) reaches settlement_warn_percent of the ceiling gets
  --     one notice per 24 hours, and so does the owner. The flag resets when the balance falls
  --     back under the warn level so the next climb alerts again.
  FOR w IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.full_name, d.cash_warn_at,
           COALESCE(sum(CASE WHEN o.status = 'open' THEN o.amount ELSE o.amount / 2 END), 0) AS weighted
      FROM public.drivers d
      LEFT JOIN public.driver_obligations o ON o.driver_id = d.id AND o.status IN ('open', 'disputed')
     WHERE d.cash_warn_at IS NOT NULL
        OR EXISTS (SELECT 1 FROM public.driver_obligations x
                    WHERE x.driver_id = d.id AND x.status IN ('open', 'disputed'))
     GROUP BY d.id, d.user_id, d.full_name, d.cash_warn_at
  LOOP
    v_ceiling := COALESCE(v_cfg.settlement_driver_cash_ceiling, 1000);
    v_warn_level := v_ceiling * COALESCE(v_cfg.settlement_warn_percent, 80) / 100;
    IF w.weighted < v_warn_level THEN
      IF w.cash_warn_at IS NOT NULL THEN
        UPDATE public.drivers SET cash_warn_at = NULL WHERE id = w.driver_id;
      END IF;
    ELSIF w.weighted <= v_ceiling
          AND (w.cash_warn_at IS NULL OR w.cash_warn_at < now() - interval '24 hours') THEN
      -- Atomic claim: only the sweep that flips the flag sends; a concurrent sweep with a stale
      -- snapshot updates zero rows and stays silent.
      v_claimed := NULL;
      UPDATE public.drivers SET cash_warn_at = now()
       WHERE id = w.driver_id AND (cash_warn_at IS NULL OR cash_warn_at < now() - interval '24 hours')
      RETURNING id INTO v_claimed;
      IF v_claimed IS NULL THEN CONTINUE; END IF;
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      VALUES (w.driver_uid, 'تنبيه: مديونية الكاش قربت من الحد',
              'مديونيتك الحالية ' || trim(to_char(w.weighted, 'FM999990.##')) || ' جنيه من حد ' ||
                trim(to_char(v_ceiling, 'FM999990.##')) || ' جنيه. ورّد الكاش قبل ما توصل للحد عشان تفضل تستقبل الطلبات.',
              'settlement_warn',
              jsonb_build_object('driver_id', w.driver_id, 'weighted', w.weighted, 'ceiling', v_ceiling),
              'high', true);
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT u.id, 'كابتن قرّب من حد الكاش',
             split_part(COALESCE(w.full_name, ''), ' ', 1) || ': ' ||
               trim(to_char(w.weighted, 'FM999990.##')) || ' من ' || trim(to_char(v_ceiling, 'FM999990.##')) || ' جنيه.',
             'settlement_warn_admin',
             jsonb_build_object('driver_id', w.driver_id, 'weighted', w.weighted, 'ceiling', v_ceiling),
             'normal', true
        FROM public.users u WHERE u.role = 'owner';
      v_count := v_count + 2;
    END IF;
  END LOOP;
  RETURN v_count;
END;
$function$;
REVOKE ALL ON FUNCTION public._cash_warning_sweep() FROM PUBLIC, anon, authenticated;

-- cash_warn_at belongs to the sweep: no client write, insert or update.
CREATE OR REPLACE FUNCTION public._trg_drivers_guard_cash_warn()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF TG_OP = 'INSERT' THEN
      IF NEW.cash_warn_at IS NOT NULL THEN RAISE EXCEPTION 'cash_warn_at is managed by the settlement sweep'; END IF;
    ELSIF NEW.cash_warn_at IS DISTINCT FROM OLD.cash_warn_at THEN
      RAISE EXCEPTION 'cash_warn_at is managed by the settlement sweep';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_drivers_guard_cash_warn() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_guard_cash_warn ON public.drivers;
CREATE TRIGGER drivers_guard_cash_warn BEFORE INSERT OR UPDATE ON public.drivers
  FOR EACH ROW EXECUTE FUNCTION public._trg_drivers_guard_cash_warn();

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

  -- 1b) Early cash warning (SPEC-17) lives in _cash_warning_sweep() so it can also run alone.
  v_count := v_count + public._cash_warning_sweep();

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

  -- 4) Direct payments: a customer-marked transfer the merchant has not answered inside the
  --    window becomes a dispute for the owner (owner decision 2026-11-30).
  v_count := v_count + public._direct_payment_sweep();

  RETURN v_count;
END;
$function$
;
