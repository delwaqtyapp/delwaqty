-- Run after 1365. Synthetic fixtures, rolled back.
--
-- A is the defect, and it is a mutant: before 1365 merchant_storefront had no is_demo_hidden predicate,
-- so A's first assertion fails on the pre-image and passes only with the predicate in place. B is the
-- other half - a predicate that hid everybody would pass A and fail B - and C measures the disagreement
-- over the whole table rather than over one fixture.
--
-- D exists because the first cut of this file removed total_orders from merchants_public and dropped its
-- security_barrier. Both are asserted here so neither can come back quietly: the column count, the
-- column itself, and the barrier. E asserts the property the replace could still break without changing
-- a column: reloptions. merchant_storefront had none before this file and must have none after it.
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

  -- B: an ordinary active merchant is in BOTH
  SELECT count(*) INTO n FROM public.merchant_storefront WHERE id = v_plain;
  ASSERT n = 1, '1365 B: merchant_storefront hid an ordinary active merchant';
  SELECT count(*) INTO n FROM public.merchants_public WHERE id = v_plain;
  ASSERT n = 1, '1365 B: merchants_public hid an ordinary active merchant';

  -- C: the two views agree on the whole set
  SELECT count(*) INTO n
    FROM public.merchant_storefront s
   WHERE NOT EXISTS (SELECT 1 FROM public.merchants_public m WHERE m.id = s.id);
  ASSERT n = 0, format('1365 C: %s merchant(s) are in merchant_storefront and not in merchants_public', n);

  -- D: merchants_public is untouched - 23 columns, total_orders present, barrier present
  SELECT count(*) INTO n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'merchants_public';
  ASSERT n = 23, format('1365 D: merchants_public has %s columns, the tree requires 23', n);
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants_public'
                    AND column_name = 'total_orders'),
    '1365 D: merchants_public lost total_orders, which this file must not remove';
  ASSERT coalesce((SELECT reloptions::text FROM pg_class WHERE oid = 'public.merchants_public'::regclass), '') LIKE '%security_barrier=true%',
    '1365 D: merchants_public lost security_barrier';

  -- E: the replaced view gained no reloptions, and anon can still read both without writing either
  ASSERT (SELECT reloptions FROM pg_class WHERE oid = 'public.merchant_storefront'::regclass) IS NULL,
    '1365 E: merchant_storefront gained reloptions; the pre-image had none';
  ASSERT has_table_privilege('anon', 'public.merchant_storefront', 'SELECT'), '1365 E: anon lost SELECT on merchant_storefront';
  ASSERT has_table_privilege('anon', 'public.merchants_public', 'SELECT'), '1365 E: anon lost SELECT on merchants_public';
  ASSERT NOT has_table_privilege('anon', 'public.merchant_storefront', 'INSERT'), '1365 E: anon can write merchant_storefront';
END $t$;
ROLLBACK;
