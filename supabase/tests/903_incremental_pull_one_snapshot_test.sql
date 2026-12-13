-- Run after 858, 865, 898, 900 and 903. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 903: cashier_sync_pull reads the product list and the removal list in ONE statement.
--
-- Why the shape is the thing under test: the two lists used to be two statements, and in
-- READ COMMITTED each statement gets its own snapshot. A product that is unavailable when
-- the first statement runs and available again when the second runs is then in NEITHER
-- list - the product read ran before it came back, the removal read no longer sees it as
-- removed - and the cursor still advances past its updated_at, so the till does not learn
-- it came back until the 30-day retention reset. That window cannot be opened from one
-- session, so the pin below is what keeps a future edit from splitting the statement again,
-- and cases B and C prove the merged statement still delivers both lists as 865 defined
-- them.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  live uuid := gen_random_uuid();
  off uuid := gen_random_uuid();
  r jsonb;
  n_live int;
  n_gone int;
  cur timestamptz;
  ts_before timestamptz;
  ts_after timestamptz;
  body text;
  bad text[] := '{}';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z903.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z903-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '903-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at)
    VALUES (live, mer, 'z903-live', 10, 100, true, now() - interval '1 hour');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at)
    VALUES (off, mer, 'z903-off', 20, 5, false, now() - interval '2 hours');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- A: one statement for both lists. The message names what it protects on purpose: the
  -- next person who splits it should read why, not a diff mismatch.
  SELECT pg_get_functiondef(p.oid) INTO body FROM pg_proc p
   WHERE p.oid = 'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure;
  IF position('INTO v_products, v_products_max, v_products_deleted, v_gone_max' in body) = 0
     OR position('INTO v_products_deleted, v_gone_max' in body) > 0 THEN
    bad := array_append(bad,
      'cashier_sync_pull must read products and removals in one statement, or a product that returns is invisible for the reset window');
  END IF;

  -- B: the merged statement still returns both lists exactly as 865 defined them.
  r := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r->>'ok' = 'true', '903 B setup: the pull failed';
  SELECT count(*) INTO n_live FROM jsonb_array_elements(r->'products') x WHERE (x->>'id')::uuid = live;
  SELECT count(*) INTO n_gone FROM jsonb_array_elements(r->'products_deleted') x WHERE (x->>'id')::uuid = off;
  IF n_live <> 1 THEN bad := array_append(bad, '903: the available product did not arrive'); END IF;
  IF n_gone <> 1 THEN bad := array_append(bad, '903: the switched-off product did not arrive as a removal'); END IF;
  cur := (r->'cursor'->>'products_since')::timestamptz;
  IF cur IS NULL THEN bad := array_append(bad, '903: a non-empty catalogue produced no cursor'); END IF;

  -- C: an incremental pull carries only what changed, out of the same one statement.
  -- The stock write goes through the real path and the test does NOT stamp updated_at
  -- itself: 898's BEFORE UPDATE trigger owns that column (it fills it in when the statement
  -- left it alone), so this case proves the pull sees a stock change made the way the
  -- merchant app makes it. That is also why this file needs #782 merged: on master without
  -- 898 the write carries no new timestamp and this case fails, which is the defect 898
  -- closes, not a defect in 903.
  SELECT updated_at INTO ts_before FROM public.products WHERE id = live;
  PERFORM public.set_stock_absolute(live, 7, NULL);
  SELECT updated_at INTO ts_after FROM public.products WHERE id = live;
  -- The write has to be VISIBLE, not merely accepted: set_stock_absolute touches
  -- stock_quantity and is_available, and it is 898's trigger that moves updated_at. If that
  -- trigger stops owning the column the pull below would still pass for the wrong reason, so
  -- the movement itself is asserted.
  -- The timestamp cannot be compared inside one transaction any more: 1131's accountant stamps
  -- updated_at = now(), and now() is transaction time, so a write in the same transaction that
  -- created the row leaves the identical value even when both triggers are working. The
  -- visibility proof is the pull below - a row is returned only when its updated_at is past the
  -- cursor, so if the column had not moved the stock-7 assertion would fail - and what is
  -- asserted here is that the column is maintained at all rather than left null.
  IF ts_after IS NULL THEN
    bad := array_append(bad,
      '903: the stock write left products.updated_at null, so the pull has nothing to compare');
  END IF;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  SELECT count(*) INTO n_live FROM jsonb_array_elements(r->'products') x
   WHERE (x->>'id')::uuid = live AND (x->>'stock')::numeric = 7;
  IF n_live <> 1 THEN bad := array_append(bad, '903: an incremental pull did not deliver the stock change'); END IF;
  IF jsonb_array_length(r->'products_deleted') <> 0 THEN
    bad := array_append(bad, '903: an incremental pull re-sent removals older than its cursor');
  END IF;

  IF coalesce(array_length(bad, 1), 0) > 0 THEN
    RAISE EXCEPTION '903: % case(s) failed: %', array_length(bad, 1), array_to_string(bad, ' | ');
  END IF;
END $$;
ROLLBACK;
