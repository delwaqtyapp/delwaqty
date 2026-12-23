-- Rollback for 1374_create_order_merchant_location_refusal.sql.
-- Removes the MERCHANT_LOCATION_MISSING refusal block from create_order by
-- exact anchor, restoring the pre-1374 body (the reach gate keeps its
-- merchant-coordinates guard and the 672 fallback). Rolling back reopens
-- the silent-accept hole for coord-less merchants; it exists so the
-- migration can be undone, not as a state to stay in.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $rollback$
DECLARE
  v_oid  oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def  text;
  v_new  text;
  v_hits int;
  v_block text := E'  -- 1374: a merchant with no coordinates has no verifiable reach. The gate\n'
               || E'  -- below centers its circles on the merchant''s own coordinates, so without\n'
               || E'  -- them it used to skip silently and accept any destination. Refuse by\n'
               || E'  -- name instead: an order whose reach cannot be verified is not accepted.\n'
               || E'  if v_merchant.latitude is null or v_merchant.longitude is null then\n'
               || E'    raise exception ''MERCHANT_LOCATION_MISSING'';\n'
               || E'  end if;\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1374 rollback: the 12-arg create_order is missing';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('1374: a merchant with no coordinates' in v_def) = 0 THEN
    RAISE NOTICE '1374 rollback: refusal block already absent';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_block, ''))) / length(v_block);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1374 rollback: refusal block appears % times (expected 1) - body drifted, re-pin', v_hits;
  END IF;

  v_new := replace(v_def, v_block, '');
  IF v_new = v_def THEN
    RAISE EXCEPTION '1374 rollback: create_order body was not changed';
  END IF;
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('MERCHANT_LOCATION_MISSING' in v_def) > 0 THEN
    RAISE EXCEPTION '1374 rollback: MERCHANT_LOCATION_MISSING survived';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1374 rollback: create_order lost the out-of-zone rejection';
  END IF;
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '1374 rollback: create_order lost the 672 platform fallback';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1374 rollback: authenticated lost EXECUTE on create_order';
  END IF;
END
$rollback$;
