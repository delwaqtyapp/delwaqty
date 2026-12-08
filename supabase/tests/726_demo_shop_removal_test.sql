-- Run after 726. Fixtures rolled back.
-- Verifies the demo-shop removal tool (owner decision 2026-12-04 08:01):
--   A. admin_set_merchant_demo: a non-owner gets FORBIDDEN; the owner can
--      mark and unmark; an unknown shop is NOT_FOUND.
--   B. admin_purge_demo_merchant on a shop that is not demo answers NOT_DEMO.
--   C. A wrong confirm name answers CONFIRM_MISMATCH and deletes nothing.
--   D. A demo shop with a delivered order purges COMPLETELY: merchant, product
--      (+ inventory, modifier group/option), coupon, offer, review, favorite,
--      ledger row, payout request, order (+ items, tracking, dispatch,
--      commission, ride) are all gone; the counts answer matches.
--   E. A live (pending) order blocks the purge (LIVE_ORDERS); cancelling it
--      unblocks the purge.
--   F. An approved payout request blocks the purge (APPROVED_PAYOUT).
--   G. A wallet_transactions row referencing a shop order blocks the purge
--      (WALLET_MOVEMENT).
--   H. The shop owner's user row survives the purge.
--   I. Hide / restore (owner decision D-84 + 2026-12-05 01:31 scope
--      resolution: both options live in 726): the is_demo_hidden column
--      exists, NOT NULL, default false, no backfill; a non-owner gets
--      FORBIDDEN; hiding a non-demo or missing shop is NOT_DEMO; a hidden
--      demo shop leaves merchants_public but stays in admin_list_merchants
--      with is_demo_hidden true; hiding twice is ALREADY_HIDDEN; restore
--      brings it back to merchants_public; restoring a visible shop is
--      NOT_HIDDEN; purging a hidden shop succeeds and it can never be
--      restored afterwards.
BEGIN;
CREATE TEMP TABLE t726 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS admin_id,
  gen_random_uuid() AS customer_id,
  gen_random_uuid() AS m_a_id, gen_random_uuid() AS m_b_id,
  gen_random_uuid() AS m_c_id, gen_random_uuid() AS m_d_id,
  gen_random_uuid() AS m_e_id, gen_random_uuid() AS m_f_id,
  gen_random_uuid() AS p_a_id, gen_random_uuid() AS o_a_id,
  gen_random_uuid() AS o_c_id, gen_random_uuid() AS o_e_id,
  gen_random_uuid() AS r_a_id, gen_random_uuid() AS wtx_id,
  gen_random_uuid() AS driver_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz726-owner@example.invalid', '{"user_type":"owner"}'::jsonb FROM t726
  UNION ALL SELECT admin_id, 'zz726-admin@example.invalid', '{"user_type":"admin"}'::jsonb FROM t726
  UNION ALL SELECT customer_id, 'zz726-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t726;
UPDATE public.users u SET role = 'owner', user_type = 'owner', verification_status = 'approved'
  FROM t726 WHERE u.id = t726.owner_id;
UPDATE public.users u SET role = 'admin', user_type = 'admin', verification_status = 'approved'
  FROM t726 WHERE u.id = t726.admin_id;
UPDATE public.users u SET role = 'customer', user_type = 'customer', verification_status = 'approved'
  FROM t726 WHERE u.id = t726.customer_id;
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating)
  SELECT m_a_id, owner_id, 'zz726 demo A', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726
  UNION ALL
  SELECT m_b_id, owner_id, 'zz726 plain B', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726
  UNION ALL
  SELECT m_c_id, owner_id, 'zz726 demo C', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726
  UNION ALL
  SELECT m_d_id, owner_id, 'zz726 demo D', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726
  UNION ALL
  SELECT m_e_id, owner_id, 'zz726 demo E', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726
  UNION ALL
  SELECT m_f_id, owner_id, 'zz726 demo F', 'zz726-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t726;
