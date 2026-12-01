-- 572: a role change through _admin_exec_role no longer leaves stale
-- user_roles / user_active_role rows (553 follow-up).
--
-- user_roles holds ADDITIONAL roles only, and owner_grant_user_role refuses
-- admin/owner accounts. But _admin_exec_role can later move such a user:
--   * to 'admin' or 'owner': extras would remain on an account type that may
--     not hold them (the app switch would still offer them);
--   * to a role they already hold as an extra: a redundant row remains.
-- Now, right after users.role is updated, the target's user_roles rows that
-- are stale under the new primary role (all of them for admin/owner, the
-- duplicate of the new primary otherwise) are deleted, user_active_role is
-- cleared when it no longer names the primary or a held extra, and ONE audit
-- row USER_ROLES_CLEARED_ON_ROLE_CHANGE lists what was removed.
-- Extras that stay valid (e.g. driver -> customer keeps a merchant extra) are
-- NOT touched: they remain additive-only, removed by owner_revoke_user_role.
--
-- Method: in-place anchor patch of the live body (pg_get_functiondef). A0:
-- anchor exactly once or the 572 marker present; execute posture re-checked.

DO $do$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)');
  v_def text;
  v_anchor text := E'  UPDATE public.users SET role = p_new_role WHERE id = p_admin_id;\n';
  v_add text := $g$
  -- 572: drop extra roles that are stale under the new primary role.
  DECLARE
    v_removed_extra text[];
  BEGIN
    WITH removed AS (
      DELETE FROM public.user_roles
       WHERE user_id = p_admin_id
         AND (p_new_role IN ('admin', 'owner') OR role = p_new_role)
       RETURNING role
    )
    SELECT array_agg(DISTINCT role ORDER BY role) INTO v_removed_extra FROM removed;
    DELETE FROM public.user_active_role a
     WHERE a.user_id = p_admin_id
       AND a.role IS DISTINCT FROM p_new_role
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r
                        WHERE r.user_id = p_admin_id AND r.role = a.role);
    IF v_removed_extra IS NOT NULL THEN
      PERFORM public.write_audit(
        'USER_ROLES_CLEARED_ON_ROLE_CHANGE', 'user_roles', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text, 'new_role', p_new_role,
                           'roles', to_jsonb(v_removed_extra), 'reason', p_reason));
    END IF;
  END; -- 572
$g$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '572 A0: _admin_exec_role(uuid,uuid,text,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 572' in v_def) > 0 THEN
    RAISE NOTICE '572: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '572 A0: anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF to_regclass('public.user_roles') IS NULL OR to_regclass('public.user_active_role') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '572 A0: user_roles / user_active_role / write_audit missing (554 not applied?)';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_add);
  IF position('-- 572' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '572: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '572: execute posture moved (internal helper must stay closed to anon/authenticated)';
  END IF;
END $do$;
