-- 692: the mobile POS records how much cash was handed over, and the
-- server computes the change.
--
-- Gap, proven by code review on master 8a28aa5a (2026-12-04): the mobile
-- till takes cash with no "amount received" anywhere. The sale stores one
-- total and one payment method; nobody - not the cashier, not the owner,
-- not the shift close - can tell whether the customer paid exact, paid
-- 100 for a 50 sale, or was short-changed. G2-02 (change) is missing in
-- the whole mobile POS: zero hits for change/refund in
-- merchant_pos_page.dart (1214 lines). The Windows POS does this right
-- (PaymentDialog clamps cash and shows the change); the phone till does
-- not do it at all.
--
-- Fix:
--   * pos_sales gains cash_tendered / cash_change (numeric, nullable).
--     pos_sales is a pinned table (471), so the migration re-pins it
--     afterwards, following the 670 precedent, and proves no other
--     pinned table drifts.
--   * pos_create_sale gains p_cash_tendered (new 8-arg signature; the
--     7-arg overload is DROPPED so no caller can bypass the new logic,
--     and the baseline grants are re-applied). For cash sales with a
--     tendered amount, the server refuses when tendered < total
--     (CASH_TENDERED_SHORT) and stores change = tendered - total.
--     Tendered is optional (NULL): old clients that do not send it keep
--     working, they just record no change.
--   * The mobile till gains an "amount received" field (cash only) with a
--     live "change due" line, sends p_cash_tendered, and shows the change
--     on the success message.
-- The Windows sync path (631 cashier_sync_push) has its own inline sale
-- logic and is NOT changed here; recording tendered for offline Windows
-- sales is a follow-up (the Windows client already computes change).
--
-- Pre-image, pinned: the 691 body (md5 fd2295c73dfc6d820e374eb4ea176066,
-- length 5016). The keeper MUST verify it against live prod prosrc before
-- applying; the A0 gate refuses on any drift. Apply order: 690, 691, 692.
-- No top-level BEGIN/COMMIT.

-- New columns first (idempotent): the function below references them.
ALTER TABLE public.pos_sales
  ADD COLUMN IF NOT EXISTS cash_tendered numeric,
  ADD COLUMN IF NOT EXISTS cash_change numeric;

DO $apply$
DECLARE
  v_old_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure;
  v_new_oid oid;
  v_src text;
  c_pre_md5 constant text := 'fd2295c73dfc6d820e374eb4ea176066';
  c_new_md5 constant text := '88ed0865506108a5b96b6660fbceca54';
  v_new text := $fn$CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_cash_tendered numeric DEFAULT NULL)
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
  v_tendered numeric := NULL;
  v_change numeric := NULL;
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

  -- 692: cash handed over. When the till sends what the customer paid, the
  -- server is the one that says whether it covers the bill and how much
  -- change is due, so the paper and the drawer agree.
  IF p_payment_method = 'cash' AND p_cash_tendered IS NOT NULL THEN
    IF p_cash_tendered < v_total THEN
      RAISE EXCEPTION 'CASH_TENDERED_SHORT';
    END IF;
    v_tendered := p_cash_tendered;
    v_change := p_cash_tendered - v_total;
  END IF;

  INSERT INTO public.pos_sales
    (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, customer_name, notes, idempotency_key,
     cash_tendered, cash_change)
  VALUES
    (p_merchant_id, v_uid, v_lines, v_subtotal, v_discount, v_total,
     p_payment_method, NULLIF(btrim(COALESCE(p_customer_name, '')), ''),
     p_notes, p_idempotency_key, v_tendered, v_change)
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
    'cash_tendered', v_tendered,
    'cash_change', v_change,
    'items', v_lines
  );
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)') IS NULL THEN
    RAISE EXCEPTION '692: pos_create_sale (7-arg) is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_old_oid);

  -- The 8-arg check must never cast a possibly-missing signature to
  -- regprocedure: the cast raises 42883, and the md5 subquery below is
  -- an InitPlan, so it runs before the to_regprocedure guard can
  -- short-circuit the AND. Resolve the oid once with to_regprocedure
  -- (NULL while the 8-arg overload does not exist yet) and compare
  -- prosrc through that oid only.
  v_new_oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)');
  IF v_new_oid IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = v_new_oid)) = c_new_md5 THEN
    RAISE NOTICE '692: pos_create_sale (8-arg) already installed';
  ELSE
    -- A0: the 7-arg body is the 691 body this file was written against.
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 5016 THEN
      RAISE EXCEPTION '692 A0: pos_create_sale drifted from the pinned 691 body (md5 %, length %; expected fd2295c73dfc6d820e374eb4ea176066 / 5016); review by hand',
        md5(v_src), length(v_src);
    END IF;

    -- The signature changes, so CREATE OR REPLACE cannot do it: drop the
    -- 7-arg overload (grants die with it) and create the 8-arg function.
    DROP FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text);
    EXECUTE v_new;

    -- Re-apply the baseline grants (000_baseline:24598-24600, 25234).
    -- The 8-arg function exists now (EXECUTE v_new just created it);
    -- re-resolve the oid the same NULL-safe way instead of casting.
    v_new_oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)');
    IF v_new_oid IS NULL THEN
      RAISE EXCEPTION '692 postcheck: the 8-arg function did not land';
    END IF;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric) TO authenticated;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric) TO postgres;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric) TO service_role;
    REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric) FROM PUBLIC;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_new_oid);
    IF md5(v_src) <> c_new_md5 THEN
      RAISE EXCEPTION '692 postcheck: installed pos_create_sale body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
    END IF;
    IF position('CASH_TENDERED_SHORT' in v_src) = 0 THEN
      RAISE EXCEPTION '692 postcheck: the tendered check did not land in pos_create_sale';
    END IF;
    IF NOT has_function_privilege('authenticated', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '692 postcheck: authenticated lost EXECUTE on pos_create_sale';
    END IF;
    IF has_function_privilege('anon', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '692 postcheck: anon can execute pos_create_sale';
    END IF;
  END IF;
END
$apply$;

-- New columns change the pinned column-privilege surface of pos_sales, so
-- re-pin it deliberately (the 670 precedent) and prove nothing else drifts.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sales']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '692: a pinned table still drifts after the re-pin';
  END IF;
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)') IS NULL THEN
    RAISE EXCEPTION '692: pos_create_sale (8-arg) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'pos_sales'
                    AND column_name IN ('cash_tendered', 'cash_change')) THEN
    RAISE EXCEPTION '692: cash_tendered/cash_change columns did not land';
  END IF;
END
$post$;
