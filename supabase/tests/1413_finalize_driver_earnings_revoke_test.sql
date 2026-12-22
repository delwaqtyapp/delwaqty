-- 1413: finalize_driver_earnings is fenced off. Run after 1413. Rolled back.
--
-- Four things are asserted: no client role holds EXECUTE; a hand run as
-- authenticated fails with a permission error and nothing else; the body is
-- still there, so the evidence stays readable; and the note that says which
-- table captain payouts are reported from is actually in the schema.
BEGIN;

DO $$
DECLARE
  v_body text;
  v_oid  oid := 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
BEGIN
  -- 1. No client role can execute it.
  IF has_function_privilege('authenticated', v_oid, 'execute')
     OR has_function_privilege('anon', v_oid, 'execute')
     OR has_function_privilege('service_role', v_oid, 'execute') THEN
    RAISE EXCEPTION '1413: a client role still holds EXECUTE on finalize_driver_earnings';
  END IF;

  -- 2. A hand run fails loudly, with a permission error and nothing else.
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.finalize_driver_earnings(now());
    PERFORM set_config('role','none',true);
    RAISE EXCEPTION '1413: the function still ran as authenticated';
  EXCEPTION WHEN insufficient_privilege THEN
    PERFORM set_config('role','none',true);
  END;

  -- 3. The fence did not destroy the evidence: the body is readable and still
  --    writes the regional remittance ledger.
  SELECT prosrc INTO v_body FROM pg_proc WHERE oid = v_oid;
  IF v_body IS NULL OR position('platform_settlements' in v_body) = 0 THEN
    RAISE EXCEPTION '1413: body missing, or it no longer writes platform_settlements';
  END IF;

  -- 4. The two-ledger note is where the next person looks.
  IF obj_description(v_oid) IS NULL THEN
    RAISE EXCEPTION '1413: function comment missing';
  END IF;
  IF col_description('public.platform_commissions'::regclass,
        (SELECT attnum FROM pg_attribute
          WHERE attrelid = 'public.platform_commissions'::regclass AND attname = 'net_amount')) IS NULL THEN
    RAISE EXCEPTION '1413: platform_commissions.net_amount comment missing';
  END IF;
  IF col_description('public.driver_earnings'::regclass,
        (SELECT attnum FROM pg_attribute
          WHERE attrelid = 'public.driver_earnings'::regclass AND attname = 'amount')) IS NULL THEN
    RAISE EXCEPTION '1413: driver_earnings.amount comment missing';
  END IF;

  RAISE NOTICE '1413_finalize_driver_earnings_revoke_test: all assertions passed';
END $$;

SELECT 'PASS: 1413_finalize_driver_earnings_revoke_test.sql' AS result;
ROLLBACK;
