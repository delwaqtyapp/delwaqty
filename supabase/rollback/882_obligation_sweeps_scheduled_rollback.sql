-- Rollback for 882: unschedule the job, drop the gate and the two helpers this migration added,
-- put the escalation sweep back the way 830 left it, drop the currency CHECK, and DISARM the switch.
--
-- Disarming matters as much as unscheduling. If the owner had turned the sweeps on, a rollback that
-- left `settlement_sweeps_enabled` set would let a later re-apply resume reminders and suspensions
-- with no fresh decision from him - automation coming back armed because someone rolled back and
-- forward. So the two keys are removed here: a re-apply starts from off, exactly like a first
-- install, and the owner has to turn it on again. Review finding 6 on #747.
--
-- The guard that makes feature_flags owner-only (442) only fires when auth.uid() is set, so a
-- migration-applied rollback can clear it.
--
-- Lifting the holds matters for the same reason disarming does, in the other direction. The switch
-- ships off, so a first install has suspended nobody; but if the owner turned it on and captains were
-- suspended, dropping the recovery function while their holds stayed set would leave them suspended
-- with nothing left that could ever lift them - a rollback that keeps the punishment and removes the
-- cure. A member held by a live sanction stays held, because the recompute reads sanctions, not this
-- column.
--
-- The ORDER matters: unschedule, then drop the functions, then lift, and the lift is the last thing
-- this file does. Lifting first left the timer running between the lift and the unschedule, so a fire
-- in that window could suspend a captain again after he had been released. With the gate dropped and
-- the job unscheduled before the lift, nothing in this schema can issue a new hold, and putting the
-- lift last keeps the gap between releasing and committing as small as it can be. A fire that is
-- already running in another session is the one case this cannot close; it is bounded by the job's
-- own runtime.
-- Note for later: once 897 lands, _enforce_member_status() also derives a settlement floor from open
-- debt, so on a tree where 897 is applied this recompute re-suspends a captain who still owes. That
-- is 897's decision to make, not this rollback's; the rollback does the honest thing for the tree it
-- ships with.
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
END;
$cron$;

UPDATE public.platform_settings
   SET feature_flags = COALESCE(feature_flags, '{}'::jsonb)
     - 'settlement_sweeps_enabled' - 'settlement_sweeps_cairo_hour'
 WHERE id = 'default';

DROP FUNCTION IF EXISTS public._obligation_sweeps_daily();
DROP FUNCTION IF EXISTS public._settlement_expiry_recheck(boolean);
DROP FUNCTION IF EXISTS public._settlement_suspend_captain(uuid, uuid, numeric, text, numeric, integer);
DROP FUNCTION IF EXISTS public._settlement_grant_timer_callers();

-- The currency constraint goes with the sweeps that made it a rule: without the EGP-only threshold
-- nothing reads the currency to decide a suspension, so leaving a CHECK behind would block writers
-- this rollback was supposed to put back the way they were. Rows are not touched.
ALTER TABLE public.driver_obligations
  DROP CONSTRAINT IF EXISTS driver_obligations_currency_egp;

-- 830's body, verbatim: the expiry re-check is inline again, so nothing calls the dropped helpers.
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
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding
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
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'), 0) AS outstanding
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

-- The lift, last, for the ordering reason in the header.
DO $lift$
DECLARE
  r RECORD;
BEGIN
  FOR r IN UPDATE public.drivers
              SET settlement_suspended_until = NULL
            WHERE settlement_suspended_until IS NOT NULL
           RETURNING user_id
  LOOP
    IF r.user_id IS NOT NULL THEN
      PERFORM public._enforce_member_status(r.user_id);
    END IF;
  END LOOP;
END;
$lift$;


