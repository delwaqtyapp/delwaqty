-- 1366: close the six server gaps 1355 left open (R1-R6).
--
-- Founder decision 2026-12-12 11:27 EET: «أيوه — صيدلية مرخصة بس
-- وبإثبات ترخيص» — a licensed pharmacy only, and with license proof.
-- 1355 merged the gate (licenses, doors, till mirror). Six server
-- surfaces stayed open; each section below names its gap:
--
--   R1 merchant_storefront carried pharmacies to customers. The view
--      now excludes pharmacy-typed shops for everyone except the shop
--      owner (is_merchant_owner), so the provider panel keeps reading
--      its own storefront. The 1365 demo-hidden predicate is kept:
--      this file is numbered after 1365 so its replace cannot drop
--      the pharmacy exclusion when both apply.
--   R2 direct merchants reads carried pharmacies ("Merchants readable
--      by signed-in users" is status-only). Restrictive SELECT
--      policies hide pharmacy rows from anon and from customers;
--      the owner, active staff, the platform owner and admins keep
--      their reads through definer helpers (a bare subquery in a
--      policy reads with the caller's privileges - the 593 class).
--   R3 the server medicine definition was flag-or-name; the till's
--      category arm (ProductCreator.IsMedicineCategory) had no server
--      mirror, so a clean-named product in category «أدوية» could be
--      created, sold and shown to customers. Medicine is now
--      flag-or-name-or-category (_product_is_medicine) everywhere:
--      the products guard (now firing on category writes), the
--      backfill, both products policies, products_public, the
--      order-items guard, pos_create_sale, cashier_sync_push and
--      cashier_sync_pull. The 721 auto-fill (category = merchant
--      type, food -> restaurant) is not a medicine declaration: a
--      pharmacy's grocery carrying category 'pharmacy' stays grocery.
--   R4 staff_create_walk_in_sale had no medicine check. It now
--      asserts after its replay return, and a pos_sales trigger
--      (BEFORE INSERT OR UPDATE OF items, merchant_id) backstops
--      every sale door (catalog, custom, direct insert, and the
--      scoped-admin UPDATE door pos_sales_admin leaves open). Return
--      lines (qty <= 0) are never gated; a replay of a recorded sale
--      is exempt on insert only (see R5); the guard holds the
--      license row FOR SHARE so a revoke cannot commit under a sale
--      already checked (TOCTOU).
--   R5 a sync-push replay of a sale recorded before a revoke was
--      refused PHARMACY_LICENSE_REVOKED (terminal at the till)
--      instead of answering duplicate. The push medicine check now
--      exempts an op already recorded in pos_sales under its
--      idempotency key; the insert then answers duplicate through
--      the existing ON CONFLICT arm.
--   R6 PHARMACY_LICENSE_APPROVE was valid (1355) but missing from
--      the get_admin_permissions / get_permission_matrix
--      vocabularies, so no admin surface could show or offer the
--      grant. Both lists gain the code; the _valid_permission body
--      1355 installed by string patch is re-emitted as a plain
--      CREATE OR REPLACE (md5-pinned to the 477 body it came from)
--      so the Dart catalog pin reads the live 50-code list.
--
-- Number: 1366 by the recorded procedure, read live 2026-12-12:
-- master max 1355; open-PR claims 1356, 1357, 1360-1365, 1367, 1370.
-- 1358/1359 are free but below 1365, whose storefront replace would
-- drop R1 on apply; 1366 is the lowest free number above it.
-- Provisional until merge.
--
-- Depends on 1355 (declared in supabase/migrations/DEPENDENCIES.txt).
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable: every
-- patch checks its marker or its anchor count before writing.
-- Rollback: rollback/1366_pharmacy_license_gaps_rollback.sql.

-- ── 0. preconditions: the 1355 surface this file patches ─────────────
DO $m1366_pre$
BEGIN
  IF to_regprocedure('public._medicine_name_match(text)') IS NULL
     OR to_regprocedure('public._medicine_name_normalize(text)') IS NULL
     OR to_regprocedure('public._pharmacy_license_approved(uuid)') IS NULL
     OR to_regprocedure('public._pharmacy_license_status(uuid)') IS NULL
     OR to_regprocedure('public._pharmacy_merchant_owner(uuid)') IS NULL
     OR to_regprocedure('public._valid_permission(text)') IS NULL
     OR to_regprocedure('public._owner_only_permission(text)') IS NULL
     OR to_regprocedure('public.is_merchant_owner(uuid)') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NULL
     OR to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)') IS NULL
     OR to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NULL
     OR to_regprocedure('public.get_admin_permissions(uuid)') IS NULL
     OR to_regprocedure('public.get_permission_matrix()') IS NULL
     OR to_regclass('public.pos_sales') IS NULL
     OR to_regclass('public.merchant_storefront') IS NULL
     OR to_regclass('public.products_public') IS NULL THEN
    RAISE EXCEPTION '1366 aborted: a 1355 object this file patches is missing - apply 1355 first';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.merchants'::regclass) THEN
    RAISE EXCEPTION '1366 aborted: RLS is off on merchants, a restrictive policy would guard nothing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.products'::regclass
                    AND tgname = 'products_pharmacy_license_guard' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1366 aborted: the 1355 products guard trigger is missing';
  END IF;
END $m1366_pre$;

-- ── 1. R3: the category arm of the medicine definition ───────────────
CREATE OR REPLACE FUNCTION public._medicine_category_match(p_category text)
 RETURNS boolean LANGUAGE sql IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- ProductCreator.IsMedicineCategory, mirrored: category text that
  -- names medicine in either language, after the same normalization
  -- as the name gate (_medicine_name_normalize), so «ادويه»/«صيدليه»
  -- cannot walk past where «أدوية»/«صيدلية» is refused. Contains
  -- match, like the till: 'medicine' covers 'medicines', 'drug'
  -- covers 'drugs'.
  SELECT CASE WHEN btrim(COALESCE(p_category, '')) = '' THEN false
    ELSE public._medicine_name_normalize(p_category) LIKE '%صيدل%'
      OR public._medicine_name_normalize(p_category) LIKE '%ادويه%'
      OR public._medicine_name_normalize(p_category) LIKE '%دواء%'
      OR public._medicine_name_normalize(p_category) LIKE '%روشته%'
      OR public._medicine_name_normalize(p_category) LIKE '%pharmacy%'
      OR public._medicine_name_normalize(p_category) LIKE '%medicine%'
      OR public._medicine_name_normalize(p_category) LIKE '%drug%'
  END;
$function$;
REVOKE ALL ON FUNCTION public._medicine_category_match(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._product_is_medicine(
  p_merchant_id uuid, p_is_medicine boolean, p_name text, p_name_ar text, p_category text)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text;
BEGIN
  -- The one medicine definition (1366 R3): flag, or a name that
  -- declares medicine (1355), or a category that names medicine.
  IF COALESCE(p_is_medicine, false) THEN
    RETURN true;
  END IF;
  IF public._medicine_name_match(p_name)
     OR public._medicine_name_match(p_name_ar) THEN
    RETURN true;
  END IF;
  IF NOT public._medicine_category_match(p_category) THEN
    RETURN false;
  END IF;
  -- 721 fills an empty category from the merchant type ('food' maps
  -- to 'restaurant'), so a pharmacy's grocery carries category
  -- 'pharmacy' without anyone declaring medicine. The auto-fill
  -- value is not a medicine signal; an explicit medicine category
  -- («أدوية», 'drug', ...) on the same shop still is.
  SELECT m.type INTO v_type FROM public.merchants m WHERE m.id = p_merchant_id;
  IF lower(btrim(COALESCE(p_category, ''))) = lower(COALESCE(v_type, '')) THEN
    RETURN false;
  END IF;
  IF COALESCE(v_type, '') = 'food'
     AND lower(btrim(COALESCE(p_category, ''))) = 'restaurant' THEN
    RETURN false;
  END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._product_is_medicine(uuid, boolean, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._product_is_medicine(uuid, boolean, text, text, text)
  TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._medicine_lines_blocked(p_merchant_id uuid, p_items jsonb)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_item jsonb;
  v_qty numeric;
  v_prod text;
  v_product public.products%ROWTYPE;
BEGIN
  -- True when any sale line in p_items is medicine and the shop's
  -- license proof is not approved. Shared by the staff door (R4)
  -- and the pos_sales backstop; pos_create_sale and the push keep
  -- their 1355 loops, widened to the same definition.
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RETURN false;
  END IF;
  IF public._pharmacy_license_approved(p_merchant_id) THEN
    RETURN false;
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    -- Returns (qty <= 0) correct a sale made while approved; they
    -- are not new sales and stay allowed after a revoke (1355).
    v_qty := COALESCE(public._num_or_null(v_item ->> 'qty'),
                      public._num_or_null(v_item ->> 'quantity'), 1);
    IF v_qty <= 0 THEN
      CONTINUE;
    END IF;
    -- A drug-catalog line is medicine by construction.
    IF NULLIF(v_item ->> 'drug_catalog_id', '') IS NOT NULL THEN
      RETURN true;
    END IF;
    IF COALESCE(v_item ->> 'is_medicine', '') IN ('true', 't', '1')
       OR COALESCE(v_item ->> 'declared_medicine', '') IN ('true', 't', '1')
       OR COALESCE(v_item ->> 'declaredMedicine', '') IN ('true', 't', '1') THEN
      RETURN true;
    END IF;
    -- The server re-derives medicine from the product row; a client
    -- flag saying "not medicine" never hides a medicine product.
    v_prod := NULLIF(v_item ->> 'product_id', '');
    IF v_prod IS NOT NULL AND v_prod ~ '^[0-9a-fA-F-]{36}$' THEN
      SELECT * INTO v_product FROM public.products
       WHERE id = v_prod::uuid AND merchant_id = p_merchant_id;
      IF FOUND AND public._product_is_medicine(
           v_product.merchant_id, v_product.is_medicine,
           v_product.name, v_product.name_ar, v_product.category) THEN
        RETURN true;
      END IF;
    END IF;
    -- Custom lines carry no product row: the line's own name and
    -- category are the declaration (R3).
    IF public._product_is_medicine(p_merchant_id, false,
         v_item ->> 'name', v_item ->> 'name_ar', v_item ->> 'category')
       OR public._medicine_name_match(v_item ->> 'label') THEN
      RETURN true;
    END IF;
  END LOOP;
  RETURN false;
END;
$function$;
REVOKE ALL ON FUNCTION public._medicine_lines_blocked(uuid, jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._medicine_assert_lines_allowed(p_merchant_id uuid, p_items jsonb)
 RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF public._medicine_lines_blocked(p_merchant_id, p_items) THEN
    -- Plain literals, one per code (the 1190/1355 shape): the till
    -- clears a revoked shop differently from a never-approved one.
    IF public._pharmacy_license_status(p_merchant_id) = 'revoked' THEN
      RAISE EXCEPTION 'PHARMACY_LICENSE_REVOKED';
    END IF;
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._medicine_assert_lines_allowed(uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- ── 2. R3: the products guard learns category; legacy rows flagged ───
ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
UPDATE public.products
   SET is_medicine = true, updated_at = now()
 WHERE NOT is_medicine
   AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category);

CREATE OR REPLACE FUNCTION public._products_pharmacy_license_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Flag-or-name-or-category is the definition of medicine (1366
  -- R3), so a medicine declaration in any of the three flags the
  -- row on write: flag-only readers (pull, the till) can then never
  -- meet an unflagged medicine row written after this migration.
  IF public._product_is_medicine(
       NEW.merchant_id, NEW.is_medicine, NEW.name, NEW.name_ar, NEW.category) THEN
    IF NOT public._pharmacy_license_approved(NEW.merchant_id) THEN
      RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED' USING ERRCODE = '42501';
    END IF;
    NEW.is_medicine := true;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._products_pharmacy_license_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS products_pharmacy_license_guard ON public.products;
CREATE TRIGGER products_pharmacy_license_guard
  BEFORE INSERT OR UPDATE OF is_medicine, name, name_ar, category, merchant_id ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_pharmacy_license_guard();

-- ── 3. R3: customer readers use the one definition ───────────────────
DROP POLICY IF EXISTS products_no_medicine_to_anon ON public.products;
DROP POLICY IF EXISTS products_no_medicine_to_customers ON public.products;
CREATE POLICY products_no_medicine_to_anon ON public.products
  AS RESTRICTIVE FOR SELECT TO anon
  USING (NOT public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category));
CREATE POLICY products_no_medicine_to_customers ON public.products
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (NOT public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category)
         OR public._is_owner_uid(auth.uid())
         OR public.is_admin()
         OR public._pharmacy_merchant_owner(products.merchant_id));

CREATE OR REPLACE FUNCTION public._order_items_medicine_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.product_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.products p
        WHERE p.id = NEW.product_id
          AND public._product_is_medicine(
                p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)) THEN
    RAISE EXCEPTION 'MEDICINE_NOT_ORDERABLE' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._order_items_medicine_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS order_items_medicine_guard ON public.order_items;
CREATE TRIGGER order_items_medicine_guard
  BEFORE INSERT ON public.order_items
  FOR EACH ROW EXECUTE FUNCTION public._order_items_medicine_guard();

DO $m1366_pview$
DECLARE
  v_cols text[];
  v_target text[] := ARRAY['id','merchant_id','category','name','name_ar',
    'description','description_ar','price','compare_at_price','image_url',
    'is_available','is_featured','sort_order','tags','created_at','updated_at',
    'base_unit_kind','min_money_amount','selling_units'];
BEGIN
  SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_cols
    FROM pg_attribute a
   WHERE a.attrelid = to_regclass('public.products_public')
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_cols IS DISTINCT FROM v_target THEN
    RAISE EXCEPTION '1366 aborted: products_public drifted from the 910 shape - reconcile before patching';
  END IF;
END $m1366_pview$;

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
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m
                          WHERE m.status = 'active' AND m.type <> 'pharmacy')
   AND NOT public._product_is_medicine(
         p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category); /* 1366 R3 */

