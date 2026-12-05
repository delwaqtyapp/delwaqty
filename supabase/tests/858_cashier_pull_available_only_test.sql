-- Run after 858. Fixtures rolled back.
-- Verifies cashier_sync_pull:
--   A. an available product is returned;
--   B. a product with is_available = false is NOT returned (the 858 defect);
--   C. a product with is_available NULL is returned (NULL has always meant available);
--   D. the filter also holds on an incremental pull (p_since set): a hidden
--      product that changed after the cursor is still not returned;
--   E. flipping the hidden product back to available returns it again;
--   F. another owner still cannot pull this shop (Not authorized);
--   G. the live body is the 858 body (a later edit must re-pin).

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

  -- Re-pinned by 861: the pull is now the four-argument function (the two-argument
  -- one is gone), and this test's behavioural assertions above still hold on it,
  -- because the defaults keep cashier_sync_pull(mer) working. The pin follows the
  -- body that is actually installed when the tests run.
  ASSERT md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)')))
         = '1e99517200946ab7cf74dfa06d72e27b', '858 G: body drifted from the pinned 861 body';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '858 G: the old two-argument pull is still there after 861';
END
$$;

ROLLBACK;
