-- Rollback for 883: put the pre-883 message text back and drop the five helpers.
-- Text only. No data, no grants, no schedule, no switch: the bodies below are the 879, 830 and 882
-- bodies verbatim, so after this the rungs print a hardcoded 'جنيه' again, the cash warning goes
-- back to the trimmed to_char, and the ops complaint prints raw enums again.
-- The reactivation rung goes back into _settlement_expiry_recheck(), where 882 put it, with the
-- pre-883 wording; the escalation sweep keeps calling it, so the recovery path is unchanged.
-- If 882's switch is on, it stays on: rolling back the wording does not disarm the sweeps.

CREATE OR REPLACE FUNCTION public._obligation_reminder_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob RECORD;
  v_count integer := 0;
BEGIN
  -- 4h before due, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at - interval '4 hours' < now() AND o.reminded_due_soon_at IS NULL
       AND o.due_at > now() AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (ob.driver_uid, 'تذكير بتسوية كاش',
            'فاضل أقل من ٤ ساعات على استحقاق توريد ' || ob.amount::text || ' ' || ob.currency || '.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true);
    UPDATE public.driver_obligations SET reminded_due_soon_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- overdue, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push, priority)
    VALUES (ob.driver_uid, 'مديونية متأخرة',
            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true, 'high');
    UPDATE public.driver_obligations SET reminded_overdue_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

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
                              AND o.owed_to = 'platform'
     WHERE d.cash_warn_at IS NOT NULL
        OR EXISTS (SELECT 1 FROM public.driver_obligations x
                    WHERE x.driver_id = d.id AND x.status IN ('open', 'disputed')
                      AND x.owed_to = 'platform')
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

