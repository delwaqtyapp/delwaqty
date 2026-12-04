-- 690: a suspended merchant must not sell through the mobile POS.
--
-- Hole, proven by code review on master 8a28aa5a (2026-12-04):
-- public.pos_create_sale (596 body) never looks at the merchant's status or
-- the owner's account status. It only checks that the caller owns the shop
-- (_is_merchant_owner_only). The member-sanction path
-- (_enforce_member_status) updates users.account_status only and never
-- touches merchants.status (V1-007), so a sanctioned merchant owner keeps
-- ringing sales on the mobile till, keeps decrementing stock and keeps
-- owing commission on sales the platform has already forbidden. The
-- Windows POS is different: _cashier_actor (471) refuses a suspended
-- merchant on every call, so the same merchant is blocked on Windows and
-- open on mobile.
--
-- Fix: refuse the sale (and the void) when either switch says suspended:
--   * merchants.status IN ('suspended','rejected') -> MERCHANT_SUSPENDED;
--   * the shop owner's users.account_status IN ('suspended','banned',
--     'deactivated') -> MERCHANT_ACCOUNT_SUSPENDED.
-- Deliberately NOT blocked, with reasons:
--   * 'restricted' keeps selling: a warning/fine sanction maps to
--     'restricted', and 614 deliberately keeps restricted accounts working
--     for personal capabilities (driver ops). Blocking sales for a warned
--     merchant would be harsher than the sanction the admin chose.
--   * merchants.status = 'pending' is not blocked: approval state is
--     enforced by the work-request flow, and a shop that only exists as
--     pending has no till; refusing here would risk blocking a shop whose
--     activation simply has not run yet.
--
-- Pre-images, pinned (computed from the repo text with the extraction
-- "bytes between AS $function$ and $function$;"):
--   pos_create_sale (596): md5 9fe584c05f5e64dd807390f1bd3294af, length 4090.
--   pos_void_sale   (442): md5 99012d284eea5896cd2ba2b6f52a6d84, length 1536.
-- The keeper MUST verify these against live prod prosrc before applying;
-- the A0 gate below refuses to run on any drift, so a wrong pin fails
-- closed instead of patching a body it was not written against.
-- New-body md5s are computed from this file's own text with the same
-- extraction (bytes between AS $body$ and $body$;) and filled in below.
-- No top-level BEGIN/COMMIT (the applier wraps the batch). No table,
-- policy, grant or ACL changes; CREATE OR REPLACE keeps the existing
-- grants, and the postchecks prove it.
--
-- Apply order: 690 first, then 691/692/693 (each pins the previous body).

DO $apply$
DECLARE
  v_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text)'::regprocedure;
  v_src text;
  c_pre_md5 constant text := '9fe584c05f5e64dd807390f1bd3294af';
  c_new_md5 constant text := '8a7bfcaf68036e8d647d529bf59524c3';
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
    RAISE EXCEPTION '690: pos_create_sale is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);

  IF md5(v_src) = c_new_md5 THEN
    RAISE NOTICE '690: pos_create_sale already patched';
  ELSE
    -- A0: the body is the live pre-image this file was written against.
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 4090 THEN
      RAISE EXCEPTION '690 A0: pos_create_sale drifted from the pinned live body (md5 %, length %; expected 9fe584c05f5e64dd807390f1bd3294af / 4090); review by hand',
        md5(v_src), length(v_src);
    END IF;

    EXECUTE v_new;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
    IF md5(v_src) <> c_new_md5 THEN
      RAISE EXCEPTION '690 postcheck: installed pos_create_sale body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
    END IF;
    IF position('MERCHANT_ACCOUNT_SUSPENDED' in v_src) = 0 THEN
      RAISE EXCEPTION '690 postcheck: the suspension gate did not land in pos_create_sale';
    END IF;
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '690 postcheck: authenticated lost EXECUTE on pos_create_sale';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '690 postcheck: anon can execute pos_create_sale';
  END IF;
END
$apply$;

DO $apply$
DECLARE
  v_oid oid := 'public.pos_void_sale(uuid, text)'::regprocedure;
  v_src text;
  c_pre_md5 constant text := '99012d284eea5896cd2ba2b6f52a6d84';
  c_new_md5 constant text := '4385bb984c18587b750b805d8f423a2a';
  v_new text := $fn$CREATE OR REPLACE FUNCTION public.pos_void_sale(p_sale_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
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

  -- 690: a suspended merchant must not void either (a void restores stock
  -- and reverses commission, so it is a money write like the sale).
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
$body$;$fn$;
BEGIN
  IF to_regprocedure('public.pos_void_sale(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '690: pos_void_sale is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);

  IF md5(v_src) = c_new_md5 THEN
    RAISE NOTICE '690: pos_void_sale already patched';
  ELSE
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 1536 THEN
      RAISE EXCEPTION '690 A0: pos_void_sale drifted from the pinned live body (md5 %, length %; expected 99012d284eea5896cd2ba2b6f52a6d84 / 1536); review by hand',
        md5(v_src), length(v_src);
    END IF;

    EXECUTE v_new;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
    IF md5(v_src) <> c_new_md5 THEN
      RAISE EXCEPTION '690 postcheck: installed pos_void_sale body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
    END IF;
    IF position('MERCHANT_ACCOUNT_SUSPENDED' in v_src) = 0 THEN
      RAISE EXCEPTION '690 postcheck: the suspension gate did not land in pos_void_sale';
    END IF;
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '690 postcheck: authenticated lost EXECUTE on pos_void_sale';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '690 postcheck: anon can execute pos_void_sale';
  END IF;
END
$apply$;
