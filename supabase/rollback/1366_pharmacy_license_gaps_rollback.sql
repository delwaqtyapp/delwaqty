-- Rollback for 1366 (pharmacy license gaps R1-R6).
--
-- Restores the 1355 surface exactly: the flag-or-name products guard
-- (no category arm), the 1355 products policies, products_public,
-- the order-items guard, the 1365 merchant_storefront (this rollback
-- runs after 1365 in number order), the unpatched staff / pos /
-- push / pull bodies, and the 49-code admin vocabularies. The
-- _valid_permission list itself never changed (1366 re-emitted the
-- list 1355 installed), so the rollback restores 1355's written form
-- of the same list.
--
-- Two things are deliberately NOT undone:
--   * is_medicine flags the 1366 backfill set stay set. The flag is
--     canonical (1355): unflagging a medicine row would reopen it
--     to flag-only readers. The rows stay medicine, unsellable and
--     customer-invisible, exactly as 1355 left name-matched rows.
--   * pos_sales rows written while 1366 was live stay written; they
--     are sales that happened.
--
-- Pins both sides (1365 lesson): refuses unless the live objects
-- are the ones 1366 wrote, and refuses after restoring unless the
-- 1355 shapes are back. No top-level BEGIN/COMMIT. Re-runnable.

DO $rb1366_pre$
BEGIN
  IF pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%is_merchant_owner%' THEN
    RAISE EXCEPTION '1366 rollback aborted: merchant_storefront is not the 1366 definition - reconcile before rolling back';
  END IF;
  IF position('/* 1366 */' in
       pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'))) = 0 THEN
    RAISE EXCEPTION '1366 rollback aborted: cashier_sync_push does not carry the 1366 patch';
  END IF;
END $rb1366_pre$;

-- R4 backstop out first, so restored doors are never double-gated
-- by a trigger whose helpers are about to change.
DROP TRIGGER IF EXISTS pos_sales_medicine_guard ON public.pos_sales;
DROP FUNCTION IF EXISTS public._pos_sales_medicine_guard();
DROP FUNCTION IF EXISTS public._1366_storefront_preimage_assert();

-- R4 staff door: remove the assert, keep everything else.
DO $rb1366_staff$
DECLARE
  v_def text;
  v_insert constant text := $I$
  -- 1366 R4: medicine lines (catalog or custom) need an approved
  -- pharmacy license proof. After the replay return above (a replay
  -- is not a new sale), before the item loop prices or moves stock.
  PERFORM public._medicine_assert_lines_allowed(v_staff.merchant_id, p_items); /* 1366 */$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'));
  IF position('/* 1366 */' in v_def) = 0 THEN
    RETURN; -- already rolled back
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1366 rollback aborted: staff 1366 insert not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  IF position('_medicine_assert_lines_allowed' in
       pg_get_functiondef(to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'))) > 0 THEN
    RAISE EXCEPTION '1366 rollback postcheck failed for staff_create_walk_in_sale';
  END IF;
END $rb1366_staff$;

-- R3+R5 sale doors back to the 1355 loops.
DO $rb1366_pos$
DECLARE
  v_def text;
  v_new constant text := $I$  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._product_is_medicine(p_merchant_id, false,
          v_item->>'name', v_item->>'name_ar', v_item->>'category') /* 1366 */
       OR public._medicine_name_match(v_item->>'label')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND public._product_is_medicine(mp.merchant_id, mp.is_medicine,
                           mp.name, mp.name_ar, mp.category)) THEN$I$;
  v_old constant text := $A$  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._medicine_name_match(v_item->>'name')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND (mp.is_medicine
                          OR public._medicine_name_match(mp.name)
                          OR public._medicine_name_match(mp.name_ar))) THEN$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1366 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new) <> 1 THEN
    RAISE EXCEPTION '1366 rollback aborted: pos_create_sale 1366 loop not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
  IF position('_product_is_medicine' in
       pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'))) > 0 THEN
    RAISE EXCEPTION '1366 rollback postcheck failed for pos_create_sale';
  END IF;
END $rb1366_pos$;

DO $rb1366_push$
DECLARE
  v_def text;
  v_n1 constant text := $I$               OR public._product_is_medicine(p_merchant_id, false, v_item->>'name', v_item->>'name_ar', v_item->>'category') /* 1366 */
               OR public._medicine_name_match(v_item->>'label')$I$;
  v_o1 constant text := $A$               OR public._medicine_name_match(v_item->>'name')$A$;
  v_n2 constant text := $I$                        AND public._product_is_medicine(mp.merchant_id, mp.is_medicine, mp.name, mp.name_ar, mp.category)$I$;
  v_o2 constant text := $A$                        AND (mp.is_medicine
                             OR public._medicine_name_match(mp.name)
                             OR public._medicine_name_match(mp.name_ar))$A$;
  v_n3 constant text := $I$        -- 1366 R5: a replay of a sale recorded before a revoke
        -- answers duplicate at the insert below, not this refusal.
        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id)
           AND NOT EXISTS (SELECT 1 FROM public.pos_sales s
                            WHERE s.merchant_id = p_merchant_id
                              AND s.idempotency_key = v_op_id::text) THEN /* 1366 */$I$;
  v_o3 constant text := $A$        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id) THEN$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1366 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_n1, ''))) / length(v_n1) <> 1
     OR (length(v_def) - length(replace(v_def, v_n2, ''))) / length(v_n2) <> 1
     OR (length(v_def) - length(replace(v_def, v_n3, ''))) / length(v_n3) <> 1 THEN
    RAISE EXCEPTION '1366 rollback aborted: cashier_sync_push 1366 patches not found exactly once';
  END IF;
  v_def := replace(v_def, v_n1, v_o1);
  v_def := replace(v_def, v_n2, v_o2);
  v_def := replace(v_def, v_n3, v_o3);
  EXECUTE v_def;
  IF position('_product_is_medicine' in
       pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'))) > 0 THEN
    RAISE EXCEPTION '1366 rollback postcheck failed for cashier_sync_push';
  END IF;
END $rb1366_push$;

DO $rb1366_pull$
DECLARE
  v_def text;
  v_n1 constant text := $I$       AND (NOT public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category) OR public._pharmacy_license_approved(p_merchant_id)) /* 1366 */$I$;
  v_o1 constant text := $A$       AND (NOT p.is_medicine OR public._pharmacy_license_approved(p_merchant_id)) /* 1355 */$A$;
  v_n2 constant text := $I$       AND public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$I$;
  v_o2 constant text := $A$       AND p.is_medicine
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('/* 1366 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_n1, ''))) / length(v_n1) <> 1
     OR (length(v_def) - length(replace(v_def, v_n2, ''))) / length(v_n2) <> 1 THEN
    RAISE EXCEPTION '1366 rollback aborted: cashier_sync_pull 1366 patches not found exactly once';
  END IF;
  v_def := replace(v_def, v_n1, v_o1);
  v_def := replace(v_def, v_n2, v_o2);
  EXECUTE v_def;
  IF position('_product_is_medicine' in
       pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'))) > 0 THEN
    RAISE EXCEPTION '1366 rollback postcheck failed for cashier_sync_pull';
  END IF;
END $rb1366_pull$;

-- R3 readers back to flag-or-name (1355 texts).
CREATE OR REPLACE FUNCTION public._products_pharmacy_license_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF public._medicine_name_match(NEW.name)
     OR public._medicine_name_match(NEW.name_ar) THEN
    NEW.is_medicine := true;
  END IF;
  IF NEW.is_medicine
     AND NOT public._pharmacy_license_approved(NEW.merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._products_pharmacy_license_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS products_pharmacy_license_guard ON public.products;
CREATE TRIGGER products_pharmacy_license_guard
  BEFORE INSERT OR UPDATE OF is_medicine, name, name_ar, merchant_id ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_pharmacy_license_guard();

DROP POLICY IF EXISTS products_no_medicine_to_anon ON public.products;
DROP POLICY IF EXISTS products_no_medicine_to_customers ON public.products;
CREATE POLICY products_no_medicine_to_anon ON public.products
  AS RESTRICTIVE FOR SELECT TO anon
  USING (NOT is_medicine
         AND NOT public._medicine_name_match(name)
         AND NOT public._medicine_name_match(name_ar));
CREATE POLICY products_no_medicine_to_customers ON public.products
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING ((NOT is_medicine
          AND NOT public._medicine_name_match(name)
          AND NOT public._medicine_name_match(name_ar))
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
          AND (p.is_medicine
               OR public._medicine_name_match(p.name)
               OR public._medicine_name_match(p.name_ar))) THEN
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
   AND NOT p.is_medicine
   AND NOT public._medicine_name_match(p.name)
   AND NOT public._medicine_name_match(p.name_ar);

GRANT SELECT ON public.products_public TO anon, authenticated;

-- R1 back to the 1365 storefront; R2 policies and helper out.
CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address,
       latitude, longitude, rating, total_reviews, delivery_fee, min_order,
       delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'::text
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

GRANT SELECT ON public.merchant_storefront TO anon, authenticated;

DROP POLICY IF EXISTS merchants_no_pharmacy_to_anon ON public.merchants;
DROP POLICY IF EXISTS merchants_no_pharmacy_to_customers ON public.merchants;
DROP FUNCTION IF EXISTS public._pharmacy_merchant_staff(uuid);

-- R6 vocabularies back to 49; the valid list keeps its 50 codes in
-- 1355's written form (the list never changed).
DO $rb1366_vocab$
DECLARE
  v_def text;
  v_new constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1366 */$A$;
  v_old constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new) <> 1 THEN
      RAISE EXCEPTION '1366 rollback aborted: get_admin_permissions 1366 patch not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_new, v_old);
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new) <> 1 THEN
      RAISE EXCEPTION '1366 rollback aborted: get_permission_matrix 1366 patch not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_new, v_old);
  END IF;
END $rb1366_vocab$;

DO $rb1366_valid$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._valid_permission(text)');
  IF position('/* 1366 */' in v_src) = 0 THEN
    RETURN; -- already in 1355 form
  END IF;
  IF NOT public._valid_permission('PHARMACY_LICENSE_APPROVE') THEN
    RAISE EXCEPTION '1366 rollback aborted: the live list lost the code - reconcile before rolling back';
  END IF;
END $rb1366_valid$;

CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1355 */
  );
