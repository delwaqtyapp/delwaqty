-- Rollback for 692: pos_create_sale goes back to the pinned 691 body (md5
-- fd2295c73dfc6d820e374eb4ea176066, length 5016), and the cash_tendered /
-- cash_change columns leave pos_sales again.
--
-- WARNING: after this rollback a cash sale records no amount received and no
-- change due. That is the pre-692 behaviour, restored deliberately. The
-- 8-arg signature is dropped, so callers that pass p_cash_tendered fail;
-- that is the pre-692 behaviour too.
--
-- Both directions are pinned: the body being dropped must be the 692 body,
-- and the restored body must hash back to the 691 body. The signature
-- changes, so the 8-arg overload is DROPPED and the 7-arg function is
-- re-created (CREATE OR REPLACE cannot change a signature); the baseline
-- grants are re-applied (authenticated + postgres + service_role, PUBLIC
-- and anon revoked). pos_sales is a pinned table (471), so it is re-pinned
-- after the columns go (the 670 precedent) and the drift check proves
-- nothing else moved. Run as the migration owner (postgres). No top-level
-- BEGIN/COMMIT (tool/migration_txn_lint.sh).
--
-- Roll back 693 first if it was applied: this file refuses when the 8-arg
-- overload is missing but the 7-arg body is not the 691 body.

DO $rollback$
DECLARE
  v_old_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)'::regprocedure;
  v_new_oid oid;
  v_src text;
  c_692_md5 constant text := '88ed0865506108a5b96b6660fbceca54';
  c_692_len constant int := 5647;
  c_pre_md5 constant text := 'fd2295c73dfc6d820e374eb4ea176066';
  c_pre_len constant int := 5016;
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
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
  -- Already rolled back when the 8-arg signature is gone and the 7-arg
  -- signature holds the 691 body.
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)') IS NULL THEN
    IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)') IS NULL THEN
      RAISE EXCEPTION '692 rollback: neither pos_create_sale signature exists; review by hand';
    END IF;
    v_src := (SELECT prosrc FROM pg_proc
               WHERE oid = 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure);
    IF md5(v_src) = c_pre_md5 AND length(v_src) = c_pre_len THEN
      RAISE NOTICE '692 rollback: already on the 691 body';
      RETURN;
    END IF;
    RAISE EXCEPTION '692 rollback: pos_create_sale (7-arg) holds an unexpected body (md5 %, length %); run the 693 rollback first if 693 was applied, else review by hand',
      md5(v_src), length(v_src);
  END IF;

  -- The body being dropped is the 692 body this file was written against.
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_old_oid);
  IF md5(v_src) <> c_692_md5 OR length(v_src) <> c_692_len THEN
    RAISE EXCEPTION '692 rollback: pos_create_sale (8-arg) is not the pinned 692 body (md5 %, length %); review by hand',
      md5(v_src), length(v_src);
  END IF;

  DROP FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric);
  EXECUTE v_old;

  -- Re-apply the baseline grants (000_baseline:24598-24600, 25234).
  v_new_oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure;
  GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) TO authenticated;
  GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) TO postgres;
  GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) TO service_role;
  REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) FROM PUBLIC;
  REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) FROM anon;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_new_oid);
  IF md5(v_src) <> c_pre_md5 OR length(v_src) <> c_pre_len THEN
    RAISE EXCEPTION '692 rollback postcheck: restored pos_create_sale body md5 % / length % is not the 691 body',
      md5(v_src), length(v_src);
  END IF;
  IF position('CASH_TENDERED_SHORT' in v_src) <> 0 THEN
    RAISE EXCEPTION '692 rollback postcheck: the tendered check is still in pos_create_sale';
  END IF;
  IF position('CASHIER_LICENSE_REQUIRED' in v_src) = 0 THEN
    RAISE EXCEPTION '692 rollback postcheck: the restored body lost the 691 license gate';
  END IF;
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '692 rollback postcheck: the 8-arg signature still exists';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_new_oid) THEN
    RAISE EXCEPTION '692 rollback postcheck: pos_create_sale is not SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = v_new_oid
       AND p.proconfig IS NOT NULL
       AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c = 'search_path=public, pg_temp')
  ) THEN
    RAISE EXCEPTION '692 rollback postcheck: search_path hardening is gone';
  END IF;
  IF NOT has_function_privilege('authenticated', v_new_oid, 'EXECUTE')
     OR NOT has_function_privilege('service_role', v_new_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_new_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '692 rollback postcheck: the live ACL did not land';
  END IF;
END
$rollback$;

ALTER TABLE public.pos_sales
  DROP COLUMN IF EXISTS cash_tendered,
  DROP COLUMN IF EXISTS cash_change;

-- The columns are gone, so the pinned table's surface changed back: re-pin
-- it (the 670 precedent) and prove nothing drifts.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sales']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '692 rollback: the 8-arg pos_create_sale is still there';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'pos_sales'
                AND column_name IN ('cash_tendered', 'cash_change')) THEN
    RAISE EXCEPTION '692 rollback: cash_tendered/cash_change columns are still there';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '692 rollback: a pinned table drifts after the re-pin';
  END IF;
END
$post$;
