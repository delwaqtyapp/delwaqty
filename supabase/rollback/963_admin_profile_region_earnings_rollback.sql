-- Rollback for 963: put _kpi_effective_regions and get_admin_profile back exactly
-- as they were, then drop the helper this migration added.
--
-- Order matters: both restored bodies are self-contained, so the helper is
-- dropped last. Dropping a function drops its comment with it.
--
-- Postcheck: each restored body's md5 must equal the pin 963 recorded as current,
-- so a rollback that half-applies fails here instead of reporting success. The
-- guards refuse to overwrite a body they do not recognise.
-- Idempotent except for the DROP, which is written IF EXISTS.
-- No top-level transaction control.


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public._kpi_effective_regions(uuid)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '963 rollback: public._kpi_effective_regions is missing';
  END IF;
  IF v_md5 NOT IN ('c28407873a296fbd220900d922b503e9', '372ead8b4829868ba759ff9e489f9026') THEN
    RAISE EXCEPTION '963 rollback: public._kpi_effective_regions body is % - neither 963''s nor the body it replaced; review by hand', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._kpi_effective_regions(p_region_id uuid DEFAULT NULL)
RETURNS uuid[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_sub uuid[];
BEGIN
  IF v_uid IS NULL THEN
    RETURN '{}';
  END IF;

  IF public._is_owner_uid(v_uid) OR public._is_country_admin_uid(v_uid) THEN
    IF p_region_id IS NULL THEN
      RETURN NULL;
    END IF;
    WITH RECURSIVE t AS (
      SELECT r.id FROM public.regions r WHERE r.id = p_region_id
      UNION ALL
      SELECT r.id FROM public.regions r JOIN t ON r.parent_region_id = t.id
    )
    SELECT coalesce(array_agg(id), '{}') INTO v_sub FROM t;
    RETURN v_sub;
  END IF;

  -- Region-scoped admin: own footprint from assignments.
  WITH RECURSIVE covered AS (
    SELECT r.id, a.scope
      FROM public.regions r
      JOIN public.admin_region_assignments a
        ON a.admin_id = v_uid AND a.region_id = r.id
    UNION ALL
    SELECT r.id, c.scope
      FROM public.regions r
      JOIN covered c
        ON r.parent_region_id = c.id AND c.scope = 'descendants'
  )
  SELECT coalesce(array_agg(DISTINCT id), '{}') INTO v_ids FROM covered;

  IF p_region_id IS NULL THEN
    RETURN v_ids;
  END IF;
  IF NOT (p_region_id = ANY(v_ids)) THEN
    RETURN '{}';
  END IF;
  WITH RECURSIVE t AS (
    SELECT r.id FROM public.regions r WHERE r.id = p_region_id
    UNION ALL
    SELECT r.id FROM public.regions r JOIN t ON r.parent_region_id = t.id
  )
  SELECT coalesce(array_agg(id), '{}') INTO v_sub FROM t;
  SELECT coalesce(array_agg(u), '{}') INTO v_ids
    FROM (SELECT unnest(v_sub) INTERSECT SELECT unnest(v_ids)) AS i(u);
  RETURN v_ids;
END;
$function$;

DO $post$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._kpi_effective_regions(uuid)'::regprocedure)) IS DISTINCT FROM '372ead8b4829868ba759ff9e489f9026' THEN
    RAISE EXCEPTION '963 rollback postcheck: public._kpi_effective_regions is not the restored body';
  END IF;
END
$post$;


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.get_admin_profile(text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '963 rollback: public.get_admin_profile is missing';
  END IF;
  IF v_md5 NOT IN ('4b36d1480d4782d659cb6350d2be9bd2', '0390c5e5e0029c6f542b51fd3e4bbaba') THEN
    RAISE EXCEPTION '963 rollback: public.get_admin_profile body is % - neither 963''s nor the body it replaced; review by hand', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.get_admin_profile(p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_role text;
  v_region_name text;
  v_earnings numeric := 0;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT id, role INTO v_uid, v_role
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email));
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF v_uid <> auth.uid() AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT COALESCE(NULLIF(r.name_en, ''), r.name_ar)
    INTO v_region_name
    FROM public.admin_region_assignments a
    LEFT JOIN public.regions r ON r.id = a.region_id
   WHERE a.admin_id = v_uid
   ORDER BY a.created_at DESC
   LIMIT 1;

  IF to_regclass('public.platform_commissions') IS NOT NULL THEN
    SELECT COALESCE(SUM(commission_amount), 0)
      INTO v_earnings
      FROM public.platform_commissions
     WHERE member_id = v_uid AND status = 'fulfilled';
  END IF;

  RETURN jsonb_build_object(
    'email', p_email,
    'role', v_role,
    'is_owner', public._is_owner_uid(v_uid),
    'region_name', v_region_name,
    'total_earnings', v_earnings
  );
END;
$function$;

DO $post$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.get_admin_profile(text)'::regprocedure)) IS DISTINCT FROM '0390c5e5e0029c6f542b51fd3e4bbaba' THEN
    RAISE EXCEPTION '963 rollback postcheck: public.get_admin_profile is not the restored body';
  END IF;
END
$post$;


-- 963 also commented get_admin_profile, and neither function carried a comment
-- before it. Take that comment off: the restored body is not the body the comment
-- describes. The helper's comment goes with the function.
COMMENT ON FUNCTION public.get_admin_profile(text) IS NULL;

DROP FUNCTION IF EXISTS public._user_effective_regions(uuid, uuid);

DO $post$
BEGIN
  IF to_regprocedure('public._user_effective_regions(uuid,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '963 rollback postcheck: public._user_effective_regions is still present';
  END IF;
  IF obj_description('public.get_admin_profile(text)'::regprocedure, 'pg_proc') IS NOT NULL THEN
    RAISE EXCEPTION '963 rollback postcheck: get_admin_profile still carries a comment';
  END IF;
END
$post$;