$function$;

-- Helpers out last: nothing references them after the restores.
DROP FUNCTION IF EXISTS public._medicine_assert_lines_allowed(uuid, jsonb);
DROP FUNCTION IF EXISTS public._medicine_lines_blocked(uuid, jsonb);
DROP FUNCTION IF EXISTS public._product_is_medicine(uuid, boolean, text, text, text);
DROP FUNCTION IF EXISTS public._medicine_category_match(text);

INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
UPDATE public.cashier_policy_pins
   SET pin = public._cashier_policy_set_md5('merchants'), pinned_at = now()
 WHERE table_name = 'merchants';

DO $rb1366_post$
BEGIN
  IF pg_get_viewdef('public.merchant_storefront'::regclass, true) LIKE '%pharmacy%'
     OR pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%is_demo_hidden%' THEN
    RAISE EXCEPTION '1366 rollback postcheck: merchant_storefront is not the 1365 definition';
  END IF;
  IF to_regprocedure('public._product_is_medicine(uuid,boolean,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1366 rollback postcheck: _product_is_medicine survived the rollback';
  END IF;
  IF NOT public._valid_permission('PHARMACY_LICENSE_APPROVE') THEN
    RAISE EXCEPTION '1366 rollback postcheck: the vocabulary lost the code (the list must not change)';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '1366 rollback postcheck: 471 policy pin drift after the re-pin';
  END IF;
END $rb1366_post$;

NOTIFY pgrst, 'reload schema';
