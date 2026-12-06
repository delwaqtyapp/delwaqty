-- 883: the money messages read the way a captain talks.
--
-- Text only. Nothing here changes a threshold, a filter, a schedule or who can run what, and it
-- does not touch the 882 switch, which stays off.
--
-- What was wrong (all pre-existing, reported to the owner 2026-12-05):
--   1. The suspension and reactivation rungs printed a hardcoded 'جنيه' whatever the obligation's
--      currency was, while the reminder rungs printed the row's own currency.
--   2. Two amount formats were in use: amount::text (120.00) in the reminder and escalation rungs,
--      a trimmed to_char with FM999990.## (800) in the cash warning. A captain could see 120.00 in
--      one message and 800 in another on the same day.
--   3. The overdue ops complaint printed the raw enums: 'نوع: commission' and 'مستحق لـ platform'
--      inside an Arabic sentence.
--   4. The wording was formal MSA ('قم بالتوريد', 'المديونية غير الموردة') and the date was ISO.
--      The owner rewrote every rung in the words a captain actually uses; the strings below are his,
--      verbatim, including the dd/mm/yyyy date and the Egyptian phrasing.
--
-- Helpers, used by every rung:
--   _fmt_amount(numeric)              a 30-digit FM mask, trimmed: always two decimals, never a
--                                     trailing dot and never a stripped zero. The mask used to hold
--                                     nine integer digits, which turned 1e9 and up into
--                                     '#########.##': a wrong number that looks like a number. The
--                                     column is an unconstrained numeric, so the sum of a captain's
--                                     obligations can pass 1e9, and the widest mask costs nothing.
--   _currency_ar(text)                EGP -> جنيه, SAR -> ريال, AED -> درهم, USD -> دولار,
--                                     EUR -> يورو, GBP -> إسترليني, anything else printed as its
--                                     upper-cased code. NULL or blank reads as EGP, the column
--                                     default.
--   _fmt_money(numeric, text)         '<amount> <currency word>'
--   _label_ar(text)                   goods -> بضاعة, commission -> عمولة, reversal -> استرداد,
--                                     platform -> المنصة, merchant -> التاجر, anything else as is.
--   _obligation_reason_ar(kind, to)   the parenthetical in the ops complaint: 'عمولة مستحقة للمنصة',
--                                     'بضاعة مستحقة للتاجر', 'استرداد مستحق للمنصة', with the
--                                     agreement the noun needs.
--
-- The functions are re-declared in full because a message change is a function change; the
-- bodies are otherwise the 830, 879 and 882 bodies, line for line, including the owed_to =
-- 'platform' filters and the suspension arithmetic. 882 split the suspension into
-- _settlement_suspend_captain() (one implementation, called by the escalation sweep and by
-- the gated renewal of an expired hold) and the reactivation into
-- _settlement_expiry_recheck(), so both are re-declared here with the owner's words - the
-- suspension notice and the ops review live in the first, the reactivation in the second. The only additions to their queries are min(o.currency)
-- columns, so a message can name the currency it is talking about.
--
-- Known limit, unchanged here: the suspension and cash-warning sums add amounts without grouping by
-- currency, so a captain whose debts span currencies sees one currency word on the total and جنيه
-- on the platform threshold. Real data is single-currency today; fixing the arithmetic is not a
-- text change and is not in this file.
--
-- Lands after 879 (which creates _obligation_reminder_sweep) and after 882 (the arming switch,
-- the suspension helper, the expiry re-check and its recovery path).

CREATE OR REPLACE FUNCTION public._fmt_amount(p_amount numeric)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT trim(to_char(COALESCE(p_amount, 0), 'FM9999999999999999999999999999990.00'))
$fn$;

