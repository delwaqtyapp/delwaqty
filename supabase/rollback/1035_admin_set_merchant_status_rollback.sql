-- Rollback for 1035: drop admin_set_merchant_status.
--
-- DO NOT RUN while a build that calls it is live. The client calls this RPC for
-- every status change, and the direct table update it replaces cannot see a
-- pending merchant at all (see the migration header), so reverting this while
-- that build is out leaves the admin action failing loudly instead of silently.
-- Retire or revert the build first.
--
-- House rule: before dropping a function, look for anything whose body still
-- names it. DROP FUNCTION succeeds silently when a caller remains, because
-- pg_proc.prosrc records no dependency. If a caller is found, this rollback
-- prints it and aborts instead of dropping.
DO $rb_nnnn_pre$
DECLARE
  v_callers text;
  v_count int;
BEGIN
  SELECT count(*),
         string_agg(format('%I.%I(%s)', n.nspname, p.proname,
                           pg_get_function_identity_arguments(p.oid)),
                    E'\n  ' ORDER BY n.nspname, p.proname)
    INTO v_count, v_callers
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prosrc ILIKE '%admin_set_merchant_status%'
    AND NOT (n.nspname = 'public' AND p.proname = 'admin_set_merchant_status');
  IF v_count > 0 THEN
    RAISE EXCEPTION E'rollback 1035 abort: % function(s) still reference admin_set_merchant_status; not dropping.\nCallers found:\n  %\nRevert those callers first, then re-run this rollback.',
      v_count, v_callers;
  END IF;
END
$rb_nnnn_pre$;

DROP FUNCTION IF EXISTS public.admin_set_merchant_status(uuid, text, text);

DO $rb_nnnn$
BEGIN
  IF to_regprocedure('public.admin_set_merchant_status(uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback 1035 verify: the function is still present';
  END IF;
END
$rb_nnnn$;
