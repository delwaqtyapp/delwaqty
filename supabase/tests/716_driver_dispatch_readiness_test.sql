-- Run after 716. Fixtures rolled back.
-- Verifies:
--   A. an eligible captain reads eligible=true with every check true;
--   B. deliveries off (accepts_deliveries=false, everything else good) is
--      the first blocker — the C3 case: online and ready-looking, zero orders;
--   C. offline is the first blocker when status is offline;
--   D. unverified is the first blocker;
--   E. no active vehicle (active_vehicle_id NULL) is the first blocker;
--   F. no coordinates is the first blocker;
--   G. another user is FORBIDDEN, the owner may read it, anonymous is
--      UNAUTHENTICATED, an unknown driver id is NOT_FOUND.
--
-- Fixtures follow the 416 test: driver_complete_registration creates the
-- driver and the first vehicle; the driver row is then moved to the exact
-- state each case needs. Role switches use set_config, the 676 convention
-- (no SET LOCAL ROLE).

BEGIN;

DO $$
DECLARE
  u uuid := gen_random_uuid();
  own uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  d uuid;
  v uuid;
  a jsonb;
  r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u, u::text||'@example.invalid'),
    (own, own::text||'@example.invalid'),
    (other, other::text||'@example.invalid');
  INSERT INTO public.users(id, email, role, account_status) VALUES
    (u, u::text||'@example.invalid', 'delivery', 'active'),
    (own, own::text||'@example.invalid', 'owner', 'active'),
    (other, other::text||'@example.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  a := public.driver_complete_registration('716 driver', NULL, 'motorcycle', 'AUDIT-716', NULL);
  PERFORM set_config('role', 'none', true);
  d := (a->>'driver_id')::uuid;
  IF d IS NULL THEN RAISE EXCEPTION '716: registration failed: %', a; END IF;
  SELECT id INTO v FROM public.vehicles WHERE driver_id = d AND is_active = true LIMIT 1;
  IF v IS NULL THEN RAISE EXCEPTION '716: registration created no active vehicle'; END IF;
  UPDATE public.vehicles SET is_active = true WHERE id = v;

  -- Base state: eligible on every check.
  UPDATE public.drivers SET
    status = 'online',
    is_verified = true,
    active_vehicle_id = v,
    accepts_deliveries = true,
    service_types = ARRAY['food']::text[],
    max_delivery_distance_km = 15,
    max_weight_kg = 20,
    current_latitude = 30.0444,
    current_longitude = 31.2357
  WHERE id = d;

  -- ─── A. eligible ──────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'ok' = 'true', format('716 A: expected ok, got %s', r);
  ASSERT r->>'eligible' = 'true', format('716 A: expected eligible, got %s', r);
  ASSERT r->>'first_blocker' IS NULL, format('716 A: expected no blocker, got %s', r);
  ASSERT r->>'online' = 'true' AND r->>'verified' = 'true'
     AND r->>'has_active_vehicle' = 'true'
     AND r->>'accepts_deliveries' = 'true'
     AND r->>'has_location' = 'true',
    format('716 A: a check is false in the eligible state: %s', r);
  PERFORM set_config('role', 'none', true);

  -- ─── B. deliveries off: the C3 case ───────────────────────────────────
  UPDATE public.drivers SET accepts_deliveries = false WHERE id = d;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'eligible' = 'false', format('716 B: deliveries-off must not be eligible: %s', r);
  ASSERT r->>'first_blocker' = 'deliveries_off', format('716 B: expected deliveries_off, got %s', r);
  ASSERT r->>'accepts_deliveries' = 'false', format('716 B: accepts flag wrong: %s', r);
  PERFORM set_config('role', 'none', true);
  UPDATE public.drivers SET accepts_deliveries = true WHERE id = d;

  -- ─── C. offline ───────────────────────────────────────────────────────
  UPDATE public.drivers SET status = 'offline' WHERE id = d;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'first_blocker' = 'offline', format('716 C: expected offline, got %s', r);
  PERFORM set_config('role', 'none', true);
  UPDATE public.drivers SET status = 'online' WHERE id = d;

  -- ─── D. unverified ────────────────────────────────────────────────────
  UPDATE public.drivers SET is_verified = false WHERE id = d;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'first_blocker' = 'not_verified', format('716 D: expected not_verified, got %s', r);
  PERFORM set_config('role', 'none', true);
  UPDATE public.drivers SET is_verified = true WHERE id = d;

  -- ─── E. no vehicle ────────────────────────────────────────────────────
  UPDATE public.drivers SET active_vehicle_id = NULL WHERE id = d;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'first_blocker' = 'no_vehicle', format('716 E: expected no_vehicle, got %s', r);
  PERFORM set_config('role', 'none', true);
  UPDATE public.drivers SET active_vehicle_id = v WHERE id = d;

  -- ─── F. no coordinates ────────────────────────────────────────────────
  UPDATE public.drivers SET current_latitude = NULL, current_longitude = NULL WHERE id = d;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'first_blocker' = 'no_location', format('716 F: expected no_location, got %s', r);
  PERFORM set_config('role', 'none', true);

  -- ─── G. gates ─────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', other::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'code' = 'FORBIDDEN', format('716 G: another user must be FORBIDDEN, got %s', r);
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'ok' = 'true', format('716 G: the owner must be able to read readiness, got %s', r);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  r := public.get_driver_dispatch_readiness(d);
  ASSERT r->>'code' = 'UNAUTHENTICATED', format('716 G: anonymous must be UNAUTHENTICATED, got %s', r);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  r := public.get_driver_dispatch_readiness(gen_random_uuid());
  ASSERT r->>'code' = 'NOT_FOUND', format('716 G: unknown driver must be NOT_FOUND, got %s', r);
  PERFORM set_config('role', 'none', true);
END $$;

ROLLBACK;