GRANT SELECT ON public.products_public TO anon, authenticated;

-- ── 4. R1: merchant_storefront hides pharmacies, owner excepted ──────
-- The pre-image pin (code HOLD on 7e48b5ae): the first cut checked
-- the 17 columns and %status% only, so a 1365 text that changed
-- before merge - an extra predicate, a security_barrier reloption -
-- passed the pin and the replace below dropped the change silently,
-- the postcheck's reloptions-IS-NULL passing exactly because the
-- barrier was gone. The pin now names the only two pre-images this
-- replace may start from (pre-1365 status-only; post-1365
-- status+demo-hidden), refuses non-empty reloptions before the
-- replace, and accepts its own output so a re-run is a no-op. It
-- stays callable after apply so the pgTAP pin cases exercise the
-- same code the migration ran, not a copy of it.
CREATE OR REPLACE FUNCTION public._1366_storefront_preimage_assert()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cols text[];
  v_target text[] := ARRAY['id','name','type','status','description','logo_url',
    'cover_url','address','latitude','longitude','rating','total_reviews',
    'delivery_fee','min_order','delivery_time_min','is_featured','is_open'];
  v_reloptions text[];
  v_def text;
  v_shape_a constant text := 'SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude, rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open FROM merchants WHERE (status = ''active''::text)';
  v_shape_b constant text := 'SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude, rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open FROM merchants WHERE ((status = ''active''::text) AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false)))';
  v_shape_r1 constant text := 'SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude, rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open FROM merchants WHERE ((status = ''active''::text) AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false)) AND ((type <> ''pharmacy''::text) OR is_merchant_owner(id)))';
