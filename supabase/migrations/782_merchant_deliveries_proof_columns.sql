-- 782: the merchant sees HOW a delivery was closed.
--
-- 659 replaced get_merchant_deliveries' SETOF rides with an explicit safe
-- projection, which closed the row dump. It also dropped two columns a
-- merchant needs to run the order: proof_method and no_code_reason. Without
-- them the merchant cannot tell a delivery proven by the customer's code from
-- one closed with a photo and a reason, which is the marker 780 makes visible
-- to the customer and to an admin. delivery_proof_url alone does not say which
-- it was.
--
-- This migration adds exactly those two columns and nothing else. The
-- projection stays explicit and keeps its ban list: no pickup_otp, no
-- driver_phone, no driver coordinates, no cash collection fields, no
-- emergency_contact_id, no pricing breakdown.
--
-- Return-type change means DROP + CREATE (CREATE OR REPLACE cannot change the
-- declared columns). The argument list (uuid, text) is unchanged, so every
-- grant and caller resolves to the same signature. A DROP loses the function's
-- owner and grants, so both are captured first and restored afterwards, the
-- same way 659 did it.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

-- ------------------------------------------------------------------ preflight --
DO $a0$
DECLARE
  v_oid oid := 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '782 A0: get_merchant_deliveries(uuid,text) missing';
  v_def := pg_get_functiondef(v_oid);
  ASSERT position('r.driver_name' in v_def) > 0,
    '782 A0: get_merchant_deliveries is not the 659 projection - reconcile drift first';
  ASSERT position('driver_phone' in v_def) = 0,
    '782 A0: the 659 ban on driver_phone is already broken - reconcile first';
  ASSERT position('proof_method' in v_def) = 0,
    '782 A0: proof_method is already projected - nothing to do, reconcile first';
  ASSERT position('_merchant_owner_or_scoped_admin' in v_def) > 0,
    '782 A0: the merchant-owner-or-scoped-admin gate is missing';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_depend d
     WHERE d.refclassid = 'pg_proc'::regclass
       AND d.refobjid = v_oid
       AND d.classid IN ('pg_rewrite'::regclass, 'pg_policy'::regclass)),
    '782 A0: a view or policy depends on get_merchant_deliveries - refusing to drop it';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid <> v_oid
       AND position('get_merchant_deliveries(' in coalesce(p.prosrc, '')) > 0),
    '782 A0: another function body calls get_merchant_deliveries - refusing to change its shape';
  ASSERT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     AND has_function_privilege('service_role', v_oid, 'EXECUTE'),
    '782 A0: the EXECUTE grants are not both in place before 782 ran';
  ASSERT NOT has_function_privilege('anon', v_oid, 'EXECUTE'),
    '782 A0: anon holds EXECUTE before 782 ran - pre-image changed';
END $a0$;

DROP TABLE IF EXISTS _782_fn_owner;
DROP TABLE IF EXISTS _782_fn_acl;
CREATE TEMP TABLE _782_fn_owner AS
SELECT pg_get_userbyid(p.proowner)::text AS owner
  FROM pg_proc p
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

CREATE TEMP TABLE _782_fn_acl AS
SELECT pg_get_userbyid(x.grantee)::text AS grantee,
       x.privilege_type::text           AS privilege,
       x.is_grantable
  FROM pg_proc p
  CROSS JOIN LATERAL aclexplode(p.proacl) x
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

DO $a0b$
BEGIN
  ASSERT (SELECT count(*) FROM _782_fn_acl) > 0,
    '782 A0: the function carried no explicit ACL - refusing (nothing to restore)';
  ASSERT (SELECT count(*) FROM _782_fn_owner) = 1,
    '782 A0: could not capture the function owner';
END $a0b$;

DROP FUNCTION public.get_merchant_deliveries(uuid, text);

