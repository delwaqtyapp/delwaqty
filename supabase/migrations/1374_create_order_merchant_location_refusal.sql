-- 1374 (DB keeper assignment 2026-12-12, floor rule; PR #1909): create_order
-- refuses a merchant with no coordinates instead of silently accepting.
--
-- The hole (trial-blocking defect, red-confirmed 2026-12-12 12:31 EET):
-- the reach gate in create_order is wrapped in
--   IF v_merchant.latitude IS NOT NULL AND v_merchant.longitude IS NOT NULL
--      AND p_delivery_latitude IS NOT NULL AND p_delivery_longitude IS NOT NULL
-- The delivery half is closed by F4a (MISSING_DELIVERY_LOCATION, 526), but
-- the merchant half is not: a merchant whose own coordinates are NULL skips
-- the gate entirely, and the 672 platform fallback sits INSIDE the guard so
-- it never fires for them. An order to any destination is silently accepted
-- - the exact failure 349/672 were written to close, surviving through the
-- one door they left open (672's header names this residual gap and assigns
-- it to merchant approval; approval alone cannot close it, because a
-- coord-less merchant row can exist today and create_order is the last
-- door every order passes through).
--
-- The fix is fail-closed and named: a merchant with no coordinates has no
-- verifiable reach (delivery_zones circles center on the merchant's own
-- coordinates, so zones do not rescue it either), so create_order raises
-- MERCHANT_LOCATION_MISSING before the reach computation. The remedy for
-- the merchant is data, not code: set the shop's coordinates and orders
-- flow again. Merchants WITH coordinates are untouched: zones, then
-- profile radius, then the 672 platform default, exactly as before.
--
-- Apply order: after 941 (the 12-arg create_order is its shape) and 672
-- (the reach gate this file stands in front of). One function body is
-- replaced by anchor with CREATE OR REPLACE, so owner, SECURITY DEFINER
-- and EXECUTE grants are preserved. No grant, policy or table changes.
--
-- Rollback: supabase/rollback/1374_create_order_merchant_location_refusal_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
DECLARE
  v_oid  oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def  text;
  v_new  text;
  v_hits int;
  v_old  text := E'  if v_merchant.latitude is not null and v_merchant.longitude is not null\n     and p_delivery_latitude is not null and p_delivery_longitude is not null then\n';
  v_new_block text := E'  -- 1374: a merchant with no coordinates has no verifiable reach. The gate\n'
               || E'  -- below centers its circles on the merchant''s own coordinates, so without\n'
               || E'  -- them it used to skip silently and accept any destination. Refuse by\n'
               || E'  -- name instead: an order whose reach cannot be verified is not accepted.\n'
               || E'  if v_merchant.latitude is null or v_merchant.longitude is null then\n'
               || E'    raise exception ''MERCHANT_LOCATION_MISSING'';\n'
               || E'  end if;\n'
               || E'  if v_merchant.latitude is not null and v_merchant.longitude is not null\n     and p_delivery_latitude is not null and p_delivery_longitude is not null then\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1374 A0: the 12-arg create_order is missing - re-pin by measuring a database built from every migration';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('1374: a merchant with no coordinates' in v_def) > 0 THEN
    RAISE NOTICE '1374: already applied';
    RETURN;
  END IF;
  -- the body must still be the shape this file patches
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '1374 A0: create_order lost the 672 reach gate - body drifted, re-pin';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1374 A0: create_order lost the out-of-zone rejection - body drifted, re-pin';
  END IF;
  IF position('MISSING_DELIVERY_LOCATION' in v_def) = 0 THEN
    RAISE EXCEPTION '1374 A0: create_order lost the F4a delivery-location guard - body drifted, re-pin';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1374 A0: create_order reach guard appears % times (expected 1) - body drifted, re-pin', v_hits;
  END IF;

  v_new := replace(v_def, v_old, v_new_block);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1374: create_order body was not changed';
  END IF;
  EXECUTE v_new;

  -- ─── postchecks ─────────────────────────────────────────────────────────
  v_def := pg_get_functiondef(v_oid);
  IF position('1374: a merchant with no coordinates' in v_def) = 0 THEN
    RAISE EXCEPTION '1374: create_order lost the merchant-location refusal';
  END IF;
  IF position('MERCHANT_LOCATION_MISSING' in v_def) = 0 THEN
    RAISE EXCEPTION '1374: create_order does not raise MERCHANT_LOCATION_MISSING';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1374: create_order lost the out-of-zone rejection';
  END IF;
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '1374: create_order lost the 672 platform fallback';
  END IF;
  -- the refusal must stand BEFORE the reach computation it guards
  IF position('MERCHANT_LOCATION_MISSING' in v_def)
     > position('672: platform-wide fallback' in v_def) THEN
    RAISE EXCEPTION '1374: the merchant-location refusal landed after the reach gate';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1374: authenticated lost EXECUTE on create_order';
  END IF;
END
$apply$;
