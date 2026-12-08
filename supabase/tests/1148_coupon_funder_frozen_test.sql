-- Run after 1096 and 1148. Synthetic fixtures, rolled back.
--   A. the record exists: the column, the pair CHECK, the trigger and its shape, the seam.
--   B. a merchant-funded coupon is stamped at insert, and the seam says the shop funded it.
--   C. a platform-funded coupon stamps NULL, and the seam returns the coupon amount.
--   D. no coupon stamps NULL, and the seam returns 0.
--   E. the reason the file exists: an admin edit to coupons.merchant_id after the order exists
--      does not move who funded it, in either direction.
--   F. a missing coupon row raises, names the order and the coupon, and inserts nothing.
--   G. the pair CHECK refuses a funder on an order with no coupon.
--   H. the stamp comes from the trigger, not from the writer: with the trigger disabled the same
--      insert leaves NULL, and with it enabled the same insert is stamped. This is the red run.
--   I. setting coupon_id after the fact stamps too, which is why the trigger is UPDATE OF.
--   J. the seam's contract on an order that does not exist is NULL, not 0.
--   K. the settlement base and the platform coupon credit do not move when an admin edits the
--      coupon row after the order exists. Same fixture, real settlement, shop-funded direction.
--   L. the mirror, platform-funded direction: the base stays full and the shop is still paid.
BEGIN;

CREATE TEMP TABLE tNNNN AS
SELECT gen_random_uuid() AS owner_id,
       gen_random_uuid() AS customer_id,
       gen_random_uuid() AS m1,
       gen_random_uuid() AS m2,
       gen_random_uuid() AS c_shop,      -- merchant-funded coupon
       gen_random_uuid() AS c_platform,  -- platform-funded coupon
       gen_random_uuid() AS c_update,    -- untouched by E, for the UPDATE OF case
       gen_random_uuid() AS o_shop,
       gen_random_uuid() AS o_platform,
       gen_random_uuid() AS o_none,
       gen_random_uuid() AS o_swap,
       gen_random_uuid() AS o_update,
       gen_random_uuid() AS o_off,
       gen_random_uuid() AS o_on,
       gen_random_uuid() AS o_gone,
       gen_random_uuid() AS m_settle,
       gen_random_uuid() AS drv_user,
       gen_random_uuid() AS drv_settle,
       gen_random_uuid() AS c_k,          -- merchant-funded at creation
       gen_random_uuid() AS c_l,          -- platform-funded at creation
       gen_random_uuid() AS o_k,
       gen_random_uuid() AS o_l;
GRANT SELECT ON tNNNN TO PUBLIC;

INSERT INTO public.users(id, email, full_name, role, user_type, verification_status)
SELECT owner_id, 'zznnnn-owner@example.invalid', 'zznnnn owner', 'customer', 'customer', 'approved' FROM tNNNN
UNION ALL
SELECT customer_id, 'zznnnn-cust@example.invalid', 'zznnnn customer', 'customer', 'customer', 'approved' FROM tNNNN;

INSERT INTO public.merchants(id, owner_user_id, name, email, phone, type, status, is_open,
                             delivery_fee, min_order, delivery_time_min, rating, fulfillment_type)
SELECT m1, owner_id, 'zznnnn shop one', 'zznnnn1@example.invalid', '000', 'grocery', 'active', true, 15, 0, 30, 5, 'delivery' FROM tNNNN
UNION ALL
SELECT m2, owner_id, 'zznnnn shop two', 'zznnnn2@example.invalid', '000', 'grocery', 'active', true, 15, 0, 30, 5, 'delivery' FROM tNNNN;

INSERT INTO public.coupons(id, code, discount_type, discount_value, merchant_id)
SELECT c_shop, 'ZZNNNN-SHOP', 'fixed', 9, m1 FROM tNNNN
UNION ALL
SELECT c_platform, 'ZZNNNN-PLAT', 'fixed', 9, NULL FROM tNNNN
UNION ALL
SELECT c_update, 'ZZNNNN-UPD', 'fixed', 9, m1 FROM tNNNN;

INSERT INTO public.users(id, email, full_name, role, user_type, verification_status)
SELECT drv_user, 'zznnnn-drv@example.invalid', 'zznnnn captain', 'driver', 'driver', 'approved' FROM tNNNN;

INSERT INTO public.merchants(id, owner_user_id, name, email, phone, type, status, is_open,
                             delivery_fee, min_order, delivery_time_min, rating, fulfillment_type)
SELECT m_settle, owner_id, 'zznnnn settle shop', 'zznnnn3@example.invalid', '000', 'grocery', 'active', true, 15, 0, 30, 5, 'delivery' FROM tNNNN;

INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries,
                           service_types, max_delivery_distance_km, max_weight_kg)
SELECT drv_settle, drv_user, 'zznnnn captain', 'approved', true, true, true,
       ARRAY['parcel']::text[], 15, 20 FROM tNNNN;

INSERT INTO public.coupons(id, code, discount_type, discount_value, merchant_id)
SELECT c_k, 'ZZNNNN-K', 'fixed', 9, m_settle FROM tNNNN
UNION ALL
SELECT c_l, 'ZZNNNN-L', 'fixed', 9, NULL FROM tNNNN;

-- A: the record, its guard, its writer, and the seam
DO $t$
DECLARE v_t text; v_typ int; v_col text; v_src text;
BEGIN
  SELECT format_type(a.atttypid, a.atttypmod) INTO v_t
    FROM pg_attribute a
   WHERE a.attrelid = 'public.orders'::regclass AND a.attname = 'coupon_funder_merchant_id' AND NOT a.attisdropped;
  ASSERT v_t = 'uuid', 'A: orders.coupon_funder_merchant_id is ' || coalesce(v_t, 'missing');

  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.orders'::regclass
                    AND conname = 'orders_coupon_funder_requires_coupon'
                    AND contype = 'c' AND convalidated),
         'A: the pair CHECK is missing or not validated';

  SELECT t.tgtype INTO v_typ FROM pg_trigger t
   WHERE t.tgrelid = 'public.orders'::regclass AND t.tgname = 'orders_stamp_coupon_funder' AND t.tgenabled = 'O';
  ASSERT v_typ = 23, 'A: trigger is not BEFORE INSERT OR UPDATE, ROW (tgtype ' || coalesce(v_typ::text, 'missing') || ')';
  SELECT a.attname INTO v_col FROM pg_attribute a
   WHERE a.attrelid = 'public.orders'::regclass
     AND a.attnum = ANY ((SELECT tgattr FROM pg_trigger
                           WHERE tgrelid = 'public.orders'::regclass AND tgname = 'orders_stamp_coupon_funder')::smallint[]);
  ASSERT v_col = 'coupon_id', 'A: trigger fires on the wrong column: ' || coalesce(v_col, 'none');

  SELECT prosrc INTO v_src FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_order_platform_coupon';
  ASSERT position('coupon_funder_merchant_id' in v_src) > 0, 'A: the seam does not read the record';
  ASSERT position('JOIN public.coupons' in v_src) = 0, 'A: the seam still joins the coupon row';
END $t$;

-- B: merchant-funded, stamped at insert, and the seam says the shop paid
DO $t$
DECLARE t record; v_funder uuid; v_seam numeric;
BEGIN
  SELECT * INTO t FROM tNNNN;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_shop, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 9, 96, t.c_shop);
  SELECT coupon_funder_merchant_id INTO v_funder FROM public.orders WHERE id = t.o_shop;
  ASSERT v_funder = t.m1, 'B: funder not stamped: ' || coalesce(v_funder::text, 'null');
  v_seam := public._order_platform_coupon(t.o_shop);
  ASSERT v_seam = 0, 'B: the seam calls a shop-funded coupon platform money: ' || coalesce(v_seam::text, 'null');
END $t$;

-- C: platform-funded, NULL stamps as the platform, and the seam returns the amount
DO $t$
DECLARE t record; v_funder uuid; v_seam numeric;
BEGIN
  SELECT * INTO t FROM tNNNN;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_platform, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 9, 96, t.c_platform);
  SELECT coupon_funder_merchant_id INTO v_funder FROM public.orders WHERE id = t.o_platform;
  ASSERT v_funder IS NULL, 'C: a platform-funded coupon stamped a funder: ' || v_funder::text;
  v_seam := public._order_platform_coupon(t.o_platform);
  ASSERT v_seam = 9, 'C: the seam does not return the coupon amount: ' || coalesce(v_seam::text, 'null');
END $t$;

-- D: no coupon at all
DO $t$
DECLARE t record; v_funder uuid; v_seam numeric;
BEGIN
  SELECT * INTO t FROM tNNNN;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount)
    VALUES (t.o_none, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 0, 105);
  SELECT coupon_funder_merchant_id INTO v_funder FROM public.orders WHERE id = t.o_none;
  ASSERT v_funder IS NULL, 'D: an order with no coupon stamped a funder';
  v_seam := public._order_platform_coupon(t.o_none);
  ASSERT v_seam = 0, 'D: the seam on a couponless order is ' || coalesce(v_seam::text, 'null');