BEGIN
  SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_cols
    FROM pg_attribute a
   WHERE a.attrelid = to_regclass('public.merchant_storefront')
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_cols IS DISTINCT FROM v_target THEN
    RAISE EXCEPTION '1366 aborted: merchant_storefront drifted from the 17-column shape - reconcile before patching';
  END IF;
  SELECT reloptions INTO v_reloptions FROM pg_class
   WHERE oid = 'public.merchant_storefront'::regclass;
  IF v_reloptions IS NOT NULL THEN
    RAISE EXCEPTION '1366 aborted: merchant_storefront carries reloptions % - a replace would drop them silently; reconcile before patching', v_reloptions;
  END IF;
  v_def := btrim(regexp_replace(
    pg_get_viewdef('public.merchant_storefront'::regclass, true), '\s+', ' ', 'g'));
  v_def := replace(v_def, 'public.', '');
  IF right(v_def, 1) = ';' THEN
    v_def := btrim(left(v_def, length(v_def) - 1));
  END IF;
  IF v_def <> v_shape_a AND v_def <> v_shape_b AND v_def <> v_shape_r1 THEN
    RAISE EXCEPTION '1366 aborted: merchant_storefront viewdef is neither known pre-image (pre-1365 status-only, post-1365 status+demo-hidden) nor the 1366 shape - reconcile before patching; saw: %', v_def;
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._1366_storefront_preimage_assert() FROM PUBLIC, anon, authenticated;

