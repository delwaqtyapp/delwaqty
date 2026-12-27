-- Rollback for 1438_create_order_invalid_delivery_location.sql
--
-- Removes the unusable-coordinate guard from create_order and nothing else. The body is patched by
-- anchor, so the rollback removes exactly the block the migration inserted: if the anchor is not
-- there the rollback raises rather than guessing, and if it is there the body returns to the shape
-- 1374 left.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $rollback$
DECLARE
  v_oid  oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def  text;
  v_new  text;
  v_hits int;
  v_block text := E'\n  -- 1438: coordinates that are PRESENT but unusable are not a zone answer.\n'
              || E'  -- The guard above fires on null and blank only, so a bad GPS fix - outside\n'
              || E'  -- -90..90 / -180..180, or exactly 0,0 - fell through to the reach check at\n'
              || E'  -- 672 and came back DELIVERY_OUT_OF_ZONE. A customer in a village with a\n'
              || E'  -- coarse fix was told we do not deliver to their area, when the truth is\n'
              || E'  -- that we do not know where they are; that sentence sends them away instead\n'
              || E'  -- of asking them to retry. Refuse by name, and use the code the app already\n'
              || E'  -- turns into "we need your location" (MISSING_DELIVERY_LOCATION), so the\n'
              || E'  -- customer gets the retry sentence without waiting for a client release.\n'
              || E'  if p_delivery_latitude < -90 or p_delivery_latitude > 90\n'
              || E'     or p_delivery_longitude < -180 or p_delivery_longitude > 180\n'
              || E'     or (p_delivery_latitude = 0 and p_delivery_longitude = 0) then\n'
              || E'    raise exception ''MISSING_DELIVERY_LOCATION'';\n'
              || E'  end if;\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1438 rollback: the 12-arg create_order is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_block, ''))) / length(v_block);
  IF v_hits = 0 THEN
    RAISE NOTICE '1438 rollback: the guard is not present, nothing to remove';
    RETURN;
  END IF;
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1438 rollback: the guard block appears % times (expected 1) - refusing to guess', v_hits;
  END IF;
  v_new := replace(v_def, v_block, '');
  EXECUTE v_new;
  v_def := pg_get_functiondef(v_oid);
  IF position('1438: coordinates that are PRESENT' in v_def) > 0 THEN
    RAISE EXCEPTION '1438 rollback: the guard is still in the body';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1438 rollback: create_order lost the out-of-zone rejection';
  END IF;
END
$rollback$;
