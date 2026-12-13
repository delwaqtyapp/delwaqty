-- Rollback for 659: restores get_merchant_deliveries to its PRE-659 shape -
-- RETURNS SETOF rides with SELECT *, but with the gate 617 left in place
-- (public._merchant_owner_or_scoped_admin(p_merchant_id), not the raw
-- is_merchant_owner check), plus its owner, EXECUTE grants and nothing else.
-- WARNING: this re-exposes pickup_otp, driver_phone, the driver's live
-- coordinates and cash_collected_* to any merchant owner who calls it.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.
--
-- The DROP and the CREATE are inside one DO block, and that is the point: 659
-- changed the return type from record to SETOF rides, and CREATE OR REPLACE
-- cannot change a return type, so the function has to be dropped first. Two
-- top-level statements would commit the DROP on their own under plain psql, and
-- a CREATE that failed after that would leave the function gone. In one block
-- the pair is one step: either both happen or neither does.

--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.

DO $a0$
BEGIN
  IF to_regprocedure('public.get_merchant_deliveries(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '%', 'rollback: get_merchant_deliveries missing';
  END IF;
  IF NOT ((SELECT prorettype FROM pg_proc
           WHERE oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure) = 'record'::regtype) THEN
    RAISE EXCEPTION '%', 'rollback: 659 is not applied - nothing to roll back';
  END IF;
END $a0$;

-- the CREATE below starts owned by the applier, so the pre-DROP owner is kept
DROP TABLE IF EXISTS _659_rb_owner;
CREATE TEMP TABLE _659_rb_owner AS
SELECT pg_get_userbyid(p.proowner)::text AS owner
  FROM pg_proc p
 WHERE p.oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;

DO $a1$
BEGIN
  EXECUTE 'DROP FUNCTION public.get_merchant_deliveries(uuid, text)';
  EXECUTE $c$
CREATE FUNCTION public.get_merchant_deliveries(p_merchant_id uuid, p_status text DEFAULT NULL::text)
 RETURNS SETOF public.rides
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT * FROM rides
  WHERE merchant_id = p_merchant_id
    AND service_type != 'ride'
    AND (p_status IS NULL OR status = p_status)
    AND (EXISTS (
      SELECT 1 FROM public.merchants m
       WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
    ) OR public._merchant_owner_or_scoped_admin(p_merchant_id))
  ORDER BY created_at DESC
  LIMIT 50;
$function$;
  $c$;
END $a1$;

DO $own$
DECLARE
  v_owner text;
BEGIN
  SELECT owner INTO v_owner FROM _659_rb_owner;
  IF v_owner IS DISTINCT FROM current_user THEN
    EXECUTE format('ALTER FUNCTION public.get_merchant_deliveries(uuid, text) OWNER TO %I', v_owner);
  END IF;
END $own$;

REVOKE ALL ON FUNCTION public.get_merchant_deliveries(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_merchant_deliveries(uuid, text) TO authenticated, postgres, service_role;

DO $do$
BEGIN
  IF NOT ((SELECT prorettype FROM pg_proc
           WHERE oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure) = 'public.rides'::regtype) THEN
    RAISE EXCEPTION '%', 'rollback: return type is not SETOF rides';
  END IF;
  IF NOT (position('SELECT * FROM rides' in
           pg_get_functiondef('public.get_merchant_deliveries(uuid,text)'::regprocedure)) > 0) THEN
    RAISE EXCEPTION '%', 'rollback: body is not the pre-659 body';
  END IF;
  IF NOT (position('_merchant_owner_or_scoped_admin' in
           pg_get_functiondef('public.get_merchant_deliveries(uuid,text)'::regprocedure)) > 0) THEN
    RAISE EXCEPTION '%', 'rollback: the 617 gate was not restored';
  END IF;
  IF NOT (has_function_privilege('authenticated', 'public.get_merchant_deliveries(uuid,text)'::regprocedure, 'EXECUTE')) THEN
    RAISE EXCEPTION '%', 'rollback: authenticated lost EXECUTE';
  END IF;
END $do$;

DROP TABLE IF EXISTS _659_rb_owner;
