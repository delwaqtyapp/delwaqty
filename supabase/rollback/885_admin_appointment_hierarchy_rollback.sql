-- 885 rollback: put the seven appointing wrappers back to 534's owner-only
-- shape, verbatim.
--
-- Each restore runs inside one block with the check that the live body is the
-- 885 one and the re-read that proves the gate is gone and the owner-only guard
-- is back: a raise on its own does not stop the next statement when the file
-- runs without ON_ERROR_STOP, and a restore that prints success is not evidence
-- it acted.
--
-- The three helpers 885 added stay behind only if nothing calls them; the gate
-- block drops them inside its own check.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $r885a$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.create_admin_account(uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'r885a: public.create_admin_account(uuid,uuid,uuid,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.create_admin_account(uuid,uuid,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885a: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.create_admin_account(p_user_id uuid, p_supervisor_id uuid DEFAULT NULL::uuid, p_region_id uuid DEFAULT NULL::uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_create_admin_account(p_user_id => p_user_id, p_supervisor_id => p_supervisor_id, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.create_admin_account(uuid,uuid,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885a postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885a postcheck: the owner-only guard did not come back';
  END IF;
END $r885a$;

DO $r885b$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL THEN
    RAISE EXCEPTION 'r885b: public.admin_promote_and_configure_member(uuid,text,uuid,text[]) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885b: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  RETURN public._legacy_admin_promote_and_configure_member(p_member_id => p_member_id, p_role => p_role, p_region_id => p_region_id, p_permissions => p_permissions);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885b postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885b postcheck: the owner-only guard did not come back';
  END IF;
END $r885b$;

DO $r885c$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.admin_assign_region_by_id(text,uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'r885c: public.admin_assign_region_by_id(text,uuid,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885c: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.admin_assign_region_by_id(p_email text, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_assign_region_by_id(p_email => p_email, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885c postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885c postcheck: the owner-only guard did not come back';
  END IF;
END $r885c$;

DO $r885d$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.assign_admin_region(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'r885d: public.assign_admin_region(uuid,uuid,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.assign_admin_region(uuid,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885d: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.assign_admin_region(p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_region(p_admin_id => p_admin_id, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.assign_admin_region(uuid,uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885d postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885d postcheck: the owner-only guard did not come back';
  END IF;
END $r885d$;

DO $r885e$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.assign_admin_region(text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'r885e: public.assign_admin_region(text,text,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.assign_admin_region(text,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885e: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.assign_admin_region(p_email text, p_region text, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_region(p_email => p_email, p_region => p_region, p_scope => p_scope);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.assign_admin_region(text,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885e postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885e postcheck: the owner-only guard did not come back';
  END IF;
END $r885e$;

DO $r885f$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'r885f: public.admin_set_user_role(uuid,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.admin_set_user_role(uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885f: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.admin_set_user_role(p_user_id uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id, p_role => p_role);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.admin_set_user_role(uuid,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885f postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885f postcheck: the owner-only guard did not come back';
  END IF;
END $r885f$;

DO $r885g$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.admin_apply_role_template(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'r885g: public.admin_apply_role_template(uuid,text,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.admin_apply_role_template(uuid,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885g: the live body does not carry the 885 gate, nothing restored';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.admin_apply_role_template(p_admin_id uuid, p_role_key text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_apply_role_template(p_admin_id => p_admin_id, p_role_key => p_role_key, p_reason => p_reason);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.admin_apply_role_template(uuid,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION 'r885g postcheck: the gate is still in the restored body';
  END IF;
  IF position('forbidden: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION 'r885g postcheck: the owner-only guard did not come back';
  END IF;
END $r885g$;

-- the three helpers, dropped only when nothing calls them any more
DO $r885z$
DECLARE v_left text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.prokind = 'f'
     AND p.proname NOT IN ('_assert_may_appoint', '_admin_level_rank', '_region_level', '_region_in_admin_scope')
     AND pg_get_functiondef(p.oid) ~ '(_assert_may_appoint|_admin_level_rank|_region_level|_region_in_admin_scope)[[:space:]]*\(';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '885 rollback refused: these functions still call the 885 helpers, so nothing was dropped: %', v_left;
  END IF;
  EXECUTE 'DROP FUNCTION IF EXISTS public._assert_may_appoint(uuid,uuid,text,uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._region_in_admin_scope(uuid,uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._region_level(uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_level_rank(text)';
  IF to_regprocedure('public._assert_may_appoint(uuid,uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '885 rollback postcheck: the gate is still present';
  END IF;
END $r885z$;
