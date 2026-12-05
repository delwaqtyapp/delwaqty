-- Run after 836. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- cashier_find_product_by_barcode is the publish sweep's lookup: it asks "does
-- this shop already have this barcode" before creating the item. Three things
-- have to hold, and each of them is a bug that would be invisible until a shop
-- lost an item:
--   * it finds the shop's own barcode, canonicalized the way the 400 trigger
--     stored it, or a padded scan misses every row the trigger rewrote;
--   * an unknown barcode answers null (the item is genuinely new);
--   * a caller with no relationship to the shop is REFUSED, never answered
--     empty - the sweep reads empty as "not on the server yet" and would retry
--     the same item forever.
-- The call is made as `authenticated`, because that is who makes it in the app.
-- The fixture it needs is read before the role switch: a temp table created
-- here belongs to postgres, so reading it as `authenticated` is refused with
-- "permission denied for table t798" and the suite would fail before it
-- asserted anything. The ids cross the switch in transaction-local settings.
BEGIN;

CREATE TEMP TABLE t798 (
  owner_a uuid, owner_b uuid, staff uuid, staff_off uuid,
  shop_a uuid, shop_b uuid, branch_a uuid, prod uuid) ON COMMIT DROP;
INSERT INTO t798 VALUES (
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT owner_a, 'z798.a@example.invalid' FROM t798
  UNION ALL SELECT owner_b, 'z798.b@example.invalid' FROM t798
  UNION ALL SELECT staff, 'z798.staff@example.invalid' FROM t798
  UNION ALL SELECT staff_off, 'z798.staffoff@example.invalid' FROM t798;

INSERT INTO public.merchants(id, name, owner_user_id, type, status, is_open)
  SELECT shop_a, 'z798-a', owner_a, 'grocery', 'active', true FROM t798;
INSERT INTO public.merchants(id, name, owner_user_id, type, status, is_open)
  SELECT shop_b, 'z798-b', owner_b, 'grocery', 'active', true FROM t798;
INSERT INTO public.branches(id, merchant_id, name, is_primary)
  SELECT branch_a, shop_a, 'z798-b1', true FROM t798;

-- The barcode goes in padded; the 400 trigger stores the canonical form. The
-- lookup below must find it from the same padded input a scanner produces.
INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, barcode)
  SELECT prod, shop_a, 'أرز', 10, 5, '  6221798  ' FROM t798;

INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, must_change_password)
  SELECT shop_a, staff, 'z798staff', 'Z Staff', 'cashier', branch_a, false FROM t798;
INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, must_change_password)
  SELECT shop_a, staff_off, 'z798off', 'Z Off', 'cashier', branch_a, false FROM t798;
UPDATE public.merchant_staff SET is_active = false WHERE user_id IN (SELECT staff_off FROM t798);

SELECT set_config('z798.owner', owner_a::text, true),
       set_config('z798.owner_b', owner_b::text, true),
       set_config('z798.staff', staff::text, true),
       set_config('z798.staff_off', staff_off::text, true),
       set_config('z798.shop', shop_a::text, true),
       set_config('z798.prod', prod::text, true)
  FROM t798;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_owner uuid; v_shop uuid; v_prod uuid; v_id uuid; v_msg text;
BEGIN
  v_owner := current_setting('z798.owner')::uuid;
  v_shop := current_setting('z798.shop')::uuid;
  v_prod := current_setting('z798.prod')::uuid;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- 1) the owner finds the shop's own item
  v_id := public.cashier_find_product_by_barcode(v_shop, '6221798');
  ASSERT v_id = v_prod, '798 a: the owner lookup returned ' || coalesce(v_id::text, 'null');

  -- 2) the same barcode with the whitespace a scanner leaves behind
  v_id := public.cashier_find_product_by_barcode(v_shop, '  6221798  ');
  ASSERT v_id = v_prod, '798 b: a padded barcode missed the row the trigger canonicalized';

  -- 3) an unknown barcode is null, not an error: that item is genuinely new
  v_id := public.cashier_find_product_by_barcode(v_shop, '0000000');
  ASSERT v_id IS NULL, '798 c: an unknown barcode returned a product';

  -- 4) a blank barcode is null too, not a refusal
  v_id := public.cashier_find_product_by_barcode(v_shop, '   ');
  ASSERT v_id IS NULL, '798 d: a blank barcode returned a product';

  -- 5) the other shop's owner is refused, and the refusal is not an empty answer
  PERFORM set_config('request.jwt.claim.sub', current_setting('z798.owner_b'), true);
  BEGIN
    v_id := public.cashier_find_product_by_barcode(v_shop, '6221798');
    RAISE EXCEPTION 'z798 sentinel: another shop''s owner read this catalog';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL;
  END;

  -- 6) an inactive staff member is refused the same way
  PERFORM set_config('request.jwt.claim.sub', current_setting('z798.staff_off'), true);
  BEGIN
    v_id := public.cashier_find_product_by_barcode(v_shop, '6221798');
    RAISE EXCEPTION 'z798 sentinel: an inactive staff member read this catalog';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL;
  END;

  -- 7) an active staff member of the shop does find it: the till runs on a
  -- staff session, and the sweep has to publish their items too
  PERFORM set_config('request.jwt.claim.sub', current_setting('z798.staff'), true);
  v_id := public.cashier_find_product_by_barcode(v_shop, '6221798');
  ASSERT v_id = v_prod, '798 g: an active staff lookup returned ' || coalesce(v_id::text, 'null');

  -- 8) no identity at all
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    v_id := public.cashier_find_product_by_barcode(v_shop, '6221798');
    RAISE EXCEPTION 'z798 sentinel: an unauthenticated call returned';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL;
  END;

  -- 9) the shop id is not a free parameter: a null shop is a refusal, never a
  -- fallback to anything the caller happens to own
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  BEGIN
    v_id := public.cashier_find_product_by_barcode(NULL, '6221798');
    RAISE EXCEPTION 'z798 sentinel: a null shop was accepted';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL;
  END;
END $$;
RESET ROLE;

ROLLBACK;