DO $m1366_storefront$
BEGIN
  PERFORM public._1366_storefront_preimage_assert();
END $m1366_storefront$;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address,
       latitude, longitude, rating, total_reviews, delivery_fee, min_order,
       delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false))
   AND (type <> 'pharmacy' OR public.is_merchant_owner(id)); /* 1366 R1 */

GRANT SELECT ON public.merchant_storefront TO anon, authenticated;

-- ── 5. R2: direct merchants reads hide pharmacies ────────────────────
CREATE OR REPLACE FUNCTION public._pharmacy_merchant_staff(p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.merchant_staff ms
                  WHERE ms.merchant_id = p_merchant_id
                    AND ms.user_id = auth.uid() AND ms.is_active);
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_merchant_staff(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_merchant_staff(uuid) TO authenticated;

DROP POLICY IF EXISTS merchants_no_pharmacy_to_anon ON public.merchants;
DROP POLICY IF EXISTS merchants_no_pharmacy_to_customers ON public.merchants;
CREATE POLICY merchants_no_pharmacy_to_anon ON public.merchants
  AS RESTRICTIVE FOR SELECT TO anon
  USING (type <> 'pharmacy');
CREATE POLICY merchants_no_pharmacy_to_customers ON public.merchants
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (type <> 'pharmacy'
         OR public.is_merchant_owner(id)
         OR public._pharmacy_merchant_staff(id)
         OR public._is_owner_uid(auth.uid())
         OR public.is_admin());

-- ── 6. R4: the staff door asserts; pos_sales backstops every door ────
DO $m1366_staff$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'items required';
  END IF;$A$;
  v_insert constant text := $I$
  -- 1366 R4: medicine lines (catalog or custom) need an approved
  -- pharmacy license proof. After the replay return above (a replay
  -- is not a new sale), before the item loop prices or moves stock.
  PERFORM public._medicine_assert_lines_allowed(v_staff.merchant_id, p_items); /* 1366 */$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'));
  IF position('/* 1366 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: items-required anchor not found exactly once in staff_create_walk_in_sale - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'));
  IF position('_medicine_assert_lines_allowed' in v_def) = 0
     OR position('items required' in v_def) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for staff_create_walk_in_sale';
  END IF;