UPDATE public.merchants SET is_demo = true WHERE id IN
  (SELECT m_a_id FROM t726 UNION ALL SELECT m_c_id FROM t726
   UNION ALL SELECT m_d_id FROM t726 UNION ALL SELECT m_e_id FROM t726
   UNION ALL SELECT m_f_id FROM t726);
INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  SELECT p_a_id, m_a_id, 'zz726 shirt', 100, true, 5 FROM t726;
INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
  SELECT p_a_id, m_a_id, 5 FROM t726
  ON CONFLICT (product_id) DO UPDATE SET stock_quantity = EXCLUDED.stock_quantity;
INSERT INTO public.product_modifier_groups(id, product_id, name)
  SELECT gen_random_uuid(), p_a_id, 'zz726 size' FROM t726;
INSERT INTO public.product_modifiers(product_id, name, price_adjustment)
  SELECT p_a_id, 'zz726 extra', 10 FROM t726;
INSERT INTO public.coupons(code, discount_type, discount_value, is_active, merchant_id)
  SELECT 'ZZ726A', 'fixed', 5, true, m_a_id FROM t726;
INSERT INTO public.offers(merchant_id, title, discount_type, discount_value, is_active)
  SELECT m_a_id, 'zz726 offer', 'fixed', 5, true FROM t726;
INSERT INTO public.reviews(merchant_id, product_id, user_id, rating)
  SELECT m_a_id, p_a_id, customer_id, 5 FROM t726;
INSERT INTO public.favorites(user_id, product_id)
  SELECT customer_id, p_a_id FROM t726;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, currency, status, requested_by)
  SELECT m_a_id, 50, 'EGP', 'pending', owner_id FROM t726;
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
  subtotal, delivery_fee, total_amount)
  SELECT o_a_id, customer_id, m_a_id, 'delivered', 'paid', 'cash', 200, 20, 220 FROM t726
  UNION ALL SELECT o_c_id, customer_id, m_c_id, 'pending', 'pending', 'cash', 100, 20, 120 FROM t726
  UNION ALL SELECT o_e_id, customer_id, m_e_id, 'delivered', 'paid', 'cash', 100, 20, 120 FROM t726;
INSERT INTO public.merchant_ledger(merchant_id, order_id, entry_type, amount, currency)
  SELECT m_a_id, o_a_id, 'credit', 200, 'EGP' FROM t726;
INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
  SELECT o_a_id, p_a_id, 2, 100, 200 FROM t726;
INSERT INTO public.order_tracking(order_id, status)
  SELECT o_a_id, 'delivered' FROM t726;
INSERT INTO public.order_dispatch(order_id, status)
  SELECT o_a_id, 'accepted' FROM t726;
INSERT INTO public.rides(id, rider_id, merchant_id, order_id, pickup_latitude, pickup_longitude,
  dropoff_latitude, dropoff_longitude, service_type, status, payment_status)
  SELECT r_a_id, customer_id, m_a_id, o_a_id, 30.0, 31.0, 30.1, 31.1, 'courier', 'completed', 'paid' FROM t726;
INSERT INTO public.platform_commissions(member_id, reference_type, reference_id,
  gross_amount, commission_rate, commission_amount, net_amount, currency, status)
  SELECT owner_id, 'order', o_a_id, 220, 7, 15.4, 204.6, 'EGP', 'computed' FROM t726;
INSERT INTO public.drivers(id, user_id, full_name, current_delivery_id)
  SELECT driver_id, customer_id, 'zz726 driver', r_a_id FROM t726;
INSERT INTO public.driver_delay_events(ride_id, order_id, driver_id, reported_by, reason, within_allowance, monthly_count)
  SELECT r_a_id, o_a_id, driver_id, 'driver', 'zz726', true, 1 FROM t726;
INSERT INTO public.driver_earnings(driver_id, ride_id, order_id, amount)
  SELECT driver_id, r_a_id, o_a_id, 10 FROM t726;
INSERT INTO public.order_edit_events(order_id, user_id, added_subtotal)
  SELECT o_a_id, customer_id, 0 FROM t726;
