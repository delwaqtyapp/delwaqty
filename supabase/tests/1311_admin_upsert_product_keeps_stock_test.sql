-- 1311: an admin edit that does not name a stock quantity keeps the stock.
--
--   A  the signature              -> p_stock_quantity defaults to NULL, not 0
--   B  an edit that omits it      -> the count is unchanged and the rest of the edit lands
--   C  an edit that states one    -> the count is written, as one count_adjustment
--   D  an edit that withdraws     -> availability and the count both go where it says
--   E  an edit that omits both    -> the count and the withdrawal are both still there
--   F  an insert that omits it    -> the new product opens UNTRACKED (1362 superseded the
--                                     original "opens at 0" this file asserted)
--   G  the body                   -> each of the three lines appears, and the 0 is gone
--
-- B is the case that failed before this file: 42 became 0 and the product left the shelf
-- because an admin renamed it. C is the case that keeps the fix honest - a stated count
-- still has to land, and still has to reach the ledger as one count adjustment.
--
-- The fixture is 983's: a platform owner passes is_admin() and _admin_write_scope.
-- Everything is rolled back.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mowner uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_res jsonb;
  v_src text;
  v_line text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid'),
                                           (v_mowner, v_mowner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@example.invalid', 'owner'),
                                                   (v_mowner, v_mowner::text || '@example.invalid', 'merchant')
    ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_mowner, 'zz1311 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz1311 rice', 20, true, 42);

  -- A: the door itself. The default is what an edit that says nothing about stock gets.
  ASSERT (SELECT pg_get_function_arguments('public.admin_upsert_product'::regproc))
           LIKE '%p_stock_quantity integer DEFAULT NULL%',
    '1311 A: p_stock_quantity no longer defaults to NULL, so an edit that says nothing about stock writes one anyway';
  ASSERT (SELECT pg_get_function_arguments('public.admin_upsert_product'::regproc))
           NOT LIKE '%p_stock_quantity integer DEFAULT 0%',
    '1311 A: p_stock_quantity still defaults to 0';

  -- B: the defect. A rename and a price change, no quantity named.
  v_res := public.admin_upsert_product(v_p, v_mer, 'zz1311 rice renamed', NULL, 25);
  ASSERT (v_res ->> 'success')::boolean, format('1311 B: the admin edit failed: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 42,
    format('1311 B: an edit that names no quantity zeroed the stock: 42 -> %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS TRUE,
    '1311 B: the edit took a stocked product off the shelf';
  ASSERT (SELECT name FROM public.products WHERE id = v_p) = 'zz1311 rice renamed',
    '1311 B: the rest of the edit did not land - the name is unchanged';
  ASSERT (SELECT price FROM public.products WHERE id = v_p) = 25,
    '1311 B: the rest of the edit did not land - the price is unchanged';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind <> 'opening') = 0,
    format('1311 B: an edit that kept the count wrote a stock movement: %s',
           (SELECT COALESCE(string_agg(kind || ' ' || qty, ', '), 'none') FROM public.pos_stock_moves
             WHERE product_id = v_p AND kind <> 'opening'));

  -- C: a stated count still lands, and still reaches the ledger as a count adjustment.
  v_res := public.admin_upsert_product(v_p, v_mer, 'zz1311 rice renamed', NULL, 25,
                                       NULL, NULL, NULL, NULL, 7);
  ASSERT (v_res ->> 'success')::boolean, format('1311 C: the admin edit failed: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('1311 C: a stated count of 7 did not land, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment') = 1,
    format('1311 C: a stated count must write exactly one count_adjustment, got %s',
           (SELECT count(*) FROM public.pos_stock_moves
             WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT (SELECT qty FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment') = -35,
    format('1311 C: the count adjustment must carry the delta (-35), got %s',
           (SELECT qty FROM public.pos_stock_moves
             WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 7,
    format('1311 C: the ledger must add up to the stock (7), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  -- D: an admin withdraws it by hand and says nothing about stock.
  v_res := public.admin_upsert_product(v_p, v_mer, 'zz1311 rice renamed', NULL, 25,
                                       NULL, NULL, NULL, false, NULL);
  ASSERT (v_res ->> 'success')::boolean, format('1311 D: the admin edit failed: %s', v_res::text);
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1311 D: an edit that said false left the product on sale';
  ASSERT (SELECT withdrawn_at FROM public.products WHERE id = v_p) IS NOT NULL,
    '1311 D: the withdrawal was not recorded';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('1311 D: the withdrawal edit moved the count, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));

  -- E: both 1243's rule and this file's rule at once. An edit that says nothing about
  -- availability leaves it withdrawn, and one that says nothing about stock leaves the count.
  v_res := public.admin_upsert_product(v_p, v_mer, 'zz1311 rice renamed again', NULL, 26);
  ASSERT (v_res ->> 'success')::boolean, format('1311 E: the admin edit failed: %s', v_res::text);
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1311 E: an edit that said nothing about availability put a withdrawn product back on sale (1243 regressed)';
  ASSERT (SELECT withdrawn_at FROM public.products WHERE id = v_p) IS NOT NULL,
    '1311 E: an edit that said nothing about availability cleared the withdrawal (1243 regressed)';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('1311 E: an edit that said nothing about stock moved the count, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment') = 1,
    '1311 E: an edit that kept the count wrote a second count adjustment';

  -- F: the insert branch. This file left it alone and asserted that a new product opens at
  -- zero. 1362 superseded that: a new product starts UNTRACKED in both create paths, because a
  -- shopkeeper who says nothing about quantity means "I have this", and a product that exists
  -- and cannot be sold is the defect. The assertion is changed to the rule that is now in force,
  -- not deleted - the insert branch is still what this file checks, it just checks the other
  -- answer.
  v_res := public.admin_upsert_product(NULL, v_mer, 'zz1311 new product', NULL, 5);
  ASSERT (v_res ->> 'success')::boolean, format('1311 F: the admin insert failed: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE name = 'zz1311 new product') IS NULL,
    format('1311 F: a new product that names no quantity is tracked at %s; 1362 says it starts untracked (NULL)',
           (SELECT stock_quantity FROM public.products WHERE name = 'zz1311 new product'));

  -- G: the three lines this file depends on, each present, and the 0 gone from the update.
  v_src := (SELECT prosrc FROM pg_proc WHERE proname = 'admin_upsert_product');
  v_line := 'stock_quantity = COALESCE(p_stock_quantity, stock_quantity),';
  ASSERT (length(v_src) - length(replace(v_src, v_line, ''))) = length(v_line),
    '1311 G: the stock write is not in the body exactly once';
  ASSERT position('stock_quantity = COALESCE(p_stock_quantity, 0),' IN v_src) = 0,
    '1311 G: the update still writes 0 when no quantity is named';
  v_line := 'PERFORM set_config(''pos.stock_kind'', ''count_adjustment'', true);';
  ASSERT position(v_line IN v_src) > 0,
    '1311 G: 1242''s count_adjustment marker is gone from the body';
  v_line := 'is_available = COALESCE(p_is_available, is_available),';
  ASSERT (length(v_src) - length(replace(v_src, v_line, ''))) = length(v_line),
    '1311 G: 1243''s availability write is not in the body exactly once';
  ASSERT position('COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)' IN v_src) = 0,
    '1311 G: the insert branch still coalesces a new product''s quantity to 0; 1362 replaced that write with a plain pass-through';
  ASSERT position('COALESCE(p_is_available, true), p_stock_quantity' IN v_src) > 0,
    '1311 G: the insert branch no longer passes the quantity through, which is what 1362 wrote';
END
$t$;
ROLLBACK;
