-- Rollback of 1355_pharmacy_license_gate.sql.
--
-- Reverses the same anchor edits the migration installed (1252 pattern:
-- anchored replaces on the live bodies, never a whole-body restore),
-- then drops the objects the migration created. Each reversal proves
-- its marker is gone and the pre-1355 anchor is back.
--
-- Production note (design §5): rolling this back on a live database
-- that already holds license records is done by a NEW migration that
-- makes _pharmacy_license_approved return false for everyone (state
-- data stays, the server name check stays), not by this file. This
-- file is the schema reversal the chain exercises.

-- ── reverse the body patches first (they call the helpers) ───────────
DO $r1355_valid$
DECLARE
  v_def text;
  v_anchor constant text := $A$    'VERIFICATION_GRANT'
  );$A$;
  v_insert constant text := $I$    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1355 */
  );$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._valid_permission(text)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) = 0 THEN
    RETURN; -- already reversed
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: _valid_permission insert not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public._valid_permission(text)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for _valid_permission';
  END IF;
END $r1355_valid$;

DO $r1355_issue$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;$A$;
  v_insert constant text := $I$  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 1355: a pharmacy shop activates the cashier only with an approved
  -- license proof on record (founder decision 2026-12-12). Trial and
  -- paid plans both pass this door. /* 1355 */
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = p_merchant_id AND m.type = 'pharmacy')
     AND NOT public._pharmacy_license_approved(p_merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
  END IF;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('/* 1355 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: cashier_license_issue insert not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('/* 1355 */' in v_def) > 0
     OR position('PAID_PLANS_REQUIRE_OWNER' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for cashier_license_issue';
  END IF;
END $r1355_issue$;

DO $r1355_push$
DECLARE
  v_def text;
  v_had_1252 boolean;
  v_anchor_decl constant text := $A$  v_foreign boolean;$A$;
  v_insert_decl constant text := $I$  v_foreign boolean;
  v_med boolean; /* 1355 */$I$;
  v_anchor_sale constant text := $A$        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;$A$;
  v_insert_sale constant text := $I$        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;
        -- 1355: a medicine line needs an approved pharmacy license
        -- proof. The refusal is the whole op, final, in the same shape
        -- as FOREIGN_PRODUCT: totals and payments do not split safely.
        -- Return lines (qty <= 0) are not gated - correcting a sale
        -- made while approved stays possible after a revoke. /* 1355 */
        v_med := false;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'items') LOOP
          IF COALESCE((v_item->>'qty')::numeric, 0) > 0 THEN
            v_prod := NULLIF(v_item->>'product_id','')::uuid;
            IF NULLIF(v_item->>'drug_catalog_id','') IS NOT NULL
               OR COALESCE((v_item->>'declared_medicine')::boolean, false)
               OR public._medicine_name_match(v_item->>'name')
               OR (v_prod IS NOT NULL AND EXISTS (
                     SELECT 1 FROM public.products mp
                      WHERE mp.id = v_prod AND mp.merchant_id = p_merchant_id
                        AND (mp.is_medicine
                             OR public._medicine_name_match(mp.name)
                             OR public._medicine_name_match(mp.name_ar)))) THEN
              v_med := true;
              EXIT;
            END IF;
          END IF;
        END LOOP;
        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id) THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', CASE WHEN public._pharmacy_license_status(p_merchant_id) = 'revoked'
                           THEN 'PHARMACY_LICENSE_REVOKED'
                           ELSE 'PHARMACY_LICENSE_REQUIRED' END);
          CONTINUE;
        END IF;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1355 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  v_had_1252 := position('PAYMENT_SUM_OVER' in v_def) > 0;
  IF (length(v_def) - length(replace(v_def, v_insert_decl, ''))) / length(v_insert_decl) <> 1
     OR (length(v_def) - length(replace(v_def, v_insert_sale, ''))) / length(v_insert_sale) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: cashier_sync_push inserts not found exactly once';
  END IF;
  v_def := replace(v_def, v_insert_sale, v_anchor_sale);
  v_def := replace(v_def, v_insert_decl, v_anchor_decl);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1355 */' in v_def) > 0
     OR (v_had_1252 AND position('PAYMENT_SUM_OVER' in v_def) = 0) THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for cashier_sync_push';
  END IF;
END $r1355_push$;

