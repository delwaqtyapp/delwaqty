-- 1438: a delivery coordinate that is present but unusable is refused by name, not
-- reported as an out-of-zone address.
--
-- THE HOLE. create_order's F4a guard (350:56-59, from 526) raises MISSING_DELIVERY_LOCATION for a
-- null or blank latitude, longitude or address, and nothing else. A coordinate that is present but
-- unusable - outside -90..90 / -180..180, or exactly 0,0 - passes that guard, reaches 672's reach
-- computation, and comes back DELIVERY_OUT_OF_ZONE. The customer is told we do not deliver to their
-- area when the truth is that we do not know where they are. In a closed trial with low-tech
-- customers on coarse fixes that sentence sends them away instead of asking them to retry, which is
-- the worst available answer to a fix we cannot use.
--
-- MEASURED ON PRODUCTION, read-only, 2026-12-27 13:53 EET (bttnlkmwhorjamzemwda):
--   create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)   [12 args]
--   length(prosrc) 16649, md5(prosrc) c3a69a89367156c9c6b34a03efde2e5a
--   'MISSING_DELIVERY_LOCATION' occurs 1 time, at offset 2437
--   'DELIVERY_OUT_OF_ZONE'      occurs 1 time, at offset 6544
--   the F4a guard reads: if p_delivery_latitude is null or p_delivery_longitude is null
--                        or p_delivery_address is null or btrim(p_delivery_address) = '' then ...
-- That is the premise of this file confirmed live rather than inferred from the tree.
--
-- WHY THE SAME ERROR CODE. The app already maps MISSING_DELIVERY_LOCATION to "we need your
-- location" (lib/core/errors/app_error_text.dart:270, l10n.checkoutMissingDeliveryLocation) and maps
-- DELIVERY_OUT_OF_ZONE to the out-of-area sentence. A new code would reach the customer as a generic
-- error until an app release shipped the mapping, which defeats the point of the fix. So the
-- condition widens and the code does not change. If the app lane later wants invalid and missing
-- distinguished for telemetry, that is a new code plus the mapping, in one client change.
--
-- THE BODY THIS PATCHES IS NOT INSTALLED BY ANY CREATE IN THE TREE. 788 builds create_order in a
-- variable through five replaces and runs EXECUTE, and 1374 patched it the same way, so there is no
-- single CREATE OR REPLACE whose text matches what production runs. Do not go looking for one: the
-- anchor is asserted at apply time against pg_get_functiondef(), which is the body the database
-- actually holds, and the apply refuses if that body is not the shape this file was written for.
--
-- NUMBER. 1438, allocated by main 2026-12-27 13:57 EET. Measured at cut: master d3c49c4, 559 .sql,
-- tree top 1434, production high-water 1434 (09:00 read, nothing applied since), and 1435/1436/1437
-- held as claims above it - so 1438 is the next free by the rule, and the ticket's 1431 was stale
-- by seven.
--
-- Apply order: after 1374 (this anchors on the body it left) and 350/672 (the guards asserted
-- below). One function body is patched by anchor with CREATE OR REPLACE, so owner, SECURITY DEFINER
-- and EXECUTE grants are preserved. No grant, policy or table change.
--
-- Rollback: supabase/rollback/1438_create_order_invalid_delivery_location_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
DECLARE
  v_oid  oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def  text;
  v_new  text;
  v_hits int;
  v_old  text := E'    raise exception ''MISSING_DELIVERY_LOCATION'';\n  end if;\n';
  v_add  text := E'\n  -- 1438: coordinates that are PRESENT but unusable are not a zone answer.\n'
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
    RAISE EXCEPTION '1438 A0: the 12-arg create_order is missing - re-pin by measuring a database built from every migration';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('1438: coordinates that are PRESENT' in v_def) > 0 THEN
    RAISE NOTICE '1438: already applied';
    RETURN;
  END IF;

  -- the body must still be the shape this file was written against
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '1438 A0: create_order lost the 672 reach gate - body drifted, re-pin';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1438 A0: create_order lost the out-of-zone rejection - body drifted, re-pin';
  END IF;
  IF position('MISSING_DELIVERY_LOCATION' in v_def) = 0 THEN
    RAISE EXCEPTION '1438 A0: create_order lost the F4a delivery-location guard - body drifted, re-pin';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1438 A0: the F4a guard anchor appears % times in create_order (expected exactly 1) - body drifted, re-pin', v_hits;
  END IF;

  v_new := replace(v_def, v_old, v_old || v_add);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1438: create_order body was not changed';
  END IF;
  EXECUTE v_new;

  -- ─── postchecks ─────────────────────────────────────────────────────────
  v_def := pg_get_functiondef(v_oid);
  IF position('1438: coordinates that are PRESENT' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: create_order did not take the unusable-coordinate guard';
  END IF;
  IF position('p_delivery_latitude < -90' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: the range half of the guard is missing';
  END IF;
  IF position('p_delivery_longitude < -180' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: the longitude range half of the guard is missing';
  END IF;
  IF position('(p_delivery_latitude = 0 and p_delivery_longitude = 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: the 0,0 half of the guard is missing';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: create_order lost the out-of-zone rejection';
  END IF;
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '1438: create_order lost the 672 platform fallback';
  END IF;
  -- the new refusal must stand BEFORE the reach computation it is there to keep out of
  IF position('p_delivery_latitude < -90' in v_def)
     > position('672: platform-wide fallback' in v_def) THEN
    RAISE EXCEPTION '1438: the unusable-coordinate guard landed after the reach gate';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1438: authenticated lost EXECUTE on create_order';
  END IF;
END
$apply$;
