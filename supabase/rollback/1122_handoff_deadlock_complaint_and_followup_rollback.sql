-- Rollback of 1122: restore 907's two bodies and 533's resolve, drop the merchant path and
-- the sweep.
--
-- driver_file_handoff_complaint goes back to the 907 body, which refuses a captain who has
-- already confirmed (:676). _direct_handoff_captain_change goes back to the 907 body, which
-- writes a captain's id into complaint_filed_by on every complaint it carries.
-- owner_resolve_handoff goes back to the 533 body (:716-727), which closes the follow-up
-- without asking whether the goods obligation was settled - the state this file leaves is
-- the pre-1122 state, guard and all.
--
-- merchant_file_handoff_complaint is dropped, the follow-up sweep and its cron job with it,
-- and complaint_side is dropped last: after this file runs the merchant has no complaint path,
-- so the column would record nothing. The rows that carry it lose their side, and that is the
-- one loss this rollback takes. It is the pre-1122 state.
--
-- The two restored bodies are copied from 907 in the tree rather than retyped.

DROP FUNCTION IF EXISTS public._handoff_followup_announce();
DROP FUNCTION IF EXISTS public.merchant_file_handoff_complaint(uuid, text);
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'handoff-followup-announce') THEN
    PERFORM cron.unschedule('handoff-followup-announce');
  END IF;
END $cron$;

-- 907:605-637
CREATE OR REPLACE FUNCTION public._direct_handoff_captain_change()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    RAISE WARNING '907: handoff % is %; it stays with the captain it names', OLD.order_id, OLD.state;
    NEW.driver_id := OLD.driver_id;
    RETURN NEW;
  END IF;
  -- A complaint moves with the order. Who filed it, when and why are facts about the
  -- complaint, not about the captain, so they are carried over rather than cleared.
  -- The test is on the new row as well as the old one: a caller that files a complaint
  -- and changes the captain in the same statement is a complaint arriving with a move,
  -- and the record wins over the state machine rather than being rewritten by it.
  IF OLD.state = 'complaint' OR NEW.state = 'complaint' OR NEW.complaint_filed_by IS NOT NULL THEN
    -- a confirmation belongs to the captain who gave it, and this row now names
    -- another one; a complaint carries none by construction (the filer refuses a
    -- row that has one), so this clears nothing in practice and closes the path
    -- where a row acquired one another way
    NEW.driver_confirmed_at := NULL;
    NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
    NEW.complaint_reason := COALESCE(NEW.complaint_reason, OLD.complaint_reason);
    NEW.state := 'complaint';
    RETURN NEW;
  END IF;
  NEW.driver_confirmed_at := NULL;
  NEW.state := CASE WHEN NEW.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'pending' END;
  RETURN NEW;
END;
$function$;

-- 907:664-697
CREATE OR REPLACE FUNCTION public.driver_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF h.state IN ('both_confirmed', 'resolved') OR h.driver_confirmed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  -- Counted by who filed, not by who holds the row now: a handoff that moved after
  -- the complaint would otherwise charge one captain's complaint to the next.
  IF (SELECT count(*) FROM public.direct_handoffs x
       WHERE x.complaint_filed_by = h.driver_id
         AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs
     SET state = 'complaint', complaint_reason = v_reason, complaint_at = now(),
         complaint_filed_by = h.driver_id
   WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى سائق: لم يستلم أجرة التوصيل', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من السائق.',
         'handoff_complaint', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- 533:716-727
CREATE OR REPLACE FUNCTION public.owner_resolve_handoff(p_order_id uuid, p_notes text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  UPDATE public.direct_handoffs SET state = 'resolved', resolved_by = auth.uid(), resolved_at = now(), resolve_notes = left(btrim(COALESCE(p_notes, '')), 300)
   WHERE order_id = p_order_id AND state <> 'resolved';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

ALTER TABLE public.direct_handoffs DROP CONSTRAINT IF EXISTS direct_handoffs_complaint_side_check;
ALTER TABLE public.direct_handoffs DROP COLUMN IF EXISTS complaint_side;
