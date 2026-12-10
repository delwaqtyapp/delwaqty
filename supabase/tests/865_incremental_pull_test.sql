-- Run after 858 and 865. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 865: the incremental pull. Proves:
--   A. a first pull with no cursor returns everything, and hands back a cursor;
--   B. a second pull with that cursor repeats no debt row and invents no tombstone;
--   C. a hard-deleted product reaches the till exactly once, as a tombstone;
--   D. a deactivated customer is returned with is_active = false (the only way a
--      customer ever leaves the till), and the whole list comes back every poll;
--   E. a new ledger row is returned once and moves the cursor past it;
--   F. a cursor older than the 30-day window falls back to a full pull;
--   G. a non-owner is refused, and the old two-argument pull is gone;
--   H. a deletion OLDER than a product update in the same window still reaches
--      the till, because both lists are read against the same incoming boundary
--      and the cursor only moves past what the same response carried.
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
  p3 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; r3 jsonb; r3b jsonb; r4 jsonb; r5 jsonb; r6 jsonb; r7 jsonb;
  cur jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z861.owner@example.invalid'), (oth, 'z861.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (mer, 'z861-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '865-K1', 'core_monthly', true, 'active', 3);
  -- The fixture products were last touched a minute ago, not "now". now() is
  -- transaction-start time, so inside this one transaction an insert, a pull and a delete
  -- all carry the same instant: the first pull's cursor equals the tombstone's deleted_at,
  -- and no predicate can tell "later" from "the same instant". A minute of daylight lets
  -- the deletion be genuinely after the cursor, which is the real shape - a till pulls, and
  -- the product is deleted afterwards - and the cursor stays the server's own value.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at) VALUES
    (p1, mer, 'p1', 10, 100, true, now() - interval '1 minute'),
    (p2, mer, 'p2', 20, 100, true, now() - interval '1 minute');
  INSERT INTO public.pos_customers(id, merchant_id, name) VALUES (c1, mer, 'c1'), (c2, mer, 'c2');
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount) VALUES (mer, c1, 'charge', 50);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- A: first pull, no cursor
  r1 := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r1->>'ok' = 'true', '865 A: ok';
  ASSERT jsonb_array_length(r1->'products') = 2, '865 A: products';
  ASSERT jsonb_array_length(r1->'customers') = 2, '865 A: customers';
  ASSERT jsonb_array_length(r1->'debt') = 1, '865 A: debt';
  cur := r1->'cursor';
  ASSERT (cur->>'ledger_after')::bigint IS NOT NULL, '865 A: no ledger cursor';
  ASSERT (cur->>'products_since') IS NOT NULL, '865 A: no products cursor';

  -- B: same cursor again, nothing new
  r2 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r2->'debt') = 0, '865 B: a debt row was returned twice';
  ASSERT jsonb_array_length(r2->'products_deleted') = 0, '865 B: a tombstone appeared from nowhere';
  ASSERT (r2->'cursor'->>'ledger_after') = (cur->>'ledger_after'), '865 B: the ledger cursor moved with nothing new';

  -- C: a deleted product is reported once, and is no longer in the list
  -- 1131 refuses to delete a product that has stock movements, which is the right refusal for a
  -- merchant and the wrong one for a fixture teardown: the movement record goes first, then the
  -- product, so the tombstone this block is about is still what the pull reports.
  DELETE FROM public.pos_stock_moves WHERE product_id = p2;
  DELETE FROM public.products WHERE id = p2;
  r3 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r3->'products_deleted') = 1, '865 C: the deletion never reached the till';
  ASSERT (r3->'products_deleted'->0->>'id')::uuid = p2, '865 C: wrong tombstone';
  ASSERT jsonb_array_length(r3->'products') = 1, '865 C: the deleted product is still in the product list';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r3->'products') x WHERE (x->>'id')::uuid = p2) = 0,
    '865 C: the deleted product came back as a product';
  cur := r3->'cursor';

  -- C2: the tombstone now sits exactly at the cursor the response handed back, and a
  --     strict predicate must not deliver it again. This is what 1161 changed: with
  --     "deleted_at >= v_boundary" the cursor is the tombstone's own timestamp, so every
  --     poll re-sent the same deletion forever. Nothing else in this file fails under
  --     ">=" - B has no tombstone yet and F and H read with a boundary older than it - so
  --     this assertion is the only one that pins the strict comparison rather than the
  --     text of it.
  r3b := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r3b->'products_deleted') = 0,
    '865 C2: the same tombstone came back twice';
  ASSERT (cur->>'products_since')::timestamptz = (SELECT max(deleted_at) FROM public.pos_product_tombstones WHERE merchant_id = mer),
    '865 C2: the cursor is not the tombstone it just delivered, so the duplicate case is not being tested';

  -- D: a deactivated customer is returned as inactive; an untouched one is not
  UPDATE public.pos_customers SET is_active = false WHERE id = c2;
  r4 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r4->'customers') x WHERE (x->>'id')::uuid = c2) = 1,
    '865 D: the deactivated customer never arrived';
  ASSERT (SELECT NOT (x->>'is_active')::boolean FROM jsonb_array_elements(r4->'customers') x
           WHERE (x->>'id')::uuid = c2), '865 D: the customer did not come back as inactive';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r4->'customers') x
           WHERE (x->>'id')::uuid = c1 AND NOT (x->>'is_active')::boolean) = 0,
    '865 D: an untouched customer was reported inactive';
  cur := r4->'cursor';

  -- E: a new ledger row is returned once, and the cursor moves past it
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount) VALUES (mer, c1, 'payment', 20);
  r5 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r5->'debt') = 1, '865 E: the new ledger row did not arrive';
  ASSERT (r5->'debt'->0->>'kind') = 'payment', '865 E: wrong ledger row';
  ASSERT (r5->'cursor'->>'ledger_after')::bigint > (cur->>'ledger_after')::bigint, '865 E: the ledger cursor did not move';
  cur := r5->'cursor';
  r6 := public.cashier_sync_pull(mer, (cur->>'products_since')::timestamptz,
      (cur->>'customers_since')::timestamptz, (cur->>'ledger_after')::bigint);
  ASSERT jsonb_array_length(r6->'debt') = 0, '865 E: the ledger row was returned twice';

  -- F: a cursor older than the 30-day window falls back to a full pull
  r6 := public.cashier_sync_pull(mer, now() - interval '40 days', now() - interval '40 days', NULL);
  ASSERT jsonb_array_length(r6->'products') = 1, '865 F: a stale cursor did not fall back to a full product pull';
  ASSERT jsonb_array_length(r6->'customers') = 2, '865 F: a stale cursor did not fall back to a full customer pull';
  ASSERT jsonb_array_length(r6->'products_deleted') = 1, '865 F: a stale cursor did not bring the tombstones back';

  -- H: a deletion older than a product update in the same window must still arrive.
  --    The product list used to move the cursor to the update BEFORE the removal
  --    list was read, so the earlier deletion fell out of the response, the till
  --    saved the newer cursor, and nothing ever sent that deletion again.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p3, mer, 'p3', 30, 5, true);
  DELETE FROM public.pos_stock_moves WHERE product_id = p3;
  DELETE FROM public.products WHERE id = p3;
  UPDATE public.pos_product_tombstones SET deleted_at = now() - interval '10 minutes'
   WHERE merchant_id = mer AND product_id = p3;
  UPDATE public.products SET name = 'p1-after', updated_at = now() WHERE id = p1;
  r7 := public.cashier_sync_pull(mer, now() - interval '1 hour', now() - interval '1 hour', NULL);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r7->'products_deleted') x
           WHERE (x->>'id')::uuid = p3) = 1,
    '865 H: a deletion older than a product update in the same window never reached the till';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r7->'products') x
           WHERE (x->>'id')::uuid = p1) = 1,
    '865 H: the updated product was not in the same response';
  ASSERT (r7->'cursor'->>'products_since')::timestamptz >= now(),
    '865 H: the cursor did not advance to the newest row this response carried';

  -- G: a non-owner is refused; the old signature is gone
  PERFORM set_config('request.jwt.claims', json_build_object('sub', oth, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_sync_pull(mer, NULL, NULL, NULL);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '865 G: a non-owner must be refused, got ' || coalesce(v_err, 'no error');
  -- exact-identity lookup: 865 dropped the two-argument form (this file's migration,
  -- 865_incremental_pull.sql:114) and installed the four-argument one. Presence is
  -- asserted first so the absence cannot pass on a chain where nothing was installed.
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NOT NULL,
    '865 G: the four-argument pull is missing';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '865 G: the old two-argument pull still exists';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)', 'EXECUTE'),
    '865 G: anon can pull';
END $$;
-- There is no D2 for a customer touch trigger any more: the pull returns the whole
-- customer list on every poll, so nothing depends on updated_at moving. The delta
-- design that needed that trigger is gone, and with it the test. If a delta comes
-- back, the trigger and this assertion come back with it.
ROLLBACK;
