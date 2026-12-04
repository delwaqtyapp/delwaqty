-- Rollback for 681: report_delivery_incident goes back to the pinned
-- live pre-image (baseline body), the reporter SELECT policy is dropped,
-- and get_my_delivery_incidents is dropped.
--
-- WARNING: after this rollback a problem report is a black hole again
-- (R4-CAP-08 returns): the captain cannot read his own report (403) and
-- nobody is notified when a report arrives. That is the pre-681
-- behaviour, restored deliberately.
--
-- Both directions are pinned: the body being replaced must be the 681
-- body, and the restored body must hash back to the live pre-image md5
-- f922ed756d2dc09b5b81c246a003c86a (length 1271). Run as the migration
-- owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.report_delivery_incident(uuid,text,text)'::regprocedure;
  v_src text;
  c_681_md5 constant text := 'a37a91aa4cc24d992cbe909a7f7e05e4';
  c_pre_md5 constant text := 'f922ed756d2dc09b5b81c246a003c86a';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.report_delivery_incident(p_ride_id uuid, p_kind text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  r rides%ROWTYPE;
  v_role text;
  v_id uuid;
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
  RETURN jsonb_build_object('ok', true, 'incident_id', v_id, 'role', v_role);
END;
$body$;
$fn$;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_681_md5 THEN
    RAISE EXCEPTION '681 rollback aborted: live body is not the 681 body';
  END IF;
  EXECUTE v_old;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_pre_md5 THEN
    RAISE EXCEPTION '681 rollback aborted: restored body does not match the pre-image';
  END IF;
  DROP POLICY IF EXISTS delivery_incidents_select_reporter ON public.delivery_incidents;
  DROP FUNCTION IF EXISTS public.get_my_delivery_incidents();
END
$rollback$;

REVOKE ALL ON FUNCTION public.report_delivery_incident(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.report_delivery_incident(uuid, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.report_delivery_incident(uuid, text, text) TO service_role;
