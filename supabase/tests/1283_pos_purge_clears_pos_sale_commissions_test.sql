-- 1283: a purge takes the POS commissions with the sales it deletes.
--
-- Fixture: a demo merchant the owner can purge, one product, one POS sale, and the commission row 985
-- writes for it (reference_type 'pos_sale'). The purge runs as the owner and must report ok.
--
-- THE ASSERTION THAT MATTERS is the last one: zero `pos_sale` commission rows for the deleted sale.
-- On a body without the pos_sale arm that count is 1, which is the leak - and that is the mutant this
-- file is paired with (supabase/mutants/1283_purge_without_pos_sale_arm.sql). If the fixture is wrong
-- the purge itself refuses and the earlier assertion fails, not this one.
--
-- It does not assert anything about the orphan row that already exists on production; that row is
-- recorded in 1283's header and is kept.

BEGIN;

DO $t1283$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_merchant uuid;
  v_product uuid;
  v_sale uuid;
  v_name text := 'zz-1283 purge shop';
  v_r jsonb;
BEGIN
  INSERT INTO auth.users(id, email, raw_user_meta_data)
  VALUES (v_owner, 'zz-1283-owner@fixture', '{"user_type":"owner"}'::jsonb);
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = v_owner;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_demo,
                               is_open, delivery_fee, min_order, delivery_time_min, rating)
  VALUES (v_owner, v_name, 'zz-1283-shop@fixture', 'restaurant', 'active', true,
          true, 20, 30, 30, 4.5)
  RETURNING id INTO v_merchant;

  INSERT INTO public.products(merchant_id, name, price, stock_quantity)
  VALUES (v_merchant, 'zz-1283 product', 10, 5)
  RETURNING id INTO v_product;

  INSERT INTO public.pos_sales(merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status)
  VALUES (v_merchant, v_owner,
          jsonb_build_array(jsonb_build_object('product_id', v_product, 'qty', 1,
                                               'unit_price', 10, 'total_price', 10)),
          10, 0, 10, 'cash', 'completed')
  RETURNING id INTO v_sale;

  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount,
                                          commission_rate, commission_amount, net_amount, currency, status)
  VALUES (v_owner, 'pos_sale', v_sale, 10, 3.00, 0.30, 9.70, 'EGP', 'computed');

  ASSERT (SELECT count(*) FROM public.pos_sales WHERE id = v_sale) = 1,
    '1283 fixture: the sale was not created';
  ASSERT (SELECT count(*) FROM public.platform_commissions
           WHERE reference_type = 'pos_sale' AND reference_id = v_sale) = 1,
    '1283 fixture: the commission was not created, so the leak cannot be reproduced';

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_r := public.admin_purge_demo_merchant(v_merchant, v_name);
  ASSERT coalesce((v_r->>'ok')::boolean, false),
    '1283: the purge refused and the fixture is wrong: ' || v_r::text;

  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_merchant) = 0,
    '1283: pos_sales rows survived the purge, so the fixture did not reach the delete this file is about';

  ASSERT (SELECT count(*) FROM public.platform_commissions
           WHERE reference_type = 'pos_sale' AND reference_id = v_sale) = 0,
    '1283: the POS sale is gone and its commission row is still here - the purge does not clear pos_sale';
END
$t1283$;

ROLLBACK;
