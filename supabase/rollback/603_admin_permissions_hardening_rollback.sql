-- Rollback for 603: restores the pre-603 state.
--
-- Anchor patches are stripped (H6, M1, M2); _owner_only_permission goes
-- back to the 554 denylist body and _delegable_permission is dropped;
-- admin_remove_region_assignment is dropped; the write grants revoked by
-- H4 are re-granted to authenticated (restoring the pre-603 posture -- the
-- RLS owner policies + aa_owner_write_guard trigger remain the defense,
-- exactly as before 603); FORCE RLS is lifted; the uniqueness rule stays
-- the bare uni_admin_perm index (603 creates no constraint -- Postgres
-- 42809 forbids one on this expression index -- so there is nothing to
-- convert back; the rollback only drops the name defensively if it ever
-- exists and re-asserts the index); the
-- role_before_deactivation column is dropped; get_all_admins goes back to
-- the live (365) body.
-- NOT rolled back here: the Flutter data source change (it calls RPCs that
-- still exist after this rollback -- assign_admin_region predates 603 --
-- except admin_remove_region_assignment, which this file drops; revert the
-- Dart change separately if the client must delete assignments directly
-- again), the Dart catalog test change, and the CI list addition.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

-- ------------------------------------------- H6: un-scope the promote --
DO $rb603_h6$
DECLARE
  v_oid oid := to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])');
  v_def text;
  v_new_delete text := E'    -- 603 H6: scope the replace to the region being configured. The old\n    -- unscoped DELETE wiped grants in every other region too.\n    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_member_id\n       AND region_id IS NOT DISTINCT FROM p_region_id\n       AND NOT (permission = ANY(p_permissions));';
  v_old_delete text := E'    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_member_id\n       AND NOT (permission = ANY(p_permissions));';
  v_new_insert text := E'        -- 603 H6: insert the grant in the region being configured, not\n        -- unscoped. (ON CONFLICT DO NOTHING now arbitrates on the 603\n        -- asserted unique index, uni_admin_perm.)\n        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)\n        SELECT p_member_id, v_perm, auth.uid(), p_region_id\n         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g\n                            WHERE g.admin_id = p_member_id AND g.permission = v_perm\n                              AND g.region_id IS NOT DISTINCT FROM p_region_id)\n        ON CONFLICT DO NOTHING;';
  v_old_insert text := E'        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)\n        SELECT p_member_id, v_perm, auth.uid()\n         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g\n                            WHERE g.admin_id = p_member_id AND g.permission = v_perm)\n        ON CONFLICT DO NOTHING;';
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '603 rollback H6: function missing';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 H6' in v_def) = 0 THEN
    RAISE NOTICE '603 rollback H6: patch not present';
    RETURN;
  END IF;
  EXECUTE replace(replace(v_def, v_new_delete, v_old_delete), v_new_insert, v_old_insert);
  IF position('-- 603 H6' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '603 rollback H6: patch still present';
  END IF;
END $rb603_h6$;

-- --------------------------------- M1: strip the deactivate cleanup --
DO $rb603_m1$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
  v_add text := $g$
  -- 603 M1: 572's extra-role cleanup, applied to deactivation too. The role
  -- is now 'customer'; drop the duplicate customer extra and clear a stale
  -- active-role pointer, exactly as 572 does on role change. Valid extras
  -- (e.g. a merchant extra) are kept.
  DECLARE
    v_removed_extra text[];
  BEGIN
    WITH removed AS (
      DELETE FROM public.user_roles
       WHERE user_id = p_admin_id
         AND role = 'customer'
       RETURNING role
    )
    SELECT array_agg(DISTINCT role ORDER BY role) INTO v_removed_extra FROM removed;
    DELETE FROM public.user_active_role a
     WHERE a.user_id = p_admin_id
       AND a.role IS DISTINCT FROM 'customer'
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r
                        WHERE r.user_id = p_admin_id AND r.role = a.role);
    IF v_removed_extra IS NOT NULL THEN
      PERFORM public.write_audit(
        'USER_ROLES_CLEARED_ON_DEACTIVATE', 'user_roles', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text, 'roles', to_jsonb(v_removed_extra), 'reason', p_reason));
    END IF;
  END; -- 603 M1