END $m1366_staff$;

CREATE OR REPLACE FUNCTION public._pos_sales_medicine_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- A replay of a sale recorded before a revoke is not a new sale:
  -- the insert is about to be absorbed by ON CONFLICT DO NOTHING,
  -- and the till must hear "duplicate", not a license refusal for a
  -- sale the server already holds (1366 R5, trigger arm). Inserts
  -- only (security HOLD on 7e48b5ae): on UPDATE the EXISTS would
  -- match the row's own key and re-open the door it guards.
  IF TG_OP = 'INSERT' AND NEW.idempotency_key IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.pos_sales s
        WHERE s.merchant_id = NEW.merchant_id
          AND s.idempotency_key = NEW.idempotency_key) THEN
    RETURN NEW;
  END IF;
  -- An UPDATE that changes neither items nor merchant writes no new
  -- sale (a touch rewrite of the same lines); a status-only UPDATE
  -- never reaches here at all (UPDATE OF below).
  IF TG_OP = 'UPDATE'
     AND NEW.merchant_id = OLD.merchant_id
     AND NEW.items IS NOT DISTINCT FROM OLD.items THEN
    RETURN NEW;
  END IF;
  -- Serialize against revoke (TOCTOU inherited from 1355): revoke
  -- takes the license row FOR UPDATE, so holding it FOR SHARE until
  -- this transaction ends makes the approved check below read the
  -- state revoke must wait behind - a sale checked before a revoke
  -- can no longer land after it. Every sale door writes pos_sales,
  -- so the trigger is the one serialization point.
  PERFORM 1 FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = NEW.merchant_id
   FOR SHARE;
  PERFORM public._medicine_assert_lines_allowed(NEW.merchant_id, NEW.items);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_sales_medicine_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS pos_sales_medicine_guard ON public.pos_sales;
