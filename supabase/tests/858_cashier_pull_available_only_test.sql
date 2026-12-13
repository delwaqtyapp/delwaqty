-- Run after 858. Fixtures rolled back.
-- Verifies cashier_sync_pull:
--   A. an available product is returned;
--   B. a product with is_available = false is NOT returned (the 858 defect);
--   C. a product with is_available NULL is returned (NULL has always meant available);
--   D. the filter also holds on an incremental pull (p_since set): a hidden
--      product that changed after the cursor is still not returned;
--   E. flipping the hidden product back to available returns it again;
--   F. another owner still cannot pull this shop (Not authorized);
--   G. the pull running here is 865's (four arguments, an incremental cursor in the
--      response) and the two-argument one is gone.

BEGIN;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  oth uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p_ok uuid := gen_random_uuid();
  p_hid uuid := gen_random_uuid();
  p_nul uuid := gen_random_uuid();
  v_res jsonb;
  v_ids text[];
  v_err text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own, oth]) z;
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active'),
    (oth, oth::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role, account_status = excluded.account_status;
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer, own, '858 test shop', 'restaurant', 'active');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available) VALUES
    (p_ok,  mer, '858 available', 10, 5, true),
    (p_hid, mer, '858 hidden',    10, 5, false),
    (p_nul, mer, '858 null',      10, 5, NULL);

  PERFORM set_config('request.jwt.claim.sub', own::text, true);

  v_res := public.cashier_sync_pull(mer);
  SELECT array_agg(e->>'id') INTO v_ids FROM jsonb_array_elements(v_res->'products') e;
  ASSERT p_ok::text  = ANY(v_ids), '858 A: the available product must be returned';
  ASSERT NOT (p_hid::text = ANY(v_ids)), '858 B: the hidden product must not be returned';
  ASSERT p_nul::text = ANY(v_ids), '858 C: is_available NULL must be returned';

  UPDATE public.products SET updated_at = now() + interval '1 minute' WHERE id = p_hid;
  v_res := public.cashier_sync_pull(mer, now() - interval '1 hour');
  SELECT array_agg(e->>'id') INTO v_ids FROM jsonb_array_elements(v_res->'products') e;
  ASSERT NOT (p_hid::text = ANY(v_ids)), '858 D: the hidden product must not come back on an incremental pull';

  UPDATE public.products SET is_available = true WHERE id = p_hid;
  v_res := public.cashier_sync_pull(mer);
  SELECT array_agg(e->>'id') INTO v_ids FROM jsonb_array_elements(v_res->'products') e;
  ASSERT p_hid::text = ANY(v_ids), '858 E: made available again, the product must be returned';

  PERFORM set_config('request.jwt.claim.sub', oth::text, true);
  BEGIN
    PERFORM public.cashier_sync_pull(mer);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'Not authorized', '858 F: another owner must not pull this shop, got ' || coalesce(v_err, 'no error');

  -- Re-pinned by 865: the pull is now the four-argument function (the two-argument
  -- one is gone), and this test's behavioural assertions above still hold on it,
  -- because the defaults keep cashier_sync_pull(mer) working.
  --
  -- This used to compare an md5 literal of the installed body. That had to be updated by
  -- hand in TWO files whenever 865 changed, and it was updated in one and forgotten in
  -- the other, which is how a red run found this. What the test actually needs to know is
  -- that the body running here is 865's, and that is behaviour: only 865's response
  -- carries the incremental cursor, and the 858 body does not have that key at all. A
  -- behavioural check cannot drift from the body it describes.
  ASSERT v_res ? 'cursor' AND (v_res->'cursor') ? 'products_since',
    '858 G: the pull running here is not the 865 body - its response carries no '
    'incremental cursor. Apply 865 after 858; if 865 was reverted, this test belongs '
    'with it.';
  -- exact-identity lookup, and paired with the presence assertion below: the old
  -- two-argument pull is gone because 865 dropped it (865_incremental_pull.sql:114),
  -- and the four-argument one is what runs now. Without the presence half this would
  -- pass on a chain where the pull never existed at all.
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NOT NULL,
    '858 G: the four-argument pull is missing';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '858 G: the old two-argument pull is still there after 865';
END
$$;

ROLLBACK;
