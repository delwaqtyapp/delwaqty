-- 1312: the unified promotion RPC calls assign_admin_role by name.
--
-- WHY. `admin_promote_and_configure_member` (361) calls `assign_admin_role`
-- positionally with three arguments:
--
--   PERFORM public.assign_admin_role(p_member_id::text, p_role, 'Configured from Member Operations Center');
--
-- That was the three-argument form (385). 1303 dropped it and left only the
-- four-argument one,
-- `assign_admin_role(p_email, p_role, p_region_id uuid, p_reason text)`, so
-- the same positional call now resolves to the four-argument function with
-- the third argument - the string 'Configured from Member Operations
-- Center' - landing in `p_region_id uuid`. PostgreSQL accepts the call (the
-- text-to-uuid cast is an assignment cast) and the promotion dies at
-- runtime with `invalid input syntax for type uuid` (22P02). Every promotion
-- through the unified RPC is broken, not just the ones without a region.
--
-- THE FIX. The call is rewritten with named arguments, and the RPC's own
-- region is passed through it:
--
--   PERFORM public.assign_admin_role(
--     p_email     => p_member_id::text,
--     p_role      => p_role,
--     p_region_id => p_region_id,
--     p_reason    => 'Configured from Member Operations Center');
--
-- A name cannot land in the wrong parameter, and a promotion that carries a
-- region now satisfies the REGION_REQUIRED branch inside assign_admin_role
-- instead of dying on the cast. A promotion without a region still refuses
-- for a new admin, with REGION_REQUIRED (22023) - the meaningful refusal,
-- not the cast error.
--
-- THE SECOND CALL. The RPC also calls `admin_assign_region_by_id` after the
-- promotion. For a new admin that call is now redundant - assign_admin_role
-- already assigned the region inside _admin_exec_create - and running it
-- would hit the (admin_id, region_id) key in _admin_exec_region's plain
-- INSERT. So the call is kept only when the row is not already there: an
-- existing admin takes the role-update path inside assign_admin_role, which
-- assigns no region, and the RPC call is what assigns theirs. The guard is
-- the row, not the admin's age - a re-promotion to a region already held is
-- a no-op either way.
--
-- Pre-image: 361's body, the current body on master. 1303 does not touch
-- this function, so the body 1312 rewrites is the one 361 wrote. The gate
-- compares prosrc with whitespace normalised, as 1303's gate does.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_missing text[] := '{}';
  v_body text;
BEGIN
  IF to_regprocedure('public.admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL THEN
    v_missing := v_missing || 'admin_promote_and_configure_member(uuid,text,uuid,text[]) is missing';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'assign_admin_role(text,text,uuid,text) is missing - 1303 has not applied';
  END IF;

  -- 361's body, the current body on master. A body that still carries the
  -- positional call is the one this file rewrites; anything else is a body
  -- this file would silently discard.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure;
  IF regexp_replace(v_body, '\s+', ' ', 'g')
     IS DISTINCT FROM regexp_replace($x$
DECLARE
  v_perm text;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  PERFORM public.assign_admin_role(p_member_id::text, p_role, 'Configured from Member Operations Center');

  IF p_region_id IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    PERFORM public.admin_assign_region_by_id(p_member_id::text, p_region_id, 'descendants');
  END IF;

  IF p_permissions IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_member_id
       AND NOT (permission = ANY(p_permissions));

    FOREACH v_perm IN ARRAY p_permissions LOOP
      IF public._valid_permission(v_perm) THEN
        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
        VALUES (p_member_id, v_perm, auth.uid())
        ON CONFLICT (admin_id, permission) DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'member_id', p_member_id,
    'role', p_role,
    'region_id', p_region_id
  );
END;
$x$, '\s+', ' ', 'g') THEN
    v_missing := v_missing || format('admin_promote_and_configure_member is not the body 1312 rewrites (361); it reads: %s', left(v_body, 400));
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1312 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

-- ── The named call ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_perm text;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  PERFORM public.assign_admin_role(
    p_email     => p_member_id::text,
    p_role      => p_role,
    p_region_id => p_region_id,
    p_reason    => 'Configured from Member Operations Center');

  IF p_region_id IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery')
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_region_assignments
        WHERE admin_id = p_member_id AND region_id = p_region_id
     ) THEN
    PERFORM public.admin_assign_region_by_id(p_member_id::text, p_region_id, 'descendants');
  END IF;

  IF p_permissions IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_member_id
       AND NOT (permission = ANY(p_permissions));

    FOREACH v_perm IN ARRAY p_permissions LOOP
      IF public._valid_permission(v_perm) THEN
        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
        VALUES (p_member_id, v_perm, auth.uid())
        ON CONFLICT (admin_id, permission) DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'member_id', p_member_id,
    'role', p_role,
    'region_id', p_region_id
  );
END;
$function$;

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure);
  -- whitespace-normalised, as the gate is: the named arguments are aligned
  -- in the source, so the stored text does not carry a single-space form.
  v_def := regexp_replace(v_def, '\s+', ' ', 'g');
  IF position('p_email =>' in v_def) = 0 THEN
    RAISE EXCEPTION '1312 postcheck: admin_promote_and_configure_member does not call assign_admin_role by name';
  END IF;
  IF position('p_region_id =>' in v_def) = 0 THEN
    RAISE EXCEPTION '1312 postcheck: admin_promote_and_configure_member does not pass its region into assign_admin_role';
  END IF;
  IF position('assign_admin_role(p_member_id::text, p_role, ''Configured' in v_def) > 0 THEN
    RAISE EXCEPTION '1312 postcheck: the positional call is still in admin_promote_and_configure_member';
  END IF;
END
$post$;