CREATE TRIGGER pos_sales_medicine_guard
  BEFORE INSERT OR UPDATE OF items, merchant_id ON public.pos_sales
  FOR EACH ROW EXECUTE FUNCTION public._pos_sales_medicine_guard();

-- ── 7. R3+R5: pos sale, push and pull read the one definition ────────
DO $m1366_pos$
DECLARE
  v_def text;
  v_anchor constant text := $A$  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._medicine_name_match(v_item->>'name')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND (mp.is_medicine
                          OR public._medicine_name_match(mp.name)
                          OR public._medicine_name_match(mp.name_ar))) THEN$A$;
  v_insert constant text := $I$  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._product_is_medicine(p_merchant_id, false,
          v_item->>'name', v_item->>'name_ar', v_item->>'category') /* 1366 */
       OR public._medicine_name_match(v_item->>'label')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND public._product_is_medicine(mp.merchant_id, mp.is_medicine,
                           mp.name, mp.name_ar, mp.category)) THEN$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1366 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: pos_create_sale medicine-loop anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('_product_is_medicine' in v_def) = 0
     OR position('PHARMACY_LICENSE_REQUIRED' in v_def) = 0
     OR position('PHARMACY_LICENSE_REVOKED' in v_def) = 0
     OR position('MERCHANT_SUSPENDED' in v_def) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for pos_create_sale';
  END IF;
END $m1366_pos$;

DO $m1366_push$
DECLARE
  v_def text;
  v_a1 constant text := $A$               OR public._medicine_name_match(v_item->>'name')$A$;
  v_i1 constant text := $I$               OR public._product_is_medicine(p_merchant_id, false, v_item->>'name', v_item->>'name_ar', v_item->>'category') /* 1366 */
               OR public._medicine_name_match(v_item->>'label')$I$;
  v_a2 constant text := $A$                        AND (mp.is_medicine
                             OR public._medicine_name_match(mp.name)
                             OR public._medicine_name_match(mp.name_ar))$A$;
  v_i2 constant text := $I$                        AND public._product_is_medicine(mp.merchant_id, mp.is_medicine, mp.name, mp.name_ar, mp.category)$I$;
  v_a3 constant text := $A$        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id) THEN$A$;
  v_i3 constant text := $I$        -- 1366 R5: a replay of a sale recorded before a revoke
        -- answers duplicate at the insert below, not this refusal.
        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id)
           AND NOT EXISTS (SELECT 1 FROM public.pos_sales s
                            WHERE s.merchant_id = p_merchant_id
                              AND s.idempotency_key = v_op_id::text) THEN /* 1366 */$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1366 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1
     OR (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: cashier_sync_push anchors not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, v_a1, v_i1);
  v_def := replace(v_def, v_a2, v_i2);
  v_def := replace(v_def, v_a3, v_i3);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('_product_is_medicine' in v_def) = 0
     OR position('idempotency_key = v_op_id::text' in v_def) = 0
     OR position('PHARMACY_LICENSE_REVOKED' in v_def) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for cashier_sync_push';
  END IF;