DO $r1355_pos$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;$A$;
  v_insert constant text := $I$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;

  -- 1355: a medicine line needs an approved pharmacy license proof.
  -- Checked after the replay lookup (a replay is not a new sale) and
  -- before the pricing loop decrements any stock. /* 1355 */
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._medicine_name_match(v_item->>'name')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND (mp.is_medicine
                          OR public._medicine_name_match(mp.name)
                          OR public._medicine_name_match(mp.name_ar))) THEN
      IF NOT public._pharmacy_license_approved(p_merchant_id) THEN
        RAISE EXCEPTION '%', CASE WHEN public._pharmacy_license_status(p_merchant_id) = 'revoked'
                                  THEN 'PHARMACY_LICENSE_REVOKED'
                                  ELSE 'PHARMACY_LICENSE_REQUIRED' END;
      END IF;
      EXIT;
    END IF;
  END LOOP;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1355 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: pos_create_sale insert not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1355 */' in v_def) > 0
     OR position('MERCHANT_SUSPENDED' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for pos_create_sale';
  END IF;
END $r1355_pos$;

DO $r1355_pull$
DECLARE
  v_def text;
  v_a1 constant text := $A$           COALESCE(p.is_available, true) AS is_available,
           p.reorder_level, p.barcode, p.updated_at$A$;
  v_i1 constant text := $I$           COALESCE(p.is_available, true) AS is_available,
           p.is_medicine, /* 1355 */
           p.reorder_level, p.barcode, p.updated_at$I$;
  v_a2 constant text := $A$       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS ($A$;
  v_i2 constant text := $I$       AND COALESCE(p.is_available, true)
       AND (NOT p.is_medicine OR public._pharmacy_license_approved(p_merchant_id)) /* 1355 */
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS ($I$;
  v_a3 constant text := $A$       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )$A$;
  v_i3 constant text := $I$       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
    UNION ALL
    -- 1355: medicine products leave the till while the license proof
    -- is not approved. Revoke bumps their updated_at, so this arm
    -- delivers the removal on the next incremental pull.
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND p.is_medicine
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )$I$;
  v_a4 constant text := $A$             'barcode', barcode, 'updated_at', updated_at$A$;
  v_i4 constant text := $I$             'barcode', barcode, 'is_medicine', is_medicine, 'updated_at', updated_at$I$;
  v_a5 constant text := $A$    'ok', true,
    'server_time', now(),$A$;
  v_i5 constant text := $I$    'ok', true,
    'server_time', now(),
    'pharmacy_license', public._pharmacy_license_state_json(p_merchant_id), /* 1355 */$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('/* 1355 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_i1, ''))) / length(v_i1) <> 1
     OR (length(v_def) - length(replace(v_def, v_i2, ''))) / length(v_i2) <> 1
     OR (length(v_def) - length(replace(v_def, v_i3, ''))) / length(v_i3) <> 1
     OR (length(v_def) - length(replace(v_def, v_i4, ''))) / length(v_i4) <> 1
     OR (length(v_def) - length(replace(v_def, v_i5, ''))) / length(v_i5) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: cashier_sync_pull inserts not found exactly once';
  END IF;
  v_def := replace(v_def, v_i5, v_a5);
  v_def := replace(v_def, v_i4, v_a4);
  v_def := replace(v_def, v_i3, v_a3);
  v_def := replace(v_def, v_i2, v_a2);
  v_def := replace(v_def, v_i1, v_a1);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('pharmacy_license' in v_def) > 0
     OR position('is_medicine' in v_def) > 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for cashier_sync_pull';
  END IF;
END $r1355_pull$;

DO $r1355_nearby$
DECLARE
  v_def text;
  v_anchor constant text := $A$       WHERE p_latitude IS NOT NULL AND p_longitude IS NOT NULL$A$;
  v_insert constant text := $I$       WHERE v.type <> 'pharmacy' /* 1355: customer apps never list a pharmacy */
         AND p_latitude IS NOT NULL AND p_longitude IS NOT NULL$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.nearby_merchants(numeric,numeric,integer)'));
  IF position('/* 1355' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1355 rollback aborted: nearby_merchants insert not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.nearby_merchants(numeric,numeric,integer)'));
  IF position('/* 1355' in v_def) > 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck failed for nearby_merchants';
  END IF;
END $r1355_nearby$;

-- ── restore the public views to their pre-1355 bodies ────────────────
-- 1355 recreated both views with the medicine/pharmacy exclusion;
-- the rollback puts back the 910 products_public and the 726
-- merchants_public, byte-for-byte, before the match function the
-- 1355 bodies call is dropped below.
CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at,
       p.base_unit_kind,
       p.min_money_amount,
       coalesce(
         (SELECT jsonb_agg(
            jsonb_build_object(
              'id', u.id,
              'unit_kind', u.unit_kind,
              'grams', u.grams,
              'amount_egp', u.amount_egp,
              'item_count', u.item_count,
              'liters', u.liters,
              'fixed_price_egp', u.fixed_price_egp,
              'approx_weight_grams', u.approx_weight_grams,
              'label_ar', u.label_ar,
              'is_default', u.is_default,
              'sort_order', u.sort_order)
            ORDER BY u.sort_order, u.id)
          FROM public.product_selling_units u
          WHERE u.product_id = p.id AND u.is_active),
         '[]'::jsonb) AS selling_units
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active');

CREATE OR REPLACE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

GRANT SELECT ON public.products_public TO anon, authenticated;
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

-- ── drop the created objects ─────────────────────────────────────────
DROP TRIGGER IF EXISTS products_pharmacy_license_guard ON public.products;
DROP TRIGGER IF EXISTS orders_pharmacy_guard ON public.orders;
DROP TRIGGER IF EXISTS order_items_medicine_guard ON public.order_items;
DROP POLICY IF EXISTS products_no_medicine_to_customers ON public.products;
DROP POLICY IF EXISTS products_no_medicine_to_anon ON public.products;

DROP POLICY IF EXISTS pharmacy_licenses_insert_owner ON storage.objects;
DROP POLICY IF EXISTS pharmacy_licenses_update_owner ON storage.objects;
DROP POLICY IF EXISTS pharmacy_licenses_select_owner ON storage.objects;
DROP POLICY IF EXISTS pharmacy_licenses_select_decider ON storage.objects;
-- The bucket row goes only when it holds no objects: proof documents
-- are merchant data, and a schema rollback must not delete them. With
-- the policies gone the bucket is unreachable either way.
DELETE FROM storage.buckets b
 WHERE b.id = 'pharmacy-licenses'
   AND NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = b.id);

DROP FUNCTION IF EXISTS public.merchant_pharmacy_license_state(uuid);
DROP FUNCTION IF EXISTS public.revoke_pharmacy_license(uuid, text);
DROP FUNCTION IF EXISTS public.decide_pharmacy_license(uuid, boolean, text, date, timestamptz, text, text);
DROP FUNCTION IF EXISTS public.decide_pharmacy_license(uuid, boolean, text, date);
DROP FUNCTION IF EXISTS public._pharmacy_license_document_locked(text);
DROP FUNCTION IF EXISTS public._pharmacy_license_document_etag(text);
DROP FUNCTION IF EXISTS public.submit_pharmacy_license(uuid, text, text);
DROP FUNCTION IF EXISTS public._order_items_medicine_guard();
DROP FUNCTION IF EXISTS public._orders_pharmacy_guard();
DROP FUNCTION IF EXISTS public._products_pharmacy_license_guard();
DROP FUNCTION IF EXISTS public._pharmacy_license_can_decide(uuid, uuid);
DROP FUNCTION IF EXISTS public._pharmacy_license_path_decider(text);
DROP FUNCTION IF EXISTS public._pharmacy_license_path_owner(text);
DROP FUNCTION IF EXISTS public._pharmacy_merchant_owner(uuid);
DROP FUNCTION IF EXISTS public._pharmacy_license_state_json(uuid);
DROP FUNCTION IF EXISTS public._pharmacy_license_approved(uuid);
DROP FUNCTION IF EXISTS public._pharmacy_license_status(uuid);
DROP FUNCTION IF EXISTS public._medicine_name_match(text);
DROP FUNCTION IF EXISTS public._medicine_name_normalize(text);

DROP TABLE IF EXISTS public.merchant_pharmacy_license_events;
DROP TABLE IF EXISTS public.merchant_pharmacy_licenses;

ALTER TABLE public.products DROP COLUMN IF EXISTS is_medicine;

DO $r1355_post$
BEGIN
  IF position('is_medicine' in pg_get_viewdef('public.products_public'::regclass, true)) > 0
     OR position('pharmacy' in pg_get_viewdef('public.merchants_public'::regclass, true)) > 0 THEN
    RAISE EXCEPTION '1355 rollback postcheck: a public view still carries the 1355 exclusion';
  END IF;
  IF to_regclass('public.merchant_pharmacy_licenses') IS NOT NULL
     OR to_regclass('public.merchant_pharmacy_license_events') IS NOT NULL
     OR to_regprocedure('public._pharmacy_license_approved(uuid)') IS NOT NULL
     OR EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema = 'public' AND table_name = 'products'
                   AND column_name = 'is_medicine') THEN
    RAISE EXCEPTION '1355 rollback postcheck: a created object survived';
  END IF;
END $r1355_post$;

-- The clearing rows name codes this rollback removes from pos_create_sale;
-- a row for a code nobody can raise fails 1190 in the other direction.
DELETE FROM public.cashier_refusal_clearing
 WHERE entry = 'pos_create_sale'
   AND code IN ('PHARMACY_LICENSE_REQUIRED', 'PHARMACY_LICENSE_REVOKED');

-- Re-pin products on its restored surface, so the 471 drift check
-- reads the rollback as deliberate.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
