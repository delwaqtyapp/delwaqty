-- 785: the merchant's own product write path, and validation for product data.
--
-- FINDINGS (simulation lab, staging, 2026-12-05; owner decision same day)
--   F1. There is no merchant product RPC at all. The merchant app creates and
--       edits products by writing public.products directly under RLS
--       (supabase_merchant_dashboard_data_source.dart: createProduct /
--       updateProduct / deleteProduct). Nothing validates the row: price 0,
--       price -5 and stock -3 were all accepted on staging. The admin has
--       admin_upsert_product (gated, but validates nothing); the merchant had
--       no equivalent, so everything a shop types went in raw.
--   F3. set_stock_absolute / adjust_stock (617) accept p_low_stock_threshold
--       and write it to product_inventory.low_stock_threshold, but
--       products.reorder_level - the column get_my_products returns to the
--       merchant app and cashier_shortage_list compares stock against - stays
--       NULL, so the low-stock warning has nothing to compare with.
--       cashier_set_reorder_level (343/361) has the mirror-image bug: it
--       writes products.reorder_level only and leaves
--       product_inventory.low_stock_threshold at its default.
--
-- WHAT THIS FILE DOES
--   §1 merchant_upsert_product(p_merchant_id uuid, p_product jsonb)
--      Create or edit ONE product of the caller's own merchant. The payload
--      carries only the keys the caller wants written, so an edit cannot
--      blank a field the form did not send (admin_upsert_product's full-row
--      overwrite would). On an edit p_merchant_id may be NULL: the shop is
--      the one the row already belongs to, and the same ownership check
--      still runs. Validation, with the {ok:false, code} shape the rest
--      of the app uses:
--        name / category      required, trimmed, length-capped
--        price                > 0 and <= 1,000,000 EGP
--        compare_at_price     > price when set (a "was" price below the price
--                             is a fake discount)
--        stock_quantity       >= 0 (and <= 1,000,000); an edit that omits it
--                             keeps the stored value, including NULL, because
--                             NULL means unlimited stock while 0 means sold out
--        reorder_level        >= 0 when set; sending null clears it on both
--                             products and product_inventory, omitting it
--                             leaves both alone
--        min_money_amount     > 0 when set
--        base_unit_kind       one of 704's five kinds
--        barcode              <= 64 chars, unique per merchant (400 index)
--      Keys outside the merchant's own column set are refused
--      (INVALID_FIELD), so this RPC can never be used to set merchant_id,
--      is_featured (418 admin-only), preset_key/preset_source or timestamps.
--      The row is returned in the reply: base-table RETURNING * is denied to
--      authenticated (556 grants SELECT(id) only), so a definer reply is the
--      only way the app can see what it just wrote.
--   §2 adjust_stock / set_stock_absolute: mirror the threshold into
--      products.reorder_level as well as product_inventory, so the merchant
--      app and the shortage list finally see the number the caller passed.
--   §3 cashier_set_reorder_level: mirror into
--      product_inventory.low_stock_threshold (same bug, other direction).
--   §4 Table CHECK constraints as the backstop for a raw write: a direct
--      PostgREST INSERT/UPDATE that bypasses the RPC still cannot publish a
--      free, negative-priced, negative-stock or blank-named product. They are
--      added NOT VALID on purpose: existing rows are not rescanned, so a bad
--      legacy row cannot block the apply, while every new row and every UPDATE
--      of an old row is checked from now on. Because a NOT VALID constraint
--      still checks every UPDATE, a legacy bad row would also break writes
--      that only touch its stock, such as a cancellation restocking it; §6
--      keeps that working.
--   §5 admin_upsert_product: the same price/stock rules, returned in its own
--      {success, reason} shape instead of surfacing a raw constraint error.
--   §6 _finalize_order_cancel: the 601 body, with the restock done per
--      product inside an exception block, so a legacy row that violates a
--      CHECK cannot block a cancellation, its refund or its coupon release.
--      The refund branch also sends the one notice that tells a refunded
--      customer the money is back in their wallet: _wallet_credit writes the
--      ledger and notifies nobody, and notify_order_events' cancellation
--      notice only carries the reason.
--   §7 postcheck.
--
-- NOT IN THIS FILE: products grants. The 556/449 surface (anon nothing,
-- authenticated SELECT(id) + owner-gated writes, reads through
-- get_my_products / admin_get_merchant_products / products_public) is correct
-- and is asserted by supabase/tests/785_merchant_product_write_test.sql §S.
-- This migration changes no policy and no privilege on products, so the 471
-- pin does not move; the postcheck proves that.

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(c, ',') INTO v_missing
    FROM unnest(ARRAY['id','merchant_id','name','price','category','stock_quantity',
                      'reorder_level','is_available','barcode','base_unit_kind',
                      'min_money_amount','compare_at_price']) c
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND table_name = 'products'
                        AND column_name = c);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '785 A0: products is missing column(s) %', v_missing;
  END IF;
  IF to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL THEN
    RAISE EXCEPTION '785 A0: _is_merchant_owner_only(uuid) is missing';
  END IF;
  IF to_regprocedure('public.adjust_stock(uuid,int,int)') IS NULL
     OR to_regprocedure('public.set_stock_absolute(uuid,int,int)') IS NULL
     OR to_regprocedure('public.cashier_set_reorder_level(uuid,uuid,integer)') IS NULL
     OR to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)') IS NULL THEN
    RAISE EXCEPTION '785 A0: a function this migration rewrites is missing';
  END IF;
  -- The stock RPCs must still be the 617 bodies (this file only adds one
  -- statement to each). If someone redefined them, abort instead of silently
  -- overwriting the newer body.
  IF position('617' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.adjust_stock(uuid,int,int)'::regprocedure)) = 0
     AND position('low_stock_threshold = COALESCE(p_low_stock_threshold' in
                 (SELECT prosrc FROM pg_proc WHERE oid = 'public.adjust_stock(uuid,int,int)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '785 A0: adjust_stock is not the 617 body';
  END IF;
  IF position('low_stock_threshold = COALESCE(p_low_stock_threshold' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.set_stock_absolute(uuid,int,int)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '785 A0: set_stock_absolute is not the 617 body';
  END IF;
  -- Never re-pin on top of drift: the products pin must be clean right now.
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '785 A0: a 471 policy pin already drifts: %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
END $a0$;

-- ─────────────── §1: the merchant's validated product write path ─────────
CREATE OR REPLACE FUNCTION public.merchant_upsert_product(p_merchant_id uuid, p_product jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_bad text;
  v_id uuid;
  v_row public.products%ROWTYPE;
  v_found boolean := false;
  v_name text;
  v_category text;
  v_price numeric;
  v_cmp numeric;
  v_min numeric;
  v_stock bigint;
  v_stock_set boolean := false;
  v_reorder integer;
  v_reorder_set boolean := false;
  v_unit text;
  v_barcode text;
  v_tags text[];
  v_created boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_product IS NULL OR jsonb_typeof(p_product) <> 'object' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;

  -- Only the merchant's own columns. Anything else is refused rather than
  -- ignored, so a client cannot believe it set a field it did not.
  SELECT string_agg(k, ',' ORDER BY k) INTO v_bad
    FROM jsonb_object_keys(p_product) AS k
   WHERE k NOT IN ('id','name','name_ar','description','description_ar','price',
                   'compare_at_price','category','image_url','is_available',
                   'stock_quantity','reorder_level','barcode','sku',
                   'base_unit_kind','min_money_amount','tags');
  IF v_bad IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_FIELD', 'fields', v_bad);
  END IF;

  -- A non-uuid id is a client bug, not a 500.
  IF p_product ? 'id' THEN
    BEGIN
      v_id := (p_product->>'id')::uuid;
    EXCEPTION WHEN others THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ID');
    END;
  END IF;

  IF v_id IS NOT NULL THEN
    SELECT * INTO v_row FROM public.products WHERE id = v_id FOR UPDATE;
    IF FOUND THEN
      v_found := true;
    END IF;
  END IF;

  -- The shop is the one the caller names, or (on an edit) the one the row
  -- already belongs to: an update does not need the client to resend it.
  IF p_merchant_id IS NULL AND v_found THEN
    p_merchant_id := v_row.merchant_id;
  END IF;
  IF p_merchant_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_REQUIRED');
  END IF;
  -- Owner only, exactly the predicate the products write policies use
  -- (products_insert_merchant / products_update_merchant, 359).
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_found AND v_row.merchant_id IS DISTINCT FROM p_merchant_id THEN
    -- Someone else's product: same answer as a product that does not exist.
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Length guard first: a 40-digit "price" would otherwise reach numeric and
  -- only fail at the column cast, outside every validation code below.
  IF (p_product ? 'price' AND char_length(COALESCE(p_product->>'price', '')) > 20)
     OR (p_product ? 'compare_at_price' AND char_length(COALESCE(p_product->>'compare_at_price', '')) > 20)
     OR (p_product ? 'min_money_amount' AND char_length(COALESCE(p_product->>'min_money_amount', '')) > 20)
     OR (p_product ? 'stock_quantity' AND char_length(COALESCE(p_product->>'stock_quantity', '')) > 12)
     OR (p_product ? 'reorder_level' AND char_length(COALESCE(p_product->>'reorder_level', '')) > 12) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_NUMBER');
  END IF;

  -- Format guards first: a client that sends "abc" for a price must get a
  -- code, not a 500 from a failed cast.
  IF (p_product ? 'price' AND p_product->>'price' IS NOT NULL
      AND (p_product->>'price') !~ '^-?[0-9]+(\.[0-9]+)?$')
     OR (p_product ? 'compare_at_price' AND NULLIF(p_product->>'compare_at_price', '') IS NOT NULL
      AND (p_product->>'compare_at_price') !~ '^-?[0-9]+(\.[0-9]+)?$')
     OR (p_product ? 'min_money_amount' AND NULLIF(p_product->>'min_money_amount', '') IS NOT NULL
      AND (p_product->>'min_money_amount') !~ '^-?[0-9]+(\.[0-9]+)?$') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_NUMBER');
  END IF;
  IF (p_product ? 'stock_quantity' AND p_product->>'stock_quantity' IS NOT NULL
      AND (p_product->>'stock_quantity') !~ '^-?[0-9]+$')
     OR (p_product ? 'reorder_level' AND NULLIF(p_product->>'reorder_level', '') IS NOT NULL
      AND (p_product->>'reorder_level') !~ '^-?[0-9]+$') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_NUMBER');
  END IF;
  IF p_product ? 'is_available' AND p_product->>'is_available' IS NOT NULL
     AND p_product->>'is_available' NOT IN ('true','false') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF p_product ? 'tags' AND jsonb_typeof(p_product->'tags') <> 'array' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;

  -- Effective values: the row as it will be after this write. Validating the
  -- result (not only the keys sent) means an edit can never leave the row in
  -- a state the rules forbid, and a legacy bad value has to be fixed with it.
  v_name     := btrim(COALESCE(p_product->>'name', v_row.name));
  v_category := btrim(COALESCE(p_product->>'category', v_row.category));
  v_price    := COALESCE((p_product->>'price')::numeric, v_row.price);
  v_cmp      := CASE WHEN p_product ? 'compare_at_price'
                     THEN NULLIF(p_product->>'compare_at_price', '')::numeric
                     ELSE v_row.compare_at_price END;
  v_min      := CASE WHEN p_product ? 'min_money_amount'
                     THEN NULLIF(p_product->>'min_money_amount', '')::numeric
                     ELSE v_row.min_money_amount END;
  v_stock    := NULL;
  IF p_product ? 'stock_quantity' AND NULLIF(p_product->>'stock_quantity', '') IS NOT NULL THEN
    v_stock := (p_product->>'stock_quantity')::bigint;
    v_stock_set := true;
  ELSIF v_found THEN
    -- An edit that does not send stock_quantity keeps the stored value,
    -- including NULL. NULL means unlimited stock (_price_order_line); writing
    -- 0 here would turn a product that never runs out into one that cannot be
    -- ordered at all.
    v_stock := v_row.stock_quantity;
    v_stock_set := v_row.stock_quantity IS NOT NULL;
  ELSE
    -- A new product with no stock value starts at 0.
    v_stock := 0;
    v_stock_set := true;
  END IF;
  IF p_product ? 'reorder_level' THEN
    v_reorder := NULLIF(p_product->>'reorder_level', '')::integer;
    v_reorder_set := true;
  ELSIF v_found THEN
    v_reorder := v_row.reorder_level;
  ELSE
    -- The baseline default the inventory trigger uses for a new product.
    v_reorder := 5;
    v_reorder_set := true;
  END IF;
  v_unit     := COALESCE(p_product->>'base_unit_kind', v_row.base_unit_kind, 'piece');
  v_barcode  := CASE WHEN p_product ? 'barcode'
                     THEN NULLIF(btrim(p_product->>'barcode'), '')
                     ELSE v_row.barcode END;
  IF p_product ? 'tags' AND jsonb_typeof(p_product->'tags') = 'array' THEN
    SELECT array_agg(t) INTO v_tags FROM jsonb_array_elements_text(p_product->'tags') AS t;
  ELSE
    v_tags := v_row.tags;
  END IF;

  IF v_name IS NULL OR v_name = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NAME_REQUIRED');
  END IF;
  IF char_length(v_name) > 120 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NAME_TOO_LONG', 'max', 120);
  END IF;
  IF v_category IS NULL OR v_category = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CATEGORY_REQUIRED');
  END IF;
  IF char_length(v_category) > 60 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CATEGORY_TOO_LONG', 'max', 60);
  END IF;
  IF v_price IS NULL OR v_price <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PRICE');
  END IF;
  IF v_price > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PRICE_TOO_HIGH', 'max', 1000000);
  END IF;
  IF v_cmp IS NOT NULL AND (v_cmp <= v_price OR v_cmp > 1000000) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_COMPARE_PRICE');
  END IF;
  IF v_min IS NOT NULL AND (v_min <= 0 OR v_min > 1000000) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MIN_AMOUNT');
  END IF;
  IF v_stock IS NOT NULL AND v_stock < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NEGATIVE_STOCK');
  END IF;
  IF v_stock > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'STOCK_TOO_HIGH', 'max', 1000000);
  END IF;
  IF v_reorder IS NOT NULL AND (v_reorder < 0 OR v_reorder > 1000000) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REORDER_LEVEL');
  END IF;
  IF v_unit IS NULL OR v_unit NOT IN ('weight','piece','liter','carton','bundle') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_UNIT');
  END IF;
  IF v_barcode IS NOT NULL AND char_length(v_barcode) > 64 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BARCODE_TOO_LONG', 'max', 64);
  END IF;

  BEGIN
    IF v_found THEN
      UPDATE public.products SET
        name              = v_name,
        name_ar           = CASE WHEN p_product ? 'name_ar' THEN NULLIF(btrim(p_product->>'name_ar'), '') ELSE name_ar END,
        description       = CASE WHEN p_product ? 'description' THEN NULLIF(btrim(p_product->>'description'), '') ELSE description END,
        description_ar    = CASE WHEN p_product ? 'description_ar' THEN NULLIF(btrim(p_product->>'description_ar'), '') ELSE description_ar END,
        price             = v_price,
        compare_at_price  = v_cmp,
        category          = v_category,
        image_url         = CASE WHEN p_product ? 'image_url' THEN NULLIF(btrim(p_product->>'image_url'), '') ELSE image_url END,
        is_available      = COALESCE((p_product->>'is_available')::boolean, is_available),
        stock_quantity    = v_stock,
        reorder_level     = v_reorder,
        barcode           = v_barcode,
        sku               = CASE WHEN p_product ? 'sku' THEN NULLIF(btrim(p_product->>'sku'), '') ELSE sku END,
        base_unit_kind    = v_unit,
        min_money_amount  = v_min,
        tags              = v_tags,
        updated_at        = now()
       WHERE id = v_id AND merchant_id = p_merchant_id
      RETURNING * INTO v_row;
    ELSE
      INSERT INTO public.products (
        id, merchant_id, name, name_ar, description, description_ar, price,
        compare_at_price, category, image_url, is_available, stock_quantity,
        reorder_level, barcode, sku, base_unit_kind, min_money_amount, tags)
      VALUES (
        COALESCE(v_id, gen_random_uuid()), p_merchant_id, v_name,
        NULLIF(btrim(p_product->>'name_ar'), ''),
        NULLIF(btrim(p_product->>'description'), ''),
        NULLIF(btrim(p_product->>'description_ar'), ''),
        v_price, v_cmp, v_category,
        NULLIF(btrim(p_product->>'image_url'), ''),
        COALESCE((p_product->>'is_available')::boolean, true),
        COALESCE(v_stock, 0), v_reorder, v_barcode,
        NULLIF(btrim(p_product->>'sku'), ''),
        v_unit, v_min, v_tags)
      RETURNING * INTO v_row;
      v_created := true;
    END IF;
  EXCEPTION
    WHEN unique_violation THEN
      -- 400's per-merchant barcode index; the app shows its own Arabic
      -- message for this code, so return it instead of a raw 23505.
      RETURN jsonb_build_object('ok', false, 'code', 'BARCODE_DUPLICATE');
  END;

  -- Keep the inventory row in step. auto_sync_product_inventory (baseline)
  -- creates it on INSERT with low_stock_threshold = 5 and only refreshes
  -- is_in_stock on later writes, so the threshold the merchant typed has to
  -- be written here (F3).
  INSERT INTO public.product_inventory
    (product_id, merchant_id, stock_quantity, reserved_quantity,
     low_stock_threshold, is_in_stock, updated_at)
  VALUES
    (v_row.id, p_merchant_id, COALESCE(v_row.stock_quantity, 0), 0,
     v_row.reorder_level,
     COALESCE(v_row.is_available, true)
       AND (v_row.stock_quantity IS NULL OR v_row.stock_quantity > 0), now())
  ON CONFLICT (product_id) DO UPDATE SET
    -- An unlimited product (stock_quantity IS NULL) has no count to overwrite;
    -- leave the inventory row's own count alone.
    stock_quantity = CASE WHEN v_row.stock_quantity IS NULL
                          THEN product_inventory.stock_quantity
                          ELSE EXCLUDED.stock_quantity END,
    -- A NULL here means the merchant cleared the threshold, not that they left
    -- it alone. Only a key they actually sent may clear the inventory side, so
    -- the two columns cannot drift apart (cashier_set_reorder_level clears
    -- both, and this path now does the same).
    low_stock_threshold = CASE WHEN v_reorder_set
                               THEN EXCLUDED.low_stock_threshold
                               ELSE product_inventory.low_stock_threshold END,
    is_in_stock = CASE WHEN v_row.stock_quantity IS NULL
                       THEN COALESCE(v_row.is_available, true)
                       ELSE EXCLUDED.is_in_stock END,
    updated_at = now();

  PERFORM public.write_audit(
    'MERCHANT_PRODUCT_UPSERT', 'products', v_row.id::text,
    jsonb_build_object('actor', v_uid::text, 'merchant_id', p_merchant_id::text,
                       'created', v_created, 'price', v_price));

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
                            'product_id', v_row.id::text,
                            'created', v_created,
                            'product', to_jsonb(v_row));
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_upsert_product(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_product(uuid, jsonb) TO authenticated;

-- ───────── §2: the stock RPCs persist the threshold (617 bodies) ─────────
CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- Lock order: products first, then product_inventory, the same order
  -- merchant_upsert_product takes them. Two writers that lock in opposite
  -- orders deadlock (40P01) when they touch the same product at once.
  PERFORM 1 FROM public.products WHERE id = p_product_id FOR UPDATE;
  SELECT * INTO v_inv FROM public.product_inventory
   WHERE product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
    IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    INSERT INTO public.product_inventory
      (product_id, merchant_id, stock_quantity, reserved_quantity,
       low_stock_threshold, is_in_stock)
    VALUES (p_product_id, v_merchant, GREATEST(p_delta, 0), 0,
      COALESCE(p_low_stock_threshold, 10), GREATEST(p_delta, 0) > 0)
    -- Two concurrent first-adjusts can both take the NOT FOUND branch and
    -- both INSERT; without ON CONFLICT the loser dies with a unique
    -- violation on product_id. On conflict, apply this delta on top of the
    -- row the winner just inserted instead of failing.
    ON CONFLICT (product_id) DO UPDATE SET
      stock_quantity = GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
      is_in_stock = (GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0) > 0)
    RETURNING * INTO v_inv;
  ELSE
    IF NOT public._is_merchant_owner_only(v_inv.merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    UPDATE public.product_inventory SET
      stock_quantity = GREATEST(stock_quantity + p_delta, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, low_stock_threshold),
      is_in_stock = (GREATEST(stock_quantity + p_delta, 0) > 0)
     WHERE product_id = p_product_id
    RETURNING * INTO v_inv;
  END IF;
  UPDATE public.products SET
    stock_quantity = v_inv.stock_quantity,
    is_available = v_inv.is_in_stock,
    -- 785: the merchant app and cashier_shortage_list read
    -- products.reorder_level, so the threshold the caller passed has to
    -- land there too, not only on product_inventory.
    reorder_level = v_inv.low_stock_threshold
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_inv.stock_quantity,
    'is_in_stock', v_inv.is_in_stock, 'low_stock_threshold', v_inv.low_stock_threshold);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, int, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
  v_qty int := GREATEST(p_quantity, 0);
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- Lock order: products first (see adjust_stock above).
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id FOR UPDATE;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  INSERT INTO public.product_inventory
    (product_id, merchant_id, stock_quantity, reserved_quantity,
     low_stock_threshold, is_in_stock)
  VALUES (p_product_id, v_merchant, v_qty, 0,
    COALESCE(p_low_stock_threshold, 10), v_qty > 0)
  ON CONFLICT (product_id) DO UPDATE SET
    stock_quantity = EXCLUDED.stock_quantity,
    low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
    is_in_stock = EXCLUDED.is_in_stock
  RETURNING * INTO v_inv;
  UPDATE public.products SET
    stock_quantity = v_qty,
    is_available = (v_qty > 0),
    -- 785: mirror the threshold (see adjust_stock above).
    reorder_level = v_inv.low_stock_threshold
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_qty,
    'is_in_stock', v_qty > 0, 'low_stock_threshold', v_inv.low_stock_threshold);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, int, int) TO authenticated;

-- ─────── §3: the cashier's reorder-level setter writes both columns ──────
CREATE OR REPLACE FUNCTION public.cashier_set_reorder_level(p_merchant_id uuid, p_product_id uuid, p_level integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  -- 589 rewrote this setter to the owner-only helper because it writes stock
  -- as the merchant; a scoped admin must not. Keep that helper here: this
  -- redefinition must not hand the capability back.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_level IS NOT NULL AND (p_level < 0 OR p_level > 1000000) THEN
    RAISE EXCEPTION 'Invalid reorder level';
  END IF;
  UPDATE public.products SET reorder_level = p_level, updated_at = now()
   WHERE id = p_product_id AND merchant_id = p_merchant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;
  -- 785: the shortage list reads products.reorder_level, but the stock RPCs
  -- and the merchant app read product_inventory.low_stock_threshold. One
  -- number, two columns, written together.
  UPDATE public.product_inventory
     SET low_stock_threshold = p_level, updated_at = now()
   WHERE product_id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'reorder_level', p_level);
END;
$function$;

-- ─────────── §4: table-level backstop for a raw (non-RPC) write ──────────
-- NOT VALID: existing rows are not rescanned (a legacy bad row must not
-- block the apply), but every INSERT and every UPDATE is checked from now on.
DO $constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_price_positive' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_price_positive CHECK (price > 0) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_price_max' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_price_max CHECK (price <= 1000000) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_stock_non_negative' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_stock_non_negative CHECK (stock_quantity IS NULL OR stock_quantity >= 0) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_stock_max' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_stock_max CHECK (stock_quantity IS NULL OR stock_quantity <= 1000000) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_reorder_non_negative' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_reorder_non_negative CHECK (reorder_level IS NULL OR reorder_level >= 0) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_name_not_blank' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_name_not_blank CHECK (btrim(name) <> '') NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_compare_at_above_price' AND conrelid = 'public.products'::regclass) THEN
    ALTER TABLE public.products ADD CONSTRAINT products_compare_at_above_price CHECK (compare_at_price IS NULL OR compare_at_price > price) NOT VALID;
  END IF;
END $constraints$;

COMMENT ON CONSTRAINT products_price_positive ON public.products IS
  '785: a product cannot be published free. Backstop for a raw write; merchant_upsert_product returns INVALID_PRICE and admin_upsert_product returns invalid_price before this fires. NOT VALID: pre-785 rows are not rescanned.';
COMMENT ON CONSTRAINT products_stock_non_negative ON public.products IS
  '785: stock cannot go negative. NOT VALID: pre-785 rows are not rescanned.';

-- ──────── §5: the admin path returns its own reason, not a 23514 ─────────
CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true, p_stock_quantity integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege';
  END IF;

  IF p_merchant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = p_merchant_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'merchant_not_found');
  END IF;

  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'outside_region_scope');
  END IF;

  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'name_required');
  END IF;

  -- 785: the same price/stock rules the merchant RPC applies. Before this,
  -- a price of 0 or -5 and a stock of -3 were written straight through.
  IF p_price IS NULL OR p_price <= 0 OR p_price > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_price');
  END IF;
  IF p_compare_at_price IS NOT NULL AND (p_compare_at_price <= p_price OR p_compare_at_price > 1000000) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_compare_at_price');
  END IF;
  IF p_stock_quantity IS NOT NULL AND (p_stock_quantity < 0 OR p_stock_quantity > 1000000) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_stock');
  END IF;

  IF p_id IS NOT NULL THEN
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, 0),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    v_product_id := p_id;
  ELSE
    INSERT INTO public.products (
      merchant_id, name, description, price, compare_at_price,
      category, image_url, is_available, stock_quantity
    ) VALUES (
      p_merchant_id, p_name, p_description, COALESCE(p_price, 0),
      p_compare_at_price, p_category, p_image_url,
      COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)
    )
    RETURNING id INTO v_product_id;
  END IF;

  INSERT INTO public.product_inventory (
    product_id, merchant_id, stock_quantity, is_in_stock, updated_at
  ) VALUES (
    v_product_id, p_merchant_id, COALESCE(p_stock_quantity, 0),
    COALESCE(p_stock_quantity, 0) > 0, NOW()
  )
  ON CONFLICT (product_id) DO UPDATE
    SET stock_quantity = EXCLUDED.stock_quantity,
        is_in_stock = EXCLUDED.stock_quantity > 0,
        updated_at = NOW();

  PERFORM public.write_audit(
    'ADMIN_PRODUCT_UPSERT', 'products', v_product_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'merchant_id', p_merchant_id::text));

  RETURN jsonb_build_object(
    'success', true,
    'product_id', v_product_id::text,
    'merchant_id', p_merchant_id::text
  );