END $m1366_push$;

DO $m1366_pull$
DECLARE
  v_def text;
  v_a1 constant text := $A$       AND (NOT p.is_medicine OR public._pharmacy_license_approved(p_merchant_id)) /* 1355 */$A$;
  v_i1 constant text := $I$       AND (NOT public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category) OR public._pharmacy_license_approved(p_merchant_id)) /* 1366 */$I$;
  v_a2 constant text := $A$       AND p.is_medicine
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$A$;
  v_i2 constant text := $I$       AND public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('/* 1366 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: cashier_sync_pull anchors not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, v_a1, v_i1);
  v_def := replace(v_def, v_a2, v_i2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('_product_is_medicine' in v_def) = 0
     OR position('pharmacy_license' in v_def) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for cashier_sync_pull';
  END IF;
END $m1366_pull$;

-- ── 8. R6: the grant code reaches the admin surfaces ─────────────────
DO $m1366_gap$
DECLARE
  v_def text;
  v_anchor constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: vocabulary anchor not found exactly once in get_admin_permissions';
  END IF;
  EXECUTE replace(v_def, v_anchor,
    $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1366 */$A$);
  IF position('PHARMACY_LICENSE_APPROVE' in
       pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for get_admin_permissions';
  END IF;
END $m1366_gap$;

DO $m1366_gpm$
DECLARE
  v_def text;
  v_anchor constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1366 aborted: vocabulary anchor not found exactly once in get_permission_matrix';
  END IF;
  EXECUTE replace(v_def, v_anchor,
    $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1366 */$A$);
  IF position('PHARMACY_LICENSE_APPROVE' in
       pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck failed for get_permission_matrix';
  END IF;
END $m1366_gpm$;

-- The vocabulary body 1355 installed by string patch, re-emitted
-- whole: same 50 codes, written so the Dart catalog pin (which
-- reads migration files) sees the live list. The pin below refuses
-- unless the live body is exactly the 477 body plus 1355's insert.
DO $m1366_valid_pin$
DECLARE
  v_src text;
  v_reverted text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._valid_permission(text)');
  IF position('/* 1366 */' in v_src) > 0 THEN
    RETURN; -- already applied
  END IF;
  v_reverted := replace(v_src,
    $I$    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1355 */
  );$I$,
    $A$    'VERIFICATION_GRANT'
  );$A$);
  IF md5(v_reverted) <> '940912d95e497282fa8844cc687ac52f' OR length(v_reverted) <> 1051 THEN
    RAISE EXCEPTION '1366 aborted: _valid_permission drifted from the 477+1355 body (md5 %, length %) - re-pin before re-emitting',
      md5(v_reverted), length(v_reverted);
  END IF;
END $m1366_valid_pin$;

CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1366: the 50-code list 1355 installed, re-emitted whole.
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE', 'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1366 */
  );
$function$;

-- ── 9. re-pin the access surfaces this file changed (471) ────────────
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
UPDATE public.cashier_policy_pins
   SET pin = public._cashier_policy_set_md5('merchants'), pinned_at = now()
 WHERE table_name = 'merchants';

-- ── 10. postcheck: the file proves what it did ───────────────────────
DO $m1366_post$
BEGIN
  IF NOT public._medicine_category_match('أدوية')
     OR NOT public._medicine_category_match('صيدلية')
     OR NOT public._medicine_category_match('Drug')
     OR public._medicine_category_match('grocery')
     OR public._medicine_category_match(NULL) THEN
    RAISE EXCEPTION '1366 postcheck: _medicine_category_match truth table is wrong';
  END IF;
  IF NOT public._product_is_medicine('00000000-0000-0000-0000-000000000000'::uuid,
       false, 'plain', 'صنف عام', 'أدوية')
     OR public._product_is_medicine('00000000-0000-0000-0000-000000000000'::uuid,
       false, 'plain', 'صنف عام', 'grocery')
     OR NOT public._product_is_medicine('00000000-0000-0000-0000-000000000000'::uuid,
       true, 'plain', 'صنف عام', 'grocery') THEN
    RAISE EXCEPTION '1366 postcheck: _product_is_medicine truth table is wrong';
  END IF;
  IF NOT public._valid_permission('PHARMACY_LICENSE_APPROVE')
     OR NOT public._owner_only_permission('PHARMACY_LICENSE_APPROVE') THEN
    RAISE EXCEPTION '1366 postcheck: PHARMACY_LICENSE_APPROVE is not valid and owner-only';
  END IF;
  IF position('PHARMACY_LICENSE_APPROVE' in
       pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'))) = 0
     OR position('PHARMACY_LICENSE_APPROVE' in
       pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck: an admin vocabulary list still misses the code (R6)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.pos_sales'::regclass
                    AND tgname = 'pos_sales_medicine_guard' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1366 postcheck: the pos_sales backstop trigger is missing (R4)';
  END IF;
  IF pg_get_triggerdef((SELECT oid FROM pg_trigger
                         WHERE tgrelid = 'public.pos_sales'::regclass
                           AND tgname = 'pos_sales_medicine_guard')) NOT LIKE '%UPDATE OF items%' THEN
    RAISE EXCEPTION '1366 postcheck: the pos_sales backstop does not fire on UPDATE (R4)';
  END IF;
  IF position('FOR SHARE' in pg_get_functiondef(
       to_regprocedure('public._pos_sales_medicine_guard()'))) = 0
     OR position('TG_OP = ''INSERT''' in pg_get_functiondef(
       to_regprocedure('public._pos_sales_medicine_guard()'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck: the pos_sales guard lost its insert-only replay scope or its license lock (R4/R5)';
  END IF;
  IF to_regprocedure('public._1366_storefront_preimage_assert()') IS NULL THEN
    RAISE EXCEPTION '1366 postcheck: the storefront pre-image pin is missing (R1)';
  END IF;
  IF pg_get_triggerdef((SELECT oid FROM pg_trigger
                         WHERE tgrelid = 'public.products'::regclass
                           AND tgname = 'products_pharmacy_license_guard')) NOT LIKE '%category%' THEN
    RAISE EXCEPTION '1366 postcheck: the products guard does not fire on category writes (R3)';
  END IF;
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'merchants'
         AND policyname IN ('merchants_no_pharmacy_to_anon',
                            'merchants_no_pharmacy_to_customers')
         AND permissive = 'RESTRICTIVE') <> 2 THEN
    RAISE EXCEPTION '1366 postcheck: the merchants restrictive policies are missing (R2)';
  END IF;
  IF pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%pharmacy%'
     OR pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%is_merchant_owner%'
     OR pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%is_demo_hidden%' THEN
    RAISE EXCEPTION '1366 postcheck: merchant_storefront lost a predicate (R1/1365)';
  END IF;
  IF (SELECT reloptions FROM pg_class
       WHERE oid = 'public.merchant_storefront'::regclass) IS NOT NULL THEN
    RAISE EXCEPTION '1366 postcheck: merchant_storefront gained reloptions; the pre-image had none (1365)';
  END IF;
  IF pg_get_viewdef('public.products_public'::regclass, true) NOT LIKE '%_product_is_medicine%' THEN
    RAISE EXCEPTION '1366 postcheck: products_public does not read the one definition (R3)';
  END IF;
  IF position('_medicine_assert_lines_allowed' in
       pg_get_functiondef(to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck: the staff door carries no medicine check (R4)';
  END IF;
  IF position('idempotency_key = v_op_id::text' in
       pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'))) = 0 THEN
    RAISE EXCEPTION '1366 postcheck: the push replay exemption is missing (R5)';
  END IF;
  IF EXISTS (SELECT 1 FROM public.products
              WHERE NOT is_medicine
                AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category)) THEN
    RAISE EXCEPTION '1366 postcheck: an unflagged medicine product remains after the backfill (R3)';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '1366 postcheck: 471 policy pin drift after the re-pin';
  END IF;
END $m1366_post$;

NOTIFY pgrst, 'reload schema';
