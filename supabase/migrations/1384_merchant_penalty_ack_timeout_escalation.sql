-- 1384: the merchant penalty acknowledgement gets a deadline, and silence
-- escalates instead of hanging forever.
--
-- THE OPEN QUESTION (Q-17). 1338/1339 built the founder's 2026-12-12 11:26
-- flow: a penalty is born 'pending_ack', the merchant's acknowledgement
-- executes it once, his objection sends it to admin review. What neither
-- file answers is the merchant who does neither. His penalty sits in
-- pending_ack forever: the captain's compensation is never credited and
-- never refused, the merchant owes nothing and is told nothing more, and
-- the only recovery is a person noticing a row that has been waiting for
-- weeks. A claim nobody can act on is the same defect 1338's own comment
-- names for a hidden second shop.
--
-- THE FOUNDER'S DECISION (2026-12-12 21:46 EET, approving the CEO
-- recommendation): an acknowledgement deadline, then escalation to the
-- admin with the evidence - no automatic release. The penalty is never
-- cancelled by silence and never executed by silence; a person decides.
--
-- WHAT THIS FILE DOES.
--   1. platform_settings.penalty_ack_timeout_hours (default 48, admin-set
--      through admin_set_penalty_ack_timeout). 48 hours is a team decision:
--      two full trading days is long enough for a shop owner who checks the
--      app once a day to see the creation notification and the reminder and
--      still act, and short enough that the captain's compensation is not
--      parked for a week on someone else's silence. The admin can change it
--      without a migration; the change moves only penalties born after it.
--   2. Every pending_ack penalty carries ack_deadline_at, stamped at birth
--      by a trigger from the setting in force at that moment, so no insert
--      path - this file's, 1338's, or a future one - can create a penalty
--      with no deadline. Existing pending rows are backfilled from their
--      own created_at; one already past its deadline escalates on the first
--      sweep, which is the correct reading of silence that has already
--      lasted longer than the deadline allows.
--   3. A sweep (_merchant_penalty_ack_sweep, pg_cron every 15 minutes, the
--      1237 shape) does two things and nothing else: it reminds the
--      merchant once when 12 hours or less remain, and it escalates a
--      penalty whose deadline passed with neither acknowledgement nor
--      objection - state 'escalated', escalated_at stamped, an evidence
--      snapshot (order, amounts, timestamps, distances, the notification
--      log) frozen into escalation_evidence, merchant and captain told,
--      audit written. No money moves at escalation: the captain is
--      credited only by the same one-time execution 1338 built, now also
--      reachable by an admin accept from 'escalated'.
--   4. The doors learn the new state. Merchant acknowledgement on an
--      escalated penalty answers IN_ADMIN_REVIEW (the decision is the
--      admin's now, exactly as after an objection). A merchant objection
--      after escalation is still recorded - objected_at and the note land
--      on the row the admin is deciding - because escalation by silence
--      must not silence the merchant. admin_decide_merchant_penalty accepts
--      or rejects from 'escalated' exactly as from 'disputed', once, with
--      the decision recorded; a second decision is refused by name.
--   5. The read surfaces carry the deadline and the escalation: the
--      merchant's list, the captain's claims, the admin queue (state
--      'review' = disputed + escalated) and the pending-review view.
--
-- WHAT THIS FILE DOES NOT DO. It does not execute or cancel anything by
-- timer, it does not touch collection (1339's door still settles only
-- 'outstanding'), and it does not apply itself to production - application
-- is the DB keeper's channel, as with 1338/1339.
--
-- Rollback: rollback/1384_merchant_penalty_ack_timeout_escalation_rollback.sql
-- (refuses while escalated rows exist; an admin decides them first).
--
-- DEPENDENCIES: 1384 requires 1338 1339
-- Number 1384 issued by the acting DB keeper registry (2026-12-14,
-- #1933 comment 7711565382). The file first claimed 1375, which the
-- applied 1375_cashier_order_status_authority holds.

-- ─────────── 1. the deadline setting ───────────
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS penalty_ack_timeout_hours integer NOT NULL DEFAULT 48
  CHECK (penalty_ack_timeout_hours BETWEEN 1 AND 720);

COMMENT ON COLUMN public.platform_settings.penalty_ack_timeout_hours IS
  '1384: hours a merchant has to acknowledge or object to a penalty before it escalates to admin review. Default 48 (team decision 2026-12-12). Changing it moves only penalties born after the change; each penalty keeps the deadline stamped at its birth.';

CREATE OR REPLACE FUNCTION public._penalty_ack_timeout_hours()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce((SELECT penalty_ack_timeout_hours FROM public.platform_settings WHERE id = 'default'), 48);
$function$;
REVOKE ALL ON FUNCTION public._penalty_ack_timeout_hours() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_penalty_ack_timeout(p_hours integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_old integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- A platform-wide money-path setting, so is_admin() alone is not
  -- authority (H2 on #1899; the 672/706 pair): SETTINGS_EDIT, which is
  -- not in the default admin matrix and reaches an admin only as a
  -- deliberate grant, held at platform scope - a grant inside one region
  -- does not move a value every region's penalties are born under.
  IF NOT (public.has_permission('SETTINGS_EDIT')
          AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'SETTINGS_EDIT');
  END IF;
  IF p_hours IS NULL OR p_hours < 1 OR p_hours > 720 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_HOURS', 'hours', p_hours);
  END IF;
  SELECT penalty_ack_timeout_hours INTO v_old FROM public.platform_settings WHERE id = 'default' FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  UPDATE public.platform_settings
     SET penalty_ack_timeout_hours = p_hours, updated_at = now()
   WHERE id = 'default';
  PERFORM public.write_audit('PENALTY_ACK_TIMEOUT_SET', 'platform_settings', 'default',
    jsonb_build_object('old_hours', v_old, 'new_hours', p_hours, 'actor', v_uid));
  RETURN jsonb_build_object('ok', true, 'code', 'SET', 'hours', p_hours, 'previous_hours', v_old);
END;
$function$;

COMMENT ON FUNCTION public.admin_set_penalty_ack_timeout(integer) IS
  '1384: sets the merchant penalty acknowledgement deadline in hours (1..720). SETTINGS_EDIT at platform scope only (the 672/706 pair), audited; a guard trigger holds the same pair against direct table writes. Penalties already born keep the deadline stamped at their birth.';

REVOKE ALL ON FUNCTION public.admin_set_penalty_ack_timeout(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_penalty_ack_timeout(integer) TO authenticated, postgres, service_role;

-- The permission backstop on a direct table write, the 672 shape:
-- platform_settings is writable by country admins under its RLS policy,
-- and a country admin without SETTINGS_EDIT is exactly who the policy
-- admits and the permission does not. Without this trigger the column
-- could be moved by a direct UPDATE with no PENALTY_ACK_TIMEOUT_SET
-- audit, bounded only by the CHECK.
CREATE OR REPLACE FUNCTION public.guard_penalty_ack_timeout()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NEW.penalty_ack_timeout_hours IS DISTINCT FROM OLD.penalty_ack_timeout_hours
     AND NOT (public.has_permission('SETTINGS_EDIT')
              AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change the penalty ack timeout';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.guard_penalty_ack_timeout() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_guard_penalty_ack_timeout ON public.platform_settings;
CREATE TRIGGER trg_guard_penalty_ack_timeout
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_penalty_ack_timeout();

-- ─────────── 2. the deadline on the penalty itself ───────────
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS ack_deadline_at timestamptz,
  ADD COLUMN IF NOT EXISTS ack_reminder_sent_at timestamptz,
  ADD COLUMN IF NOT EXISTS escalated_at timestamptz,
  ADD COLUMN IF NOT EXISTS escalation_evidence jsonb;

-- Backfill before the constraints: a pending row's deadline is its own
-- birth plus the setting now in force. Rows in terminal states keep NULL -
-- their deadline no longer governs anything, and inventing one for them
-- would rewrite history the audit already recorded.
UPDATE public.merchant_penalties
   SET ack_deadline_at = created_at + make_interval(hours => public._penalty_ack_timeout_hours())
 WHERE state = 'pending_ack' AND ack_deadline_at IS NULL;

ALTER TABLE public.merchant_penalties DROP CONSTRAINT IF EXISTS merchant_penalties_state_check;
ALTER TABLE public.merchant_penalties ADD CONSTRAINT merchant_penalties_state_check
  CHECK (state IN ('pending_ack', 'disputed', 'escalated', 'outstanding', 'collected', 'waived', 'rejected'));

-- Impossible states stay unrepresentable (1338's rule, extended): an
-- escalated row without its stamp and evidence, or a pending row with no
-- deadline, cannot be inserted by any path.
ALTER TABLE public.merchant_penalties
  ADD CONSTRAINT merchant_penalties_escalated_has_stamp
    CHECK (state <> 'escalated' OR (escalated_at IS NOT NULL AND escalation_evidence IS NOT NULL)),
  ADD CONSTRAINT merchant_penalties_pending_has_deadline
    CHECK (state <> 'pending_ack' OR ack_deadline_at IS NOT NULL);

-- The deadline is stamped by trigger, not by each insert path remembering
-- to: 1338's insert is one path today, and the next path is the one that
-- forgets. The stamp reads the setting at birth; a later setting change
-- does not move a deadline a merchant was already notified under.
CREATE OR REPLACE FUNCTION public._merchant_penalty_stamp_deadline()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.state = 'pending_ack' AND NEW.ack_deadline_at IS NULL THEN
    NEW.ack_deadline_at := coalesce(NEW.created_at, now())
      + make_interval(hours => public._penalty_ack_timeout_hours());
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_penalty_stamp_deadline() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS merchant_penalties_stamp_deadline ON public.merchant_penalties;
CREATE TRIGGER merchant_penalties_stamp_deadline
  BEFORE INSERT ON public.merchant_penalties
  FOR EACH ROW EXECUTE FUNCTION public._merchant_penalty_stamp_deadline();

CREATE INDEX IF NOT EXISTS merchant_penalties_pending_deadline_idx
  ON public.merchant_penalties (ack_deadline_at)
  WHERE state = 'pending_ack';
CREATE INDEX IF NOT EXISTS merchant_penalties_escalated_idx
  ON public.merchant_penalties (state, escalated_at)
  WHERE state = 'escalated';

COMMENT ON INDEX public.merchant_penalties_pending_deadline_idx IS
  '1384: the ack sweep queue - pending penalties by deadline, oldest first.';
COMMENT ON INDEX public.merchant_penalties_escalated_idx IS
  '1384: the escalated half of the admin review queue, oldest escalation first.';

-- ─────────── 3. the sweep: remind once, escalate on silence ───────────
-- Idempotent by construction, the 1237 shape: the reminder rung stamps
-- ack_reminder_sent_at and never selects a row that carries one; the
-- escalation rung only ever selects 'pending_ack' and restates that state
-- in its UPDATE, so a repeated or missed tick costs a scan, not a second
-- escalation. Each row is locked before its notification is written and
-- the state is rechecked at the stamp, so an acknowledgement committing
-- in the middle is never escalated over.
CREATE OR REPLACE FUNCTION public._merchant_penalty_ack_sweep()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.merchant_penalties%ROWTYPE;
  v_reminded integer := 0;
  v_escalated integer := 0;
  v_short text;
  v_captain_uid uuid;
  v_evidence jsonb;
  v_n integer;
BEGIN
  -- Rung 1: the reminder. Twelve hours is the last window in which a
  -- merchant who opens the app once a day still sees the warning before
  -- the deadline, on the same daily rhythm the 48-hour default assumes.
  FOR v_row IN
    SELECT * FROM public.merchant_penalties
     WHERE state = 'pending_ack'
       AND ack_reminder_sent_at IS NULL
       AND ack_deadline_at > now()
       AND ack_deadline_at <= now() + interval '12 hours'
     ORDER BY ack_deadline_at
     FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.merchant_penalties
       SET ack_reminder_sent_at = now()
     WHERE id = v_row.id AND state = 'pending_ack' AND ack_reminder_sent_at IS NULL;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      CONTINUE;
    END IF;
    v_reminded := v_reminded + 1;
    v_short := right(v_row.order_id::text, 6);
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT m.owner_user_id,
           'مهلة الإقرار بالغرامة قربت تخلص',
           'غرامة الطلب ' || v_short || ' (' ||
             trim(to_char(v_row.amount, 'FM999990.##')) ||
             ' جنيه) لسه مستنية قرارك، وفاضل أقل من 12 ساعة على مهلة الإقرار. اقر بيها فتتنفذ، أو اعترض عليها فتروح لمراجعة الإدارة. لو المهلة خلصت من غير قرار، الغرامة هتتصعّد للإدارة تقرر فيها.',
           'order',
           jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_ack_reminder',
                              'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                              'state', 'pending_ack', 'ack_deadline_at', v_row.ack_deadline_at),
           'high', true
      FROM public.merchants m WHERE m.id = v_row.merchant_id;
  END LOOP;

  -- Rung 2: escalation. The evidence snapshot is frozen at escalation so
  -- the admin decides on what was true when the deadline passed, not on
  -- whatever the row looks like when he opens it.
  FOR v_row IN
    SELECT * FROM public.merchant_penalties
     WHERE state = 'pending_ack'
       AND ack_deadline_at <= now()
     ORDER BY ack_deadline_at
     FOR UPDATE SKIP LOCKED
  LOOP
    SELECT jsonb_build_object(
             'order_id', v_row.order_id,
             'merchant_id', v_row.merchant_id,
             'driver_id', v_row.driver_id,
             'kind', v_row.kind,
             'amount', v_row.amount,
             'captain_share', v_row.captain_share,
             'platform_share', v_row.platform_share,
             'currency', v_row.currency,
             'reason', v_row.reason,
             'accepted_distance_km', v_row.accepted_distance_km,
             'arrival_distance_m', v_row.arrival_distance_m,
             'created_at', v_row.created_at,
             'ack_deadline_at', v_row.ack_deadline_at,
             'ack_reminder_sent_at', v_row.ack_reminder_sent_at,
             'escalated_at', now(),
             'notifications', coalesce((
               SELECT jsonb_agg(jsonb_build_object(
                        'event', n.data->>'event', 'created_at', n.created_at)
                      ORDER BY n.created_at)
                 FROM public.notifications n
                WHERE n.data->>'penalty_id' = v_row.id::text), '[]'::jsonb))
      INTO v_evidence;

    UPDATE public.merchant_penalties
       SET state = 'escalated', escalated_at = now(), escalation_evidence = v_evidence
     WHERE id = v_row.id AND state = 'pending_ack';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      CONTINUE;
    END IF;
    v_escalated := v_escalated + 1;
    v_short := right(v_row.order_id::text, 6);

    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT m.owner_user_id,
           'غرامة الطلب اتصعّدت لمراجعة الإدارة',
           'مهلة الإقرار بغرامة الطلب ' || v_short || ' (' ||
             trim(to_char(v_row.amount, 'FM999990.##')) ||
             ' جنيه) خلصت من غير إقرار ولا اعتراض، فالغرامة اتصعّدت للإدارة تقرر فيها. لسه تقدر تسجل اعتراضك، والإدارة هتشوفه مع قرارها.',
           'order',
           jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_escalated',
                              'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                              'state', 'escalated'),
           'high', true
      FROM public.merchants m WHERE m.id = v_row.merchant_id;

    IF v_row.driver_id IS NOT NULL THEN
      SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_row.driver_id;
      IF v_captain_uid IS NOT NULL THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        VALUES (v_captain_uid,
                'تعويضك قيد مراجعة الإدارة',
                'مهلة إقرار التاجر بغرامة الطلب ' || v_short ||
                  ' خلصت من غير قرار، فالغرامة اتصعّدت للإدارة. لسه مفيش تعويض اتحسب، وهنبلغك بقرار الإدارة.',
                'order',
                jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_escalated',
                                   'penalty_id', v_row.id, 'amount', v_row.captain_share,
                                   'state', 'escalated'),
                'normal', true);
      END IF;
    END IF;

    PERFORM public.write_audit('MERCHANT_PENALTY_ESCALATED', 'merchant_penalties', v_row.id::text,
      jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                         'amount', v_row.amount, 'created_at', v_row.created_at,
                         'ack_deadline_at', v_row.ack_deadline_at,
                         'ack_reminder_sent_at', v_row.ack_reminder_sent_at));
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'reminded', v_reminded, 'escalated', v_escalated);
END;
$function$;

COMMENT ON FUNCTION public._merchant_penalty_ack_sweep() IS
  '1384: reminds a merchant once inside the last 12 hours of his acknowledgement deadline and escalates a penalty whose deadline passed in silence to admin review with a frozen evidence snapshot. Moves no money; idempotent by stamp and state guard.';

REVOKE ALL ON FUNCTION public._merchant_penalty_ack_sweep() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._merchant_penalty_ack_sweep() TO postgres, service_role;

-- The timer, the 1237 shape: cron.schedule replaces in place, no
-- unschedule first, no exception handler swallowing a missing pg_cron -
-- 000_baseline creates the extension, and a database without it must fail
-- here rather than leave the deadline dark. Fifteen minutes bounds the
-- escalation delay at a quarter hour past the deadline.
SELECT cron.schedule('merchant-penalty-ack-sweep', '*/15 * * * *',
                     'SELECT public._merchant_penalty_ack_sweep()');

-- ─────────── 4. execution learns the escalated state ───────────
-- The live 1338 body with two anchored changes and no others: an admin
-- accept may execute from 'escalated' (the decision the escalation exists
-- to reach), and a merchant acknowledgement against 'escalated' answers
-- IN_ADMIN_REVIEW - after escalation the decision is the admin's, and an
-- acknowledgement that could still execute over the escalation would make
-- the deadline a suggestion. Everything else, including the H1/H2/F1
-- guards, is the body the chain already runs.
CREATE OR REPLACE FUNCTION public._execute_merchant_penalty(p_penalty_id uuid, p_actor uuid, p_via text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.merchant_penalties%ROWTYPE;
  v_captain_uid uuid;
  v_short text;
BEGIN
  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- An unknown via is refused by name (security HOLD non-blocking note on
  -- #1899): without this, a value naming neither door skips both
  -- via-guards below and executes a pending or disputed row. Unreachable
  -- by clients today - the function is revoked and its two callers pass
  -- literals - but the money path names its own doors.
  IF p_via IS NULL OR p_via NOT IN ('merchant_ack', 'admin_accept') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_VIA',
                              'penalty_id', v_row.id, 'via', p_via);
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'executed_at', v_row.executed_at);
  END IF;
  IF p_via = 'merchant_ack' AND v_row.state IN ('disputed', 'escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IN_ADMIN_REVIEW',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF p_via = 'admin_accept' AND v_row.state = 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state NOT IN ('pending_ack', 'disputed', 'escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_EXECUTABLE',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  -- A circular claim never executes (security HOLD F1-b on #1899). When the
  -- shop's owner and the penalty's driver are the same auth user there is
  -- no arm's-length dispute to review: the arrival evidence is
  -- self-supplied, the cancel self-issued, the objection self-filed, and
  -- execution would credit 15 of real earnings against a 20 debt the
  -- debit cannot yet collect - a repeatable manufactured-event payout, one
  -- per order. The refusal lives here, in the one money path, so neither
  -- door can execute it; reject remains the admin's decision for such
  -- rows, and the acknowledgement door already refuses the driver himself.
  IF v_row.driver_id IS NOT NULL AND EXISTS (
       SELECT 1
         FROM public.merchants m
         JOIN public.drivers d ON d.id = v_row.driver_id
        WHERE m.id = v_row.merchant_id
          AND m.owner_user_id = d.user_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CIRCULAR_CLAIM',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'outstanding',
         executed_at = now(),
         acknowledged_at = CASE WHEN p_via = 'merchant_ack' THEN now() ELSE acknowledged_at END,
         acknowledged_by = CASE WHEN p_via = 'merchant_ack' THEN p_actor ELSE acknowledged_by END,
         decided_at = CASE WHEN p_via = 'admin_accept' THEN now() ELSE decided_at END,
         decided_by = CASE WHEN p_via = 'admin_accept' THEN p_actor ELSE decided_by END,
         decision_note = CASE WHEN p_via = 'admin_accept' THEN p_note ELSE decision_note END
   WHERE id = v_row.id AND state = v_row.state;

  v_short := right(v_row.order_id::text, 6);

  -- The captain's share is credited now - at execution, not at collection of
  -- the merchant's 20: the platform carries the receivable, per the
  -- 2026-12-09 rule the 2026-12-12 decision left standing.
  IF v_row.driver_id IS NOT NULL AND v_row.captain_share > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES
      (v_row.driver_id, v_row.ride_id, v_row.order_id, 'cancellation_compensation',
       v_row.captain_share, v_row.currency,
       'Merchant cancelled after the captain arrived (order ' || left(v_row.order_id::text, 8) || ')');

    SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_row.driver_id;
    IF v_captain_uid IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      VALUES (v_captain_uid,
              'تعويض إلغاء بعد وصولك',
              'الطلب ' || v_short || ' اتلغى بعد ما وصلت المحل، والغرامة اتنفذت. اتحسبلك ' ||
                trim(to_char(v_row.captain_share, 'FM999990.##')) || ' جنيه تعويض في محفظتك.',
              'order',
              jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival',
                                 'penalty_id', v_row.id, 'amount', v_row.captain_share,
                                 'state', 'outstanding'),
              'normal', true);
    END IF;
  END IF;

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         'غرامة إلغاء بعد وصول الكابتن اتنفذت',
         'الطلب ' || v_short || ': غرامة ' ||
           trim(to_char(v_row.amount, 'FM999990.##')) ||
           ' جنيه بقت مستحقة عليك، وهتتخصم من رصيد التأمين لما يتفعل.',
         'order',
         jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_executed',
                            'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                            'state', 'outstanding'),
         'normal', true
    FROM public.merchants m WHERE m.id = v_row.merchant_id;

  PERFORM public.write_audit('MERCHANT_PENALTY_EXECUTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'captain_share', v_row.captain_share,
                       'via', p_via, 'actor', p_actor));

  RETURN jsonb_build_object('ok', true, 'code', 'EXECUTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'amount', v_row.amount, 'currency', v_row.currency,
                            'state', 'outstanding', 'via', p_via,
                            'executed_at', now());
END;
$function$;
REVOKE ALL ON FUNCTION public._execute_merchant_penalty(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;

-- ─────────── 5. an objection after escalation is still heard ───────────
-- The live objection door with one inserted branch: on an escalated
-- penalty the objection is recorded (objected_at + note, once) and the
-- row stays escalated for the admin already deciding it. Escalation
-- happened because the merchant was silent; the first thing that silence
-- must not cost him is the right to speak before the decision lands. A
-- second objection answers ALREADY_ESCALATED with the first one's stamp,
-- so the record the admin reads cannot be rewritten.
CREATE OR REPLACE FUNCTION public.merchant_object_merchant_penalty(p_penalty_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_owner uuid;
  v_captain_uid uuid;
  v_short text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_row.merchant_id;
  IF v_owner IS NULL OR v_owner IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  IF v_row.state = 'disputed' THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'objected_at', v_row.objected_at);
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  -- 1384: after escalation the decision is the admin's, but the merchant's
  -- objection is still recorded - once - on the row being decided.
  IF v_row.state = 'escalated' THEN
    IF v_row.objected_at IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_ESCALATED',
                                'penalty_id', v_row.id, 'state', v_row.state,
                                'objected_at', v_row.objected_at,
                                'escalated_at', v_row.escalated_at);
    END IF;
    UPDATE public.merchant_penalties
       SET objected_at = now(), objection_note = p_note
     WHERE id = v_row.id AND state = 'escalated' AND objected_at IS NULL;
    PERFORM public.write_audit('MERCHANT_PENALTY_ESCALATED_OBJECTION', 'merchant_penalties', v_row.id::text,
      jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                         'amount', v_row.amount, 'objection_note', p_note,
                         'escalated_at', v_row.escalated_at));
    RETURN jsonb_build_object('ok', true, 'code', 'ESCALATED_OBJECTION_RECORDED',
                              'penalty_id', v_row.id, 'order_id', v_row.order_id,
                              'state', 'escalated', 'objected_at', now(),
                              'escalated_at', v_row.escalated_at);
  END IF;
  IF v_row.state <> 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_PENDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'disputed', objected_at = now(), objection_note = p_note
   WHERE id = v_row.id AND state = 'pending_ack';

  v_short := right(v_row.order_id::text, 6);
  IF v_row.driver_id IS NOT NULL THEN
    SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_row.driver_id;
    IF v_captain_uid IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      VALUES (v_captain_uid,
              'تعويضك قيد مراجعة الإدارة',
              'التاجر اعترض على غرامة الطلب ' || v_short ||
                '، والموضوع عند الإدارة للمراجعة. لسه مفيش تعويض اتحسب، وهنبلغك بالقرار.',
              'order',
              jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_disputed',
                                 'penalty_id', v_row.id, 'amount', v_row.captain_share,
                                 'state', 'disputed'),
              'normal', true);
    END IF;
  END IF;

  PERFORM public.write_audit('MERCHANT_PENALTY_DISPUTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'objection_note', p_note));

  RETURN jsonb_build_object('ok', true, 'code', 'DISPUTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'state', 'disputed', 'objected_at', now());
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_object_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_object_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 6. the admin decides an escalated penalty ───────────
-- The live 1339 decision door with the decidable states widened to
-- 'disputed' and 'escalated' - the H1 NULL-decision guard, the F1-a
-- party guard, and the H2 ESCALATION_RESOLVE-plus-write-scope authority
-- all stand exactly as 1339 wrote them. A penalty still inside its
-- acknowledgement deadline still answers NOT_DISPUTED: un-escalated
-- silence is the merchant's to break until his deadline, and this door
-- does not execute over it. The reject notification names the route
-- honestly - an escalated merchant never objected, so his message does
-- not tell him his objection was accepted.
CREATE OR REPLACE FUNCTION public.admin_decide_merchant_penalty(p_penalty_id uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_short text;
  v_region uuid;
  v_was_escalated boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- NULL is named explicitly: `p_decision NOT IN (...)` is NULL for a NULL
  -- decision, so the guard was bypassed and execution fell through to the
  -- reject branch - a malformed call terminally rejected the claim
  -- (code-review HOLD H1 on #1899).
  IF p_decision IS NULL OR p_decision NOT IN ('accept', 'reject') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION',
                              'decision', p_decision);
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- A party to the penalty does not decide it (security HOLD F1-a on
  -- #1899). An admin who is the penalty's driver accepting his own
  -- disputed claim is the self-execution the acknowledgement door refuses,
  -- returning through the decision door for anyone holding both roles; an
  -- admin who owns the shop deciding his own penalty is the same conflict
  -- from the other side. Under the row lock, before any state answer.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- Authority (owner ruling 2026-12-05, recorded in 1174): ruling on a
  -- captain's debt requires the resolve permission scoped to the shop's
  -- region, plus the write scope; is_admin() alone is not authority (H2).
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('ESCALATION_RESOLVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'ESCALATION_RESOLVE');
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'executed_at', v_row.executed_at);
  END IF;
  IF v_row.state = 'rejected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_DECIDED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'decided_by', v_row.decided_by, 'decided_at', v_row.decided_at);
  END IF;
  IF v_row.state = 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state NOT IN ('disputed', 'escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  -- 1384: an escalated penalty reaches this door by silence, not by
  -- objection; the reject message and the audit name the route honestly.
  v_was_escalated := v_row.state = 'escalated';

  IF p_decision = 'accept' THEN
    RETURN public._execute_merchant_penalty(v_row.id, v_uid, 'admin_accept', p_note);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'rejected', decided_at = now(), decided_by = v_uid,
         decision_note = p_note
   WHERE id = v_row.id AND state IN ('disputed', 'escalated');

  v_short := right(v_row.order_id::text, 6);
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         CASE WHEN v_was_escalated THEN 'قرار الإدارة في غرامة الطلب'
              ELSE 'اعتراضك على الغرامة اتقبل' END,
         'الإدارة راجعت غرامة الطلب ' || v_short || ' وقررت رفضها. مفيش مبلغ مستحق عليك في الغرامة دي.',
         'order',
         jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_rejected',
                            'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                            'state', 'rejected'),
         'normal', true
    FROM public.merchants m WHERE m.id = v_row.merchant_id;

  IF v_row.driver_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT d.user_id,
           'قرار الإدارة في تعويض الطلب',
           'الإدارة راجعت غرامة الطلب ' || v_short || ' وقررت رفضها، فمفيش تعويض هيتحسب على الطلب ده.',
           'order',
           jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_rejected',
                              'penalty_id', v_row.id, 'amount', v_row.captain_share,
                              'state', 'rejected'),
           'normal', true
      FROM public.drivers d WHERE d.id = v_row.driver_id;
  END IF;

  PERFORM public.write_audit('MERCHANT_PENALTY_REJECTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'decided_by', v_uid,
                       'decision_note', p_note,
                       'via', CASE WHEN v_was_escalated THEN 'escalated' ELSE 'disputed' END));

  RETURN jsonb_build_object('ok', true, 'code', 'REJECTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'amount', v_row.amount, 'currency', v_row.currency,
                            'state', 'rejected', 'decided_by', v_uid,
                            'decided_at', now());
END;
$function$;

COMMENT ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) IS
  '1384: the admin decision on a disputed or escalated merchant penalty. Accept executes it exactly once (captain credited, debt outstanding); reject records the decision and moves no money. Refuses non-admins, parties, out-of-scope admins, penalties still inside their acknowledgement deadline, and second decisions by name.';

REVOKE ALL ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) TO authenticated, postgres, service_role;

-- ─────────── 7. the read surfaces carry the deadline ───────────
-- The live read bodies with columns appended, never re-authored: the
-- merchant's list gains his deadline and escalation stamp, the captain's
-- claims gain the decision and escalation stamps, and the admin queue
-- gains the deadline, the escalation stamp, and the frozen evidence -
-- keeping 1339's region-scope filter and the owner/driver ids the
-- circular-claim check reads (H2/F1-b). State 'review' reads disputed
-- and escalated together; the default stays 'disputed'.
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);
CREATE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, reason text, created_at timestamp with time zone, objected_at timestamp with time zone, executed_at timestamp with time zone, decided_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  -- Every shop the caller owns, not one picked by LIMIT 1: this list is the
  -- surface the merchant acknowledges or objects from, and a second shop's
  -- pending penalty hidden by an arbitrary pick is a claim nobody can act on.
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.amount, p.currency, p.state, p.reason, p.created_at,
           p.objected_at, p.executed_at, p.decided_at, p.ack_deadline_at, p.escalated_at
      FROM public.merchant_penalties p
      JOIN public.merchants m ON m.id = p.merchant_id
     WHERE m.owner_user_id = v_uid
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

DROP FUNCTION IF EXISTS public.captain_my_penalty_claims(integer);
CREATE FUNCTION public.captain_my_penalty_claims(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, created_at timestamp with time zone, executed_at timestamp with time zone, decided_at timestamp with time zone, escalated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  SELECT d.id INTO v_driver FROM public.drivers d WHERE d.user_id = v_uid;
  IF v_driver IS NULL THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.captain_share, p.currency, p.state,
           p.created_at, p.executed_at, p.decided_at, p.escalated_at
      FROM public.merchant_penalties p
     WHERE p.driver_id = v_driver
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_my_penalty_claims(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_my_penalty_claims(integer) TO authenticated, postgres, service_role;

DROP FUNCTION IF EXISTS public.admin_list_merchant_penalties(text, integer);
CREATE FUNCTION public.admin_list_merchant_penalties(p_state text DEFAULT 'disputed'::text, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, merchant_id uuid, merchant_name text, order_id uuid, driver_id uuid, amount numeric, captain_share numeric, platform_share numeric, currency text, state text, reason text, accepted_distance_km numeric, arrival_distance_m numeric, objection_note text, objected_at timestamp with time zone, created_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone, escalation_evidence jsonb, owner_user_id uuid, driver_user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN;
  END IF;
  -- Visibility follows 1174's read: any active admin may read the queue,
  -- but a scoped admin sees his own region only - the split and the
  -- objection notes in these rows are not every region's to read (H2).
  -- owner_user_id and driver_user_id ride along so the reviewing admin can
  -- see a circular claim (both sides one user) before deciding it (F1-b).
  RETURN QUERY
    SELECT p.id, p.merchant_id, m.name, p.order_id, p.driver_id, p.amount,
           p.captain_share, p.platform_share, p.currency, p.state, p.reason,
           p.accepted_distance_km, p.arrival_distance_m, p.objection_note,
           p.objected_at, p.created_at, p.ack_deadline_at, p.escalated_at, p.escalation_evidence, m.owner_user_id, d.user_id
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN public.drivers d ON d.id = p.driver_id
     WHERE ((p_state = 'review' AND p.state IN ('disputed', 'escalated')) OR p.state = p_state)
       AND public._region_in_scope(auth.uid(), public._merchant_region(p.merchant_id))
     ORDER BY COALESCE(p.objected_at, p.escalated_at, p.created_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_merchant_penalties(text, integer) IS
  '1384: the admin penalty queue by state (disputed by default; ''review'' is disputed + escalated together), region-scoped as 1339 left it, with the evidence, the merchant objection, and the escalation snapshot the decision rests on. Non-admins see an empty list.';

REVOKE ALL ON FUNCTION public.admin_list_merchant_penalties(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_penalties(text, integer) TO authenticated, postgres, service_role;

DROP VIEW IF EXISTS public.merchant_penalties_pending_review;
CREATE VIEW public.merchant_penalties_pending_review
WITH (security_invoker = true) AS
SELECT p.id,
       p.merchant_id,
       m.name AS merchant_name,
       m.owner_user_id,
       p.order_id,
       p.ride_id,
       p.driver_id,
       d.user_id AS driver_user_id,
       p.kind,
       p.amount,
       p.captain_share,
       p.platform_share,
       p.currency,
       p.state,
       p.reason,
       p.accepted_distance_km,
       p.arrival_distance_m,
       p.objection_note,
       p.objected_at,
       p.ack_deadline_at,
       p.escalated_at,
       p.escalation_evidence,
       p.created_at,
       (now() - COALESCE(p.objected_at, p.escalated_at)) AS waiting_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
  LEFT JOIN public.drivers d ON d.id = p.driver_id
 WHERE p.state IN ('disputed', 'escalated');

COMMENT ON VIEW public.merchant_penalties_pending_review IS
  '1384: every merchant penalty under admin review - objected to, or escalated after the acknowledgement deadline passed in silence - with the objection or the frozen escalation evidence and how long it has waited.';

REVOKE ALL ON public.merchant_penalties_pending_review FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_pending_review TO service_role;

-- ─────────── 8. the birth notification names the deadline ───────────
-- Anchored patch on 1338's merchant_cancel_order_after_arrival, the 1339
-- discipline: each anchor must occur exactly once in the live body or the
-- file refuses, because a body that does not match the pin is a body this
-- file was not written against. Three anchors: a deadline variable in the
-- DECLARE block, its read after the penalty insert (the trigger has
-- stamped it by then), and the merchant notification naming the deadline
-- and what silence does.
DO $patch$
DECLARE
  v_def text;
  v_new text;
  v_n integer;
  c_decl_old constant text := $lit$  v_captain_uid uuid;
BEGIN$lit$;
  c_decl_new constant text := $lit$  v_captain_uid uuid;
  v_ack_deadline timestamptz;
BEGIN$lit$;
  c_read_old constant text := $lit$    IF v_penalty_id IS NULL THEN
      SELECT p.id INTO v_penalty_id FROM public.merchant_penalties p
       WHERE p.order_id = p_order_id AND p.kind = 'cancel_after_captain_arrival';
    END IF;$lit$;
  c_read_new constant text := $lit$    IF v_penalty_id IS NULL THEN
      SELECT p.id INTO v_penalty_id FROM public.merchant_penalties p
       WHERE p.order_id = p_order_id AND p.kind = 'cancel_after_captain_arrival';
    END IF;

    -- 1384: the deadline the trigger stamped at birth, read back so the
    -- notification below names the same deadline the sweep will enforce.
    SELECT p.ack_deadline_at INTO v_ack_deadline FROM public.merchant_penalties p
     WHERE p.id = v_penalty_id;$lit$;
  c_note_old constant text := $lit$              ' جنيه معلقة: اقر بيها فتتنفذ وتتخصم من رصيد التأمين لما يتفعل، أو اعترض عليها فتروح لمراجعة الإدارة.',
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival',
                               'penalty_id', v_penalty_id,
                               'penalty_amount', v_penalty, 'state', 'pending_ack'),$lit$;
  c_note_new constant text := $lit$              ' جنيه معلقة: اقر بيها فتتنفذ وتتخصم من رصيد التأمين لما يتفعل، أو اعترض عليها فتروح لمراجعة الإدارة. عندك مهلة للإقرار أو الاعتراض لحد ' ||
              to_char(v_ack_deadline AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') ||
              '، ولو المهلة خلصت من غير قرار الغرامة هتتصعّد للإدارة تقرر فيها.',
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival',
                               'penalty_id', v_penalty_id,
                               'penalty_amount', v_penalty, 'state', 'pending_ack',
                               'ack_deadline_at', v_ack_deadline),$lit$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'merchant_cancel_order_after_arrival';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1384: public.merchant_cancel_order_after_arrival does not exist; nothing to patch';
  END IF;
  IF position('v_ack_deadline' IN v_def) > 0 THEN
    RAISE NOTICE '1384: merchant_cancel_order_after_arrival already names the deadline, skipped';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, c_decl_old, ''))) / length(c_decl_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1384: declaration anchor occurs % times (want 1) - body drifted, re-pin', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, c_read_old, ''))) / length(c_read_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1384: deadline-read anchor occurs % times (want 1) - body drifted, re-pin', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, c_note_old, ''))) / length(c_note_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1384: notification anchor occurs % times (want 1) - body drifted, re-pin', v_n;
  END IF;
  v_new := replace(replace(replace(v_def, c_decl_old, c_decl_new), c_read_old, c_read_new), c_note_old, c_note_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1384: merchant_cancel_order_after_arrival body was not changed';
  END IF;
  EXECUTE v_new;
END;
$patch$;

-- ─────────── 9. postchecks: behaviour, not text ───────────
DO $postcheck$
DECLARE
  v_mid uuid := gen_random_uuid();
  v_oid uuid := gen_random_uuid();
  v_pid uuid;
  v_deadline timestamptz;
  v_job integer;
  v_hours integer;
BEGIN
  -- The setting exists and reads inside its bounds.
  v_hours := public._penalty_ack_timeout_hours();
  IF v_hours IS NULL OR v_hours < 1 OR v_hours > 720 THEN
    RAISE EXCEPTION '1384 postcheck: penalty ack timeout reads % (want 1..720)', v_hours;
  END IF;

  -- The timer is registered.
  SELECT count(*) INTO v_job FROM cron.job WHERE jobname = 'merchant-penalty-ack-sweep' AND active;
  IF v_job <> 1 THEN
    RAISE EXCEPTION '1384 postcheck: merchant-penalty-ack-sweep cron job missing or inactive (count %)', v_job;
  END IF;

  BEGIN
    INSERT INTO auth.users(id, email)
      SELECT x, x::text || '@example.invalid'
        FROM unnest(ARRAY[v_mid, v_oid]) x;
    INSERT INTO public.users(id, email, role, full_name, phone)
      SELECT x, x::text || '@example.invalid', 'customer', '1384 postcheck',
             '+2010928' || lpad((row_number() over ())::text, 5, '0')
        FROM unnest(ARRAY[v_mid, v_oid]) x ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                                 latitude, longitude)
      VALUES (v_mid, v_mid, '1384 postcheck shop', 'active', true, 20, 20, 30.0, 31.0);
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status,
                              payment_status, payment_method, subtotal, delivery_fee, total_amount)
      VALUES (v_oid, v_oid, v_mid, '1384 postcheck shop', 'cancelled',
              'pending', 'cash', 100, 20, 120);

    -- The trigger stamps a deadline on a penalty born without one.
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share, state)
      VALUES (v_mid, v_oid, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack')
      RETURNING id, ack_deadline_at INTO v_pid, v_deadline;
    IF v_deadline IS NULL THEN
      RAISE EXCEPTION '1384 postcheck: a pending penalty was born with no ack deadline';
    END IF;
    IF v_deadline <= now() THEN
      RAISE EXCEPTION '1384 postcheck: a newborn penalty deadline % is not in the future', v_deadline;
    END IF;

    -- An escalated row without its stamp and evidence is unrepresentable.
    BEGIN
      UPDATE public.merchant_penalties SET state = 'escalated' WHERE id = v_pid;
      RAISE EXCEPTION '1384 postcheck: merchant_penalties accepted an escalated row with no stamp or evidence';
    EXCEPTION WHEN check_violation THEN
      NULL;
    END;

    -- The sweep escalates a past-deadline row and moves no money.
    UPDATE public.merchant_penalties
       SET ack_deadline_at = now() - interval '1 minute' WHERE id = v_pid;
    PERFORM public._merchant_penalty_ack_sweep();
    IF NOT EXISTS (SELECT 1 FROM public.merchant_penalties
                    WHERE id = v_pid AND state = 'escalated'
                      AND escalated_at IS NOT NULL AND escalation_evidence IS NOT NULL) THEN
      RAISE EXCEPTION '1384 postcheck: the sweep did not escalate a past-deadline penalty';
    END IF;
    IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = v_oid) THEN
      RAISE EXCEPTION '1384 postcheck: escalation moved money (an earning row exists)';
    END IF;

    -- A second sweep is a no-op on the escalated row.
    PERFORM public._merchant_penalty_ack_sweep();
    IF (SELECT count(*) FROM public.notifications
         WHERE data->>'penalty_id' = v_pid::text
           AND data->>'event' = 'cancel_after_arrival_escalated') <> 1 THEN
      RAISE EXCEPTION '1384 postcheck: a repeated sweep re-escalated or re-notified';
    END IF;

    RAISE EXCEPTION '1384 postcheck rollback';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> '1384 postcheck rollback' THEN
      RAISE;
    END IF;
  END;
END;
$postcheck$;
