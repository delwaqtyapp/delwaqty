-- 451 rollback: drops ONLY the 451 signatures. The 449 zero-arg
-- get_my_merchant_profile is kept byte-identical (md5-pinned before and
-- after). Never touches 449 objects, views, policies or grants.
--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.


-- preconditions: 451 is applied and the 449 zero-arg profile is intact
DO $$
BEGIN
  IF NOT (md5(pg_get_functiondef('public.get_my_merchant_profile()'::regprocedure))
         = '93a34d4eba42dddd85c5af26b1c5c8bb') THEN
    RAISE EXCEPTION '%', '451 rollback: the 449 zero-arg get_my_merchant_profile drifted';
  END IF;
  IF to_regprocedure('public.get_my_merchant_profile(uuid)') IS NULL THEN
    RAISE EXCEPTION '%', '451 rollback: overload missing (451 not applied?)';
  END IF;
  IF to_regprocedure('public.get_my_products_count(uuid)') IS NULL THEN
    RAISE EXCEPTION '%', '451 rollback: get_my_products_count missing (451 not applied?)';
  END IF;
  IF to_regprocedure('public.get_my_products_by_ids(uuid,uuid[])') IS NULL THEN
    RAISE EXCEPTION '%', '451 rollback: get_my_products_by_ids missing (451 not applied?)';
  END IF;
  IF to_regprocedure('public.admin_get_merchants_count()') IS NULL THEN
    RAISE EXCEPTION '%', '451 rollback: admin_get_merchants_count missing (451 not applied?)';
  END IF;
END $$;

DROP FUNCTION public.get_my_merchant_profile(uuid);
DROP FUNCTION public.get_my_products_count(uuid);
DROP FUNCTION public.get_my_products_by_ids(uuid, uuid[]);
DROP FUNCTION public.admin_get_merchants_count();

-- postconditions: only the zero-arg 449 profile remains, byte-identical
DO $$
BEGIN
  IF NOT (md5(pg_get_functiondef('public.get_my_merchant_profile()'::regprocedure))
         = '93a34d4eba42dddd85c5af26b1c5c8bb') THEN
    RAISE EXCEPTION '%', '451 rollback: damaged the 449 zero-arg get_my_merchant_profile';
  END IF;
  IF to_regprocedure('public.get_my_merchant_profile(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '%', '451 rollback: overload survived';
  END IF;
  IF to_regprocedure('public.get_my_products_count(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '%', '451 rollback: get_my_products_count survived';
  END IF;
  IF to_regprocedure('public.get_my_products_by_ids(uuid,uuid[])') IS NOT NULL THEN
    RAISE EXCEPTION '%', '451 rollback: get_my_products_by_ids survived';
  END IF;
  IF to_regprocedure('public.admin_get_merchants_count()') IS NOT NULL THEN
    RAISE EXCEPTION '%', '451 rollback: admin_get_merchants_count survived';
  END IF;
END $$;

