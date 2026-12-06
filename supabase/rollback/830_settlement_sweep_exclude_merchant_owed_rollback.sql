-- Rollback for 830: the merchant-owed exclusion comes back out of the two sweeps.
--
-- 830 added one predicate in four places - the early cash warning, the 24h ops
-- complaint, the suspension sum and the expiry re-check - so a captain is never
-- warned, complained about, suspended or kept suspended for cash the merchant
-- owes him. This restores the pre-830 bodies of _cash_warning_sweep() and
-- _settlement_escalation_sweep(), which sum every open/disputed obligation
-- whatever owed_to says.
--
-- WARNING: after this rollback a shop that goes quiet costs the captain his
-- account for five days, for a debt that is not his. That is the hole 830
-- closed, restored deliberately. Nothing else changes: no table, no column, no
-- grant, no cron entry.
--
-- Deliberate non-revert: 830 also corrected _settlement_escalation_sweep's
-- search_path (it carried 'public' without pg_temp). 550 had already altered
-- that function to public, pg_temp, and the security-definer lint requires it,
-- so both functions here are re-emitted with 'public', 'pg_temp'. This rollback
-- undoes the predicate, not the security fix.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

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
;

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
;


-- Postcheck: the predicate must be gone from both bodies, and the pg_temp fix
-- must still be there. Fails loudly rather than leaving a half-restored sweep.
DO $do$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._cash_warning_sweep()'::regprocedure);
  IF position('owed_to = ''platform''' in v_def) > 0 THEN
    RAISE EXCEPTION '830 rollback: _cash_warning_sweep still filters on owed_to';
  END IF;
  IF position('pg_temp' in v_def) = 0 THEN
    RAISE EXCEPTION '830 rollback: _cash_warning_sweep lost its pg_temp search_path';
  END IF;

  v_def := pg_get_functiondef('public._settlement_escalation_sweep()'::regprocedure);
  IF position('owed_to = ''platform''' in v_def) > 0 THEN
    RAISE EXCEPTION '830 rollback: _settlement_escalation_sweep still filters on owed_to';
  END IF;
  IF position('pg_temp' in v_def) = 0 THEN
    RAISE EXCEPTION '830 rollback: _settlement_escalation_sweep lost its pg_temp search_path';
  END IF;
END
$do$;
