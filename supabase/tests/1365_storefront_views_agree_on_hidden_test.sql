-- Run after 1365. Synthetic fixtures, rolled back.
--
-- A is the defect this file closes, and it is a mutant in the same sense as the gate tests: before
-- 1365 merchant_storefront had no is_demo_hidden predicate, so A's first assertion fails on the
-- pre-image and passes only with the predicate in place. B is the other half of the mutant - a
-- predicate that hides everybody would pass A and fail B - and C measures the disagreement directly
-- over the whole table instead of one fixture.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $t$
DECLARE
  v_hidden uuid := gen_random_uuid();
  v_plain  uuid := gen_random_uuid();
  n int;
BEGIN
  INSERT INTO public.merchants (id, name, status, is_demo, is_demo_hidden)
  VALUES (v_hidden, 'zz1365 hidden demo', 'active', true, true),
         (v_plain,  'zz1365 plain shop',  'active', false, false);

  -- A: the hidden demo merchant is in NEITHER anon-readable view
  SELECT count(*) INTO n FROM public.merchant_storefront WHERE id = v_hidden;
  ASSERT n = 0, '1365 A: merchant_storefront still shows a merchant flagged is_demo_hidden';
  SELECT count(*) INTO n FROM public.merchants_public WHERE id = v_hidden;
  ASSERT n = 0, '1365 A: merchants_public shows a merchant flagged is_demo_hidden';

  -- B: an ordinary active merchant is in BOTH, so the predicate did not hide everyone
  SELECT count(*) INTO n FROM public.merchant_storefront WHERE id = v_plain;
  ASSERT n = 1, '1365 B: merchant_storefront hid an ordinary active merchant';
  SELECT count(*) INTO n FROM public.merchants_public WHERE id = v_plain;
  ASSERT n = 1, '1365 B: merchants_public hid an ordinary active merchant';

  -- C: the two views agree on the whole set, which is the sentence the defect was
  SELECT count(*) INTO n
    FROM public.merchant_storefront s
   WHERE NOT EXISTS (SELECT 1 FROM public.merchants_public m WHERE m.id = s.id);
  ASSERT n = 0, format('1365 C: %s merchant(s) are in merchant_storefront and not in merchants_public', n);

  -- D: total_orders is gone and phone stayed
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND table_name = 'merchants_public'
                        AND column_name = 'total_orders'),
    '1365 D: merchants_public still publishes total_orders';
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants_public'
                    AND column_name = 'phone'),
    '1365 D: merchants_public lost phone, which this file leaves alone';

  -- E: anon still reads both and still cannot write either
  ASSERT has_table_privilege('anon', 'public.merchants_public', 'SELECT'), '1365 E: anon lost SELECT on merchants_public';
  ASSERT has_table_privilege('anon', 'public.merchant_storefront', 'SELECT'), '1365 E: anon lost SELECT on merchant_storefront';
  ASSERT NOT has_table_privilege('anon', 'public.merchants_public', 'INSERT'), '1365 E: anon can write merchants_public';
END $t$;
ROLLBACK;