END;
$function$;

-- ───── §6: a cancellation still completes when a row predates the rules ─────
-- Same body as 601_admin_money_fixes.sql, with one change: the restock runs
-- per product and swallows a CHECK violation, so a legacy row cannot block
-- a cancellation, its refund or its coupon release.
CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_item record;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  -- 785: restock one product at a time, each in its own exception block. A
  -- legacy row that violates one of the 785 CHECKs (prod carries a price = -5
  -- test fixture that a real order references) would otherwise make this
  -- UPDATE raise 23514 and take the whole cancellation, its refund and its
  -- coupon release down with it. The bad row keeps its stock; every other line
  -- still restocks and the cancellation always completes.
  if p_restock and v_order.stock_decremented then
    for v_item in
      select oi.product_id, sum(oi.quantity) as qty
        from public.order_items oi
       where oi.order_id = p_order_id
       group by oi.product_id
    loop
      begin
        update public.products
           set stock_quantity = stock_quantity + v_item.qty
         where id = v_item.product_id
           and stock_quantity is not null;
      exception when check_violation then
        raise warning '785: restock skipped for product % (row violates a 785 CHECK)', v_item.product_id;
      end;
    end loop;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_order.total_amount,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    -- 785: _wallet_credit writes the ledger and sends no notification, so the
    -- customer is never told the money is back. This is that notice: one per
    -- cancelled order, with the amount and the reason, and an idempotency key
    -- so a retried cancellation cannot send it twice. notify_order_events
    -- already sent the cancellation itself, with the reason, so this one says
    -- only what that notice cannot: the money is in the wallet.
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key, send_push)
    VALUES (v_order.user_id,
            'رجّعنا فلوسك لمحفظتك',
            'الطلب رقم ' || right(p_order_id::text, 6) || ' اتلغى، ورجّعنا ' ||
              trim_scale(round(v_order.total_amount, 2))::text ||
              ' ج.م لمحفظتك. تقدر تستخدمها في أي طلب جديد.',
            'wallet',
            jsonb_build_object('entity_type', 'wallet',
                               'entity_id', v_order.user_id::text,
                               'order_id', p_order_id,
                               'amount', v_order.total_amount,
                               'reason', 'order_cancelled'),
            '/wallet/transactions',
            'refund-notice-' || p_order_id::text,
            true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$;

-- ───────────────────────────── §7: postcheck ─────────────────────────────
DO $post$
DECLARE
  v_n integer;
  v_bad integer;
  v_line text;
BEGIN
  IF to_regprocedure('public.merchant_upsert_product(uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION '785 postcheck: merchant_upsert_product missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_upsert_product(uuid,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION '785 postcheck: anon can execute merchant_upsert_product';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.merchant_upsert_product(uuid,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION '785 postcheck: authenticated cannot execute merchant_upsert_product';
  END IF;
  IF position('reorder_level = v_inv.low_stock_threshold' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.adjust_stock(uuid,int,int)'::regprocedure)) = 0
     OR position('reorder_level = v_inv.low_stock_threshold' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.set_stock_absolute(uuid,int,int)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '785 postcheck: a stock RPC still drops the threshold';
  END IF;
  IF position('low_stock_threshold = p_level' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.cashier_set_reorder_level(uuid,uuid,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '785 postcheck: cashier_set_reorder_level does not mirror the threshold';
  END IF;
  IF position('785: restock skipped' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '785 postcheck: _finalize_order_cancel lost its per-product restock guard';
  END IF;
  SELECT count(*) INTO v_n FROM pg_constraint
   WHERE conrelid = 'public.products'::regclass AND conname LIKE 'products\_%' AND contype = 'c';
  IF v_n < 7 THEN
    RAISE EXCEPTION '785 postcheck: expected 7 products CHECK constraints, found %', v_n;
  END IF;
  -- No policy and no privilege changed here, so the 471 pin must not move.
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '785 postcheck: a 471 pin drifted (this file changes no policy or grant): %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;

  -- Report (do not fail on) rows that predate the rules, broken down per rule
  -- and per owner, so the owner knows what a later VALIDATE would still refuse.
  SELECT count(*) INTO v_bad
    FROM public.products
   WHERE price <= 0 OR price > 1000000
      OR stock_quantity < 0 OR stock_quantity > 1000000
      OR (reorder_level IS NOT NULL AND reorder_level < 0)
      OR btrim(name) = ''
      OR (compare_at_price IS NOT NULL AND compare_at_price <= price);
  IF v_bad = 0 THEN
    RAISE NOTICE '785 postcheck: no existing product violates the new rules; the 7 CHECKs can be VALIDATEd once CI is green';
  ELSE
    RAISE NOTICE '785 postcheck: % existing product(s) violate the new rules; a later VALIDATE would refuse them. Breakdown:', v_bad;
    FOR v_line IN
      WITH bad AS (
        SELECT id, merchant_id, 'price = 0' AS rule
          FROM public.products WHERE price = 0
        UNION ALL
        SELECT id, merchant_id, 'price < 0'
          FROM public.products WHERE price < 0
        UNION ALL
        SELECT id, merchant_id, 'price > 1000000'
          FROM public.products WHERE price > 1000000
        UNION ALL
        SELECT id, merchant_id, 'stock_quantity < 0'
          FROM public.products WHERE stock_quantity < 0
        UNION ALL
        SELECT id, merchant_id, 'stock_quantity > 1000000'
          FROM public.products WHERE stock_quantity > 1000000
        UNION ALL
        SELECT id, merchant_id, 'reorder_level < 0'
          FROM public.products WHERE reorder_level IS NOT NULL AND reorder_level < 0
        UNION ALL
        SELECT id, merchant_id, 'blank name'
          FROM public.products WHERE btrim(name) = ''
        UNION ALL
        SELECT id, merchant_id, 'compare_at_price <= price'
          FROM public.products WHERE compare_at_price IS NOT NULL AND compare_at_price <= price
      )
      SELECT format('  %s: %s row(s) across %s merchant(s), e.g. product %s',
                    b.rule, count(*), count(DISTINCT b.merchant_id), min(b.id::text))
        FROM bad b
       GROUP BY b.rule
       ORDER BY b.rule
    LOOP
      RAISE NOTICE '785 postcheck:%', v_line;
    END LOOP;
  END IF;
END $post$;