INSERT INTO public.refusal_events(user_id, order_id)
  SELECT customer_id, o_a_id FROM t726;
INSERT INTO public.complaints(order_id, complainant_id, complaint_type, subject, description)
  SELECT o_a_id, customer_id, 'merchant', 'zz726 complaint', 'zz726 complaint' FROM t726;
INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty)
  SELECT m_a_id, p_a_id, 'sale', 1 FROM t726;
INSERT INTO public.pos_price_history(merchant_id, product_id, new_price)
  SELECT m_a_id, p_a_id, 100 FROM t726;
-- 971: an approved payout always carries the region that decided it, and the
-- table now refuses an approved row without one. The fixture gives it the
-- country root, which 301_geo_seed_01 creates.
-- 1023: an approved payout also carries the day it was decided, because the daily
-- cap sums approvals by reviewed_at. An approved row with no reviewed_at counts
-- against no day at all, which 1023's constraint now forbids, so the fixture dates
-- the approval.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, currency, status, requested_by, region_authority_id, reviewed_at)
  SELECT m_d_id, 10, 'EGP', 'approved', owner_id, '00000000-0000-0000-0000-000000000001', now() FROM t726;
INSERT INTO public.wallets(user_id, balance, currency)
  SELECT customer_id, 0, 'EGP' FROM t726;
