-- Run after 1367. Rollback-only, no fixtures: the claim under test is a
-- privilege, and a privilege is checked before any body runs.
--
-- What this file proves, in the order the instruction asks for it:
--   A. authenticated cannot execute any of the four referral RPCs - by
--      privilege and by an actual call that must raise insufficient_privilege,
--      because a privilege that is absent in the catalog and still reachable
--      through a grant chain is the defect this class keeps producing.
--   B. anon cannot either.
--   C. service_role still can, on every one. This is the "keeping
--      service_role" half of the instruction: a revoke from PUBLIC is exactly
--      how a role loses a privilege it never held directly, so this asserts the
--      role survived the file rather than assuming it.
--   D. the referral tables are still readable by authenticated, so a future
--      re-enable is a grant and not a rebuild.
BEGIN;

DO $test$
DECLARE
  v_sigs text[] := ARRAY[
    'public.register_referral(text)',
    'public.referral_status()',
    'public.get_or_create_referral_code()',
    'public.referral_free_delivery_enabled()'
  ];
  v_sig text;
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    ASSERT to_regprocedure(v_sig) IS NOT NULL,
      format('1367: % is missing - this file only moves a privilege', v_sig);
    ASSERT NOT has_function_privilege('authenticated', v_sig, 'EXECUTE'),
      format('1367: authenticated still holds EXECUTE on %', v_sig);
    ASSERT NOT has_function_privilege('anon', v_sig, 'EXECUTE'),
      format('1367: anon holds EXECUTE on %', v_sig);
    ASSERT has_function_privilege('service_role', v_sig, 'EXECUTE'),
      format('1367: service_role lost EXECUTE on % - the revoke was too wide', v_sig);
  END LOOP;

  ASSERT has_table_privilege('authenticated', 'public.referrals', 'SELECT'),
    '1367: authenticated lost SELECT on public.referrals - the revoke was too wide';
END
$test$;

-- The functional half. A catalog check alone would pass on a function that is
-- still reachable, so every call is made as the client role and must raise.
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
  BEGIN
    PERFORM public.register_referral('ZZZZZZ');
    RAISE EXCEPTION '1367: authenticated executed register_referral';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM public.referral_status();
    RAISE EXCEPTION '1367: authenticated executed referral_status';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM public.get_or_create_referral_code();
    RAISE EXCEPTION '1367: authenticated executed get_or_create_referral_code';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM public.referral_free_delivery_enabled();
    RAISE EXCEPTION '1367: authenticated executed referral_free_delivery_enabled';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$test$;

RESET ROLE;

SELECT 'PASS1367: referral RPCs closed to clients, service_role intact' result;
ROLLBACK;