CREATE OR REPLACE FUNCTION public._currency_ar(p_currency text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT CASE upper(COALESCE(NULLIF(btrim(p_currency), ''), 'EGP'))
           WHEN 'EGP' THEN 'جنيه'
           WHEN 'SAR' THEN 'ريال'
           WHEN 'AED' THEN 'درهم'
           WHEN 'USD' THEN 'دولار'
           WHEN 'EUR' THEN 'يورو'
           WHEN 'GBP' THEN 'إسترليني'
           ELSE upper(COALESCE(NULLIF(btrim(p_currency), ''), 'EGP'))
         END
$fn$;

CREATE OR REPLACE FUNCTION public._fmt_money(p_amount numeric, p_currency text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT public._fmt_amount(p_amount) || ' ' || public._currency_ar(p_currency)
$fn$;

CREATE OR REPLACE FUNCTION public._label_ar(p_value text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT CASE lower(COALESCE(p_value, ''))
           WHEN 'goods' THEN 'بضاعة'
           WHEN 'commission' THEN 'عمولة'
           WHEN 'reversal' THEN 'استرداد'
           WHEN 'platform' THEN 'المنصة'
           WHEN 'merchant' THEN 'التاجر'
           ELSE COALESCE(p_value, '')
         END
$fn$;

CREATE OR REPLACE FUNCTION public._obligation_reason_ar(p_kind text, p_owed_to text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT CASE lower(COALESCE(p_kind, ''))
           WHEN 'goods' THEN 'بضاعة مستحقة'
           WHEN 'commission' THEN 'عمولة مستحقة'
           WHEN 'reversal' THEN 'استرداد مستحق'
           ELSE public._label_ar(p_kind) || ' مستحق'
         END
         || CASE lower(COALESCE(p_owed_to, ''))
              WHEN 'platform' THEN ' للمنصة'
              WHEN 'merchant' THEN ' للتاجر'
              ELSE ' لـ ' || public._label_ar(p_owed_to)
            END
$fn$;

REVOKE ALL ON FUNCTION public._fmt_amount(numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._currency_ar(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._fmt_money(numeric, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._label_ar(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._obligation_reason_ar(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._fmt_amount(numeric) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public._currency_ar(text) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public._fmt_money(numeric, text) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public._label_ar(text) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public._obligation_reason_ar(text, text) TO postgres, service_role;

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
            'فاضل أقل من ٤ ساعات على توريد ' || public._fmt_money(ob.amount, ob.currency) || '.',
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
            'عدّى ميعاد توريد ' || public._fmt_money(ob.amount, ob.currency) ||
              '. ورّدها عشان تفضل تقدر تاخد طلبات كاش.',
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
           COALESCE(sum(CASE WHEN o.status = 'open' THEN o.amount ELSE o.amount / 2 END), 0) AS weighted,
           COALESCE(min(o.currency), 'EGP') AS currency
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
              'مديونتك دلوقتي ' || public._fmt_money(w.weighted, w.currency) || ' من حد ' ||
                public._fmt_money(v_ceiling, 'EGP') || '. ورّد الكاش قبل ما توصل للحد عشان تفضل تستقبل طلبات.',
              'settlement_warn',
              jsonb_build_object('driver_id', w.driver_id, 'weighted', w.weighted, 'ceiling', v_ceiling),
              'high', true);
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT u.id, 'كابتن قرّب من حد الكاش',
             split_part(COALESCE(w.full_name, ''), ' ', 1) || ': ' ||
               public._fmt_money(w.weighted, w.currency) || ' من ' || public._fmt_money(v_ceiling, 'EGP') || '.',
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
  v_locked uuid;
BEGIN
  -- The driver row is locked BEFORE the ride check, and that order is the whole point. accept_ride_request()
  -- takes the same row FOR UPDATE before it assigns anything, so the two serialise: if an acceptance is
  -- in flight, this waits for it and then sees the ride and defers; if this holds the lock first, the
  -- acceptance waits, and when it re-reads the row after the wait it finds the account offline. Checking
  -- before taking the lock would leave a window where a ride is assigned between the check and the
  -- suspension, which is the stranded-delivery bug again.
  SELECT d.id INTO v_locked FROM public.drivers d WHERE d.id = p_driver_id FOR UPDATE;
  IF v_locked IS NULL THEN
    RETURN 0;
  END IF;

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

  -- status goes to 'offline' as well as is_online: they are separate columns, and only status is what
  -- accept_ride_request() reads (drv.status IS DISTINCT FROM 'online' -> driver_ineligible). Leaving
  -- status alone let a suspended captain accept a new ride and then be unable to complete it, which is
  -- the same stranded delivery one step earlier. The status trigger syncs is_online from it.
  UPDATE public.drivers
     SET settlement_suspended_until = now() + make_interval(days => p_days),
         status = 'offline',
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
    'تم إيقاف حسابك ' || p_days || ' أيام. عليك ' ||
      public._fmt_money(p_outstanding, p_currency) || ' كاش لسه ما ورّدتهاش، والحد المسموح ' ||
      public._fmt_money(p_amount, 'EGP') || '. ورّد المبلغ عشان حسابك يرجع يشتغل.',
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
       'تم إيقاف الكابتن ' || p_days || ' أيام: كاش غير مورّد ' ||
         public._fmt_money(p_outstanding, p_currency) || ' (الحد ' || public._fmt_money(p_amount, 'EGP') || ').',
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
           -- The threshold is an EGP figure and there is no FX source here, so the decision counts
           -- EGP obligations only. Summing across currencies made 500 EGP and 500 SAR read as 1000,
           -- which is a plausible wrong number rather than an error: a captain owing 500 EGP was
           -- renewed as if he owed 1000. Obligations in another currency still exist and still show
           -- in his messages; they do not move an EGP threshold until there is a rate to move it by.
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'
                        AND COALESCE(o.currency, 'EGP') = 'EGP'), 0) AS outstanding,
           'EGP'::text AS currency
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
     ORDER BY d.id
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
          'انتهت فترة الإيقاف، ومديونتك دلوقتي ' || public._fmt_money(v_driver.outstanding, v_driver.currency) ||
            ' ودي ضمن الحد المسموح. تقدر تستقبل طلبات من جديد.',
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
       'الكابتن متأخر في توريد ' || public._fmt_money(ob.amount, ob.currency) ||
         ' (' || public._obligation_reason_ar(ob.kind, ob.owed_to) || ') من ' ||
         to_char(ob.due_at AT TIME ZONE 'Africa/Cairo', 'DD/MM/YYYY') || '.',
       'pending', 'high');
    UPDATE public.driver_obligations SET escalated_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- 1b) Early cash warning (SPEC-17) lives in _cash_warning_sweep() so it can also run alone.
  v_count := v_count + public._cash_warning_sweep();

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days. EGP only, for the reason spelled out
  --    in _settlement_expiry_recheck(): an EGP threshold compared against a cross-currency sum is a
  --    wrong number that looks right. Ordered by driver id so two sweeps that ever overlap take the
  --    driver row locks in the same order and cannot deadlock.
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding,
           'EGP'::text AS currency
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status IN ('open','disputed')
       AND o.owed_to = 'platform'
       AND COALESCE(o.currency, 'EGP') = 'EGP'
     GROUP BY o.driver_id, d.user_id
    HAVING sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) > v_amount
     ORDER BY o.driver_id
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

-- 5. The formatter helpers are callees of the timer path, so the rule 882 shipped for the settlement
--    callees applies to them too: whoever owns a timer-called function must be able to execute
--    everything that function reaches. 882's first version listed four callees by hand and left these
--    five granted to postgres and service_role, which holds only while postgres owns the sweeps: move
--    them to another owner and the sweep runs and dies on the first notice it writes. 882 now derives
--    the list by walking the function bodies, so this migration carries the same function rather than
--    a second hand-written list, and calls it again after its own functions exist - anything 883 adds
--    to the path is granted by that call. It stays a function rather than a DO block so the test can
--    move the functions to a second owner, call it, and check.
CREATE OR REPLACE FUNCTION public._settlement_grant_timer_callers()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner text;
  v_callee regprocedure;
  v_count integer := 0;
  v_missing text[];
BEGIN
  -- One owner at a time, and only the tree that owner's own scheduled function reaches. The gate and
  -- the escalation sweep need not share an owner, and an owner is not required to execute a function
  -- its own timer never calls.
  FOR v_owner IN
    SELECT DISTINCT pg_get_userbyid(proowner)
      FROM pg_proc
     WHERE oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                   'public._settlement_escalation_sweep()'::regprocedure)
  LOOP
    v_missing := '{}';
    -- Everything that function reaches, found by walking the bodies instead of by memory. A written
    -- list is how _enforce_member_status, _settlement_settings and the money formatter stayed
    -- ungranted: the sweep owner runs each one, and a role that is neither postgres nor service_role
    -- would die on the first it touched - at 03:00, with nothing going red. The walk finds the next
    -- callee without anyone remembering it.
    FOR v_callee IN
      WITH RECURSIVE reach(oid) AS (
        SELECT p.oid FROM pg_proc p
         WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                         'public._settlement_escalation_sweep()'::regprocedure)
           AND pg_get_userbyid(p.proowner) = v_owner
        UNION
        SELECT q.oid FROM reach r2
          JOIN pg_proc p2 ON p2.oid = r2.oid
          JOIN pg_proc q ON q.pronamespace = 'public'::regnamespace AND q.prokind = 'f'
                        AND pg_get_functiondef(p2.oid) ~ ('public\.' || q.proname || '\(')
      )
      SELECT q.oid::regprocedure FROM reach JOIN pg_proc q ON q.oid = reach.oid
    LOOP
      BEGIN
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %I', v_callee, v_owner);
      EXCEPTION WHEN insufficient_privilege THEN
        -- Not this migration's to grant: it belongs to an older one, applied - possibly - by another
        -- role. The sweep owner still has to execute it, so either it already can, or this migration
        -- stops here, at deploy time, naming the function and the role. A timer that dies at 03:00
        -- with permission denied is worse than a deploy that refuses.
        IF NOT has_function_privilege(v_owner, v_callee, 'EXECUTE') THEN
          v_missing := v_missing || v_callee::text;
        END IF;
      END;
    END LOOP;
    IF cardinality(v_missing) > 0 THEN
      RAISE EXCEPTION '882: % owns a timer-called function but cannot execute %, and this migration does not own it to grant it. Apply the tree as the role that owns both, or grant it by hand.', v_owner, array_to_string(v_missing, ' | ');
    END IF;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._settlement_grant_timer_callers() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._settlement_grant_timer_callers() TO postgres, service_role;

DO $g$
BEGIN
  PERFORM public._settlement_grant_timer_callers();
END;
$g$;
