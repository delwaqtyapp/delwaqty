-- 691: the mobile POS must not sell without an eligible cashier license.
--
-- Hole, proven by code review on master 8a28aa5a (2026-12-04):
-- the mobile POS route ('pos' in merchant_module.dart) has no license
-- check at all: no redirect, no guard in MerchantPosPage, and
-- pos_create_sale never calls _cashier_entitlement_ok. The Windows POS
-- refuses to sell without a license (StartupGate/LicenseGuard), but the
-- phone till sells for free, forever, even after the subscription ends.
-- A merchant whose cashier subscription expired (or who never bought one)
-- keeps taking walk-in sales on the phone.
--
-- Fix: pos_create_sale refuses with CASHIER_LICENSE_REQUIRED when the shop
-- has no eligible license, using the same single predicate the Windows
-- POS uses (_cashier_entitlement_ok, 471/612). The mobile till shows the
-- refusal in Arabic with a button to the license page
-- (/merchant-dashboard/cashier-license), where the merchant can start the
-- free trial or ask an admin for a paid plan.
--
-- DECISION NEEDED FROM THE OWNER BEFORE MERGE: this patch assumes the
-- mobile POS is a PAID cashier like the Windows POS. If the owner intends
-- the phone till to be free for merchants (and only the Windows POS paid),
-- DO NOT merge this migration - close it as "by design" and keep only the
-- client banner (which then becomes informational). This is a product
-- decision, not a code decision, and it blocks every mobile-POS seller.
--
-- Pre-image, pinned: the 690 body (md5 8a7bfcaf68036e8d647d529bf59524c3,
-- length 4567). The keeper MUST verify it against live prod prosrc before
-- applying; the A0 gate refuses on any drift. Apply order: 690, then 691.
-- No top-level BEGIN/COMMIT. No table, policy, grant or ACL changes.

DO $apply$
DECLARE
  v_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure;
  v_src text;
  c_pre_md5 constant text := '8a7bfcaf68036e8d647d529bf59524c3';
  c_new_md5 constant text := 'fd2295c73dfc6d820e374eb4ea176066';
  v_new text := $fn$CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_qty int;
  v_subtotal numeric := 0;
  v_total numeric;
  v_discount numeric := 0;
  v_lines jsonb := '[]'::jsonb;
  v_line jsonb;
  v_sale_id uuid;
  v_existing uuid;
  v_rate numeric;
  v_commission numeric;
  v_touched int;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_payment_method NOT IN ('cash', 'instapay', 'vodafone_cash') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_METHOD';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_YOUR_STORE';
  END IF;

  -- 690: a suspended merchant must not sell. Both switches are consulted
  -- because the sanction path only flips users.account_status.
  IF v_merchant.status IN ('suspended', 'rejected') THEN
    RAISE EXCEPTION 'MERCHANT_SUSPENDED';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.users u
     WHERE u.id = v_merchant.owner_user_id
       AND u.account_status IN ('suspended', 'banned', 'deactivated')
  ) THEN
    RAISE EXCEPTION 'MERCHANT_ACCOUNT_SUSPENDED';
  END IF;

  -- 691: the mobile till is a paid cashier (same rule as the Windows POS
  -- StartupGate). A shop with no eligible license must not sell from the
  -- phone. _cashier_entitlement_ok (471/612) is the single eligibility
  -- predicate: issued/active inside expiry+grace, expired-but-inside-
  -- grace, or lifetime (NULL expiry).
  IF NOT public._cashier_entitlement_ok(p_merchant_id) THEN
    RAISE EXCEPTION 'CASHIER_LICENSE_REQUIRED';
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_existing FROM public.pos_sales
      WHERE idempotency_key = p_idempotency_key
        AND merchant_id = p_merchant_id;
    IF FOUND THEN
      RETURN (
        SELECT jsonb_build_object(
          'ok', true, 'sale_id', s.id, 'idempotent', true,
          'subtotal', s.subtotal, 'discount', s.discount,
          'total', s.total_amount, 'items', s.items)
        FROM public.pos_sales s WHERE s.id = v_existing);
    END IF;
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;

  -- Price every line from the live products table; stock-check and decrement
  -- atomically so two tills cannot sell the same last unit.
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    v_qty := COALESCE((v_item->>'qty')::int, 0);
    IF v_qty <= 0 THEN
      RAISE EXCEPTION 'INVALID_QTY';
    END IF;
    -- #21: same shared pricing as the order flow (modifiers priced and
    -- group-validated when the till sends modifier_option_ids).
    v_line := public._price_order_line(
      p_merchant_id,
      jsonb_build_object(
        'product_id', v_item->>'product_id',
        'quantity', v_qty,
        'modifier_option_ids', COALESCE(v_item->'modifier_option_ids', '[]'::jsonb)),
      true);
    v_subtotal := v_subtotal + (v_line->>'total_price')::numeric;
    v_lines := v_lines || jsonb_build_object(
      'product_id', v_line->>'product_id',
      'name', v_line->>'name',
      'name_ar', v_line->>'name_ar',
      'qty', v_qty,
      'unit_price', (v_line->>'unit_price')::numeric,
      'line_total', (v_line->>'total_price')::numeric,
      'modifiers', v_line->'modifiers'
    );
  END LOOP;

  v_discount := LEAST(GREATEST(COALESCE(p_discount, 0), 0), v_subtotal);
  v_total := v_subtotal - v_discount;

  INSERT INTO public.pos_sales
    (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, customer_name, notes, idempotency_key)
  VALUES
    (p_merchant_id, v_uid, v_lines, v_subtotal, v_discount, v_total,
     p_payment_method, NULLIF(btrim(COALESCE(p_customer_name, '')), ''),
     p_notes, p_idempotency_key)
  RETURNING id INTO v_sale_id;

  -- Same commission posting as orders/bookings: merchant owes the platform
  -- its rate on the walk-in gross, once.
  v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
  END IF;
  IF v_rate > 0 THEN
    v_commission := public.calculate_commission(v_total, v_rate);
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES (v_merchant.owner_user_id, 'pos_sale', v_sale_id, v_total, v_rate,
            v_commission, v_total - v_commission, 'EGP', 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'sale_id', v_sale_id,
    'subtotal', v_subtotal,
    'discount', v_discount,
    'total', v_total,
    'items', v_lines
  );
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)') IS NULL THEN
    RAISE EXCEPTION '691: pos_create_sale is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);

  IF md5(v_src) = c_new_md5 THEN
    RAISE NOTICE '691: pos_create_sale already patched';
  ELSE
    -- A0: the body is the 690 body this file was written against.
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 4567 THEN
      RAISE EXCEPTION '691 A0: pos_create_sale drifted from the pinned 690 body (md5 %, length %; expected 8a7bfcaf68036e8d647d529bf59524c3 / 4567); review by hand',
        md5(v_src), length(v_src);
    END IF;

    EXECUTE v_new;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
    IF md5(v_src) <> c_new_md5 THEN
      RAISE EXCEPTION '691 postcheck: installed pos_create_sale body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
    END IF;
    IF position('CASHIER_LICENSE_REQUIRED' in v_src) = 0 THEN
      RAISE EXCEPTION '691 postcheck: the license gate did not land in pos_create_sale';
    END IF;
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '691 postcheck: authenticated lost EXECUTE on pos_create_sale';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '691 postcheck: anon can execute pos_create_sale';
  END IF;
END
$apply$;
