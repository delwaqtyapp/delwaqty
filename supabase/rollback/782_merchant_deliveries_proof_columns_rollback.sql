-- Rollback for 782: get_merchant_deliveries goes back to the 659 projection,
-- which does not carry proof_method or no_code_reason. Owner and grants are
-- captured and restored, the same way the forward migration does it.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE
  v_oid oid := 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '782 rollback: get_merchant_deliveries missing';
  v_def := pg_get_functiondef(v_oid);
  ASSERT position('proof_method' in v_def) > 0, '782 rollback: proof_method is not projected - already rolled back?';
  ASSERT position('driver_phone' in v_def) = 0, '782 rollback: the 659 ban is broken, reconcile first';
END $a0$;

DROP TABLE IF EXISTS _782r_fn_owner;
DROP TABLE IF EXISTS _782r_fn_acl;
CREATE TEMP TABLE _782r_fn_owner AS
SELECT pg_get_userbyid(p.proowner)::text AS owner FROM pg_proc p
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
CREATE TEMP TABLE _782r_fn_acl AS
SELECT pg_get_userbyid(x.grantee)::text AS grantee, x.privilege_type::text AS privilege, x.is_grantable
  FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) x
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

DROP FUNCTION public.get_merchant_deliveries(uuid, text);

CREATE FUNCTION public.get_merchant_deliveries(p_merchant_id uuid, p_status text DEFAULT NULL::text)
 RETURNS TABLE(
   id uuid, order_id uuid, merchant_id uuid, driver_id uuid, driver_name text,
   vehicle_type text, vehicle_plate text, vehicle_color text, ride_type text, service_type text,
   status text, delivery_status public.delivery_status,
   pickup_address text, pickup_notes text, dropoff_address text,
   dropoff_latitude numeric, dropoff_longitude numeric, dropoff_notes text, delivery_notes text,
   recipient_name text, recipient_phone text, items_summary text, weight_kg numeric,
   priority text, scheduled_at timestamp with time zone, signature_required boolean,
   fare numeric, currency text, distance numeric, estimated_minutes integer,
   delivery_proof_url text,
   created_at timestamp with time zone, matched_at timestamp with time zone,
   accepted_at timestamp with time zone, arrived_at timestamp with time zone,
   picked_up_at timestamp with time zone, delivered_at timestamp with time zone
 )
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT r.id, r.order_id, r.merchant_id, r.driver_id, r.driver_name,
         r.vehicle_type, r.vehicle_plate, r.vehicle_color, r.ride_type, r.service_type,
         r.status, r.delivery_status,
         r.pickup_address, r.pickup_notes, r.dropoff_address,
         r.dropoff_latitude, r.dropoff_longitude, r.dropoff_notes, r.delivery_notes,
         r.recipient_name, r.recipient_phone, r.items_summary, r.weight_kg,
         r.priority, r.scheduled_at, r.signature_required,
         r.fare, r.currency, r.distance, r.estimated_minutes,
         r.delivery_proof_url,
         r.created_at, r.matched_at, r.accepted_at, r.arrived_at, r.picked_up_at, r.delivered_at
    FROM public.rides r
   WHERE r.merchant_id = p_merchant_id
     AND r.service_type <> 'ride'
     AND (p_status IS NULL OR r.status = p_status)
     AND (EXISTS (SELECT 1 FROM public.merchants m
                   WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid())
          OR public._merchant_owner_or_scoped_admin(p_merchant_id))
   ORDER BY r.created_at DESC
   LIMIT 50;
$function$;

DO $own$
DECLARE v_owner text;
BEGIN
  SELECT owner INTO v_owner FROM _782r_fn_owner;
  IF v_owner IS DISTINCT FROM current_user THEN
    EXECUTE format('ALTER FUNCTION public.get_merchant_deliveries(uuid, text) OWNER TO %I', v_owner);
  END IF;
END $own$;

DO $acl$
DECLARE r record;
BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.get_merchant_deliveries(uuid, text) FROM PUBLIC, anon';
  FOR r IN SELECT * FROM _782r_fn_acl ORDER BY grantee, privilege LOOP
    EXECUTE format('GRANT %s ON FUNCTION public.get_merchant_deliveries(uuid, text) TO %I%s',
                   r.privilege, r.grantee,
                   CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
END $acl$;

DROP TABLE IF EXISTS _782r_fn_owner;
DROP TABLE IF EXISTS _782r_fn_acl;