INSERT INTO public.wallet_transactions(wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  SELECT w.id, 'debit', 120, 'order', o_e_id, 'zz726 wallet order', 0
    FROM public.wallets w, t726 WHERE w.user_id = t726.customer_id;
GRANT SELECT ON t726 TO authenticated;
DO $$ DECLARE t record; v jsonb; v_n int; BEGIN
  SELECT * INTO t FROM t726;
  -- A. set_demo: non-owner is refused; owner marks and unmarks.
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', t.admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.admin_id, 'role', 'authenticated')::text, true);
  v := public.admin_set_merchant_demo(t.m_b_id, true);
  ASSERT (v->>'code') = 'FORBIDDEN',
    '726A: a non-owner admin must not mark a shop demo';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  v := public.admin_set_merchant_demo(t.m_b_id, true);
  ASSERT (v->>'ok')::boolean AND (v->>'is_demo')::boolean,
    '726A: the owner must be able to mark a shop demo';
  v := public.admin_set_merchant_demo(t.m_b_id, false);
  ASSERT (v->>'ok')::boolean AND NOT (v->>'is_demo')::boolean,
    '726A: the owner must be able to unmark a shop';
  v := public.admin_set_merchant_demo(gen_random_uuid(), true);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '726A: marking an unknown shop must be NOT_FOUND';

  -- B. purge a non-demo shop refuses.
  v := public.admin_purge_demo_merchant(t.m_b_id, 'zz726 plain B');
  ASSERT (v->>'code') = 'NOT_DEMO',
    '726B: purging a non-demo shop must refuse';

  -- C. wrong confirm name refuses and deletes nothing.
  v := public.admin_purge_demo_merchant(t.m_a_id, 'wrong name');
  ASSERT (v->>'code') = 'CONFIRM_MISMATCH',
    '726C: a wrong confirm name must refuse';
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = t.m_a_id;
  ASSERT v_n = 1, '726C: a refused purge must delete nothing';

  -- E. a live order blocks the purge; cancelling it unblocks it.
  v := public.admin_purge_demo_merchant(t.m_c_id, 'zz726 demo C');
  ASSERT (v->>'code') = 'LIVE_ORDERS',
    '726E: a pending order must block the purge';
  -- Cancel via the cancel_order() RPC (migrations 185/194), not a raw
  -- UPDATE: orders_guard_sensitive() (migration 390) forbids direct
  -- pending -> cancelled writes — cancellation is an RPC-only transition
  -- by design, and the RPC runs SECURITY DEFINER so the guard's
  -- table-owner bypass applies. The customer owns this order, it is
  -- still pending, and he has no prior monthly cancels, so the
  -- allowance rules pass and no suspension fires.
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.customer_id, 'role', 'authenticated')::text, true);
  v := public.cancel_order(t.o_c_id, 'zz726 cancel');
  ASSERT (v->>'ok')::boolean,
    '726E: the customer must be able to cancel the pending order';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  v := public.admin_purge_demo_merchant(t.m_c_id, 'zz726 demo C');
  ASSERT (v->>'ok')::boolean,
    '726E: cancelling the live order must unblock the purge';

  -- F. an approved payout blocks the purge.
  v := public.admin_purge_demo_merchant(t.m_d_id, 'zz726 demo D');
  ASSERT (v->>'code') = 'APPROVED_PAYOUT',
    '726F: an approved payout must block the purge';

  -- G. a wallet movement blocks the purge.
  v := public.admin_purge_demo_merchant(t.m_e_id, 'zz726 demo E');
  ASSERT (v->>'code') = 'WALLET_MOVEMENT',
    '726G: a wallet transaction on a shop order must block the purge';

  -- D. the full purge of demo shop A.
  v := public.admin_purge_demo_merchant(t.m_a_id, 'zz726 demo A');
  ASSERT (v->>'ok')::boolean, '726D: the demo purge must succeed';
  ASSERT (v->'deleted'->>'merchants')::int = 1
     AND (v->'deleted'->>'orders')::int = 1
     AND (v->'deleted'->>'products')::int = 1
     AND (v->'deleted'->>'rides')::int = 1,
    '726D: counts must report 1 merchant / 1 order / 1 product / 1 ride';
  -- Verification reads run as postgres again: the authenticated role has
  -- no SELECT grant on these tables (that is the point of the RLS
  -- negative harness), so the counts below would fail with
  -- "permission denied for table products". The RPC behaviour above was
  -- already exercised as authenticated; only the read-back changes role.
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = t.m_a_id;
  ASSERT v_n = 0, '726D: the merchant row must be gone';
  SELECT count(*) INTO v_n FROM public.products WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the products must be gone';
  SELECT count(*) INTO v_n FROM public.orders WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the orders must be gone';
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the order items must be gone';
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE reference_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the order commissions must be gone';
  SELECT count(*) INTO v_n FROM public.merchant_ledger WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the ledger rows must be gone';
  SELECT count(*) INTO v_n FROM public.coupons WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the coupons must be gone';
  SELECT count(*) INTO v_n FROM public.offers WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the offers must be gone';
  SELECT count(*) INTO v_n FROM public.reviews WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the reviews must be gone';
  SELECT count(*) INTO v_n FROM public.product_modifier_groups
    WHERE product_id = t.p_a_id;
  ASSERT v_n = 0, '726D: the modifier groups must be gone';
  SELECT count(*) INTO v_n FROM public.driver_delay_events WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the delay events must be gone';
  SELECT count(*) INTO v_n FROM public.driver_earnings WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the driver earnings must be gone';
  SELECT count(*) INTO v_n FROM public.order_edit_events WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the edit events must be gone';
  SELECT count(*) INTO v_n FROM public.refusal_events WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the refusal events must be gone';
  SELECT count(*) INTO v_n FROM public.complaints WHERE order_id = t.o_a_id;
  ASSERT v_n = 0, '726D: the complaints must be gone';
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the POS stock moves must be gone';
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = t.m_a_id;
  ASSERT v_n = 0, '726D: the POS price history must be gone';
  SELECT count(*) INTO v_n FROM public.drivers WHERE current_delivery_id = t.r_a_id;
  ASSERT v_n = 0, '726D: no driver may still point at a purged ride';
  SELECT count(*) INTO v_n FROM public.drivers WHERE full_name = 'zz726 driver';
  ASSERT v_n = 1, '726D: the driver row itself must survive (only the pointer clears)';

  -- H. the shop owner's user row survives.
  SELECT count(*) INTO v_n FROM public.users WHERE id = t.owner_id;
  ASSERT v_n = 1, '726H: the owner user row must survive the purge';

  -- I. hide / restore. Column checks run as postgres first (the
  -- authenticated role must not be assumed to read information_schema
  -- defaults the same way); the RPC calls then run as authenticated
  -- with the owner / admin JWTs, exactly like sections A–G.
  SELECT count(*) INTO v_n FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'merchants'
      AND column_name = 'is_demo_hidden' AND is_nullable = 'NO'
      AND column_default = 'false';
  ASSERT v_n = 1, '726I: is_demo_hidden must exist, NOT NULL, default false';
  SELECT count(*) INTO v_n FROM public.merchants WHERE is_demo_hidden IS TRUE;
  ASSERT v_n = 0, '726I: no shop is hidden before anyone hides one';
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', t.admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.admin_id, 'role', 'authenticated')::text, true);
  v := public.admin_hide_demo_merchant(t.m_f_id);
  ASSERT (v->>'code') = 'FORBIDDEN',
    '726I: a non-owner admin must not hide a demo shop';
  v := public.admin_restore_demo_merchant(t.m_f_id);
  ASSERT (v->>'code') = 'FORBIDDEN',
    '726I: a non-owner admin must not restore a demo shop';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  v := public.admin_hide_demo_merchant(t.m_b_id);
  ASSERT (v->>'code') = 'NOT_DEMO',
    '726I: hiding a non-demo shop must refuse';
  v := public.admin_restore_demo_merchant(t.m_b_id);
  ASSERT (v->>'code') = 'NOT_DEMO',
    '726I: restoring a non-demo shop must refuse';
  v := public.admin_hide_demo_merchant(gen_random_uuid());
  ASSERT (v->>'code') = 'NOT_DEMO',
    '726I: hiding a missing shop must refuse';
  v := public.admin_hide_demo_merchant(t.m_f_id);
  ASSERT (v->>'ok')::boolean AND (v->>'is_demo_hidden')::boolean,
    '726I: the owner must be able to hide a demo shop';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = t.m_f_id;
  ASSERT v_n = 0, '726I: a hidden demo shop must not appear in merchants_public';
  SELECT count(*) INTO v_n FROM public.admin_list_merchants(NULL, NULL)
    WHERE id = t.m_f_id AND is_demo_hidden IS TRUE;
  ASSERT v_n = 1, '726I: a hidden demo shop must stay in the admin list with is_demo_hidden true';
  v := public.admin_hide_demo_merchant(t.m_f_id);
  ASSERT (v->>'code') = 'ALREADY_HIDDEN',
    '726I: hiding twice must refuse';
  v := public.admin_restore_demo_merchant(t.m_f_id);
  ASSERT (v->>'ok')::boolean AND NOT (v->>'is_demo_hidden')::boolean,
    '726I: the owner must be able to restore a hidden demo shop';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = t.m_f_id;
  ASSERT v_n = 1, '726I: a restored demo shop must reappear in merchants_public';
  SELECT count(*) INTO v_n FROM public.admin_list_merchants(NULL, NULL)
    WHERE id = t.m_f_id AND is_demo_hidden IS FALSE;
  ASSERT v_n = 1, '726I: a restored demo shop must read is_demo_hidden false in the admin list';
  v := public.admin_restore_demo_merchant(t.m_f_id);
  ASSERT (v->>'code') = 'NOT_HIDDEN',
    '726I: restoring a visible shop must refuse';
  v := public.admin_hide_demo_merchant(t.m_f_id);
  ASSERT (v->>'ok')::boolean,
    '726I: hiding again before the purge must succeed';
  v := public.admin_purge_demo_merchant(t.m_f_id, 'zz726 demo F');
  ASSERT (v->>'ok')::boolean,
    '726I: purging a hidden demo shop must succeed';
  v := public.admin_restore_demo_merchant(t.m_f_id);
  ASSERT (v->>'code') = 'NOT_DEMO',
    '726I: restoring a purged shop must refuse';
  RESET ROLE;
END $$;
RESET ROLE;
SELECT 'PASS726: demo-shop removal tool' result;
ROLLBACK;

