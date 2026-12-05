-- 799: a delivery order must carry the customer's coordinates.
--
-- Owner rule (main, 2026-12-05): a customer placing a delivery order must set
-- their location, and the order must carry coordinates. The captain app builds
-- a multi-stop route across the orders he is carrying, and a typed address
-- cannot be routed. Refuse a delivery order with no location the way a missing
-- phone is refused (788).
--
-- Finding (checked before writing this, 2026-12-05): the CLIENT already
-- requires it - checkout_page._placeOrder refuses to place an order while
-- _deliveryLocation is null, prefills from the device location, and lets the
-- customer adjust the pin in SmartMapPickerSheet (which carries a web-map
-- fallback and a fixed fallback point, so a phone with no GPS or a locked GPS
-- can still drop a pin by hand). orders.delivery_latitude / delivery_longitude
-- already exist and create_order already takes them. What was missing is the
-- SERVER refusing an order that arrives without them - which is the half that
-- survives a bad client, a retry, or a scripted call.
--
-- What this file does
--   1. create_order refuses with DELIVERY_LOCATION_REQUIRED (P0001, plain code,
--      mapped to Arabic by the app) when an order from a DELIVERY store carries
--      no usable coordinates.
--   2. "Usable" is explicit: both values present, latitude within -90..90,
--      longitude within -180..180, and 0,0 refused. 0,0 is the client mapper's
--      "no location" default - the app already treats it as "no pin"
--      (hasCoordinates in discovery_distance.dart) - and a captain routed to the
--      Gulf of Guinea is worse than an error.
--   3. A shipping store (merchants.fulfillment_type = 'shipping', 673) ships to
--      governorates and has no door to route to, so it is exempt. Every other
--      store is a delivery store and must carry a pin.
--   4. Placement: immediately after the merchant lookup and BEFORE 672's reach
--      check, because that check computes a distance FROM these coordinates. A
--      0,0 or out-of-range order would otherwise be refused as
--      DELIVERY_OUT_OF_ZONE - a confusing code for "you did not set a
--      location" - or, for a merchant that happens to sit near that point, not
--      refused at all. Everything downstream (reach, cart, stock, min order,
--      coupons, 673 group rules, 788's recipient guard) keeps its precedence
--      among itself, unchanged.
--
-- Deliberate consequence, stated plainly: with this guard in place a delivery
-- order always carries coordinates, which also closes 672's residual gap on the
-- ORDER side (672 could not enforce reach without a delivery point). The
-- remaining 672 gap - a merchant approved without coordinates of its own - is
-- untouched and belongs to merchant approval, not here.
--
-- No feature flag (owner decision, 2026-12-05): the map picker ships in every
-- current build, the accounts on prod are test accounts, and a flag nobody
-- remembers to flip is the hidden gap this work exists to remove.
--
-- Apply order: after 788 (the two rules are one story and this file asserts
-- 788's guard is present, so a chain that skips 788 fails loudly here) and
-- therefore after 673/672/632. No top-level BEGIN/COMMIT: the applier wraps the
-- batch.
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
  -- 799: a delivery must carry the coordinates the captain's route is built from.
  -- A shipping store ships to governorates and has no door to route to.
  if v_merchant.fulfillment_type is distinct from 'shipping' then
    if p_delivery_latitude is null
       or p_delivery_longitude is null
       or p_delivery_latitude not between -90 and 90
       or p_delivery_longitude not between -180 and 180
       or (p_delivery_latitude = 0 and p_delivery_longitude = 0) then
      raise exception 'DELIVERY_LOCATION_REQUIRED';
    end if;
  end if;
$g$;

  v_def := pg_get_functiondef(v_oid);
  IF position('799: a delivery must carry the coordinates' in v_def) > 0 THEN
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
  IF position('DELIVERY_LOCATION_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost the location guard';
  END IF;
  IF position('fulfillment_type' in v_def) = 0 THEN
    RAISE EXCEPTION '799: create_order lost the shipping exemption';
  END IF;
  -- the guard must sit BEFORE the reach check, or 0,0 is reported as out of zone
  IF position('DELIVERY_LOCATION_REQUIRED' in v_def) > position('DELIVERY_OUT_OF_ZONE' in v_def) THEN
    RAISE EXCEPTION '799: the location guard landed after the reach check';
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