CREATE OR REPLACE FUNCTION public._settlement_suspend_captain(
  p_driver_id uuid, p_uid uuid, p_outstanding numeric, p_currency text,
  p_amount numeric, p_days integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_count integer := 0;
BEGIN
  -- A captain holding a live ride is not suspended mid-delivery. 614's _driver_operational()
  -- blocks arrive, start and complete for a suspended account, and redispatch only re-offers rides
  -- that are still searching, so suspending here would strand the ride with the food already in the
  -- bag: nobody can finish it and nothing reassigns it. The suspension is deferred to the first fire
  -- after the ride closes; the hold is not created and the debt is not forgiven. 'matched' counts:
  -- the captain is assigned but has not arrived, and redispatch will not take it back.
  IF EXISTS (SELECT 1 FROM public.rides r
              WHERE r.driver_id = p_driver_id
                AND r.status IN ('matched','arrived','inTrip')) THEN
    RETURN 0;
  END IF;

  UPDATE public.drivers
     SET settlement_suspended_until = now() + make_interval(days => p_days),
         is_online = false
   WHERE id = p_driver_id;
  UPDATE public.users
     SET account_status = 'suspended'
   WHERE id = p_uid
     AND account_status = 'active';

  INSERT INTO public.notifications (user_id, title, body, type, data, priority)
  VALUES (
    p_uid,
    'إيقاف مؤقت لمدة ' || p_days || ' أيام',
    'تم إيقاف حسابك ' || p_days || ' أيام لأن المديونية غير الموردة تجاوزت ' ||
      p_amount::text || ' جنيه. الإجمالي القائم: ' ||
      COALESCE(p_outstanding, 0)::text || ' جنيه. قم بالتوريد لاستعادة حسابك.',
    'settlement_suspension',
    jsonb_build_object('driver_id', p_driver_id,
                       'outstanding', p_outstanding,
                       'suspended_days', p_days),
    'high');
  v_count := v_count + 1;

  -- Ops audit trail (kept from previous behavior)
  IF NOT EXISTS (
    SELECT 1 FROM public.complaints c
     WHERE c.respondent_id = p_uid
       AND c.category = 'settlement_suspension_review'
       AND c.status IN ('pending','investigating','escalated','open')
  ) THEN
    INSERT INTO public.complaints
      (complainant_id, respondent_id, reporter_id, complaint_type, category,
       subject, description, status, priority)
    VALUES
      (p_uid, p_uid, p_uid,
       'driver', 'settlement_suspension_review',
       'إيقاف كابتن لتجاوز حد التسوية',
       'تم إيقاف الكابتن ' || p_days || ' أيام: مديونية غير موردة ' ||
         COALESCE(p_outstanding, 0)::text || ' جنيه (الحد: ' || p_amount::text || ').',
       'pending', 'urgent');
    v_count := v_count + 1;
  END IF;

  RETURN v_count;
END;
$function$;

CREATE OR REPLACE FUNCTION public._settlement_expiry_recheck(p_renew boolean DEFAULT true)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  v_driver RECORD;
  v_amount numeric;
  v_days integer;
  v_count integer := 0;
  v_prior text;
  v_status text;
BEGIN
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  FOR v_driver IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.settlement_suspended_until,
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'), 0) AS outstanding,
           COALESCE((SELECT min(o.currency) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'), 'EGP') AS currency
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
  LOOP
    IF v_driver.outstanding > v_amount THEN
      -- Still over the threshold. Extending the window is punishment, so it only happens when the
      -- caller is allowed to punish; the ungated call passes false and leaves the hold as it is.
      IF p_renew THEN
        v_count := v_count + public._settlement_suspend_captain(
          v_driver.driver_id, v_driver.driver_uid, v_driver.outstanding,
          v_driver.currency, v_amount, v_days);
      END IF;
    ELSE
      -- The status is recomputed by the same function the Ops recompute path uses, not decided
      -- here. Two paths writing one state and only one of them reconciling is how an indefinite
      -- warning plus an expired settlement hold left a member suspended where they belong
      -- restricted: this branch used to clear the marker and then leave account_status alone
      -- whenever any active sanction existed, so 'restricted' was never reached.
      SELECT u.account_status INTO v_prior
        FROM public.users u WHERE u.id = v_driver.driver_uid;
      PERFORM public._enforce_member_status(v_driver.driver_uid);
      SELECT u.account_status INTO v_status
        FROM public.users u WHERE u.id = v_driver.driver_uid;

      -- The notice is built from the status the member actually ends up with, and it is only sent
      -- when that status is active. It says he can take orders again; a member who ends restricted
      -- cannot, so telling him he was restored would be a lie the sweep wrote itself.
      IF v_prior = 'suspended' AND v_status = 'active' THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, priority)
        VALUES (
          v_driver.driver_uid,
          'تمت استعادة حسابك',
          'انتهت فترة الإيقاف ومديونيتك الحالية ' || v_driver.outstanding::text ||
            ' جنيه ضمن الحد المسموح. يمكنك استقبال الطلبات من جديد.',
          'settlement_reactivation',
          jsonb_build_object('driver_id', v_driver.driver_id,
                             'outstanding', v_driver.outstanding,
                             'account_status', v_status),
          'high');
        v_count := v_count + 1;
      END IF;

      -- The marker is cleared last, after the notice has been written. Clearing first and notifying
      -- second leaves nothing to retry from if the write fails.
      UPDATE public.drivers SET settlement_suspended_until = NULL WHERE id = v_driver.driver_id;
    END IF;
  END LOOP;

  RETURN v_count;
END;
$function$;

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
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding,
           COALESCE(min(o.currency), 'EGP') AS currency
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

    v_count := v_count + public._settlement_suspend_captain(
      v_driver.driver_id, v_driver.driver_uid, v_driver.outstanding,
      v_driver.currency, v_amount, v_days);
  END LOOP;

  -- 3) Expiry re-check and reactivation live in _settlement_expiry_recheck(), so the recovery
  --    path stays available even when the 882 switch is off (882 review finding 3). This call
  --    allows renewal: the escalation sweep only runs behind the switch.
  v_count := v_count + public._settlement_expiry_recheck(true);

  -- 4) Direct payments: a customer-marked transfer the merchant has not answered inside the
  --    window becomes a dispute for the owner (owner decision 2026-11-30).
  v_count := v_count + public._direct_payment_sweep();

  RETURN v_count;
END;
$function$
;

DROP FUNCTION IF EXISTS public._obligation_reason_ar(text, text);
DROP FUNCTION IF EXISTS public._fmt_money(numeric, text);
DROP FUNCTION IF EXISTS public._fmt_amount(numeric);
DROP FUNCTION IF EXISTS public._currency_ar(text);
DROP FUNCTION IF EXISTS public._label_ar(text);
