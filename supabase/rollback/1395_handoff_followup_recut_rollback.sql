-- Rollback of 1395: restore the four pinned pre-images, drop the
-- merchant path, the sweep, its cron job and the column.
--
-- What this reopens, stated plainly: driver_file_handoff_complaint goes
-- back to 907's body (1890 / 4ff37a5f42122d675f387f45810a6117), which
-- refuses a captain who has already confirmed - the first confirmer is
-- locked out again. The merchant has no complaint path at any state.
-- _direct_handoff_captain_change goes back to 907's body (1638 /
-- 73c78d9e46e8d4146740ce8dfcb4c995): a settled handoff's captain change
-- is silently reverted into a WARNING again, and the filer backfill is
-- unconditional again. owner_resolve_handoff goes back to 533's body
-- (466 / 33737ef0310d6d8773b55be4d494d51d), which closes the follow-up
-- without asking whether the goods obligation was settled.
-- admin_list_handoff_followups goes back to 533's body (731 /
-- 9ce1e2f61a02a995ceae31756474b889), which returns the complaint
-- reason and not the side - the owner's list cannot tell a merchant's
-- complaint from a captain's again. The stuck list stops announcing
-- itself. complaint_side is dropped last: after
-- this file runs neither complaint path records a side, so the column
-- would record nothing; rows that carry it lose their side, and that
-- is the one loss this rollback takes. It is the pre-1395 state.
--
-- Pinned at both ends: this file refuses unless each of the four
-- bodies is either 1395's post-image or already the pre-image, and it
-- verifies each restored body against the pre-image digest. A drifted
-- body is read by a person, not rolled back over.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

SET LOCAL lock_timeout = '10s';

DO $pre1395rb$
DECLARE v_src text; v_len int; v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF NOT ((v_len = 2036 AND v_md5 = '61f58f2f22f464d33c61f621d17fe7ee')
       OR (v_len = 1890 AND v_md5 = '4ff37a5f42122d675f387f45810a6117')) THEN
    RAISE EXCEPTION '1395 rollback: driver is neither the post-image nor the pre-image (stripped length %, md5 %) - read the difference before rolling back', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF NOT ((v_len = 2443 AND v_md5 = '6464d3512d0bde38067c27a6e0501564')
       OR (v_len = 1638 AND v_md5 = '73c78d9e46e8d4146740ce8dfcb4c995')) THEN
    RAISE EXCEPTION '1395 rollback: captain-change is neither the post-image nor the pre-image (stripped length %, md5 %) - read the difference before rolling back', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF NOT ((v_len = 1191 AND v_md5 = '1d44f8e652c2e2969d255d5190310052')
       OR (v_len = 466 AND v_md5 = '33737ef0310d6d8773b55be4d494d51d')) THEN
    RAISE EXCEPTION '1395 rollback: owner-resolve is neither the post-image nor the pre-image (stripped length %, md5 %) - read the difference before rolling back', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF NOT ((v_len = 765 AND v_md5 = 'be7414d64d7c9532257d4c57ade91cb2')
       OR (v_len = 731 AND v_md5 = '9ce1e2f61a02a995ceae31756474b889')) THEN
    RAISE EXCEPTION '1395 rollback: admin list is neither the post-image nor the pre-image (stripped length %, md5 %) - read the difference before rolling back', v_len, v_md5;
  END IF;
END
$pre1395rb$;

DO $cron1395rb$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'handoff-followup-announce') THEN
    PERFORM cron.unschedule('handoff-followup-announce');
  END IF;
END
$cron1395rb$;

DROP FUNCTION IF EXISTS public._handoff_followup_announce();
DROP FUNCTION IF EXISTS public.merchant_file_handoff_complaint(uuid, text);

-- 907's body, restored whole (1890 / 4ff37a5f42122d675f387f45810a6117)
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

-- 907's body, restored whole (1638 / 73c78d9e46e8d4146740ce8dfcb4c995)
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
REVOKE ALL ON FUNCTION public._direct_handoff_captain_change() FROM PUBLIC, anon, authenticated;

-- 533's body, restored whole (466 / 33737ef0310d6d8773b55be4d494d51d)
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

-- 533's body, restored whole (731 / 9ce1e2f61a02a995ceae31756474b889)
CREATE OR REPLACE FUNCTION public.admin_list_handoff_followups(p_limit integer DEFAULT 100)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('order_id', order_id, 'merchant_id', merchant_id,
    'driver_id', driver_id, 'amount', amount, 'state', state, 'complaint_reason', complaint_reason, 'delivered_at', delivered_at) ORDER BY delivered_at DESC)
    FROM (SELECT * FROM public.direct_handoffs
           WHERE state = 'complaint' OR (state IN ('pending', 'merchant_confirmed', 'driver_confirmed') AND delivered_at < now() - interval '24 hours')
           ORDER BY delivered_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$;

ALTER TABLE public.direct_handoffs
  DROP CONSTRAINT IF EXISTS direct_handoffs_complaint_side_check;
ALTER TABLE public.direct_handoffs
  DROP COLUMN IF EXISTS complaint_side;

DO $post1395rb$
DECLARE v_src text; v_len int; v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 1890 OR v_md5 <> '4ff37a5f42122d675f387f45810a6117' THEN
    RAISE EXCEPTION '1395 rollback postcheck: driver is stripped length %, md5 %, not the pre-image 1890 / 4ff37a5f42122d675f387f45810a6117', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 1638 OR v_md5 <> '73c78d9e46e8d4146740ce8dfcb4c995' THEN
    RAISE EXCEPTION '1395 rollback postcheck: captain-change is stripped length %, md5 %, not the pre-image 1638 / 73c78d9e46e8d4146740ce8dfcb4c995', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 466 OR v_md5 <> '33737ef0310d6d8773b55be4d494d51d' THEN
    RAISE EXCEPTION '1395 rollback postcheck: owner-resolve is stripped length %, md5 %, not the pre-image 466 / 33737ef0310d6d8773b55be4d494d51d', v_len, v_md5;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 731 OR v_md5 <> '9ce1e2f61a02a995ceae31756474b889' THEN
    RAISE EXCEPTION '1395 rollback postcheck: admin list is stripped length %, md5 %, not the pre-image 731 / 9ce1e2f61a02a995ceae31756474b889', v_len, v_md5;
  END IF;
  IF to_regprocedure('public.merchant_file_handoff_complaint(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1395 rollback postcheck: the merchant complaint path still exists';
  END IF;
  IF to_regprocedure('public._handoff_followup_announce()') IS NOT NULL THEN
    RAISE EXCEPTION '1395 rollback postcheck: the follow-up sweep still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
                AND column_name = 'complaint_side') THEN
    RAISE EXCEPTION '1395 rollback postcheck: complaint_side still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'handoff-followup-announce') THEN
    RAISE EXCEPTION '1395 rollback postcheck: the follow-up cron job still exists';
  END IF;
  RAISE NOTICE '1395 rollback: the pre-1395 state is restored - the confirmed-first captain is refused again, the merchant has no complaint path, the follow-up list does not say who complained, the stuck list is silent, and the owner can close over an open obligation';
END
$post1395rb$;

NOTIFY pgrst, 'reload schema';
