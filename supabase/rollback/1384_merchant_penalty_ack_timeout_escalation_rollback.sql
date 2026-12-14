-- Rollback for 1384_merchant_penalty_ack_timeout_escalation.sql.
-- Restores the 1338/1339 state machine: no acknowledgement deadline, no
-- escalation, no sweep. Rolling back reopens Q-17 (a silent merchant's
-- penalty waits forever); it exists so the migration can be undone, not
-- as a state to stay in.
--
-- Refuses while escalated rows exist: an admin decides them first (accept
-- or reject through admin_decide_merchant_penalty), because silently
-- mapping them back to pending_ack would resurrect deadlines that have
-- already passed and re-escalate on re-apply with a second evidence
-- snapshot. Decided escalations keep their decision stamps and audit
-- rows; only the machinery is removed.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $guard$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.merchant_penalties WHERE state = 'escalated';
  IF v_n > 0 THEN
    RAISE EXCEPTION '1384 rollback: % escalated penalties still await an admin decision; decide them before rolling back', v_n;
  END IF;
END;
$guard$;

SELECT cron.unschedule('merchant-penalty-ack-sweep');
DROP FUNCTION IF EXISTS public._merchant_penalty_ack_sweep();
DROP TRIGGER IF EXISTS merchant_penalties_stamp_deadline ON public.merchant_penalties;
DROP FUNCTION IF EXISTS public._merchant_penalty_stamp_deadline();
DROP INDEX IF EXISTS public.merchant_penalties_pending_deadline_idx;
DROP INDEX IF EXISTS public.merchant_penalties_escalated_idx;
ALTER TABLE public.merchant_penalties DROP CONSTRAINT IF EXISTS merchant_penalties_escalated_has_stamp;
ALTER TABLE public.merchant_penalties DROP CONSTRAINT IF EXISTS merchant_penalties_pending_has_deadline;
ALTER TABLE public.merchant_penalties DROP CONSTRAINT IF EXISTS merchant_penalties_state_check;
ALTER TABLE public.merchant_penalties ADD CONSTRAINT merchant_penalties_state_check
  CHECK (state IN ('pending_ack', 'disputed', 'outstanding', 'collected', 'waived', 'rejected'));
DROP VIEW IF EXISTS public.merchant_penalties_pending_review;
ALTER TABLE public.merchant_penalties
  DROP COLUMN IF EXISTS ack_deadline_at,
  DROP COLUMN IF EXISTS ack_reminder_sent_at,
  DROP COLUMN IF EXISTS escalated_at,
  DROP COLUMN IF EXISTS escalation_evidence;
DROP TRIGGER IF EXISTS trg_guard_penalty_ack_timeout ON public.platform_settings;
DROP FUNCTION IF EXISTS public.guard_penalty_ack_timeout();
DROP FUNCTION IF EXISTS public.admin_set_penalty_ack_timeout(integer);
DROP FUNCTION IF EXISTS public._penalty_ack_timeout_hours();
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS penalty_ack_timeout_hours;

-- The 1338/1339 bodies, restored verbatim (dumped from the live chain).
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
  IF p_via = 'merchant_ack' AND v_row.state = 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IN_ADMIN_REVIEW',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF p_via = 'admin_accept' AND v_row.state = 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state NOT IN ('pending_ack', 'disputed') THEN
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
  IF v_row.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  IF p_decision = 'accept' THEN
    RETURN public._execute_merchant_penalty(v_row.id, v_uid, 'admin_accept', p_note);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'rejected', decided_at = now(), decided_by = v_uid,
         decision_note = p_note
   WHERE id = v_row.id AND state = 'disputed';

  v_short := right(v_row.order_id::text, 6);
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         'اعتراضك على الغرامة اتقبل',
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
                       'decision_note', p_note));

  RETURN jsonb_build_object('ok', true, 'code', 'REJECTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'amount', v_row.amount, 'currency', v_row.currency,
                            'state', 'rejected', 'decided_by', v_uid,
                            'decided_at', now());
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) TO authenticated, postgres, service_role;

DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);
CREATE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, reason text, created_at timestamp with time zone, objected_at timestamp with time zone, executed_at timestamp with time zone, decided_at timestamp with time zone)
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
           p.objected_at, p.executed_at, p.decided_at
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
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, created_at timestamp with time zone, executed_at timestamp with time zone)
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
           p.created_at, p.executed_at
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
 RETURNS TABLE(id uuid, merchant_id uuid, merchant_name text, order_id uuid, driver_id uuid, amount numeric, captain_share numeric, platform_share numeric, currency text, state text, reason text, accepted_distance_km numeric, arrival_distance_m numeric, objection_note text, objected_at timestamp with time zone, created_at timestamp with time zone, owner_user_id uuid, driver_user_id uuid)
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
           p.objected_at, p.created_at, m.owner_user_id, d.user_id
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN public.drivers d ON d.id = p.driver_id
     WHERE p.state = p_state
       AND public._region_in_scope(auth.uid(), public._merchant_region(p.merchant_id))
     ORDER BY COALESCE(p.objected_at, p.created_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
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
       p.reason,
       p.accepted_distance_km,
       p.arrival_distance_m,
       p.objection_note,
       p.objected_at,
       p.created_at,
       (now() - p.objected_at) AS waiting_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
  LEFT JOIN public.drivers d ON d.id = p.driver_id
 WHERE p.state = 'disputed';
REVOKE ALL ON public.merchant_penalties_pending_review FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_pending_review TO service_role;


-- Reverse the birth-notification patch by exact anchor (the 1374 shape).
DO $rollback$
DECLARE
  v_def text;
  v_new text;
  v_n integer;
  c_decl_new constant text := $lit$  v_captain_uid uuid;
  v_ack_deadline timestamptz;
BEGIN$lit$;
  c_decl_old constant text := $lit$  v_captain_uid uuid;
BEGIN$lit$;
  c_read_new constant text := $lit$    IF v_penalty_id IS NULL THEN
      SELECT p.id INTO v_penalty_id FROM public.merchant_penalties p
       WHERE p.order_id = p_order_id AND p.kind = 'cancel_after_captain_arrival';
    END IF;

    -- 1384: the deadline the trigger stamped at birth, read back so the
    -- notification below names the same deadline the sweep will enforce.
    SELECT p.ack_deadline_at INTO v_ack_deadline FROM public.merchant_penalties p
     WHERE p.id = v_penalty_id;$lit$;
  c_read_old constant text := $lit$    IF v_penalty_id IS NULL THEN
      SELECT p.id INTO v_penalty_id FROM public.merchant_penalties p
       WHERE p.order_id = p_order_id AND p.kind = 'cancel_after_captain_arrival';
    END IF;$lit$;
  c_note_new constant text := $lit$              ' جنيه معلقة: اقر بيها فتتنفذ وتتخصم من رصيد التأمين لما يتفعل، أو اعترض عليها فتروح لمراجعة الإدارة. عندك مهلة للإقرار أو الاعتراض لحد ' ||
              to_char(v_ack_deadline AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') ||
              '، ولو المهلة خلصت من غير قرار الغرامة هتتصعّد للإدارة تقرر فيها.',
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival',
                               'penalty_id', v_penalty_id,
                               'penalty_amount', v_penalty, 'state', 'pending_ack',
                               'ack_deadline_at', v_ack_deadline),$lit$;
  c_note_old constant text := $lit$              ' جنيه معلقة: اقر بيها فتتنفذ وتتخصم من رصيد التأمين لما يتفعل، أو اعترض عليها فتروح لمراجعة الإدارة.',
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival',
                               'penalty_id', v_penalty_id,
                               'penalty_amount', v_penalty, 'state', 'pending_ack'),$lit$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'merchant_cancel_order_after_arrival';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1384 rollback: merchant_cancel_order_after_arrival is missing';
  END IF;
  IF position('v_ack_deadline' IN v_def) = 0 THEN
    RAISE NOTICE '1384 rollback: deadline patch already absent';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, c_decl_new, ''))) / length(c_decl_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1384 rollback: declaration anchor occurs % times (want 1)', v_n; END IF;
  v_n := (length(v_def) - length(replace(v_def, c_read_new, ''))) / length(c_read_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1384 rollback: deadline-read anchor occurs % times (want 1)', v_n; END IF;
  v_n := (length(v_def) - length(replace(v_def, c_note_new, ''))) / length(c_note_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1384 rollback: notification anchor occurs % times (want 1)', v_n; END IF;
  v_new := replace(replace(replace(v_def, c_decl_new, c_decl_old), c_read_new, c_read_old), c_note_new, c_note_old);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1384 rollback: merchant_cancel_order_after_arrival body was not changed';
  END IF;
  EXECUTE v_new;
END;
$rollback$;

