-- 846: no caller reaches country level by saying nothing. The scope argument of
-- every function that writes admin_region_assignments is now required.
--
-- WHY. 860 changed the column default to 'self'. The escalation path that was
-- left is the parameter default: _admin_exec_create, _admin_exec_region,
-- admin_assign_region_by_id, assign_admin_region (uuid and email overloads) and
-- create_admin_account, plus the _legacy_ bodies that 534 wrapped, all had
-- p_scope DEFAULT 'descendants'. A caller that omitted scope on a root region
-- made the admin country-level (_is_country_admin_uid, 356:33-47).
--
-- WHAT. Postgres cannot drop a parameter default from an existing function, so
-- the default becomes NULL and the functions that write the row, or look up
-- the target first (the email overload), raise
-- SCOPE_REQUIRED on NULL before touching any table. Wrappers and _legacy_
-- functions keep their signatures and grants (CREATE OR REPLACE), so no
-- caller, grant or dependent object changes shape. Patched in place from
-- pg_get_functiondef, the same way 649/658/744 patch these bodies, so their
-- guards stay. _admin_exec_create only needs scope when a region is given
-- (the row is written only then), so it raises only in that case.
--
-- Part 2 below closes the seventh writer, admin_promote_and_configure_member,
-- which hard-coded 'descendants'.
--
-- DEPLOY ORDER. Migration first, app after. Rolling 846 back while an updated app
-- is serving removes the only RPC signatures that accept a confirmed scope, so
-- that app fails (readable error) instead of degrading. A rollback of 846 needs
-- the app rolled back with it.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Nobody gains access. Callers that pass
-- 'self' or 'descendants' behave exactly as before. Callers that omit scope
-- now get an error instead of 'descendants'.
DO $m846$
DECLARE
  v_sig text;
  v_def text;
  v_new text;
  v_check text;
  v_marker constant text := '/* 846 */';
  v_default constant text := 'p_scope text DEFAULT ''descendants''::text';
  v_null constant text := 'p_scope text DEFAULT NULL::text';
  v_msg constant text := 'SCOPE_REQUIRED: say how far this assignment reaches: self (this one region) or descendants (this region and everything below it)';
  v_sigs constant text[] := ARRAY[
    'public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
    'public._admin_exec_region(uuid,uuid,uuid,text)',
    'public.admin_assign_region_by_id(text,uuid,text)',
    'public._legacy_admin_assign_region_by_id(text,uuid,text)',
    'public.assign_admin_region(uuid,uuid,text)',
    'public._legacy_assign_admin_region(uuid,uuid,text)',
    'public.assign_admin_region(text,text,text)',
    'public._legacy_assign_admin_region(text,text,text)',
    'public.create_admin_account(uuid,uuid,uuid,text)',
    'public._legacy_create_admin_account(uuid,uuid,uuid,text)'];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE EXCEPTION '846 aborted: % missing', v_sig;
    END IF;
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    -- Skip only a function that is verifiably in the post-846 state: no
    -- 'descendants' default, a NULL default present, and for the four that
    -- get a SCOPE_REQUIRED check, the marker too. Anything else (a default
    -- that drifted to some other expression, a missing marker) is not
    -- silently skipped.
    IF position(v_default in v_def) = 0 THEN
      IF position(v_null in v_def) > 0
         AND (v_sig NOT IN ('public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
                            'public._admin_exec_region(uuid,uuid,uuid,text)',
                            'public._legacy_admin_assign_region_by_id(text,uuid,text)',
                            'public._legacy_assign_admin_region(text,text,text)')
              OR position(v_marker in v_def) > 0) THEN
        CONTINUE; -- already applied
      END IF;
      RAISE EXCEPTION '846 aborted: % has neither the 846 state nor the expected old scope default - reconcile drift before patching', v_sig;
    END IF;
    IF (length(v_def) - length(replace(v_def, v_default, ''))) / length(v_default) <> 1 THEN
      RAISE EXCEPTION '846 aborted: scope default not found exactly once in % - reconcile drift before patching', v_sig;
    END IF;
    v_new := replace(v_def, v_default, v_null);

    v_check := NULL;
    IF v_sig = 'public._admin_exec_create(uuid,uuid,uuid,uuid,text)' THEN
      v_check := 'IF p_region_id IS NOT NULL AND p_scope IS NULL';
    ELSIF v_sig IN ('public._admin_exec_region(uuid,uuid,uuid,text)',
                    'public._legacy_admin_assign_region_by_id(text,uuid,text)',
                    'public._legacy_assign_admin_region(text,text,text)') THEN
      v_check := 'IF p_scope IS NULL';
    END IF;
    IF v_check IS NOT NULL THEN
      IF (length(v_new) - length(replace(v_new, E'\nBEGIN\n', ''))) / length(E'\nBEGIN\n') < 1 THEN
        RAISE EXCEPTION '846 aborted: BEGIN anchor not found in %', v_sig;
      END IF;
      v_new := regexp_replace(v_new, E'\nBEGIN\n',
        E'\nBEGIN\n  -- 846 ' || v_marker || E'\n  ' || v_check || E' THEN\n    RAISE EXCEPTION ''' || v_msg || E''' USING ERRCODE = ''22023'';\n  END IF;\n');
    END IF;
    EXECUTE v_new;
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    IF position(v_default in v_def) > 0 OR (v_check IS NOT NULL AND position(v_marker in v_def) = 0) THEN
      RAISE EXCEPTION '846 postcheck failed for %', v_sig;
    END IF;
  END LOOP;
END
$m846$;

-- PART 2. admin_promote_and_configure_member had no scope argument at all: its
-- legacy body (554:355) wrote 'descendants' for whatever region it was given, so
-- promoting an admin onto a root region made them country-level without anyone
-- choosing it. The 5-argument form (p_scope, no defaults anywhere, so a call
-- cannot be ambiguous with the 4-argument form) raises SCOPE_REQUIRED when a
-- region is given for an admin role and scope is missing.
--
-- The 4-argument function is NOT dropped. An old app build still calls it, and
-- "function does not exist" reads like a crash. It stays as a wrapper that
-- forwards to the 5-argument form with a NULL scope: with no region it behaves
-- exactly as before, with a region it raises the same readable SCOPE_REQUIRED
-- refusal. Its grants are untouched (CREATE OR REPLACE). The new pair gets the
-- exact 534 grants (wrapper: authenticated + service_role, owner-only by body;
-- legacy: nobody but its owner). Only the 4-argument legacy body, which no
-- caller reaches any more, is dropped.
DO $m846b$
DECLARE
  v_old_legacy constant text := 'public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])';
  v_new_legacy constant text := 'public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[],text)';
  v_old_wrap   constant text := 'public.admin_promote_and_configure_member(uuid,text,uuid,text[])';
  v_new_wrap   constant text := 'public.admin_promote_and_configure_member(uuid,text,uuid,text[],text)';
  v_args constant text := 'p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])';
  v_args_new constant text := 'p_region_id uuid, p_permissions text[], p_scope text)';
  v_call constant text := 'admin_assign_region_by_id(p_member_id::text, p_region_id, ''descendants'')';
  v_call_new constant text := 'admin_assign_region_by_id(p_member_id::text, p_region_id, p_scope)';
  v_fwd constant text := 'p_permissions => p_permissions)';
  v_fwd_new constant text := 'p_permissions => p_permissions, p_scope => p_scope)';
  v_def text;
  v_new text;
BEGIN
  IF to_regprocedure(v_new_legacy) IS NOT NULL AND to_regprocedure(v_new_wrap) IS NOT NULL THEN
    RETURN; -- already applied
  END IF;
  IF to_regprocedure(v_old_legacy) IS NULL OR to_regprocedure(v_old_wrap) IS NULL THEN
    RAISE EXCEPTION '846 part 2 aborted: promote functions missing';
  END IF;

  -- legacy body
  v_def := pg_get_functiondef(to_regprocedure(v_old_legacy));
  IF (length(v_def) - length(replace(v_def, v_args, ''))) / length(v_args) <> 1
     OR (length(v_def) - length(replace(v_def, v_call, ''))) / length(v_call) <> 1
     OR (length(v_def) - length(replace(v_def, E'\nBEGIN\n', ''))) / length(E'\nBEGIN\n') <> 1 THEN
    RAISE EXCEPTION '846 part 2 aborted: anchors not found exactly once in the legacy promote body - reconcile drift before patching';
  END IF;
  v_new := replace(replace(v_def, v_args, v_args_new), v_call, v_call_new);
  v_new := replace(v_new, E'\nBEGIN\n',
    E'\nBEGIN\n  -- 846 /* 846 */\n'
    || E'  IF p_scope IS NULL AND p_region_id IS NOT NULL\n'
    || E'     AND p_role NOT IN (''customer'', ''driver'', ''merchant'', ''provider'', ''delivery'') THEN\n'
    || E'    RAISE EXCEPTION ''SCOPE_REQUIRED: say how far this assignment reaches: self (this one region) or descendants (this region and everything below it)'' USING ERRCODE = ''22023'';\n'
    || E'  END IF;\n');
  EXECUTE v_new;

  -- 5-argument wrapper
  v_def := pg_get_functiondef(to_regprocedure(v_old_wrap));
  IF (length(v_def) - length(replace(v_def, v_args, ''))) / length(v_args) <> 1
     OR (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd) <> 1 THEN
    RAISE EXCEPTION '846 part 2 aborted: anchors not found exactly once in the promote wrapper - reconcile drift before patching';
  END IF;
  EXECUTE replace(replace(v_def, v_args, v_args_new), v_fwd, v_fwd_new);

  -- 4-argument wrapper: same signature and defaults, forwards with a NULL scope
  EXECUTE $w$
CREATE OR REPLACE FUNCTION public.admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 846: forwards to the 5-argument form with no scope. With no region this is
  -- unchanged; with a region the callee raises SCOPE_REQUIRED.
  RETURN public.admin_promote_and_configure_member(p_member_id, p_role, p_region_id, p_permissions, NULL::text);
END;
$function$
$w$;

  DROP FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]);

  REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[], text) FROM PUBLIC, anon, authenticated;
  REVOKE ALL ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[], text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[], text) TO authenticated, service_role;

  IF position('/* 846 */' in pg_get_functiondef(to_regprocedure(v_new_legacy))) = 0 THEN
    RAISE EXCEPTION '846 part 2 postcheck failed: legacy promote';
  END IF;
END
$m846b$;
