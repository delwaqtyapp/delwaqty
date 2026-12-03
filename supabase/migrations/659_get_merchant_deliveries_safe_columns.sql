-- 659: get_merchant_deliveries stops returning every rides column.
--
-- 361 defined it as RETURNS SETOF rides, i.e. SELECT *, so a merchant owner
-- calling it received the whole ride row: pickup_otp (the handoff code that
-- proves a delivery was made), driver_phone, the driver's live coordinates,
-- cash_collected_by / cash_collected_at, emergency_contact_id, the pricing
-- breakdown, payment_status and the internal cancellation/reassign fields.
-- The EXECUTE grant is to `authenticated`, and the function is SECURITY
-- DEFINER, so the row-level protection on rides does not narrow what comes
-- back: any merchant owner who knows a merchant id gets the full row of every
-- delivery of that merchant, including the OTP that lets them close a delivery
-- that never happened.
--
-- Dead surface today, which is why no client check was needed: the builder
-- confirmed the function has no call site in any app this repo builds (the
-- merchant app has no deliveries screen; only 617's pgTAP test names it). It is
-- tightened now so the surface is closed before anything starts using it.
--
-- The access gate is left exactly as 617 left it: the body calls
-- public._merchant_owner_or_scoped_admin(p_merchant_id), which is owner-only OR
-- an admin whose scope covers the merchant's region. 659 does not regress that
-- to the raw is_merchant_owner check 617 swept out, and the postcheck fails if
-- it ever does.
--
-- 659 replaces the return type with an explicit column list: what a merchant
-- needs to prepare and hand over a delivery (identifiers, courier identity and
-- plate, addresses, recipient name/phone, items, fare, timestamps, proof URL)
-- and nothing that is a handoff secret, an internal ops field or a live
-- location. The OTP and the driver's phone stay reachable through the paths
-- that already own them (delivery_handoff_code, merchant_order_contacts) rather
-- than through a row dump.
--
-- Return-type change means DROP + CREATE (CREATE OR REPLACE cannot change the
-- declared columns). The argument list (uuid, text) is unchanged, so every
-- grant and every caller resolves to the same signature. A DROP would lose the
-- function's owner and its grants, so A0 captures both - owner and the
-- aclexplode rows, which today are EXECUTE to authenticated, postgres and
-- service_role with PUBLIC and anon revoked - and the migration restores the
-- owner with ALTER FUNCTION ... OWNER TO and replays that ACL exactly. A0
-- refuses if the pre-image is not the 361 SETOF rides shape, if a view or a
-- policy depends on the function, if any other function body mentions it, or
-- if the function carries no explicit ACL - the ways a DROP would silently
-- break or strip something.
--
-- Both apply orders are safe:
--   * fresh chain: 659 runs before 667. 667 sets default privileges for new
--     objects and sweeps table grants; it does not touch this function's
--     definition or its EXECUTE grants, and 659 creates no table, so neither
--     order changes the other's outcome.
--   * prod: 667 first, then 659. 659 asserts its own pre-image (the 361 body,
--     the SETOF rides return type, the EXECUTE grants) and depends on no
--     default ACL.
--
-- Rollback: supabase/rollback/659_get_merchant_deliveries_safe_columns_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE
  v_oid oid := 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
BEGIN
  ASSERT v_oid IS NOT NULL, 'A0: get_merchant_deliveries(uuid,text) missing';
  ASSERT (SELECT prorettype FROM pg_proc WHERE oid = v_oid) = 'public.rides'::regtype,
    'A0: get_merchant_deliveries is not the 361 SETOF rides shape';
  ASSERT position('SELECT * FROM rides' in pg_get_functiondef(v_oid)) > 0,
    'A0: get_merchant_deliveries body is not the 361 body';
  -- 617 swept every is_merchant_owner( call in function bodies to
  -- _merchant_owner_or_scoped_admin(, so the pre-image body carries the helper,
  -- not the raw check.
  ASSERT position('_merchant_owner_or_scoped_admin' in pg_get_functiondef(v_oid)) > 0,
    'A0: get_merchant_deliveries lost its merchant-owner-or-scoped-admin gate (617 not applied?)';
  -- A DROP loses the owner and every grant, so both are captured here and
  -- restored after the CREATE. A view, a policy or another function body that
  -- references the function would either block the DROP or break silently.
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_depend d
     WHERE d.refclassid = 'pg_proc'::regclass
       AND d.refobjid = v_oid
       AND d.classid IN ('pg_rewrite'::regclass, 'pg_policy'::regclass)),
    'A0: a view or policy depends on get_merchant_deliveries - refusing to drop it';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid <> v_oid
       AND position('get_merchant_deliveries(' in coalesce(p.prosrc, '')) > 0),
    'A0: another function body calls get_merchant_deliveries - refusing to change its shape';
  ASSERT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     AND has_function_privilege('service_role', v_oid, 'EXECUTE'),
    'A0: the 361 EXECUTE grants are not both in place before 659 ran';
  ASSERT NOT has_function_privilege('anon', v_oid, 'EXECUTE'),
    'A0: anon holds EXECUTE before 659 ran - pre-image changed';
END $a0$;

-- Pre-image owner and ACL: the CREATE below starts with a fresh owner (the
-- applier) and no grants at all, so both are restored from these. Plain TEMP
-- tables, dropped explicitly at the end: ON COMMIT DROP would vanish the
-- moment a statement-level applier commits between statements.
DROP TABLE IF EXISTS _659_fn_owner;
DROP TABLE IF EXISTS _659_fn_acl;
CREATE TEMP TABLE _659_fn_owner AS
SELECT pg_get_userbyid(p.proowner)::text AS owner
  FROM pg_proc p
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

CREATE TEMP TABLE _659_fn_acl AS
SELECT pg_get_userbyid(x.grantee)::text AS grantee,
       x.privilege_type::text           AS privilege,
       pg_get_userbyid(x.grantor)::text AS grantor,
       x.is_grantable
  FROM pg_proc p
  CROSS JOIN LATERAL aclexplode(p.proacl) x
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

DO $a0b$
BEGIN
  ASSERT (SELECT count(*) FROM _659_fn_acl) > 0,
    'A0: the function carried no explicit ACL - refusing (nothing to restore)';
  ASSERT (SELECT count(*) FROM _659_fn_owner) = 1,
    'A0: could not capture the function owner';
END $a0b$;

DROP FUNCTION public.get_merchant_deliveries(uuid, text);

-- Explicit safe column list, and it must stay explicit. Never add pickup_otp,
-- driver_phone, driver_latitude/longitude, cash_collected_*,
-- emergency_contact_id or the pricing breakdown to this projection: the
-- merchant does not own those fields and the OTP is the delivery's proof of
-- handover. This note sits OUTSIDE the $function$ body on purpose - the
-- postcheck below scans pg_get_functiondef, which returns body source
-- including comments, so a comment naming those columns inside the body would
-- trip the assertion that the body does not mention them.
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

-- A new function is owned by the applier and carries no grants: restore the
-- pre-image owner and replay the pre-image ACL exactly.
DO $own$
DECLARE
  v_owner text;
BEGIN
  SELECT owner INTO v_owner FROM _659_fn_owner;
  IF v_owner IS DISTINCT FROM current_user THEN
    EXECUTE format('ALTER FUNCTION public.get_merchant_deliveries(uuid, text) OWNER TO %I', v_owner);
  END IF;
END $own$;

DO $acl$
DECLARE
  r record;
BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.get_merchant_deliveries(uuid, text) FROM PUBLIC, anon';
  FOR r IN SELECT * FROM _659_fn_acl ORDER BY grantee, privilege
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
  ASSERT (SELECT proretset FROM pg_proc WHERE oid = v_oid),
    '659: function no longer returns a set';
  ASSERT (SELECT prorettype FROM pg_proc WHERE oid = v_oid) = 'record'::regtype,
    '659: return type is still a composite table row';
  SELECT proargnames INTO v_args FROM pg_proc WHERE oid = v_oid;
  ASSERT v_args IS NOT NULL AND 'recipient_phone' = ANY(v_args) AND 'id' = ANY(v_args),
    '659: declared column list missing expected columns';
  ASSERT NOT (v_args && ARRAY['pickup_otp','otp_required','driver_phone','driver_photo',
                              'driver_latitude','driver_longitude','driver_heading',
                              'cash_collected_at','cash_collected_by','emergency_contact_id',
                              'payment_method','payment_status','promo_code','tip',
                              'base_fare','distance_fare','time_fare','surge_multiplier',
                              'discount_amount','cancelled_by','cancellation_reason',
                              'reassign_count','rider_id']::text[]),
    '659: a sensitive column is still declared';
  ASSERT position('pickup_otp' in v_def) = 0, '659: body still mentions pickup_otp';
  ASSERT position('driver_phone' in v_def) = 0, '659: body still mentions driver_phone';
  ASSERT position('cash_collected' in v_def) = 0, '659: body still mentions cash_collected';
  ASSERT position('_merchant_owner_or_scoped_admin' in v_def) > 0,
    '659: merchant-owner-or-scoped-admin gate lost';
  ASSERT position('is_merchant_owner(' in v_def) = 0,
    '659: the body regressed to the raw is_merchant_owner check 617 replaced';
  ASSERT position('SECURITY DEFINER' in v_def) > 0, '659: function lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     AND has_function_privilege('service_role', v_oid, 'EXECUTE'),
    '659: the 361 EXECUTE grants were not restored';
  ASSERT NOT has_function_privilege('anon', v_oid, 'EXECUTE'),
    '659: anon can execute';
  ASSERT (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid = v_oid)
         = (SELECT owner FROM _659_fn_owner),
    '659: the function owner was not preserved';
  -- pg_get_userbyid() returns name, and there is no name[] = text[] operator
  -- (42883), so both sides are compared as text[].
  ASSERT (SELECT array_agg(DISTINCT pg_get_userbyid(x.grantee)::text
                           ORDER BY pg_get_userbyid(x.grantee)::text)
            FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) x
           WHERE p.oid = v_oid AND x.grantee <> 0)
         = (SELECT array_agg(DISTINCT grantee::text ORDER BY grantee::text)
              FROM _659_fn_acl),
    '659: the restored ACL is not the pre-image ACL';
END $do$;

DROP TABLE IF EXISTS _659_fn_owner;
DROP TABLE IF EXISTS _659_fn_acl;