$g$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '603 rollback M1: function missing';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 M1' in v_def) = 0 THEN
    RAISE NOTICE '603 rollback M1: patch not present';
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_add, '');
  IF position('-- 603 M1' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '603 rollback M1: patch still present';
  END IF;
END $rb603_m1$;

-- ---------------------------------- M2: un-store the prior role --
DO $rb603_m2$
DECLARE
  v_oid_d oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_oid_r oid := to_regprocedure('public._admin_exec_reactivate(uuid,uuid,text)');
  v_def text;
  v_new_d text := E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now(),\n        role_before_deactivation = v_target_role -- 603 M2\n    WHERE admin_id = p_admin_id;';
  v_old_d text := E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now()\n    WHERE admin_id = p_admin_id;';
  v_new_tree text := E'  UPDATE public.admin_management\n    SET is_active = true, updated_at = now(),\n        role_before_deactivation = NULL -- 603 M2: consumed on restore\n    WHERE admin_id = p_admin_id;';
  v_old_tree text := E'  UPDATE public.admin_management\n    SET is_active = true, updated_at = now()\n    WHERE admin_id = p_admin_id;';
  v_new_role text := E'  -- 603 M2: restore the role stored at deactivation instead of assuming\n  -- ''admin'' (legacy rows have NULL and fall back to ''admin'').\n  UPDATE public.users\n     SET role = COALESCE(v_row.role_before_deactivation, ''admin'')\n   WHERE id = p_admin_id\n     AND role <> COALESCE(v_row.role_before_deactivation, ''admin'');';
  v_old_role text := E'  UPDATE public.users SET role = ''admin'' WHERE id = p_admin_id AND role <> ''admin'';';
  v_new_audit text := E'    ''ADMIN_REACTIVATED'', ''admin_management'', p_admin_id::text,\n    jsonb_build_object(''actor'', p_actor::text, ''reason'', p_reason,\n                       ''restored_role'', COALESCE(v_row.role_before_deactivation, ''admin''));';
  v_old_audit text := E'    ''ADMIN_REACTIVATED'', ''admin_management'', p_admin_id::text,\n    jsonb_build_object(''actor'', p_actor::text, ''reason'', p_reason));';
BEGIN
  IF v_oid_d IS NOT NULL THEN
    v_def := pg_get_functiondef(v_oid_d);
    IF position('-- 603 M2' in v_def) > 0 THEN
      EXECUTE replace(v_def, v_new_d, v_old_d);
      IF position('-- 603 M2' in pg_get_functiondef(v_oid_d)) > 0 THEN
        RAISE EXCEPTION '603 rollback M2: deactivate patch still present';
      END IF;
    ELSE
      RAISE NOTICE '603 rollback M2: deactivate patch not present';
    END IF;
  END IF;
  IF v_oid_r IS NOT NULL THEN
    v_def := pg_get_functiondef(v_oid_r);
    IF position('-- 603 M2' in v_def) > 0 THEN
      EXECUTE replace(replace(replace(v_def, v_new_tree, v_old_tree), v_new_role, v_old_role), v_new_audit, v_old_audit);
      IF position('-- 603 M2' in pg_get_functiondef(v_oid_r)) > 0 THEN
        RAISE EXCEPTION '603 rollback M2: reactivate patch still present';
      END IF;
    ELSE
      RAISE NOTICE '603 rollback M2: reactivate patch not present';
    END IF;
  END IF;
  ALTER TABLE public.admin_management DROP COLUMN IF EXISTS role_before_deactivation;
  ALTER TABLE public.admin_management DROP CONSTRAINT IF EXISTS admin_management_role_before_deactivation_check;
END $rb603_m2$;

-- ------------------------------------------------ H3: denylist back --
DROP FUNCTION IF EXISTS public._delegable_permission(text);
CREATE OR REPLACE FUNCTION public._owner_only_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission LIKE 'FINANCIAL\_%'
      OR p_permission LIKE 'ADMIN\_%'
      OR p_permission IN (
           'PLATFORM_REVENUE', 'VERIFICATION_GRANT', 'MEMBER_BAN',
           'MEMBER_DELETE', 'SETTINGS_EDIT', 'OFFER_APPROVE',
           'OFFER_PUBLISH', 'ORDER_CANCEL', 'EMERGENCY_AUDIO',
           'MEMBER_MODERATE', 'MEMBER_VIEW_DOCUMENTS', 'MEMBER_VIEW_LOCATION',
           'MEMBER_VIEW_CHAT_HISTORY', 'AUDIT_LOG_VIEW'
         );
$function$;
REVOKE ALL ON FUNCTION public._owner_only_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._owner_only_permission(text) TO service_role;

-- --------------------------------------- H4: remove RPC, re-grant --
DROP FUNCTION IF EXISTS public.admin_remove_region_assignment(uuid, uuid);
-- Restores the pre-603 posture (RLS owner policies + trigger remain).
GRANT INSERT, UPDATE, DELETE ON public.admin_management TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.admin_permission_grants TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.admin_region_assignments TO authenticated;

-- ---------------------------------------------------- H5: un-force --
ALTER TABLE public.admin_management NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.admin_permission_grants NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.admin_region_assignments NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.admin_roles NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.user_active_role NO FORCE ROW LEVEL SECURITY;

-- --------------------------------- H1/H2: uniqueness stays the index --
-- 603 creates no UNIQUE constraint (Postgres 42809 forbids one on the
-- COALESCE expression index), so there is nothing to convert back: the
-- rule stays enforced by uni_admin_perm. Drop the name defensively in
-- case it was ever created by hand, then make sure the index exists with
-- the exact expression.
ALTER TABLE public.admin_permission_grants DROP CONSTRAINT IF EXISTS admin_permission_grants_uniq_scope;
CREATE UNIQUE INDEX IF NOT EXISTS uni_admin_perm ON public.admin_permission_grants USING btree (admin_id, permission, COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid));
DO $rb603_h1h2$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uni_admin_perm'::regclass
       AND i.indrelid = 'public.admin_permission_grants'::regclass
       AND i.indisunique AND i.indisvalid
       AND pg_get_indexdef(i.indexrelid) LIKE '%COALESCE(region_id, ''00000000-0000-0000-0000-000000000000''::uuid)%'
  ) THEN
    RAISE EXCEPTION '603 rollback H1/H2: uni_admin_perm is not a valid unique index on (admin_id, permission, COALESCE(region_id, nil))';
  END IF;