END $t$;

-- E: the admin edit does not move it, in either direction
DO $t$
DECLARE t record; v_seam numeric; v_funder uuid;
BEGIN
  SELECT * INTO t FROM tNNNN;

  -- a shop-funded coupon edited to look platform-funded
  UPDATE public.coupons SET merchant_id = NULL WHERE id = t.c_shop;
  v_seam := public._order_platform_coupon(t.o_shop);
  ASSERT v_seam = 0, 'E: an edit to coupons.merchant_id turned a shop-funded order into platform money: ' || v_seam::text;
  -- and edited to a different shop
  UPDATE public.coupons SET merchant_id = t.m2 WHERE id = t.c_shop;
  v_seam := public._order_platform_coupon(t.o_shop);
  ASSERT v_seam = 0, 'E: an edit to another merchant moved the funder: ' || v_seam::text;

  -- a platform-funded coupon edited to look shop-funded
  UPDATE public.coupons SET merchant_id = t.m1 WHERE id = t.c_platform;
  v_seam := public._order_platform_coupon(t.o_platform);
  ASSERT v_seam = 9, 'E: an edit to coupons.merchant_id stopped the platform paying its own coupon: ' || coalesce(v_seam::text, 'null');

  -- the record itself did not move
  SELECT coupon_funder_merchant_id INTO v_funder FROM public.orders WHERE id = t.o_shop;
  ASSERT v_funder = t.m1, 'E: the stamp on the order moved with the coupon row';
END $t$;

-- F: a missing coupon row raises, names both ids, and writes nothing
DO $t$
DECLARE t record; v_msg text; v_state text; v_n int;
BEGIN
  SELECT * INTO t FROM tNNNN;
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                              subtotal, delivery_fee, discount, total_amount, coupon_id)
      VALUES (t.o_gone, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 9, 96, t.o_swap);
    RAISE EXCEPTION 'ZZNNNN-f: the insert was accepted with a coupon row that does not exist'
      USING ERRCODE = 'ZZNNN';
  EXCEPTION
    WHEN SQLSTATE 'ZZNNN' THEN RAISE;
    WHEN foreign_key_violation THEN
      GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_state = RETURNED_SQLSTATE;
  END;
  ASSERT v_state = '23503', 'F: expected foreign_key_violation, got ' || coalesce(v_state, 'no error');
  ASSERT position(t.o_gone::text in v_msg) > 0, 'F: the error does not name the order: ' || v_msg;
  ASSERT position(t.o_swap::text in v_msg) > 0, 'F: the error does not name the coupon: ' || v_msg;
  SELECT count(*) INTO v_n FROM public.orders WHERE id = t.o_gone;
  ASSERT v_n = 0, 'F: the refused insert left a row behind';
END $t$;

-- G: the pair CHECK: no coupon, no funder
DO $t$
DECLARE t record; v_state text;
BEGIN
  SELECT * INTO t FROM tNNNN;
  BEGIN
    UPDATE public.orders SET coupon_funder_merchant_id = t.m1 WHERE id = t.o_none;
    RAISE EXCEPTION 'ZZNNNN-g: an order with no coupon accepted a funder' USING ERRCODE = 'ZZNNN';
  EXCEPTION
    WHEN SQLSTATE 'ZZNNN' THEN RAISE;
    WHEN check_violation THEN v_state := '23514';
  END;
  ASSERT v_state = '23514', 'G: the pair CHECK did not fire';
END $t$;

-- I: coupon_id set after the fact is stamped too
DO $t$
DECLARE t record; v_funder uuid;
BEGIN
  SELECT * INTO t FROM tNNNN;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount)
    VALUES (t.o_update, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 0, 105);
  UPDATE public.orders SET coupon_id = t.c_update, discount = 9 WHERE id = t.o_update;
  SELECT coupon_funder_merchant_id INTO v_funder FROM public.orders WHERE id = t.o_update;
  ASSERT v_funder = t.m1, 'I: coupon_id set after insert was not stamped: ' || coalesce(v_funder::text, 'null');
END $t$;

-- J: the seam on an order that does not exist
DO $t$
DECLARE t record; v_seam numeric;
BEGIN
  SELECT * INTO t FROM tNNNN;
  v_seam := public._order_platform_coupon(gen_random_uuid());
  ASSERT v_seam IS NULL, 'J: the seam invented ' || coalesce(v_seam::text, 'null') || ' for an order that does not exist';
END $t$;

