-- Rollback for 1367: put EXECUTE back on the referral RPCs for authenticated.
--
-- READ THIS BEFORE RUNNING IT. After it commits, any signed-in user can call
-- register_referral(text), referral_status(), get_or_create_referral_code()
-- and referral_free_delivery_enabled() with the anon key and their own JWT
-- again, whether or not the app shows them. That is the pre-1367 state,
-- deliberately, and it is the surface the owner asked to be closed on
-- 2026-12-09. Roll this back only together with the reason referrals are being
-- re-enabled.
--
-- It restores exactly what 1367 removed and nothing else. 941 left these four
-- with EXECUTE for authenticated and revoked from PUBLIC and anon (:144, :296,
-- :332, :357), so authenticated gets EXECUTE back on all four and PUBLIC and
-- anon stay revoked - the rollback does not hand any of them to the anon role,
-- which never had them.
--
-- service_role is not touched in either direction: 1367 compared its privilege
-- against a pre-image on every function and changed nothing, so there is
-- nothing here to undo.
--
-- On a target where 941 never applied (production, where all four are absent)
-- this is a NOTICE and no work.
--
-- Idempotent. No top-level BEGIN/COMMIT.

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sigs text[] := ARRAY[
    'public.register_referral(text)',
    'public.referral_status()',
    'public.get_or_create_referral_code()',
    'public.referral_free_delivery_enabled()'
  ];
  v_sig     text;
  v_present int := 0;
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NOT NULL THEN
      v_present := v_present + 1;
    END IF;
  END LOOP;

  IF v_present = 0 THEN
    RAISE NOTICE '1367 rollback: none of the four referral RPCs exists on this target; nothing to restore';
    RETURN;
  END IF;

  IF to_regprocedure('public.register_referral(text)') IS NOT NULL THEN
    GRANT EXECUTE ON FUNCTION public.register_referral(text) TO authenticated;
  END IF;
  IF to_regprocedure('public.referral_status()') IS NOT NULL THEN
    GRANT EXECUTE ON FUNCTION public.referral_status() TO authenticated;
  END IF;
  IF to_regprocedure('public.get_or_create_referral_code()') IS NOT NULL THEN
    GRANT EXECUTE ON FUNCTION public.get_or_create_referral_code() TO authenticated;
  END IF;
  IF to_regprocedure('public.referral_free_delivery_enabled()') IS NOT NULL THEN
    GRANT EXECUTE ON FUNCTION public.referral_free_delivery_enabled() TO authenticated;
  END IF;

  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      CONTINUE;
    END IF;
    IF NOT has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1367 rollback: the grant on % did not take', v_sig;
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1367 rollback: anon gained EXECUTE on % - the rollback was too wide', v_sig;
    END IF;
  END LOOP;

  RAISE NOTICE '1367 rollback: authenticated EXECUTE restored on % referral RPC(s); anon and PUBLIC stay revoked', v_present;
  RAISE WARNING '1367 rollback: any signed-in user can call the referral RPCs again. This is the pre-1367 state, deliberately.';
END
$do$;