END
$rb603_h1h2$;

-- --------------------------------- M5/M6: live (365) get_all_admins --
CREATE OR REPLACE FUNCTION public.get_all_admins()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows jsonb;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', u.id,
           'email', u.email,
           'full_name', u.full_name,
           'role', u.role,
           'is_active', COALESCE(m.is_active, true),
           'region_id', r.region_id,
           'region_name', r.region_name,
           'scope', r.scope,
           'supervisor_id', m.supervisor_id,
           'supervisor_email', su.email,
           'created_at', u.created_at)
         ORDER BY u.created_at), '[]'::jsonb)
    INTO v_rows
    FROM public.users u
    LEFT JOIN public.admin_management m ON m.admin_id = u.id
    LEFT JOIN public.users su ON su.id = m.supervisor_id
    LEFT JOIN LATERAL (
      SELECT aa.region_id,
             rr.name_en AS region_name,
             aa.scope
        FROM public.admin_region_assignments aa
        LEFT JOIN public.regions rr ON rr.id = aa.region_id
       WHERE aa.admin_id = u.id
       ORDER BY aa.created_at DESC
       LIMIT 1
    ) r ON true
   WHERE u.role IN ('owner','admin')
      OR m.admin_id IS NOT NULL;

  RETURN v_rows;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_all_admins() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_all_admins() TO authenticated, service_role;