-- K: the settlement base does not move when an admin edits the coupon row. The order was
--    shop-funded at creation; the coupon row is then made to look platform-funded; the shop is
--    still charged 3% of what the customer paid for goods, and the platform pays it nothing.
DO $t$
DECLARE t record; v_base numeric; v_amt numeric; v_n int;
BEGIN
  SELECT * INTO t FROM tNNNN;
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_k, t.customer_id, t.m_settle, 'ZZNNNN', t.drv_settle, 'delivering', 'pending', 'card',
            90, 15, 9, 96, t.c_k);
  ASSERT (SELECT coupon_funder_merchant_id FROM public.orders WHERE id = t.o_k) = t.m_settle,
         'K: the shop-funded coupon was not stamped at creation';

  UPDATE public.coupons SET merchant_id = NULL WHERE id = t.c_k;

  UPDATE public.orders SET status = 'delivered' WHERE id = t.o_k;
  PERFORM public._record_order_settlement(t.o_k);

  SELECT gross_amount, commission_amount INTO v_base, v_amt
    FROM public.platform_commissions WHERE reference_type = 'order' AND reference_id = t.o_k;
  ASSERT v_base = 81, 'K: the merchant base moved with the coupon row: ' || coalesce(v_base::text, 'null') || ', expected 81';
  ASSERT v_amt = 2.43, 'K: merchant commission is ' || coalesce(v_amt::text, 'null') || ', expected 2.43';
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger WHERE order_id = t.o_k AND kind = 'platform_coupon';
  ASSERT v_n = 0, 'K: the platform paid the shop for a coupon the shop funded';
END $t$;

-- L: the other direction. The order was platform-funded at creation; the coupon row is then made
--    to look shop-funded; the merchant base stays the full goods value and the platform still pays
--    the shop the coupon it owes it.
DO $t$
DECLARE t record; v_base numeric; v_amt numeric; v_n int; v_credit numeric;
BEGIN
  SELECT * INTO t FROM tNNNN;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_l, t.customer_id, t.m_settle, 'ZZNNNN', t.drv_settle, 'delivering', 'pending', 'card',
            90, 15, 9, 96, t.c_l);
  ASSERT (SELECT coupon_funder_merchant_id FROM public.orders WHERE id = t.o_l) IS NULL,
         'L: a platform-funded coupon stamped a funder at creation';

  UPDATE public.coupons SET merchant_id = t.m_settle WHERE id = t.c_l;

  UPDATE public.orders SET status = 'delivered' WHERE id = t.o_l;
  PERFORM public._record_order_settlement(t.o_l);

  SELECT gross_amount, commission_amount INTO v_base, v_amt
    FROM public.platform_commissions WHERE reference_type = 'order' AND reference_id = t.o_l;
  ASSERT v_base = 90, 'L: the merchant base moved with the coupon row: ' || coalesce(v_base::text, 'null') || ', expected 90';
  ASSERT v_amt = 2.70, 'L: merchant commission is ' || coalesce(v_amt::text, 'null') || ', expected 2.70';
  SELECT count(*), max(amount) INTO v_n, v_credit
    FROM public.merchant_cash_ledger WHERE order_id = t.o_l AND kind = 'platform_coupon';
  ASSERT v_n = 1, 'L: the platform did not pay its own coupon to the shop (' || v_n || ' ledger rows)';
  ASSERT v_credit = 9, 'L: the platform coupon paid is ' || coalesce(v_credit::text, 'null') || ', expected 9';
END $t$;

-- H: the stamp comes from the trigger. Disabled, the same insert leaves NULL; enabled, it stamps.
DO $t$
DECLARE t record; v_off uuid; v_on uuid;
BEGIN
  SELECT * INTO t FROM tNNNN;
  ALTER TABLE public.orders DISABLE TRIGGER orders_stamp_coupon_funder;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_off, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 9, 96, t.c_update);
  SELECT coupon_funder_merchant_id INTO v_off FROM public.orders WHERE id = t.o_off;
  ALTER TABLE public.orders ENABLE TRIGGER orders_stamp_coupon_funder;
  ASSERT v_off IS NULL, 'H: with the trigger disabled the row was stamped anyway, so this test proves nothing: ' || v_off::text;

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, delivery_fee, discount, total_amount, coupon_id)
    VALUES (t.o_on, t.customer_id, t.m1, 'ZZNNNN', 'pending', 'pending', 'cash', 90, 15, 9, 96, t.c_update);
  SELECT coupon_funder_merchant_id INTO v_on FROM public.orders WHERE id = t.o_on;
  ASSERT v_on = t.m1, 'H: with the trigger enabled a bypassing insert was not stamped: ' || coalesce(v_on::text, 'null');
END $t$;

ROLLBACK;
