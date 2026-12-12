-- Rollback for 1355_pharmacy_license_gate.sql.
--
-- Restores the pre-1355 world: medicine creation/sale gates return to the
-- cashier-only refusal (the server stops gating, which is the pre-1355
-- state this rollback exists to restore), customer surfaces return to
-- their 726/baseline shapes, and the license tables, RPCs, guard
-- functions, triggers and products.is_medicine are removed. License
-- history rows are dropped with the tables: a rollback is an uninstall,
-- and the audit copies in activity_logs (write_audit) remain.
--
-- Order matters: anchor patches are reversed first (they call the
-- pharmacy helpers), then views and policies, then triggers, functions,
-- tables and the column. Every step is idempotent: a missing marker or
-- object means that step is already rolled back.
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

-- ── reverse anchor patches ───────────────────────────────────────────────
DO $rb_pos$
DECLARE
  v_def text;
  v_oid oid;
BEGIN
  -- Either live signature (9-arg main chain, 10-arg gap rehearsal).
  v_oid := COALESCE(
    to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'),
    to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF v_oid IS NULL THEN RETURN; END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $I$
  -- 1355: medicine lines need an approved pharmacy license. After the
  -- replay lookup (a replay is not a new sale), before pricing/stock.
  PERFORM public._pharmacy_assert_lines_allowed(p_merchant_id, p_items); /* 1355 */$I$, '');
  IF position('/* 1355 */' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '1355 rollback: pos_create_sale patch did not reverse';
  END IF;
END $rb_pos$;

DO $rb_staff$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $I$
  -- 1355: medicine lines (catalog or custom) need an approved pharmacy
  -- license. After the replay return, before the item loop.
  PERFORM public._pharmacy_assert_lines_allowed(v_staff.merchant_id, p_items); /* 1355 */$I$, '');
  IF position('/* 1355 */' in pg_get_functiondef('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1355 rollback: staff_create_walk_in_sale patch did not reverse';
  END IF;
END $rb_staff$;

DO $rb_push$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $I$
        -- 1355: medicine lines need an approved pharmacy license. A final
        -- per-op refusal (the till clears it by removing the medicine
        -- lines), before repricing or stock. A replay of a sale recorded
        -- before a revoke answers duplicate at the insert, not this.
        IF public._pharmacy_lines_blocked(p_merchant_id, v_op -> 'payload' -> 'items')
           AND NOT EXISTS (SELECT 1 FROM public.pos_sales s
                            WHERE s.merchant_id = p_merchant_id
                              AND s.idempotency_key = v_op_id::text) THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'PHARMACY_LICENSE_REQUIRED:بيع الأدوية يحتاج ترخيص صيدلية معتمد');
          CONTINUE;
        END IF; /* 1355 */$I$, '');
  IF position('/* 1355 */' in pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1355 rollback: cashier_sync_push patch did not reverse';
  END IF;
END $rb_push$;

DO $rb_pull$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  v_def := replace(v_def, $I$
  v_pharm_ok boolean := false; /* 1355 */
  v_pharm_status text := 'none';
  v_pharm_expires date;
  v_pharm_reason text;$I$, '');
  v_def := replace(v_def, $I$

  -- 1355: the till gates medicine on this stamped state (approved flag is
  -- the fail-closed guard itself, not the raw status).
  v_pharm_ok := public._pharmacy_license_approved(p_merchant_id);
  SELECT l.status, l.expires_at, l.decision_reason
    INTO v_pharm_status, v_pharm_expires, v_pharm_reason
    FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id;
  v_pharm_status := coalesce(v_pharm_status, 'none');$I$, '');
  v_def := replace(v_def, $A$           p.stock_quantity, p.image_url, p.sku, p.is_medicine,$A$,
                         $A$           p.stock_quantity, p.image_url, p.sku,$A$);
  v_def := replace(v_def, $I$
       AND (v_pharm_ok OR NOT public._pharmacy_product_is_medicine(
              p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category))$I$, '');
  v_def := replace(v_def, $I$
    UNION ALL
    -- 1355: without approval every medicine product is reported removed
    -- on every pull, boundary or not: a revoke does not touch the
    -- product row, so a boundary-filtered removal would never arrive.
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT v_pharm_ok
       AND public._pharmacy_product_is_medicine(
             p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)$I$, '');
  v_def := replace(v_def, $A$'barcode', barcode, 'is_medicine', is_medicine, 'updated_at', updated_at$A$,
                         $A$'barcode', barcode, 'updated_at', updated_at$A$);
  v_def := replace(v_def, $I$
    'pharmacy_license', jsonb_build_object(
        'status', v_pharm_status, 'approved', v_pharm_ok,
        'expires_at', v_pharm_expires, 'decision_reason', v_pharm_reason),$I$, '');
  EXECUTE v_def;
  IF position('/* 1355 */' in pg_get_functiondef('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1355 rollback: cashier_sync_pull patch did not reverse';
  END IF;
END $rb_pull$;

DO $rb_nearby$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.nearby_merchants(numeric,numeric,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $I$
         AND v.type <> 'pharmacy' /* 1355 */$I$, '');
END $rb_nearby$;

DO $rb_searchp$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.search_products_ar(text,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $A$    FROM products p
   WHERE NOT public._pharmacy_product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
     AND NOT EXISTS (SELECT 1 FROM public.merchants m1355 WHERE m1355.id = p.merchant_id AND m1355.type = 'pharmacy') /* 1355 */
     AND ($A$, $A$    FROM products p
   WHERE
     ($A$);
END $rb_searchp$;

DO $rb_searchm$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.search_merchants_ar(text,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $A$    FROM merchants m
   WHERE m.type <> 'pharmacy' /* 1355 */
     AND ($A$, $A$    FROM merchants m
   WHERE
     ($A$);
END $rb_searchm$;

DO $rb_order$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $I$

  -- 1355: medicine never sells to customer-app orders while the company
  -- is unregistered, and a pharmacy merchant is not customer-orderable
  -- at all. An approved license opens the cashier only.
  if v_merchant.type = 'pharmacy' then
    raise exception 'MEDICINE_NOT_AVAILABLE';
  end if;
  if p_items is not null and jsonb_typeof(p_items) = 'array' then
    if exists (select 1 from jsonb_array_elements(p_items) e
       join public.products pr
         on pr.id = (e ->> 'product_id')::uuid
      where e ->> 'product_id' ~ '^[0-9a-fA-F-]{36}$'
        and pr.merchant_id = p_merchant_id
        and public._pharmacy_product_is_medicine(
              pr.merchant_id, pr.is_medicine, pr.name, pr.name_ar, pr.category)) then
      raise exception 'MEDICINE_NOT_AVAILABLE';
    end if;
  end if; /* 1355 */$I$, '');
  IF position('/* 1355 */' in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1355 rollback: create_order patch did not reverse';
  END IF;
END $rb_order$;

DO $rb_gap$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure);
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1355 */$A$,
                         $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$);
END $rb_gap$;

DO $rb_gpm$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.get_permission_matrix()'::regprocedure);
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) = 0 THEN RETURN; END IF;
  EXECUTE replace(v_def, $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1355 */$A$,
                         $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$);
END $rb_gpm$;

-- ── restore permission vocabulary pre-images ─────────────────────────────
CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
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
    'VERIFICATION_GRANT'
  );
$function$;

CREATE OR REPLACE FUNCTION public._owner_only_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT NOT public._delegable_permission(p_permission); -- 603
$function$;
REVOKE ALL ON FUNCTION public._owner_only_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._owner_only_permission(text) TO service_role;

DELETE FROM public.admin_permission_grants WHERE permission = 'PHARMACY_LICENSE_APPROVE';

-- ── restore customer views ───────────────────────────────────────────────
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
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address,
       latitude, longitude, rating, total_reviews, delivery_fee, min_order,
       delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active';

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
GRANT SELECT ON public.products_public TO anon, authenticated;
COMMENT ON VIEW public.products_public IS
  '704: + base_unit_kind, min_money_amount, selling_units (active rows only). Same active-merchants-only rule as 449.';

-- ── drop policies, triggers, functions, tables, column ───────────────────
DROP POLICY IF EXISTS products_pharmacy_customer_guard ON public.products;
DROP POLICY IF EXISTS merchants_pharmacy_customer_guard ON public.merchants;
DROP POLICY IF EXISTS merchant_pharmacy_licenses_select ON public.merchant_pharmacy_licenses;
DROP POLICY IF EXISTS merchant_pharmacy_license_events_select ON public.merchant_pharmacy_license_events;

REVOKE EXECUTE ON FUNCTION public._is_owner_uid(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public._is_active_admin_uid(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.is_merchant_owner(uuid) FROM anon;

DROP TRIGGER IF EXISTS trg_products_pharmacy_license_guard ON public.products;
DROP TRIGGER IF EXISTS trg_pos_sales_pharmacy_license_guard ON public.pos_sales;
DROP TRIGGER IF EXISTS trg_pharmacy_license_events_append_only ON public.merchant_pharmacy_license_events;
DROP TRIGGER IF EXISTS trg_pharmacy_license_events_no_truncate ON public.merchant_pharmacy_license_events;

DROP FUNCTION IF EXISTS public.submit_pharmacy_license(uuid, text, text);
DROP FUNCTION IF EXISTS public.decide_pharmacy_license(uuid, boolean, text, date);
DROP FUNCTION IF EXISTS public.revoke_pharmacy_license(uuid, text);
DROP FUNCTION IF EXISTS public._pharmacy_license_decider(uuid);
DROP FUNCTION IF EXISTS public._pharmacy_merchant_owner_is(uuid);
DROP FUNCTION IF EXISTS public._pos_sales_pharmacy_license_guard();
DROP FUNCTION IF EXISTS public._products_pharmacy_license_guard();
DROP FUNCTION IF EXISTS public._pharmacy_assert_lines_allowed(uuid, jsonb);
DROP FUNCTION IF EXISTS public._pharmacy_lines_blocked(uuid, jsonb);
DROP FUNCTION IF EXISTS public._pharmacy_license_approved(uuid);
DROP FUNCTION IF EXISTS public._pharmacy_product_is_medicine(uuid, boolean, text, text, text);
DROP FUNCTION IF EXISTS public._pharmacy_medicine_category(text);
DROP FUNCTION IF EXISTS public._pharmacy_medicine_name(text);
DROP FUNCTION IF EXISTS public._pharmacy_normalize(text);
DROP FUNCTION IF EXISTS public._pharmacy_license_events_append_only();

DROP TABLE IF EXISTS public.merchant_pharmacy_license_events;
DROP TABLE IF EXISTS public.merchant_pharmacy_licenses;

ALTER TABLE public.products DROP COLUMN IF EXISTS is_medicine;

-- Re-pin the 471 snapshots the uninstall changed (policies and the
-- is_medicine column are gone again).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
UPDATE public.cashier_policy_pins
   SET pin = public._cashier_policy_set_md5('merchants'), pinned_at = now()
 WHERE table_name = 'merchants';
