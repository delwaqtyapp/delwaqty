-- Rollback for 969: drop the combined RPC. The 592 and 673 RPCs were never
-- touched, so the dialog (reverted with this PR) goes back to calling both.
--
-- DO NOT RUN while a build whose dialog calls this function is still live: the
-- caller check below sees only database functions, not deployed Dart clients, so
-- every save would fail with no fallback. Retire or revert that build first.
--
-- House rule: before dropping a function, look for anything whose body still
-- names it. DROP FUNCTION succeeds silently when a caller remains, because
-- pg_proc.prosrc records no dependency. If a caller is found, this rollback
-- prints it and aborts instead of dropping.
DO $rb_969_pre$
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
  WHERE p.prosrc ILIKE '%admin_save_merchant_delivery_policy%'
    AND NOT (n.nspname = 'public' AND p.proname = 'admin_save_merchant_delivery_policy');
  IF v_count > 0 THEN
    RAISE EXCEPTION E'rollback 969 abort: % function(s) still reference admin_save_merchant_delivery_policy; not dropping.\nCallers found:\n  %\nRevert those callers first, then re-run this rollback.',
      v_count, v_callers;
  END IF;
END
$rb_969_pre$;

DROP FUNCTION IF EXISTS public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text);

DO $rb_969$
BEGIN
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback verify: function still present';
  END IF;
  IF to_regprocedure('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)') IS NULL
     OR to_regprocedure('public.admin_set_merchant_fulfillment_type(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'rollback verify: a 592/673 RPC is missing';
  END IF;
END
$rb_969$;
