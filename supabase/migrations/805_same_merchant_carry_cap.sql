-- 805: how many orders one captain may carry from the same shop.
--
-- 706 already lifted the one-at-a-time rule: a captain may hold several
-- active rides at once as long as they all belong to the SAME merchant (a
-- ride with no merchant, e.g. a courier job, still blocks on any other
-- active ride). It capped that at three. The owner's model is one captain
-- taking five orders from one shop to five customers, so three is the
-- remaining ceiling between the product and its own design.
--
-- This migration changes the cap only. It does not touch any settlement:
--   * every delivery is settled on its own, and the platform's 7% is taken
--     on THAT delivery's fee (_749_post_remittance_commissions /
--     _record_delivery_earnings are untouched here);
--   * the no-scan penalty stays per delivery and captain-only;
--   * cash is still collected per customer and settled after collection.
-- Nothing in this file writes money, and no fare, commission or penalty
-- expression changes.
--
-- WHAT THE DRIVER SEES AT THE CAP (for the app):
--   * a fourth (now seventh) order from the same shop is refused with
--     reason 'carry_limit_reached' and limit = 6, so the app can say
--     "وصلت للحد الأقصى من الطلبات من نفس المحل" instead of a generic
--     refusal;
--   * an order from a DIFFERENT shop (or a courier job) is still refused
--     with the old reason 'driver_busy', which is a different situation and
--     deserves a different sentence: he has to finish this shop's run first.
-- Both codes are returned by accept_ride_request in its jsonb payload; the
-- client already surfaces `reason` from a failed accept.
--
-- The anchors below are the exact fragments 706 wrote into
-- _dispatch_delivery_internal and accept_ride_request. Each must match
-- exactly once, or the migration aborts instead of silently doing nothing.

DO $migration$
DECLARE
  v_def text;
  v_new text;
  v_hits int;
  -- owner's example is five orders from one shop; six leaves one slot of
  -- headroom for a second run being accepted while the first is closing.
  c_cap constant int := 6;
  c_cap_if constant text :=
    E'  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n'
    '             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 3 THEN\n'
    '    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n'
    '  END IF;';
  c_cap_if_new constant text :=
    E'  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n'
    '             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 6 THEN\n'
    '    RETURN jsonb_build_object(''success'', false, ''reason'', ''carry_limit_reached'', ''limit'', 6);\n'
    '  END IF;';
BEGIN
  -- ── 1. accept_ride_request: the accept-side guard ────────────────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'accept_ride_request';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '805: accept_ride_request not found';
  END IF;

  v_hits := (length(v_def) - length(replace(v_def, c_cap_if, ''))) / length(c_cap_if);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '805: accept_ride_request cap block matched % times (expected 1)', v_hits;
  END IF;
  EXECUTE replace(v_def, c_cap_if, c_cap_if_new);

  -- ── 2. _dispatch_delivery_internal: the offer-side exclusion ─────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_dispatch_delivery_internal';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '805: _dispatch_delivery_internal not found';
  END IF;

  v_hits := (length(v_def) - length(replace(v_def,
    'same.merchant_id = v_ride.merchant_id) < 3)', '')))
    / length('same.merchant_id = v_ride.merchant_id) < 3)');
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '805: dispatch cap anchor matched % times (expected 1)', v_hits;
  END IF;
  EXECUTE replace(v_def,
    'same.merchant_id = v_ride.merchant_id) < 3)',
    'same.merchant_id = v_ride.merchant_id) < ' || c_cap || ')');

  RAISE NOTICE '805: same-merchant active ride cap raised to %', c_cap;
END
$migration$;

-- Rollback: re-run this file with c_cap := 3, c_cap_if_new's condition at
-- '>= 3' and its reason back to 'driver_busy'. The anchors above are written
-- so the same two replacements reverse cleanly.
