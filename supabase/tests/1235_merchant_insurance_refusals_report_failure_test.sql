-- 1235: the two merchant-side insurance refusals stop reporting success, and keep the flag.
--
-- WHY THIS FILE EXISTS. Before 1235 both settlement paths answered "merchant insurance is off"
-- with jsonb_build_object('ok', true, 'insurance_disabled', true): the caller was told the call
-- succeeded while nothing was reserved, charged or settled. A till that reads ok cannot tell that
-- answer from a completed settlement. 1235 turns both into ok = false with
-- 'code', 'MERCHANT_INSURANCE_OFF'.
--
-- On master, MERCHANT_INSURANCE_OFF appears in 1235's migration, its rollback and nowhere else -
-- no test names it. A regression that reverted ok to true and dropped the code would pass every
-- test we have, and the merchant would believe a settlement happened when it was refused.
--
-- THE ASSERTIONS ARE WRITTEN SO A REFUSAL CANNOT PASS AS A SUCCESS OR AS A DIFFERENT REFUSAL:
-- each path is checked for all three of ok not true, code = MERCHANT_INSURANCE_OFF, and
-- insurance_disabled still true. The third one is 1227's contract - its "captain on / merchant
-- off" case reads the flag with COALESCE((v->>'insurance_disabled')::boolean, false), so a
-- refusal that carried only a code would read there as false and break it. Asserting only
-- "ok is false" would pass for NOT_FOUND, which is what the same call returns against an order
-- that does not exist, and would prove nothing about the switch.
--
-- The switch is arranged through the owner RPC rather than by an UPDATE, so the fixture uses the
-- surface the owner actually has. Fixtures are synthetic and the file rolls itself back.
-- Unexecuted in the author's environment (no database there); CI is its first run.

BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();   -- owner: a country admin, and the only caller who may flip a switch
  u2 uuid := gen_random_uuid();   -- shop owner's user
  m1 uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (ow, ow::text || '@example.invalid'),
                                           (u2, u2::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, full_name, phone)
    VALUES (ow, ow::text || '@example.invalid', 'customer', '1235 fixture owner',
            '+2010931' || lpad((random() * 99999)::int::text, 5, '0')),
           (u2, u2::text || '@example.invalid', 'customer', '1235 fixture shop',
            '+2010932' || lpad((random() * 99999)::int::text, 5, '0'))
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order)
    VALUES (m1, u2, '1235 shop', 'active', true, 20, 20);

  -- ── arrange: the merchant switch OFF, through the owner RPC ─────────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_platform_feature('insurance_merchant', false, '1235 test: merchant switch off', true);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to turn the merchant switch off, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  -- Read back the state the fixture just set, before asserting anything about it: a test that
  -- reaches the refusal because the switch happened to be off already would prove nothing.
  ASSERT NOT public._merchant_insurance_enabled(),
    'fixture: the merchant switch is not off, so both refusals below would be reached for another reason';

  -- ── 1. the merchant accepts a shortfall on a covered order ─────────────────
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  ASSERT (v->>'ok')::boolean IS NOT TRUE,
    'merchant_accept_order_shortfall told the caller the call succeeded while nothing was settled: ' || v::text;
  ASSERT (v->>'code') IS NOT DISTINCT FROM 'MERCHANT_INSURANCE_OFF',
    'merchant_accept_order_shortfall did not refuse with MERCHANT_INSURANCE_OFF, got ' || COALESCE(v->>'code', 'no code') || ' from ' || v::text;
  ASSERT COALESCE((v->>'insurance_disabled')::boolean, false) IS TRUE,
    'merchant_accept_order_shortfall dropped insurance_disabled, which 1227''s contract reads: ' || v::text;

  -- ── 2. the admin settles a customer refund from the merchant's insurance ───
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, '1235 check');
  ASSERT (v->>'ok')::boolean IS NOT TRUE,
    'admin_settle_customer_refund_from_merchant_insurance told the caller the refund succeeded while nothing was settled: ' || v::text;
  ASSERT (v->>'code') IS NOT DISTINCT FROM 'MERCHANT_INSURANCE_OFF',
    'admin_settle_customer_refund_from_merchant_insurance did not refuse with MERCHANT_INSURANCE_OFF, got ' || COALESCE(v->>'code', 'no code') || ' from ' || v::text;
  ASSERT COALESCE((v->>'insurance_disabled')::boolean, false) IS TRUE,
    'admin_settle_customer_refund_from_merchant_insurance dropped insurance_disabled, which 1227''s contract reads: ' || v::text;

  -- ── 3. the counter-case: with the switch ON, the same call is no longer this
  --        refusal, so the two assertions above are about the switch and not
  --        about a code that is returned unconditionally.
  PERFORM set_config('role', 'none', true);
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_platform_feature('insurance_merchant', true, '1235 test: merchant switch on', false);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to turn the merchant switch back on, got ' || v::text;
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, '1235 check');
  ASSERT (v->>'code') IS DISTINCT FROM 'MERCHANT_INSURANCE_OFF',
    'with the merchant switch ON the refund still answered MERCHANT_INSURANCE_OFF, so section 2 proves nothing about the switch: ' || v::text;
  ASSERT (v->>'code') IS NOT DISTINCT FROM 'NOT_FOUND',
    'with the switch on, the random order id should stop at NOT_FOUND, got ' || COALESCE(v->>'code', 'no code') || ' from ' || v::text;

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1235 test: both merchant insurance refusals report failure with a code, and the flag survives';
END $$;

ROLLBACK;
