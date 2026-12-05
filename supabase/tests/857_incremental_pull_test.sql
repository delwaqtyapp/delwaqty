-- Run after 858 and 857. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 857: the incremental pull. Proves:
--   A. a first pull with no cursor returns everything, and hands back a cursor;
--   B. a second pull with that cursor repeats no debt row and invents no tombstone;
--   C. a hard-deleted product reaches the till exactly once, as a tombstone;
--   D. a deactivated customer is returned with is_active = false (the only way a
--      customer ever leaves the till), and a customer nobody touched is not;
--   E. a new ledger row is returned once and moves the cursor past it;
--   F. a cursor older than the 30-day window falls back to a full pull;
--   G. a non-owner is refused, and the old two-argument pull is gone.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  oth uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  c2 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; r3 jsonb; r4 jsonb; r5 jsonb; r6 jsonb;
  cur jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z857.owner@example.invalid'), (oth, 'z857.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (mer, 'z857-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '857-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available) VALUES
    (p1, mer, 'p1', 10, 100, true), (p2, mer, 'p2', 20, 100, true);
  INSERT INTO public.pos_customers(id, merchant_id, name) VALUES (c1, mer, 'c1'), (c2, mer, 'c2');
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount) VALUES (mer, c1, 'charge', 50);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- A: first pull, no cursor
  r1 := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r1->>'ok' = 'true', '857 A: ok';
  ASSERT jsonb_array_length(r1->'products') = 2, '857 A: products';
  ASSERT jsonb_array_length(r1->'customers') = 2, '857 A: customers';
  ASSERT jsonb_array_length(r1->'debt') = 1, '857 A: debt';
  cur := r1->'cursor';
  ASSERT (cur->>'ledger_after')::bigint IS NOT NULL, '857 A: no ledger cursor';
  ASSERT (cur->>'products_since') IS NOT NULL, '857 A: no products cursor';

  -- B: same cursor again, nothing new
  r2 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r2->'debt') = 0, '857 B: a debt row was returned twice';
  ASSERT jsonb_array_length(r2->'products_deleted') = 0, '857 B: a tombstone appeared from nowhere';
  ASSERT (r2->'cursor'->>'ledger_after') = (cur->>'ledger_after'), '857 B: the ledger cursor moved with nothing new';

  -- C: a deleted product is reported once, and is no longer in the list
  DELETE FROM public.products WHERE id = p2;
  r3 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r3->'products_deleted') = 1, '857 C: the deletion never reached the till';
  ASSERT (r3->'products_deleted'->0->>'id')::uuid = p2, '857 C: wrong tombstone';
  ASSERT jsonb_array_length(r3->'products') = 1, '857 C: the deleted product is still in the product list';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r3->'products') x WHERE (x->>'id')::uuid = p2) = 0,
    '857 C: the deleted product came back as a product';
  cur := r3->'cursor';

  -- D: a deactivated customer is returned as inactive; an untouched one is not
  UPDATE public.pos_customers SET is_active = false WHERE id = c2;
  r4 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r4->'customers') x WHERE (x->>'id')::uuid = c2) = 1,
    '857 D: the deactivated customer never arrived';
  ASSERT (SELECT NOT (x->>'is_active')::boolean FROM jsonb_array_elements(r4->'customers') x
           WHERE (x->>'id')::uuid = c2), '857 D: the customer did not come back as inactive';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r4->'customers') x
           WHERE (x->>'id')::uuid = c1 AND NOT (x->>'is_active')::boolean) = 0,
    '857 D: an untouched customer was reported inactive';
  cur := r4->'cursor';

  -- E: a new ledger row is returned once, and the cursor moves past it
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount) VALUES (mer, c1, 'payment', 20);
  r5 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r5->'debt') = 1, '857 E: the new ledger row did not arrive';
  ASSERT (r5->'debt'->0->>'kind') = 'payment', '857 E: wrong ledger row';
  ASSERT (r5->'cursor'->>'ledger_after')::bigint > (cur->>'ledger_after')::bigint, '857 E: the ledger cursor did not move';
  cur := r5->'cursor';
  r6 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r6->'debt') = 0, '857 E: the ledger row was returned twice';

  -- F: a cursor older than the 30-day window falls back to a full pull
  r6 := public.cashier_sync_pull(mer, now() - interval '40 days', now() - interval '40 days', NULL);
  ASSERT jsonb_array_length(r6->'products') = 1, '857 F: a stale cursor did not fall back to a full product pull';
  ASSERT jsonb_array_length(r6->'customers') = 2, '857 F: a stale cursor did not fall back to a full customer pull';
  ASSERT jsonb_array_length(r6->'products_deleted') = 1, '857 F: a stale cursor did not bring the tombstones back';

  -- G: a non-owner is refused; the old signature is gone
  PERFORM set_config('request.jwt.claims', json_build_object('sub', oth, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_sync_pull(mer, NULL, NULL, NULL);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '857 G: a non-owner must be refused, got ' || coalesce(v_err, 'no error');
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '857 G: the old two-argument pull still exists';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)', 'EXECUTE'),
    '857 G: anon can pull';
END $$;
-- D2 (the mutation that proves the touch trigger): the cursor here sits STRICTLY
-- past the row on purpose. This whole file runs in one transaction, so now() is
-- frozen and the ">=" comparison matches on equality even with the trigger
-- dropped - which is exactly how the D assertion above passed for the wrong
-- reason when the trigger was removed on staging. With explicit timestamps the
-- trigger is the only thing that can move the row over the cursor, so removing it
-- fails here and nowhere else.
DO $$
DECLARE
  own2 uuid := gen_random_uuid();
  mer2 uuid := gen_random_uuid();
  k1 uuid := gen_random_uuid();
  k2 uuid := gen_random_uuid();
  r7 jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own2, 'z857.d2@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (mer2, 'z857-d2-shop', own2, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer2, '857-D2', 'core_monthly', true, 'active', 3);
  INSERT INTO public.pos_customers(id, merchant_id, name, updated_at) VALUES
    (k1, mer2, 'k1', now() - interval '2 hours'),
    (k2, mer2, 'k2', now() - interval '1 hour');
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own2, 'role', 'authenticated')::text, true);

  UPDATE public.pos_customers SET is_active = false WHERE id = k2;

  r7 := public.cashier_sync_pull(mer2, NULL, now() - interval '30 minutes', NULL);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r7->'customers') x WHERE (x->>'id')::uuid = k2) = 1,
    '857 D2: a deactivation whose updated_at did not move never reached the till';
  ASSERT (SELECT NOT (x->>'is_active')::boolean FROM jsonb_array_elements(r7->'customers') x WHERE (x->>'id')::uuid = k2),
    '857 D2: the customer did not come back as inactive';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r7->'customers') x WHERE (x->>'id')::uuid = k1) = 0,
    '857 D2: an untouched customer was returned';
END $$;
ROLLBACK;
