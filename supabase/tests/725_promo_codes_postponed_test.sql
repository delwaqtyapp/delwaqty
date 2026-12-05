-- Run after 725. Fixtures rolled back.
-- Verifies promo codes are postponed (owner decision 2026-12-04 08:01):
--   A. promo_codes_enabled() is false by default.
--   B. apply_coupon answers PROMO_POSTPONED (not NOT_FOUND) while the flag
--      is off; redeem_coupon answers promo_postponed; validate_promo
--      answers postponed.
--   C. An active coupon row is invisible to an authenticated read while the
--      flag is off (the SELECT policy is gated).
--   D. Flipping the flag on (as the migration owner would after launch)
--      re-opens the paths: apply_coupon proceeds to NOT_FOUND for an unknown
--      code, redeem_coupon to coupon_not_found, and the coupon row reads.
--      The flag flip is inside this rolled-back transaction only.
BEGIN;
INSERT INTO public.coupons(code, discount_type, discount_value, is_active)
VALUES ('ZZ725', 'fixed', 10, true)
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.promo_codes(code, discount_type, discount_value, is_active)
VALUES ('ZZ725P', 'fixed', 10, true)
ON CONFLICT (code) DO NOTHING;
CREATE TEMP TABLE t725 AS SELECT gen_random_uuid() AS uid;
INSERT INTO auth.users(id, email)
  SELECT uid, 'zz725-customer@example.invalid' FROM t725;
INSERT INTO public.users(id, email, role, user_type, verification_status)
  SELECT uid, 'zz725-customer@example.invalid', 'customer', 'customer', 'approved' FROM t725
  ON CONFLICT (id) DO NOTHING;
GRANT SELECT ON t725 TO authenticated;
DO $$ DECLARE t record; v jsonb; v_n int; BEGIN
  SELECT * INTO t FROM t725;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', t.uid::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.uid, 'role', 'authenticated')::text, true);

  -- A. flag defaults off.
  ASSERT public.promo_codes_enabled() IS FALSE,
    '725A: promo_codes_enabled() must default to false';

  -- B. all three RPCs refuse while off. apply_coupon is called as
  -- service_role: migration 218 revoked it from authenticated by design
  -- (the app never calls it directly; checkout prices server-side via
  -- create_order -> redeem_coupon), so the gate is exercised by the role
  -- that can actually execute it. redeem_coupon / validate_promo keep
  -- their authenticated grants and are called as the customer.
  SET LOCAL ROLE service_role;
  v := public.apply_coupon('ZZ725', 100);
  SET LOCAL ROLE authenticated;
  ASSERT (v->>'ok')::boolean IS FALSE AND (v->>'reason') = 'PROMO_POSTPONED',
    '725B: apply_coupon must answer PROMO_POSTPONED while off';
  v := public.redeem_coupon('ZZ725', t.uid);
  ASSERT (v->>'success')::boolean IS FALSE AND (v->>'reason') = 'promo_postponed',
    '725B: redeem_coupon must answer promo_postponed while off';
  v := public.validate_promo('ZZ725P', t.uid, 100);
  ASSERT (v->>'valid')::boolean IS FALSE AND (v->>'reason') = 'postponed',
    '725B: validate_promo must answer postponed while off';

  -- C. active coupon rows are invisible to authenticated reads while off.
  SELECT count(*) INTO v_n FROM public.coupons WHERE code = 'ZZ725';
  ASSERT v_n = 0, '725C: coupons must be invisible while the flag is off';
  SELECT count(*) INTO v_n FROM public.promo_codes WHERE code = 'ZZ725P';
  ASSERT v_n = 0, '725C: promo_codes must be invisible while the flag is off';
END $$;
RESET ROLE;
-- D. flipping the flag re-opens the paths (rolled back with the test).
-- The flip runs as the migration owner: the platform_settings UPDATE policy
-- requires an admin, and the test user is a customer.
UPDATE public.platform_settings SET promo_codes_enabled = true WHERE id = 'default';
DO $$ DECLARE t record; v jsonb; v_n int; BEGIN
  SELECT * INTO t FROM t725;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', t.uid::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.uid, 'role', 'authenticated')::text, true);
  ASSERT public.promo_codes_enabled() IS TRUE,
    '725D: the flag must flip on';
  -- apply_coupon as service_role again: 218 revoked it from authenticated.
  SET LOCAL ROLE service_role;
  v := public.apply_coupon('ZZ725-NOPE', 100);
  SET LOCAL ROLE authenticated;
  ASSERT (v->>'reason') = 'NOT_FOUND',
    '725D: apply_coupon must pass the gate once the flag is on';
  v := public.redeem_coupon('ZZ725-NOPE', t.uid);
  ASSERT (v->>'reason') = 'coupon_not_found',
    '725D: redeem_coupon must pass the gate once the flag is on';
  SELECT count(*) INTO v_n FROM public.coupons WHERE code = 'ZZ725';
  ASSERT v_n = 1, '725D: coupons must read again once the flag is on';
END $$;
RESET ROLE;
SELECT 'PASS725: promo codes postponed' result;
ROLLBACK;
