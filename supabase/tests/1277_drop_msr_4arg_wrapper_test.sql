-- Run after 1277. Synthetic, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1277: the four-argument merchant_stop_remittance is gone and the five-argument form is what is left.
-- Proves:
--   A. the four-argument signature no longer resolves as a function;
--   B. exactly one merchant_stop_remittance remains, and it is the five-argument form, still carrying
--      907's captain guard and still executable by authenticated - the drop removed a way in, not the
--      RPC;
--   C. a four-argument call now fails at the call surface rather than reaching any body, so the
--      absence is real and not only a catalog fact;
--   D. the five-argument form still refuses a captain mismatch, which is the guard the dropped
--      wrapper bypassed - asserted here so the drop cannot be read as "the guard is gone".

BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_n int;
  v_caught boolean;
  v_msg text;
BEGIN
  -- A
  ASSERT to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text)') IS NULL,
    '1277: the four-argument merchant_stop_remittance still exists';

  -- B
  SELECT count(*) INTO v_n FROM pg_proc WHERE proname = 'merchant_stop_remittance';
  ASSERT v_n = 1, format('1277: %s merchant_stop_remittance functions exist, expected exactly 1', v_n);
  ASSERT to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL,
    '1277: the five-argument merchant_stop_remittance is missing';
  ASSERT position('907:EXPECT:START' in pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure)) > 0,
    '1277: the surviving merchant_stop_remittance has lost the 907 captain guard';
  ASSERT has_function_privilege('authenticated', 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)', 'EXECUTE'),
    '1277: authenticated cannot execute the surviving merchant_stop_remittance';

  -- C
  v_caught := false;
  v_msg := '';
  BEGIN
    EXECUTE $q$SELECT public.merchant_stop_remittance($1::uuid, $2::numeric, $3::text, $4::text)$q$
      USING gen_random_uuid(), 1.00::numeric, 'probe'::text, 'cash'::text;
  EXCEPTION WHEN OTHERS THEN
    v_caught := true;
    v_msg := SQLERRM;
  END;
  ASSERT v_caught, '1277: a four-argument call still reaches a body';
  ASSERT position('merchant_stop_remittance' in v_msg) > 0,
    format('1277: the four-argument call failed for some other reason: %s', v_msg);

  -- D: the surviving body still refuses a captain it does not expect. A random obligation id is
  -- enough: the guard is evaluated against the row the call locks, and a missing row returns before
  -- the guard. So this asserts the shape the drop preserves, not a settlement.
  ASSERT position('CAPTAIN_CHANGED' in pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure)) > 0,
    '1277: the surviving body no longer answers CAPTAIN_CHANGED for a captain it does not expect';
END $$;
ROLLBACK;
