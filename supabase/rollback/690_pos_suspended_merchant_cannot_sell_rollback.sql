-- Rollback for 690: pos_create_sale and pos_void_sale go back to the pinned
-- live pre-images (596 body, md5 9fe584c05f5e64dd807390f1bd3294af, length 4090;
-- 442 body, md5 99012d284eea5896cd2ba2b6f52a6d84, length 1536), so a suspended
-- merchant (or a suspended owner account) can sell and void from the mobile
-- POS again.
--
-- WARNING: after this rollback the suspension gates (MERCHANT_SUSPENDED /
-- MERCHANT_ACCOUNT_SUSPENDED) are gone. That is the pre-690 behaviour,
-- restored deliberately.
--
-- Both directions are pinned: the bodies being dropped must be the 690
-- bodies, and the restored bodies must hash back to the live pre-images.
-- The signature, SECURITY DEFINER flag, search_path and grants are unchanged,
-- so CREATE OR REPLACE is enough; the live ACL is re-applied anyway
-- (authenticated + postgres + service_role, PUBLIC and anon revoked). Run as
-- the migration owner (postgres). No top-level BEGIN/COMMIT
-- (tool/migration_txn_lint.sh). No columns were added by 690, so none are
-- dropped here.

DO $rollback$
DECLARE
  v_create_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure;
  v_void_oid oid := 'public.pos_void_sale(uuid, text)'::regprocedure;
  v_src text;
  c_690_create_md5 constant text := '8a7bfcaf68036e8d647d529bf59524c3';
  c_690_create_len constant int := 4567;
  c_690_void_md5 constant text := '4385bb984c18587b750b805d8f423a2a';
  c_690_void_len constant int := 2020;
  c_pre_create_md5 constant text := '9fe584c05f5e64dd807390f1bd3294af';
  c_pre_create_len constant int := 4090;
  c_pre_void_md5 constant text := '99012d284eea5896cd2ba2b6f52a6d84';
  c_pre_void_len constant int := 1536;
  v_old_create text := $fn$CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;$fn$;
  v_old_void text := $fn$CREATE OR REPLACE FUNCTION public.pos_void_sale(p_sale_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_sale public.pos_sales%ROWTYPE;
  v_merchant public.merchants%ROWTYPE;
  v_res jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'SALE_NOT_FOUND';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_sale.merchant_id;
  IF v_sale.cashier_user_id <> v_uid
     AND v_merchant.owner_user_id <> v_uid
     AND NOT public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_sale.merchant_id))) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;
  -- 442/#258: staff identities NEVER use the legacy void, whatever their
  -- staff row state (active, disabled, password-change pending): the new
  -- gate owns staff voids.
  IF EXISTS (SELECT 1 FROM public.merchant_staff ms
              WHERE ms.merchant_id = v_sale.merchant_id AND ms.user_id = v_uid) THEN
    RAISE EXCEPTION 'shop staff must void through staff_void_sale';
  END IF;
  IF v_sale.status = 'voided' THEN
    RETURN jsonb_build_object('ok', true, 'sale_id', v_sale.id, 'already_voided', true);
  END IF;
  -- One shared locking/accounting implementation (#252): owner/admin
  -- voids of staff-attributed sales take the sale owner's shift lock
  -- here too, so they cannot race that staff member's close.
  v_res := public._pos_void_core(p_sale_id, p_reason, v_uid);
  RETURN jsonb_build_object('ok', true, 'sale_id', v_sale.id);
END;
$function$;$fn$;
BEGIN
  -- pos_create_sale
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)') IS NULL THEN
    RAISE EXCEPTION '690 rollback: pos_create_sale (7-arg) is missing; review by hand';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_create_oid);
  IF md5(v_src) = c_pre_create_md5 AND length(v_src) = c_pre_create_len THEN
    RAISE NOTICE '690 rollback: pos_create_sale already on the pre-image';
  ELSE
    -- The body being dropped is the 690 body this file was written against.
    IF md5(v_src) <> c_690_create_md5 OR length(v_src) <> c_690_create_len THEN
      RAISE EXCEPTION '690 rollback: pos_create_sale is not the pinned 690 body (md5 %, length %); review by hand',
        md5(v_src), length(v_src);
    END IF;

    EXECUTE v_old_create;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_create_oid);
    IF md5(v_src) <> c_pre_create_md5 OR length(v_src) <> c_pre_create_len THEN
      RAISE EXCEPTION '690 rollback postcheck: restored pos_create_sale body md5 % / length % is not the live pre-image',
        md5(v_src), length(v_src);
    END IF;
    IF position('MERCHANT_SUSPENDED' in v_src) <> 0 THEN
      RAISE EXCEPTION '690 rollback postcheck: the suspension gate is still in pos_create_sale';
    END IF;
    IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_create_oid) THEN
      RAISE EXCEPTION '690 rollback postcheck: pos_create_sale is not SECURITY DEFINER';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_proc p
       WHERE p.oid = v_create_oid
         AND p.proconfig IS NOT NULL
         AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c = 'search_path=public, pg_temp')
    ) THEN
      RAISE EXCEPTION '690 rollback postcheck: search_path hardening is gone on pos_create_sale';
    END IF;

    REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) FROM PUBLIC;
    REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text) FROM anon;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)
      TO authenticated, postgres, service_role;
    IF NOT has_function_privilege('authenticated', v_create_oid, 'EXECUTE')
       OR NOT has_function_privilege('service_role', v_create_oid, 'EXECUTE')
       OR has_function_privilege('anon', v_create_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '690 rollback postcheck: the live ACL did not land on pos_create_sale';
    END IF;
  END IF;

  -- pos_void_sale
  IF to_regprocedure('public.pos_void_sale(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '690 rollback: pos_void_sale is missing; review by hand';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_void_oid);
  IF md5(v_src) = c_pre_void_md5 AND length(v_src) = c_pre_void_len THEN
    RAISE NOTICE '690 rollback: pos_void_sale already on the pre-image';
  ELSE
    IF md5(v_src) <> c_690_void_md5 OR length(v_src) <> c_690_void_len THEN
      RAISE EXCEPTION '690 rollback: pos_void_sale is not the pinned 690 body (md5 %, length %); review by hand',
        md5(v_src), length(v_src);
    END IF;

    EXECUTE v_old_void;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_void_oid);
    IF md5(v_src) <> c_pre_void_md5 OR length(v_src) <> c_pre_void_len THEN
      RAISE EXCEPTION '690 rollback postcheck: restored pos_void_sale body md5 % / length % is not the live pre-image',
        md5(v_src), length(v_src);
    END IF;
    IF position('MERCHANT_SUSPENDED' in v_src) <> 0 THEN
      RAISE EXCEPTION '690 rollback postcheck: the suspension gate is still in pos_void_sale';
    END IF;
    IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_void_oid) THEN
      RAISE EXCEPTION '690 rollback postcheck: pos_void_sale is not SECURITY DEFINER';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_proc p
       WHERE p.oid = v_void_oid
         AND p.proconfig IS NOT NULL
         AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c = 'search_path=public, pg_temp')
    ) THEN
      RAISE EXCEPTION '690 rollback postcheck: search_path hardening is gone on pos_void_sale';
    END IF;

    REVOKE ALL ON FUNCTION public.pos_void_sale(uuid, text) FROM PUBLIC;
    REVOKE ALL ON FUNCTION public.pos_void_sale(uuid, text) FROM anon;
    GRANT EXECUTE ON FUNCTION public.pos_void_sale(uuid, text)
      TO authenticated, postgres, service_role;
    IF NOT has_function_privilege('authenticated', v_void_oid, 'EXECUTE')
       OR NOT has_function_privilege('service_role', v_void_oid, 'EXECUTE')
       OR has_function_privilege('anon', v_void_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '690 rollback postcheck: the live ACL did not land on pos_void_sale';
    END IF;
  END IF;
END
$rollback$;
