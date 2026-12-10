-- 1275: an admin edit that omits the stock quantity must not write 0 over it
--
-- The defect this pins is live on master: admin_upsert_product carries
-- `p_stock_quantity integer DEFAULT 0` and the UPDATE writes
-- COALESCE(p_stock_quantity, 0), so renaming a product or changing its price
-- without touching the stock field writes 0. 1243's derivation then takes the
-- product off sale at zero and the merchant finds it sold out on the shelf.
--
-- RED BEFORE 1275, GREEN AFTER. Assertion 1 fails on master with stock 0 where 5 is
-- expected; assertion 3 fails with 0 where NULL is expected. Assertions 2 and 4 pass
-- on both, and exist so that a "fix" which simply stops writing stock cannot pass: an
-- explicit 0 must still mean zero, and a new product must still start at 0.
-- Assertion 5 is the one that would have caught the first attempt at this fix: it reads
-- the installed body and refuses if 1242's POS stock-kind marking or 1243's availability
-- line is missing, which a whole-body rewrite written before them would drop.
--
-- Rolled back. Fixtures are named zz1275 so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();   -- platform owner: is_admin() and _admin_write_scope both pass
  v_mowner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_tracked   uuid := gen_random_uuid();
  v_untracked uuid := gen_random_uuid();
  v_new   uuid;
  v_res   jsonb;
  v_stock integer;
  v_src   text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid'),
                                          (v_mowner, v_mowner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','owner'),
                                                 (v_mowner, v_mowner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_mowner, 'zz1275 store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_tracked, v_mer, 'zz1275 tracked', 20, true, 5),
           (v_untracked, v_mer, 'zz1275 untracked', 20, true, NULL);

  -- 1. an edit that omits the quantity leaves tracked stock alone.
  --    p_stock_quantity is left out of the call entirely, which is what the app does
  --    when the admin does not touch the field.
  v_res := public.admin_upsert_product(v_tracked, v_mer, 'zz1275 tracked renamed');
  ASSERT (v_res->>'success')::boolean, format('1275: the admin edit failed: %s', v_res::text);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_tracked;
  ASSERT v_stock = 5,
    format('1275: an edit with the quantity omitted wrote %s over stock 5', coalesce(v_stock::text, 'NULL'));

  -- 2. an explicit 0 still means zero: the fix keeps the meaning of a typed number.
  v_res := public.admin_upsert_product(v_tracked, v_mer, 'zz1275 tracked renamed',
                                       NULL, 20, NULL, NULL, NULL, true, 0);
  ASSERT (v_res->>'success')::boolean, format('1275: the zeroing edit failed: %s', v_res::text);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_tracked;
  ASSERT v_stock = 0,
    format('1275: an explicit 0 left stock at %s', coalesce(v_stock::text, 'NULL'));

  -- 3. a product with NULL stock (untracked) stays untracked through an edit that
  --    omits the quantity. This is the case the app shows as an empty field.
  v_res := public.admin_upsert_product(v_untracked, v_mer, 'zz1275 untracked renamed');
  ASSERT (v_res->>'success')::boolean, format('1275: the untracked edit failed: %s', v_res::text);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_untracked;
  ASSERT v_stock IS NULL,
    format('1275: an edit started tracking an untracked product at %s', coalesce(v_stock::text, 'NULL'));

  -- 4. a NEW product with no quantity starts at 0. The INSERT keeps
  --    COALESCE(p_stock_quantity, 0) on purpose: a new product with no stock is 0,
  --    and there is no previous value to keep.
  v_res := public.admin_upsert_product(NULL, v_mer, 'zz1275 new', NULL, 60);
  ASSERT (v_res->>'success')::boolean, format('1275: creating a product failed: %s', v_res::text);
  v_new := (v_res->>'product_id')::uuid;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_new) = 0,
    format('1275: a new product with no quantity should be 0, it is %s',
           coalesce((SELECT stock_quantity::text FROM public.products WHERE id = v_new), 'NULL'));

  -- 5. the installed body still carries the two newer fixes. Without this, a
  --    whole-body rewrite written before 1242 and 1243 installs a function that loses
  --    the POS stock-kind marking and the availability line, and 1-4 still pass.
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  ASSERT position('pos.stock_kind' IN v_src) > 0,
    '1275: the installed body lost 1242''s POS stock-kind marking';
  ASSERT position('COALESCE(p_is_available, is_available)' IN v_src) > 0,
    '1275: the installed body lost 1243''s availability line, so an edit turns a withdrawn product back on';
  ASSERT position('COALESCE(p_stock_quantity, stock_quantity)' IN v_src) > 0,
    '1275: the installed body does not keep the stock it was not told about';
  ASSERT position('COALESCE(p_stock_quantity, 0)' IN v_src) > 0,
    '1275: the INSERT branch no longer starts a new product at 0';
END
$$;

ROLLBACK;