-- Explicit safe column list, and it must stay explicit. Never add pickup_otp,
-- driver_phone, driver_latitude/longitude, cash_collected_*, emergency_contact_id
-- or the pricing breakdown to this projection: the merchant does not own those
-- fields and the OTP is the delivery's proof of handover. This note sits OUTSIDE
-- the $function$ body on purpose - the postcheck below scans pg_get_functiondef,
-- which returns body source including comments.
CREATE FUNCTION public.get_merchant_deliveries(p_merchant_id uuid, p_status text DEFAULT NULL::text)
 RETURNS TABLE(
   id uuid,
   order_id uuid,
   merchant_id uuid,
   driver_id uuid,
   driver_name text,
   vehicle_type text,
   vehicle_plate text,
   vehicle_color text,
   ride_type text,
   service_type text,
   status text,
   delivery_status public.delivery_status,
   pickup_address text,
   pickup_notes text,
   dropoff_address text,
   dropoff_latitude numeric,
   dropoff_longitude numeric,
   dropoff_notes text,
   delivery_notes text,
   recipient_name text,
   recipient_phone text,
   items_summary text,
   weight_kg numeric,
   priority text,
   scheduled_at timestamp with time zone,
   signature_required boolean,
   fare numeric,
   currency text,
   distance numeric,
   estimated_minutes integer,
   delivery_proof_url text,
   proof_method text,
   no_code_reason text,
   created_at timestamp with time zone,
   matched_at timestamp with time zone,
   accepted_at timestamp with time zone,
   arrived_at timestamp with time zone,
   picked_up_at timestamp with time zone,
   delivered_at timestamp with time zone
 )
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT r.id,
         r.order_id,
         r.merchant_id,
         r.driver_id,
         r.driver_name,
         r.vehicle_type,
         r.vehicle_plate,
         r.vehicle_color,
         r.ride_type,
         r.service_type,
         r.status,
         r.delivery_status,
         r.pickup_address,
         r.pickup_notes,
         r.dropoff_address,
         r.dropoff_latitude,
         r.dropoff_longitude,
         r.dropoff_notes,
         r.delivery_notes,
         r.recipient_name,
         r.recipient_phone,
         r.items_summary,
         r.weight_kg,
         r.priority,
         r.scheduled_at,
         r.signature_required,
         r.fare,
         r.currency,
         r.distance,
         r.estimated_minutes,
         r.delivery_proof_url,
         r.proof_method,
         r.no_code_reason,
         r.created_at,
         r.matched_at,
         r.accepted_at,
         r.arrived_at,
         r.picked_up_at,
         r.delivered_at
    FROM public.rides r
   WHERE r.merchant_id = p_merchant_id
     AND r.service_type <> 'ride'
     AND (p_status IS NULL OR r.status = p_status)
     AND (EXISTS (
           SELECT 1 FROM public.merchants m
            WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
         ) OR public._merchant_owner_or_scoped_admin(p_merchant_id))
   ORDER BY r.created_at DESC
   LIMIT 50;
$function$;

DO $own$
DECLARE
  v_owner text;
BEGIN
  SELECT owner INTO v_owner FROM _782_fn_owner;
  IF v_owner IS DISTINCT FROM current_user THEN
    EXECUTE format('ALTER FUNCTION public.get_merchant_deliveries(uuid, text) OWNER TO %I', v_owner);
  END IF;
END $own$;

DO $acl$
DECLARE
  r record;
BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.get_merchant_deliveries(uuid, text) FROM PUBLIC, anon';
  FOR r IN SELECT * FROM _782_fn_acl ORDER BY grantee, privilege
  LOOP
    EXECUTE format('GRANT %s ON FUNCTION public.get_merchant_deliveries(uuid, text) TO %I%s',
                   r.privilege, r.grantee,
                   CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
END $acl$;

DO $do$
DECLARE
  v_oid oid := 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_args text[];
BEGIN
  ASSERT (SELECT proretset FROM pg_proc WHERE oid = v_oid), '782: function no longer returns a set';
  ASSERT (SELECT prorettype FROM pg_proc WHERE oid = v_oid) = 'record'::regtype,
    '782: return type is not the declared column list';
  SELECT proargnames INTO v_args FROM pg_proc WHERE oid = v_oid;
  ASSERT 'proof_method' = ANY(v_args) AND 'no_code_reason' = ANY(v_args),
    '782: the two proof columns are not declared';
  ASSERT NOT (v_args && ARRAY['pickup_otp','otp_required','driver_phone','driver_photo',
                              'driver_latitude','driver_longitude','driver_heading',
                              'cash_collected_at','cash_collected_by','emergency_contact_id',
                              'payment_method','payment_status','promo_code','tip',
                              'base_fare','distance_fare','time_fare','surge_multiplier',
                              'discount_amount','cancelled_by','cancellation_reason',
                              'reassign_count','rider_id']::text[]),
    '782: a sensitive column is declared again';
  ASSERT position('driver_phone' in v_def) = 0, '782: body mentions driver_phone';
  ASSERT position('pickup_otp' in v_def) = 0, '782: body mentions pickup_otp';
  ASSERT position('_merchant_owner_or_scoped_admin' in v_def) > 0,
    '782: merchant-owner-or-scoped-admin gate lost';
  ASSERT position('SECURITY DEFINER' in v_def) > 0, '782: function lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     AND has_function_privilege('service_role', v_oid, 'EXECUTE'),
    '782: the EXECUTE grants were not restored';
  ASSERT NOT has_function_privilege('anon', v_oid, 'EXECUTE'), '782: anon can execute';
  ASSERT (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid = v_oid)
         = (SELECT owner FROM _782_fn_owner),
    '782: the function owner was not preserved';
  ASSERT (SELECT array_agg(DISTINCT pg_get_userbyid(x.grantee)::text
                           ORDER BY pg_get_userbyid(x.grantee)::text)
            FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) x
           WHERE p.oid = v_oid AND x.grantee <> 0)
         = (SELECT array_agg(DISTINCT grantee::text ORDER BY grantee::text) FROM _782_fn_acl),
    '782: the restored ACL is not the pre-image ACL';
END $do$;

DROP TABLE IF EXISTS _782_fn_owner;
DROP TABLE IF EXISTS _782_fn_acl;
