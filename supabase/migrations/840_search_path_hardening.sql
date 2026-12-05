-- 840_search_path_hardening.sql
--
-- Four SECURITY DEFINER functions in public carry `SET search_path TO 'public'`
-- with no pg_temp at the end, which leaves the implicit temp-first lookup in
-- place: a caller who can create a temp object in the same session can shadow a
-- name the function resolves. Migration 550 added the test that refuses this;
-- these four are the ones still failing it, and #620's run failed on exactly
-- them.
--
--   _finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)
--   _wallet_credit(uuid,numeric,text,text,uuid)
--   deliveries_view_update()
--   verify_whatsapp_otp(text,text)
--
-- All four are ordinary functions (prokind 'f') in both environments; none is a
-- procedure and none is a trigger function, so ALTER FUNCTION is the right verb
-- for all four.
--
-- ALTER FUNCTION, deliberately, not CREATE OR REPLACE: the bodies stay
-- byte-identical and only the config moves. _wallet_credit is the credit
-- primitive, and a body reproduced by hand to change one line of config is how
-- a money function quietly changes behaviour. The rollback is the same four
-- statements with the prior config, so both directions are mechanical.
--
-- Honest scope: this is hardening, not an incident. Exploiting it needs a temp
-- object in the same session that then calls the function, and the PostgREST
-- path does not give a caller that. It is fixed because 550 is right.

SET lock_timeout = '5s';

ALTER FUNCTION public._finalize_order_cancel(uuid, text, text, boolean, boolean, boolean, text)
  SET search_path TO 'public', 'pg_temp';

ALTER FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid)
  SET search_path TO 'public', 'pg_temp';

ALTER FUNCTION public.deliveries_view_update()
  SET search_path TO 'public', 'pg_temp';

ALTER FUNCTION public.verify_whatsapp_otp(text, text)
  SET search_path TO 'public', 'pg_temp';

-- Assert the result: 550's predicate, run here, must now return zero. If a
-- fifth function appears between writing this and applying it, the migration
-- fails instead of leaving a silent partial fix.
DO $assert$
DECLARE
  v_left int;
BEGIN
  SELECT count(*) INTO v_left
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.prosecdef
     AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
     AND NOT EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%pg_temp%');
  IF v_left <> 0 THEN
    RAISE EXCEPTION '840: % SECURITY DEFINER function(s) still lack pg_temp after the ALTERs', v_left;
  END IF;
END $assert$;
