-- 681 (R4-CAP-08): a problem report stops being a black hole.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): the
-- captain reports a problem, sees "reported", and then nothing. His own
-- read of delivery_incidents fails with 403 — RLS is enabled on the
-- table and it has NO SELECT policy at all — and no party is notified,
-- so the report sits unseen. The admin queue (list_delivery_incidents)
-- exists but nobody is told a report arrived.
--
-- Fix:
--   * a reporter SELECT policy: the reporter reads his own rows. The
--     table had no SELECT grant for authenticated at all (only
--     service_role/postgres), so the grant below is part of the same fix;
--     the policy is what keeps a reporter to his own rows;
--   * new get_my_delivery_incidents RPC: the caller's own reports with
--     status and resolution, newest first;
--   * report_delivery_incident now notifies the earliest owner account
--     (the only guaranteed follower-up today) with the incident kind.
--     Who owns follow-up long-term is an owner question — see the PR
--     body; this notice is the routing until he decides.
--   * resolve_delivery_incident is unchanged: resolving stays admin-only
--     and the captain sees the resolution through the RPC above.
--
-- Pre-image, pinned: the live baseline body was reproduced byte-for-byte
-- from supabase/migrations/000_baseline.sql — prosrc md5
-- f922ed756d2dc09b5b81c246a003c86a, length 1271. The gate below aborts on
-- any drift, so this file can never patch a body it was not written
-- against. Security reviewer to confirm the pin against live prod before
-- apply.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 680. Rollback:
-- supabase/rollback/681_delivery_incident_visibility_rollback.sql.

DO $pre681$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.report_delivery_incident(uuid,text,text)'::regprocedure))
     <> 'f922ed756d2dc09b5b81c246a003c86a' THEN
    RAISE EXCEPTION '681 aborted: report_delivery_incident pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre681$;

CREATE POLICY delivery_incidents_select_reporter
  ON public.delivery_incidents
  FOR SELECT TO authenticated
  USING (reporter_user_id = (SELECT auth.uid()));

GRANT SELECT ON TABLE public.delivery_incidents TO authenticated;

CREATE OR REPLACE FUNCTION public.get_my_delivery_incidents()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', i.id,
      'ride_id', i.ride_id,
      'order_id', i.order_id,
      'kind', i.kind,
      'note', i.note,
      'status', i.status,
      'resolution', i.resolution,
      'created_at', i.created_at,
      'resolved_at', i.resolved_at)
      ORDER BY i.created_at DESC)
    FROM public.delivery_incidents i
    WHERE i.reporter_user_id = auth.uid()
  ), '[]'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_delivery_incidents() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_my_delivery_incidents() FROM anon;
GRANT EXECUTE ON FUNCTION public.get_my_delivery_incidents() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_delivery_incidents() TO postgres;
GRANT EXECUTE ON FUNCTION public.get_my_delivery_incidents() TO service_role;

CREATE OR REPLACE FUNCTION public.report_delivery_incident(p_ride_id uuid, p_kind text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_role text;
  v_id uuid;
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'unauthenticated');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_found');
  END IF;
  IF r.rider_id = auth.uid() THEN
    v_role := 'rider';
  ELSIF EXISTS (SELECT 1 FROM drivers WHERE id = r.driver_id AND user_id = auth.uid()) THEN
    v_role := 'driver';
  ELSE
    RETURN jsonb_build_object('ok', false, 'reason', 'forbidden');
  END IF;
  IF r.status NOT IN ('matched','arrived','inTrip') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_transition');
  END IF;
  IF p_kind IS NULL OR btrim(p_kind) = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_kind');
  END IF;

  INSERT INTO public.delivery_incidents (ride_id, order_id, reporter_user_id, reporter_role, kind, note)
    VALUES (p_ride_id, r.order_id, auth.uid(), v_role, btrim(p_kind), NULLIF(btrim(p_note), ''))
    RETURNING id INTO v_id;
  INSERT INTO trip_events (ride_id, event_type, actor)
    VALUES (p_ride_id, 'incident_reported', v_role);

  -- 681: route the report to a follow-up. The admin queue already exists
  -- (list_delivery_incidents) but nobody was told a report arrived, so
  -- reports sat unseen. The owner is the only guaranteed follower-up
  -- today — notify the earliest owner account. Who owns follow-up
  -- long-term is an owner question (see the PR body); this notice is the
  -- routing until he decides. A notification failure must never block
  -- the report itself, so it runs after the insert and _notify_user
  -- swallows its own errors.
  SELECT id INTO v_owner FROM public.users
   WHERE role = 'owner' ORDER BY created_at ASC LIMIT 1;
  IF v_owner IS NOT NULL THEN
    PERFORM public._notify_user(v_owner,
      'بلاغ جديد عن توصيل',
      'وصل بلاغ جديد عن توصيل — النوع: ' ||
        CASE btrim(p_kind)
          WHEN 'breakdown' THEN 'عطل'
          WHEN 'accident' THEN 'حادث'
          WHEN 'goods_damaged' THEN 'تلف بضائع'
          WHEN 'customer_unreachable' THEN 'العميل لا يرد'
          ELSE 'أخرى'
        END || '. راجعه من قائمة البلاغات.',
      'New delivery incident',
      'A new delivery incident was reported — kind: ' || btrim(p_kind) ||
        '. Review it in the incidents queue.',
      'incident', 'incident', v_id, 'incident_reported',
      NULL,
      'incident-' || v_id::text);
  END IF;
  RETURN jsonb_build_object('ok', true, 'incident_id', v_id, 'role', v_role);
END;
$function$;

REVOKE ALL ON FUNCTION public.report_delivery_incident(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.report_delivery_incident(uuid, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO service_role;
