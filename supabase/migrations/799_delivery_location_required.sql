-- 799: coordinates that are present but unusable are not a location.
--
-- Owner rule (main, 2026-12-05): a customer placing a delivery order must set
-- their location, and the order must carry coordinates. The captain app builds
-- a multi-stop route across the orders he is carrying, and a typed address
-- cannot be routed. Refuse a delivery order with no location the way a missing
-- phone is refused (788).
--
-- Correction, from 799's first CI run (2026-12-05): the SERVER already refuses
-- an order with no location. 415 ("F4a") raises MISSING_DELIVERY_LOCATION in
-- create_order when the address or either coordinate is null, for every order,
-- and app_error_text.dart already maps that code to Arabic. An earlier draft of
-- this file claimed a hole there. There is none, and the claim is withdrawn.
-- The client refuses it too (checkout_page._placeOrder + SmartMapPickerSheet).
--
-- What is actually left, and what this file does:
--   1. Coordinates that are PRESENT but unusable. 0,0 and 999 pass 415's null
--      check and are then refused by 672's reach maths as DELIVERY_OUT_OF_ZONE -
--      so the order is refused, but the customer is told "we do not deliver to
--      your area" when the truth is "we do not know where you are". A villager
--      on a cheap phone with a bad GPS fix reads that as "this app does not
--      serve my village", does not retry, and does not report it. This file
--      raises the SAME existing code, MISSING_DELIVERY_LOCATION, for that case:
--      no new error code, no new vocabulary, no app change.
--   2. "Unusable" is explicit: latitude outside -90..90, longitude outside
--      -180..180, or 0,0 - the client mapper's "no pin" default, which the app
--      already treats as no location (hasCoordinates in discovery_distance.dart).
--   3. Placement: immediately after the merchant lookup and BEFORE 672's reach
--      check, because that check computes a distance FROM these coordinates.
--      Anywhere later, the wrong message wins. Everything downstream (reach,
--      cart, stock, min order, coupons, 673 group rules, 788's recipient guard)
--      keeps its precedence among itself, unchanged.
--   4. No shipping exemption. 415 requires an address and coordinates for every
--      order, shipping stores included, so a store-type exemption could never
--      fire - dead code pretending to be a rule. The null branch is gone for the
--      same reason: 415 has already refused that order before this guard runs.
--
-- Not in scope: the merchant-side gap (a merchant approved without coordinates
-- of its own) belongs to merchant approval, and the routing itself belongs to
-- the captain app.
--
-- No feature flag (owner decision, 2026-12-05): the map picker ships in every
-- current build, and a flag nobody remembers to flip is the hidden gap this
-- work exists to remove.
--
-- Apply order: after 788 (this file asserts 788's guard is present, so a chain
-- that skips 788 fails loudly here) and therefore after 673/672/632. No
-- top-level BEGIN/COMMIT: the applier wraps the batch.
--
-- Rollback: supabase/rollback/799_delivery_location_required_rollback.sql

DO $apply$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def text;
  v_new text;
  v_hits int;
  v_anchor text := E'  if not found then\n    raise exception \'MERCHANT_NOT_FOUND\';\n  end if;\n';
  v_guard text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '799 A0: create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) missing - apply 788 first';
  END IF;

  v_guard := $g$
  -- 799: coordinates that are present but unusable are not a location. 415
  -- already refuses a null address or null coordinates with
  -- MISSING_DELIVERY_LOCATION; this catches the values that pass that check and
  -- would otherwise come back from 672's distance maths as DELIVERY_OUT_OF_ZONE.
  if p_delivery_latitude is not null and p_delivery_longitude is not null
     and (p_delivery_latitude not between -90 and 90
          or p_delivery_longitude not between -180 and 180
          or (p_delivery_latitude = 0 and p_delivery_longitude = 0)) then
    raise exception 'MISSING_DELIVERY_LOCATION';
  end if;
$g$;

  v_def := pg_get_functiondef(v_oid);
  IF position('799: coordinates that are present but unusable' in v_def) > 0 THEN
    RAISE NOTICE '799: already applied';
    RETURN;
  END IF;
  IF position('788: a delivery needs a reachable recipient' in v_def) = 0 THEN
    RAISE EXCEPTION '799 A0: 788''s recipient guard is not in create_order - apply 788 first';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '799 A0: the merchant-not-found anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, v_anchor, v_anchor || v_guard);
  IF v_new = v_def THEN
    RAISE EXCEPTION '799: create_order body was not changed';
  END IF;
  EXECUTE v_new;

  -- ─── postchecks ────────────────────────────────────────────────────────
  v_def := pg_get_functiondef(v_oid);
  IF position('799: coordinates that are present but unusable' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost the unusable-coordinate guard';
  END IF;
  -- the guard must sit BEFORE the reach check, or 0,0 is reported as out of zone
  IF position('799: coordinates that are present but unusable' in v_def)
       > position('DELIVERY_OUT_OF_ZONE' in v_def) THEN
    RAISE EXCEPTION '799: the location guard landed after the reach check';
  END IF;
  -- and it must speak the code the app already maps, not a new one
  IF position('raise exception ''MISSING_DELIVERY_LOCATION'';' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost MISSING_DELIVERY_LOCATION';
  END IF;
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0
     OR position('RECIPIENT_NAME_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost 788''s recipient guard';
  END IF;
  IF position('672: platform-wide fallback' in v_def) = 0
     OR position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost the 672 reach gate';
  END IF;
  IF position('checkout_group_id' in v_def) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost the 673 group / 566 key guards';
  END IF;
  IF position('order_recipient_phones' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost 788''s private phone write';
  END IF;
  -- one signature, still: this file changes no parameter list
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '799: the 10-arg create_order reappeared';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '799: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '799: create_order is executable by anon';
  END IF;
END
$apply$;

NOTIFY pgrst, 'reload schema';
