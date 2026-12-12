-- 1355: pharmacy license gate (server, fail-closed). Founder decision
-- 2026-12-12 11:27 EET: a licensed pharmacy may use the cashier before
-- company registration, with license proof approved on the platform.
-- Medicine sales in the customer apps stay off; this file never opens them.
--
-- Number: 1355 by the recorded procedure (CONTRIBUTING "Migration
-- numbers", read live 2026-12-12): highest on master a587015e is 1354;
-- 1357, 1360-1365, 1367 and 1370 are claimed by open PRs (1353's full
-- 743-PR scan at 01:50 EET and a live scan of the 100 most recent open
-- PRs at ~11:45 EET agree); 1355 is the next free. Provisional until
-- merge, as the procedure states; the merge-time allocator settles it.
--
-- What this installs:
--   * merchant_pharmacy_licenses (one row per merchant; states
--     none/submitted/approved/revoked; rejection is submitted -> none with
--     a mandatory reason) + merchant_pharmacy_license_events (append-only
--     history). Writes only through the three RPCs below; RLS denies
--     direct writes.
--   * _pharmacy_license_approved(merchant): fail-closed guard. True only
--     for an approved, unexpired license on a pharmacy-type merchant that
--     is not suspended/rejected. Missing row, NULL and every other state
--     are false.
--   * PHARMACY_LICENSE_APPROVE in _valid_permission and (explicitly) in
--     _owner_only_permission: the platform owner alone grants or revokes
--     it (1353 gate). A decision needs _is_owner_uid OR an explicit
--     admin_permission_grants row for the code covering the merchant's
--     region under admin_has_row_permission rules; the default matrix
--     never counts. A delegate never decides on a shop they own.
--   * products.is_medicine + a products trigger and a pos_sales trigger
--     carrying the server mirror of the cashier's MedicineGate name and
--     category rules (strong terms + Arabic normalization). Creating or
--     selling medicine without an approved license refuses
--     PHARMACY_LICENSE_REQUIRED, atomically. Returns and voids of sales
--     made while approved stay allowed (negative-qty lines and voids are
--     not new sales).
--   * Sale-path checks inside pos_create_sale, staff_create_walk_in_sale
--     and cashier_sync_push (per-op final refusal), with the pos_sales
--     trigger as the backstop for every other insert path.
--   * cashier_sync_pull carries pharmacy_license {status, approved,
--     expires_at, decision_reason} and is_medicine per product; without
--     approval medicine products leave the shelf list and are reported
--     removed on every pull.
--   * Customer surface stays closed in every state: restrictive SELECT
--     policies hide medicine products and pharmacy merchants from
--     customer/anon reads, merchants_public, merchant_storefront and
--     products_public drop pharmacies/medicine (product_images_public
--     inherits via products_public), nearby_merchants and the Arabic
--     searches exclude them (the searches are service_role-only since
--     588; their bodies exclude regardless), and create_order refuses
--     pharmacy merchants and medicine lines with
--     MEDICINE_NOT_AVAILABLE.
--
-- Sale paths enumerated (each gated, each tested): pos_create_sale,
-- staff_create_walk_in_sale, cashier_sync_push 'sale' op, and the
-- pos_sales insert trigger behind all of them. The push 'insurance_sale'
-- op carries no lines; it records shares against a sale the 'sale' op
-- already gated. cashier_return_sale writes pos_return_lines against an
-- existing sale and stays open by design (returns correct money/stock).
-- Customer order paths: create_order (create_order_idempotent delegates
-- to it since 221); direct orders/order_items inserts have no INSERT
-- policy.
--
-- The system does not verify a license with any government registry; the
-- approval is a recorded human decision by the owner or an explicitly
-- granted delegate. The proof document is stored as a storage path under
-- the merchant's own folder; bucket policies for the upload itself land
-- with the provider/admin screens (PR-3) - submit validates the path
-- shape only. [مش متحقق: bucket provider-documents policies]
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: rollback/1355_pharmacy_license_gate_rollback.sql.

-- ── 0. preconditions: refuse on drift before any mutation ────────────────
DO $pre1355$
BEGIN
  IF to_regclass('public.merchants') IS NULL
     OR to_regclass('public.products') IS NULL
     OR to_regclass('public.pos_sales') IS NULL
     OR to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('public.merchant_staff') IS NULL
     OR to_regclass('public.merchants_public') IS NULL
     OR to_regclass('public.merchant_storefront') IS NULL THEN
    RAISE EXCEPTION '1355 aborted: a required table or view is missing';
  END IF;
  DECLARE
    v_sig text;
  BEGIN
    FOREACH v_sig IN ARRAY ARRAY[
      'public._valid_permission(text)',
      'public._owner_only_permission(text)',
      'public._delegable_permission(text)',
      'public._is_owner_uid(uuid)',
      'public._is_active_admin_uid(uuid)',
      'public._merchant_region_id(uuid)',
      'public._region_within(uuid,uuid)',
      'public.admin_has_row_permission(text,uuid,uuid)',
      'public._num_or_null(text)',
      'public.is_merchant_owner(uuid)',
      'public.write_audit(text,text,text,jsonb)',
      'public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)',
      'public.cashier_sync_push(uuid,jsonb,uuid,text)',
      'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)',
      'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)',
      'public.nearby_merchants(numeric,numeric,integer)',
      'public.search_products_ar(text,integer)',
      'public.search_merchants_ar(text,integer)',
      'public.get_admin_permissions(uuid)',
      'public.get_permission_matrix()'
    ] LOOP
      IF to_regprocedure(v_sig) IS NULL THEN
        RAISE EXCEPTION '1355 aborted: required function % is missing (live: %) - reconcile drift before applying',
          v_sig,
          (SELECT string_agg(p.oid::regprocedure::text, ' | ')
             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public'
              AND p.proname = split_part(split_part(v_sig, '(', 1), '.', 2));
      END IF;
    END LOOP;
    -- pos_create_sale exists in two signatures: the 9-arg 945 body the
    -- main chain ends on, and the 10-arg 985/1000 body the returns-gap
    -- rehearsal ends on. Either is patchable (same EMPTY_CART anchor);
    -- neither is drift this file can reconcile.
    IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)') IS NULL
       AND to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NULL THEN
      RAISE EXCEPTION '1355 aborted: pos_create_sale is missing in both known signatures (live: %) - reconcile drift before applying',
        (SELECT string_agg(p.oid::regprocedure::text, ' | ')
           FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'pos_create_sale');
    END IF;
  END;
END $pre1355$;

-- ── 1. license state + append-only history ───────────────────────────────
CREATE TABLE IF NOT EXISTS public.merchant_pharmacy_licenses (
  merchant_id uuid PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'none'
    CHECK (status IN ('none', 'submitted', 'approved', 'revoked')),
  license_number text,
  document_path text,
  submitted_by uuid,
  submitted_at timestamptz,
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text,
  expires_at date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.merchant_pharmacy_licenses IS
  '1355: pharmacy license proof state per merchant. none = no proof or a rejected proof (reason in decision_reason); submitted = proof awaiting decision; approved = gate open for the cashier only; revoked = approval withdrawn. Writes only via submit/decide/revoke RPCs.';

CREATE TABLE IF NOT EXISTS public.merchant_pharmacy_license_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  from_status text NOT NULL,
  to_status text NOT NULL,
  actor_id uuid,
  reason text,
  document_path text,
  license_number text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_pharmacy_license_events_merchant_idx
  ON public.merchant_pharmacy_license_events(merchant_id, created_at);
COMMENT ON TABLE public.merchant_pharmacy_license_events IS
  '1355: append-only history of pharmacy license transitions (from/to/actor/time/reason/document). UPDATE, DELETE and TRUNCATE are refused by trigger for every role.';

CREATE OR REPLACE FUNCTION public._pharmacy_license_events_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'merchant_pharmacy_license_events is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_events_append_only() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_pharmacy_license_events_append_only ON public.merchant_pharmacy_license_events;
CREATE TRIGGER trg_pharmacy_license_events_append_only
  BEFORE UPDATE OR DELETE ON public.merchant_pharmacy_license_events
  FOR EACH ROW EXECUTE FUNCTION public._pharmacy_license_events_append_only();
DROP TRIGGER IF EXISTS trg_pharmacy_license_events_no_truncate ON public.merchant_pharmacy_license_events;
CREATE TRIGGER trg_pharmacy_license_events_no_truncate
  BEFORE TRUNCATE ON public.merchant_pharmacy_license_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._pharmacy_license_events_append_only();

ALTER TABLE public.merchant_pharmacy_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_pharmacy_license_events ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.merchant_pharmacy_licenses FROM PUBLIC, anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.merchant_pharmacy_license_events FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_pharmacy_licenses TO authenticated;
GRANT SELECT ON public.merchant_pharmacy_license_events TO authenticated;

-- ── 2. products.is_medicine ──────────────────────────────────────────────
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS is_medicine boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.products.is_medicine IS
  '1355: server medicine flag. Set explicitly or by the pharmacy guard trigger when the name/category declares medicine. Customer reads exclude it in every license state.';

-- ── 3. medicine definition: server mirror of MedicineGate ───────────────
CREATE OR REPLACE FUNCTION public._pharmacy_normalize(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- Same fold as MedicineGate.Normalize: أإآٱ -> ا, ة -> ه, ى -> ي,
  -- diacritics (U+064B-U+065F, U+0670) and tatweel (U+0640) dropped,
  -- Latin lowered.
  SELECT translate(
           translate(lower(btrim(coalesce(p_text, ''))),
                     'أإآٱةى', 'ااااهي'),
           'ًٌٍَُِّْٰٕٖٜٟٓٔٗ٘ٙٚٛٝٞـ', '');
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_normalize(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_medicine_name(p_text text)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_text text := public._pharmacy_normalize(p_text);
  v_word text;
BEGIN
  IF v_text = '' THEN
    RETURN false;
  END IF;
  -- Strong terms only, exactly MedicineGate.Terms (already normalized):
  -- words that name the thing itself, not dosage forms a grocery carries.
  IF v_text LIKE '%دواء%' OR v_text LIKE '%ادويه%' OR v_text LIKE '%روشته%'
     OR v_text LIKE '%صيدليه%' OR v_text LIKE '%مضاد حيوي%' OR v_text LIKE '%برشام%'
     OR v_text LIKE '%medicine%' OR v_text LIKE '%prescription%'
     OR v_text LIKE '%pharmacy%' OR v_text LIKE '%antibiotic%' THEN
    RETURN true;
  END IF;
  -- Colloquial دوا as a whole word only (دوار الشمس is grocery).
  FOREACH v_word IN ARRAY regexp_split_to_array(v_text, '[\s\-_/().,]+') LOOP
    IF v_word IN ('دوا', 'الدوا') THEN
      RETURN true;
    END IF;
  END LOOP;
  RETURN false;
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_medicine_name(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_medicine_name(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public._pharmacy_medicine_category(p_category text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- ProductCreator.IsMedicineCategory, mirrored: category text that names
  -- medicine in either language, after the same normalization.
  SELECT CASE WHEN btrim(coalesce(p_category, '')) = '' THEN false
    ELSE public._pharmacy_normalize(p_category) LIKE '%صيدل%'
      OR public._pharmacy_normalize(p_category) LIKE '%ادويه%'
      OR public._pharmacy_normalize(p_category) LIKE '%دواء%'
      OR public._pharmacy_normalize(p_category) LIKE '%روشته%'
      OR public._pharmacy_normalize(p_category) LIKE '%pharmacy%'
      OR public._pharmacy_normalize(p_category) LIKE '%medicine%'
      OR public._pharmacy_normalize(p_category) LIKE '%drug%'
  END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_medicine_category(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_product_is_medicine(
  p_merchant_id uuid, p_is_medicine boolean, p_name text, p_name_ar text, p_category text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text;
BEGIN
  IF coalesce(p_is_medicine, false) THEN
    RETURN true;
  END IF;
  IF public._pharmacy_medicine_name(p_name)
     OR public._pharmacy_medicine_name(p_name_ar) THEN
    RETURN true;
  END IF;
  IF NOT public._pharmacy_medicine_category(p_category) THEN
    RETURN false;
  END IF;
  -- 721 fills an empty category from the merchant type, so a pharmacy's
  -- grocery carries category 'pharmacy' without anyone declaring medicine.
  -- The auto-fill value is not a medicine signal; an explicit medicine
  -- category ('أدوية', 'drug', ...) still is.
  SELECT m.type INTO v_type FROM public.merchants m WHERE m.id = p_merchant_id;
  IF lower(btrim(coalesce(p_category, ''))) = lower(coalesce(v_type, '')) THEN
    RETURN false;
  END IF;
  IF coalesce(v_type, '') = 'food'
     AND lower(btrim(coalesce(p_category, ''))) = 'restaurant' THEN
    RETURN false;
  END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_product_is_medicine(uuid, boolean, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._pharmacy_product_is_medicine(uuid, boolean, text, text, text) TO anon, authenticated, service_role;

-- ── 4. the fail-closed guard ─────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._pharmacy_license_approved(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1355: false on a missing row, a NULL merchant, an expired approval, a
  -- type flip away from pharmacy, and a suspended/rejected merchant. The
  -- COALESCE wraps the subquery so no NULL can leak into an IF NOT guard
  -- (the 1353 lesson).
  SELECT COALESCE((
    SELECT l.status = 'approved'
       AND (l.expires_at IS NULL OR l.expires_at >= CURRENT_DATE)
       AND m.type = 'pharmacy'
       AND m.status NOT IN ('suspended', 'rejected')
      FROM public.merchant_pharmacy_licenses l
      JOIN public.merchants m ON m.id = l.merchant_id
     WHERE l.merchant_id = p_merchant_id), false);
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_approved(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_approved(uuid) TO authenticated, service_role;

-- ── 5. sale-line gate shared by every sale path ──────────────────────────
CREATE OR REPLACE FUNCTION public._pharmacy_lines_blocked(p_merchant_id uuid, p_items jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_item jsonb;
  v_qty numeric;
  v_prod text;
  v_product public.products%ROWTYPE;
BEGIN
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RETURN false;
  END IF;
  IF public._pharmacy_license_approved(p_merchant_id) THEN
    RETURN false;
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    -- Returns (qty <= 0) correct a sale made while approved; they are not
    -- new sales and stay allowed after a revoke.
    v_qty := COALESCE(public._num_or_null(v_item ->> 'qty'),
                      public._num_or_null(v_item ->> 'quantity'), 1);
    IF v_qty <= 0 THEN
      CONTINUE;
    END IF;
    -- A drug-catalog line is medicine by construction.
    IF NULLIF(v_item ->> 'drug_catalog_id', '') IS NOT NULL THEN
      RETURN true;
    END IF;
    IF coalesce(v_item ->> 'is_medicine', '') IN ('true', 't', '1')
       OR coalesce(v_item ->> 'declared_medicine', '') IN ('true', 't', '1')
       OR coalesce(v_item ->> 'declaredMedicine', '') IN ('true', 't', '1') THEN
      RETURN true;
    END IF;
    -- The server re-derives medicine from the product row; a client flag
    -- saying "not medicine" never hides a medicine product.
    v_prod := NULLIF(v_item ->> 'product_id', '');
    IF v_prod IS NOT NULL AND v_prod ~ '^[0-9a-fA-F-]{36}$' THEN
      SELECT * INTO v_product FROM public.products
       WHERE id = v_prod::uuid AND merchant_id = p_merchant_id;
      IF FOUND AND public._pharmacy_product_is_medicine(
           v_product.merchant_id, v_product.is_medicine,
           v_product.name, v_product.name_ar, v_product.category) THEN
        RETURN true;
      END IF;
    END IF;
    IF public._pharmacy_medicine_name(v_item ->> 'name')
       OR public._pharmacy_medicine_name(v_item ->> 'name_ar')
       OR public._pharmacy_medicine_name(v_item ->> 'label') THEN
      RETURN true;
    END IF;
  END LOOP;
  RETURN false;
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_lines_blocked(uuid, jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_assert_lines_allowed(p_merchant_id uuid, p_items jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF public._pharmacy_lines_blocked(p_merchant_id, p_items) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_assert_lines_allowed(uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- ── 6. triggers: product creation and every pos_sales insert ─────────────
CREATE OR REPLACE FUNCTION public._products_pharmacy_license_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF public._pharmacy_product_is_medicine(
       NEW.merchant_id, NEW.is_medicine, NEW.name, NEW.name_ar, NEW.category) THEN
    IF NOT public._pharmacy_license_approved(NEW.merchant_id) THEN
      RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
    END IF;
    -- The flag becomes canonical: a medicine by name/category is flagged,
    -- so every later reader can trust is_medicine alone.
    NEW.is_medicine := true;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._products_pharmacy_license_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_products_pharmacy_license_guard ON public.products;
CREATE TRIGGER trg_products_pharmacy_license_guard
  BEFORE INSERT OR UPDATE OF is_medicine, name, name_ar, category, merchant_id
  ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_pharmacy_license_guard();

CREATE OR REPLACE FUNCTION public._pos_sales_pharmacy_license_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- A replay of a sale recorded before a revoke is not a new sale: the
  -- insert is about to be absorbed by ON CONFLICT DO NOTHING, and the
  -- till must hear "duplicate", not a license refusal for a sale the
  -- server already holds.
  IF NEW.idempotency_key IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.pos_sales s
     WHERE s.merchant_id = NEW.merchant_id
       AND s.idempotency_key = NEW.idempotency_key) THEN
    RETURN NEW;
  END IF;
  PERFORM public._pharmacy_assert_lines_allowed(NEW.merchant_id, NEW.items);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_sales_pharmacy_license_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_pos_sales_pharmacy_license_guard ON public.pos_sales;
CREATE TRIGGER trg_pos_sales_pharmacy_license_guard
  BEFORE INSERT ON public.pos_sales
  FOR EACH ROW EXECUTE FUNCTION public._pos_sales_pharmacy_license_guard();

-- ── 7. permission code PHARMACY_LICENSE_APPROVE ───────────────────────────
DO $m1355_valid$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._valid_permission(text)'::regprocedure;
  IF position('PHARMACY_LICENSE_APPROVE' in v_src) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF md5(v_src) <> '940912d95e497282fa8844cc687ac52f' THEN
    RAISE EXCEPTION '1355 aborted: _valid_permission prosrc drifted from the 477 body (md5 %), re-pin before replacing', md5(v_src);
  END IF;
END $m1355_valid$;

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
    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE'
  );
$function$;

DO $m1355_owneronly$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._owner_only_permission(text)'::regprocedure;
  IF position('PHARMACY_LICENSE_APPROVE' in v_src) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF position('_delegable_permission' in v_src) = 0 THEN
    RAISE EXCEPTION '1355 aborted: _owner_only_permission is not the 603 allowlist body, re-pin before replacing';
  END IF;
END $m1355_owneronly$;

CREATE OR REPLACE FUNCTION public._owner_only_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1355: PHARMACY_LICENSE_APPROVE is owner-only explicitly, on top of the
  -- 603 allowlist inversion (not delegable = owner-only), so a future
  -- delegable-list edit cannot quietly make license approval delegable.
  SELECT p_permission = 'PHARMACY_LICENSE_APPROVE'
      OR NOT public._delegable_permission(p_permission); -- 603 + 1355
$function$;
REVOKE ALL ON FUNCTION public._owner_only_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._owner_only_permission(text) TO service_role;

-- display lists follow the vocabulary (owner matrix + effective set)
DO $m1355_gap$
DECLARE
  v_def text;
  v_anchor constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$;
BEGIN
  v_def := pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure);
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: vocabulary anchor not found exactly once in get_admin_permissions';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1355 */$A$);
  IF position('PHARMACY_LICENSE_APPROVE' in pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for get_admin_permissions';
  END IF;
END $m1355_gap$;

DO $m1355_gpm$
DECLARE
  v_def text;
  v_anchor constant text := $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'$A$;
BEGIN
  v_def := pg_get_functiondef('public.get_permission_matrix()'::regprocedure);
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: vocabulary anchor not found exactly once in get_permission_matrix';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT','PHARMACY_LICENSE_APPROVE' /* 1355 */$A$);
  IF position('PHARMACY_LICENSE_APPROVE' in pg_get_functiondef('public.get_permission_matrix()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for get_permission_matrix';
  END IF;
END $m1355_gpm$;

-- ── 8. who may decide: owner, or explicit grant in region scope ──────────
CREATE OR REPLACE FUNCTION public._pharmacy_license_decider(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_region uuid;
BEGIN
  IF v_actor IS NULL OR p_merchant_id IS NULL THEN
    RETURN false;
  END IF;
  IF public._is_owner_uid(v_actor) THEN
    RETURN true;
  END IF;
  IF NOT public._is_active_admin_uid(v_actor) THEN
    RETURN false;
  END IF;
  v_region := public._merchant_region_id(p_merchant_id);
  -- The explicit grant is the only source (658 precedent): a default
  -- matrix entry never authorizes a license decision. A region-scoped
  -- grant covers only merchants whose region resolves inside it; an
  -- unresolved merchant region needs an unscoped (platform-wide) grant.
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = v_actor
       AND g.permission = 'PHARMACY_LICENSE_APPROVE'
       AND (g.region_id IS NULL
            OR (v_region IS NOT NULL AND public._region_within(g.region_id, v_region)))
  ) THEN
    RETURN false;
  END IF;
  RETURN public.admin_has_row_permission('PHARMACY_LICENSE_APPROVE', v_region);
END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_decider(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_decider(uuid) TO authenticated, service_role;

-- Strict shop-owner check for the read policies: a policy subquery on
-- merchants runs as the caller, and 556 grants authenticated SELECT(id)
-- only there, so the EXISTS form raises 42501 instead of refusing.
CREATE OR REPLACE FUNCTION public._pharmacy_merchant_owner_is(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
  );
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_merchant_owner_is(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_merchant_owner_is(uuid) TO authenticated, service_role;

-- read scoping: the shop owner, the platform owner and deciders
DROP POLICY IF EXISTS merchant_pharmacy_licenses_select ON public.merchant_pharmacy_licenses;
CREATE POLICY merchant_pharmacy_licenses_select ON public.merchant_pharmacy_licenses
  FOR SELECT TO authenticated
  USING (
    public._pharmacy_merchant_owner_is(merchant_id)
    OR public._pharmacy_license_decider(merchant_id)
  );
DROP POLICY IF EXISTS merchant_pharmacy_license_events_select ON public.merchant_pharmacy_license_events;
CREATE POLICY merchant_pharmacy_license_events_select ON public.merchant_pharmacy_license_events
  FOR SELECT TO authenticated
  USING (
    public._pharmacy_merchant_owner_is(merchant_id)
    OR public._pharmacy_license_decider(merchant_id)
  );

-- ── 9. RPCs: submit / decide / revoke (the only write paths) ─────────────
CREATE OR REPLACE FUNCTION public.submit_pharmacy_license(
  p_merchant_id uuid, p_license_number text, p_document_path text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_from text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  -- The shop owner alone submits proof; staff never do.
  IF v_merchant.owner_user_id IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  IF char_length(btrim(coalesce(p_license_number, ''))) < 3 THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_INVALID';
  END IF;
  -- The proof lives under the merchant's own storage folder; a path
  -- naming another shop (or escaping with ..) is not this shop's proof.
  IF p_document_path IS NULL
     OR position(p_merchant_id::text || '/' in p_document_path) <> 1
     OR position('..' in p_document_path) > 0
     OR char_length(p_document_path) <= char_length(p_merchant_id::text) + 1 THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_DOCUMENT_INVALID';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('pharmacy_license:' || p_merchant_id::text));
  SELECT status INTO v_from FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = p_merchant_id FOR UPDATE;
  v_from := coalesce(v_from, 'none');
  INSERT INTO public.merchant_pharmacy_licenses AS l
    (merchant_id, status, license_number, document_path, submitted_by, submitted_at, updated_at)
  VALUES (p_merchant_id, 'submitted', btrim(p_license_number), p_document_path, v_uid, now(), now())
  ON CONFLICT (merchant_id) DO UPDATE
    SET status = 'submitted',
        license_number = EXCLUDED.license_number,
        document_path = EXCLUDED.document_path,
        submitted_by = EXCLUDED.submitted_by,
        submitted_at = EXCLUDED.submitted_at,
        updated_at = now();
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, document_path, license_number)
  VALUES (p_merchant_id, v_from, 'submitted', v_uid, p_document_path, btrim(p_license_number));
  PERFORM public.write_audit('PHARMACY_LICENSE_SUBMITTED', 'merchant_pharmacy_licenses',
    p_merchant_id::text, jsonb_build_object('license_number', btrim(p_license_number),
      'document_path', p_document_path, 'from_status', v_from));
  RETURN jsonb_build_object('ok', true, 'status', 'submitted', 'merchant_id', p_merchant_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.submit_pharmacy_license(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_pharmacy_license(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.decide_pharmacy_license(
  p_merchant_id uuid, p_approve boolean, p_reason text, p_expires_at date DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_status text;
  v_to text;
BEGIN
  IF v_uid IS NULL OR NOT public._pharmacy_license_decider(p_merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  -- Conflict guard: a delegate never decides on a shop they own. The
  -- platform owner is the authority the delegation comes from.
  IF NOT public._is_owner_uid(v_uid) AND v_merchant.owner_user_id = v_uid THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('pharmacy_license:' || p_merchant_id::text));
  SELECT status INTO v_status FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = p_merchant_id FOR UPDATE;
  IF v_status IS DISTINCT FROM 'submitted' THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_NOT_SUBMITTED';
  END IF;
  IF p_approve THEN
    v_to := 'approved';
    UPDATE public.merchant_pharmacy_licenses
       SET status = 'approved', decided_by = v_uid, decided_at = now(),
           decision_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
           expires_at = p_expires_at, updated_at = now()
     WHERE merchant_id = p_merchant_id;
    -- The type is storage for the cashier; the license state is the gate.
    UPDATE public.merchants SET type = 'pharmacy', updated_at = now()
     WHERE id = p_merchant_id AND type <> 'pharmacy';
  ELSE
    IF char_length(btrim(coalesce(p_reason, ''))) < 3 THEN
      RAISE EXCEPTION 'PHARMACY_LICENSE_REASON_REQUIRED';
    END IF;
    v_to := 'none';
    UPDATE public.merchant_pharmacy_licenses
       SET status = 'none', decided_by = v_uid, decided_at = now(),
           decision_reason = btrim(p_reason), expires_at = NULL, updated_at = now()
     WHERE merchant_id = p_merchant_id;
  END IF;
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, reason)
  VALUES (p_merchant_id, 'submitted', v_to, v_uid, NULLIF(btrim(coalesce(p_reason, '')), ''));
  PERFORM public.write_audit(
    CASE WHEN p_approve THEN 'PHARMACY_LICENSE_APPROVED' ELSE 'PHARMACY_LICENSE_REJECTED' END,
    'merchant_pharmacy_licenses', p_merchant_id::text,
    jsonb_build_object('reason', NULLIF(btrim(coalesce(p_reason, '')), ''),
      'expires_at', p_expires_at));
  RETURN jsonb_build_object('ok', true, 'status', v_to, 'merchant_id', p_merchant_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.revoke_pharmacy_license(
  p_merchant_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_status text;
BEGIN
  IF v_uid IS NULL OR NOT public._pharmacy_license_decider(p_merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF NOT public._is_owner_uid(v_uid) AND v_merchant.owner_user_id = v_uid THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_FORBIDDEN';
  END IF;
  IF char_length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REASON_REQUIRED';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('pharmacy_license:' || p_merchant_id::text));
  SELECT status INTO v_status FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = p_merchant_id FOR UPDATE;
  IF v_status IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_NOT_APPROVED';
  END IF;
  UPDATE public.merchant_pharmacy_licenses
     SET status = 'revoked', decision_reason = btrim(p_reason), updated_at = now()
   WHERE merchant_id = p_merchant_id;
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, reason)
  VALUES (p_merchant_id, 'approved', 'revoked', v_uid, btrim(p_reason));
  PERFORM public.write_audit('PHARMACY_LICENSE_REVOKED', 'merchant_pharmacy_licenses',
    p_merchant_id::text, jsonb_build_object('reason', btrim(p_reason)));
  RETURN jsonb_build_object('ok', true, 'status', 'revoked', 'merchant_id', p_merchant_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_pharmacy_license(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_pharmacy_license(uuid, text) TO authenticated, service_role;

-- ── 10. sale paths: named refusal before any pricing or stock write ──────
DO $m1355_pos$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;$A$;
  v_insert constant text := $I$
  -- 1355: medicine lines need an approved pharmacy license. After the
  -- replay lookup (a replay is not a new sale), before pricing/stock.
  PERFORM public._pharmacy_assert_lines_allowed(p_merchant_id, p_items); /* 1355 */$I$;
  v_oid oid;
BEGIN
  -- Two live signatures (9-arg 945 body on the main chain, 10-arg
  -- 985/1000 body in the returns-gap rehearsal); patch whichever exists.
  v_oid := COALESCE(
    to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'),
    to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  v_def := pg_get_functiondef(v_oid);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: EMPTY_CART anchor not found exactly once in pos_create_sale - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  IF position('/* 1355 */' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for pos_create_sale';
  END IF;
END $m1355_pos$;

DO $m1355_staff$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'items required';
  END IF;$A$;
  v_insert constant text := $I$
  -- 1355: medicine lines (catalog or custom) need an approved pharmacy
  -- license. After the replay return, before the item loop.
  PERFORM public._pharmacy_assert_lines_allowed(v_staff.merchant_id, p_items); /* 1355 */$I$;
BEGIN
  v_def := pg_get_functiondef('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: items-required anchor not found exactly once in staff_create_walk_in_sale - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  IF position('/* 1355 */' in pg_get_functiondef('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for staff_create_walk_in_sale';
  END IF;
END $m1355_staff$;

DO $m1355_push$
DECLARE
  v_def text;
  v_anchor constant text := $A$        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;$A$;
  v_insert constant text := $I$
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
        END IF; /* 1355 */$I$;
BEGIN
  v_def := pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: FOREIGN_PRODUCT anchor not found exactly once in cashier_sync_push - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  IF position('/* 1355 */' in pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for cashier_sync_push';
  END IF;
END $m1355_push$;

-- ── 11. pull: license status + is_medicine, medicine leaves unapproved ──
DO $m1355_pull$
DECLARE
  v_def text;
  v_a1 constant text := $A$  v_ledger_after bigint := p_ledger_after;$A$;
  v_a2 constant text := $A$  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;$A$;
  v_a3 constant text := $A$           p.stock_quantity, p.image_url, p.sku,$A$;
  v_a4 constant text := $A$     WHERE p.merchant_id = p_merchant_id
       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$A$;
  v_a5 constant text := $A$    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)$A$;
  v_a6 constant text := $A$'barcode', barcode, 'updated_at', updated_at$A$;
  v_a7 constant text := $A$    'server_time', now(),$A$;
BEGIN
  v_def := pg_get_functiondef('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1
     OR (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1
     OR (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1
     OR (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1
     OR (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1
     OR (length(v_def) - length(replace(v_def, v_a7, ''))) / length(v_a7) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: a cashier_sync_pull anchor was not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, v_a1, v_a1 || $I$
  v_pharm_ok boolean := false; /* 1355 */
  v_pharm_status text := 'none';
  v_pharm_expires date;
  v_pharm_reason text;$I$);
  v_def := replace(v_def, v_a2, v_a2 || $I$

  -- 1355: the till gates medicine on this stamped state (approved flag is
  -- the fail-closed guard itself, not the raw status).
  v_pharm_ok := public._pharmacy_license_approved(p_merchant_id);
  SELECT l.status, l.expires_at, l.decision_reason
    INTO v_pharm_status, v_pharm_expires, v_pharm_reason
    FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id;
  v_pharm_status := coalesce(v_pharm_status, 'none');$I$);
  v_def := replace(v_def, v_a3, $A$           p.stock_quantity, p.image_url, p.sku, p.is_medicine,$A$);
  v_def := replace(v_def, v_a4, v_a4 || $I$
       AND (v_pharm_ok OR NOT public._pharmacy_product_is_medicine(
              p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category))$I$);
  v_def := replace(v_def, v_a5, v_a5 || $I$
    UNION ALL
    -- 1355: without approval every medicine product is reported removed
    -- on every pull, boundary or not: a revoke does not touch the
    -- product row, so a boundary-filtered removal would never arrive.
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT v_pharm_ok
       AND public._pharmacy_product_is_medicine(
             p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)$I$);
  v_def := replace(v_def, v_a6, $A$'barcode', barcode, 'is_medicine', is_medicine, 'updated_at', updated_at$A$);
  v_def := replace(v_def, v_a7, v_a7 || $I$
    'pharmacy_license', jsonb_build_object(
        'status', v_pharm_status, 'approved', v_pharm_ok,
        'expires_at', v_pharm_expires, 'decision_reason', v_pharm_reason),$I$);
  EXECUTE v_def;
  IF position('/* 1355 */' in pg_get_functiondef('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for cashier_sync_pull';
  END IF;
END $m1355_pull$;

-- ── 12. customer surface: closed in every license state ──────────────────
-- Boolean predicates the restrictive policies call: anon needs EXECUTE or
-- the policy itself errors instead of refusing.
GRANT EXECUTE ON FUNCTION public._is_owner_uid(uuid) TO anon;
GRANT EXECUTE ON FUNCTION public._is_active_admin_uid(uuid) TO anon;
GRANT EXECUTE ON FUNCTION public.is_merchant_owner(uuid) TO anon;

DROP POLICY IF EXISTS products_pharmacy_customer_guard ON public.products;
CREATE POLICY products_pharmacy_customer_guard ON public.products
  AS RESTRICTIVE FOR SELECT TO anon, authenticated
  USING (
    NOT public._pharmacy_product_is_medicine(merchant_id, is_medicine, name, name_ar, category)
    OR public.is_merchant_owner(merchant_id)
    OR EXISTS (SELECT 1 FROM public.merchant_staff ms
                WHERE ms.merchant_id = products.merchant_id
                  AND ms.user_id = auth.uid() AND ms.is_active)
    OR public._is_owner_uid(auth.uid())
    OR public._is_active_admin_uid(auth.uid())
  );

DROP POLICY IF EXISTS merchants_pharmacy_customer_guard ON public.merchants;
CREATE POLICY merchants_pharmacy_customer_guard ON public.merchants
  AS RESTRICTIVE FOR SELECT TO anon, authenticated
  USING (
    type <> 'pharmacy'
    OR owner_user_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.merchant_staff ms
                WHERE ms.merchant_id = merchants.id
                  AND ms.user_id = auth.uid() AND ms.is_active)
    OR public._is_owner_uid(auth.uid())
    OR public._is_active_admin_uid(auth.uid())
  );

DO $m1355_views$
BEGIN
  IF pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%is_demo_hidden%'
     OR pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%fulfillment_type%'
     OR pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%busy_until%' THEN
    RAISE EXCEPTION '1355 aborted: merchants_public drifted from the 726 shape; re-pin before replacing';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'merchant_storefront') <> 17 THEN
    RAISE EXCEPTION '1355 aborted: merchant_storefront column count drifted from the baseline 17; re-pin before replacing';
  END IF;
  IF pg_get_viewdef('public.products_public'::regclass, true) NOT LIKE '%selling_units%'
     OR (SELECT count(*) FROM information_schema.columns
          WHERE table_schema = 'public' AND table_name = 'products_public') <> 19 THEN
    RAISE EXCEPTION '1355 aborted: products_public drifted from the 704 shape; re-pin before replacing';
  END IF;
END $m1355_views$;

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
   AND type <> 'pharmacy' /* 1355: pharmacies are not customer-orderable */
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address,
       latitude, longitude, rating, total_reviews, delivery_fee, min_order,
       delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'
   AND type <> 'pharmacy'; /* 1355 */

-- products_public is the customer product read (556 closed base-table
-- reads to SELECT (id)); the view runs as its owner, so the exclusion
-- must live in the view itself. product_images_public (641) selects
-- from products_public and inherits the exclusion.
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
   AND NOT public._pharmacy_product_is_medicine(
         p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category); /* 1355 */
GRANT SELECT ON public.products_public TO anon, authenticated;
COMMENT ON VIEW public.products_public IS
  '1355: 704 shape, plus pharmacies and medicine products excluded (customer apps never sell medicine).';

DO $m1355_nearby$
DECLARE
  v_def text;
  v_anchor constant text := $A$       WHERE p_latitude IS NOT NULL AND p_longitude IS NOT NULL$A$;
BEGIN
  v_def := pg_get_functiondef('public.nearby_merchants(numeric,numeric,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: nearby_merchants anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || $I$
         AND v.type <> 'pharmacy' /* 1355 */$I$);
  IF position('/* 1355 */' in pg_get_functiondef('public.nearby_merchants(numeric,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for nearby_merchants';
  END IF;
END $m1355_nearby$;

DO $m1355_searchp$
DECLARE
  v_def text;
  v_anchor constant text := $A$    FROM products p
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef('public.search_products_ar(text,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: search_products_ar anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$    FROM products p
   WHERE NOT public._pharmacy_product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
     AND NOT EXISTS (SELECT 1 FROM public.merchants m1355 WHERE m1355.id = p.merchant_id AND m1355.type = 'pharmacy') /* 1355 */
     AND ($A$);
  IF position('/* 1355 */' in pg_get_functiondef('public.search_products_ar(text,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for search_products_ar';
  END IF;
END $m1355_searchp$;

DO $m1355_searchm$
DECLARE
  v_def text;
  v_anchor constant text := $A$    FROM merchants m
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef('public.search_merchants_ar(text,integer)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: search_merchants_ar anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$    FROM merchants m
   WHERE m.type <> 'pharmacy' /* 1355 */
     AND ($A$);
  IF position('/* 1355 */' in pg_get_functiondef('public.search_merchants_ar(text,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for search_merchants_ar';
  END IF;
END $m1355_searchm$;

DO $m1355_order$
DECLARE
  v_def text;
  v_anchor constant text := $A$  if v_merchant.status is distinct from 'active' then
    raise exception 'MERCHANT_UNAVAILABLE';
  end if;$A$;
  v_insert constant text := $I$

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
  end if; /* 1355 */$I$;
BEGIN
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: MERCHANT_UNAVAILABLE anchor not found exactly once in create_order - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  IF position('/* 1355 */' in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for create_order';
  END IF;
END $m1355_order$;

-- 471 policy pins: this file adds restrictive policies on products and
-- merchants and a products column, so the pinned snapshots drift by
-- design. Re-pin deliberately (704 §F pattern); merchants is re-pinned
-- only if it carries a pin.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
UPDATE public.cashier_policy_pins
   SET pin = public._cashier_policy_set_md5('merchants'), pinned_at = now()
 WHERE table_name = 'merchants';

-- ── 13. postchecks: behavior, not just presence ──────────────────────────
DO $post1355$
BEGIN
  IF public._pharmacy_license_approved(gen_random_uuid()) IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1355 postcheck: guard must be false for an unknown merchant';
  END IF;
  IF public._pharmacy_license_approved(NULL) IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1355 postcheck: guard must be false for a NULL merchant';
  END IF;
  IF NOT public._pharmacy_medicine_name('دواء كحة')
     OR NOT public._pharmacy_medicine_name('مضاد حيوى')
     OR public._pharmacy_medicine_name('بذور دوار الشمس')
     OR public._pharmacy_medicine_name('شراب توت') THEN
    RAISE EXCEPTION '1355 postcheck: medicine name mirror misclassifies a pinned case';
  END IF;
  IF NOT public._valid_permission('PHARMACY_LICENSE_APPROVE')
     OR NOT public._owner_only_permission('PHARMACY_LICENSE_APPROVE')
     OR public._delegable_permission('PHARMACY_LICENSE_APPROVE')
     OR NOT public._owner_only_permission('FINANCIAL_VIEW')
     OR public._owner_only_permission('ORDER_VIEW') THEN
    RAISE EXCEPTION '1355 postcheck: permission code wiring is wrong';
  END IF;
  IF (SELECT count(*) FROM pg_trigger
       WHERE tgname IN ('trg_products_pharmacy_license_guard',
                        'trg_pos_sales_pharmacy_license_guard',
                        'trg_pharmacy_license_events_append_only')
         AND NOT tgisinternal) <> 3 THEN
    RAISE EXCEPTION '1355 postcheck: a pharmacy guard trigger is missing';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.merchant_pharmacy_licenses'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.merchant_pharmacy_license_events'::regclass) THEN
    RAISE EXCEPTION '1355 postcheck: RLS is not enabled on the license tables';
  END IF;
  IF pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%pharmacy%'
     OR pg_get_viewdef('public.merchant_storefront'::regclass, true) NOT LIKE '%pharmacy%'
     OR pg_get_viewdef('public.products_public'::regclass, true) NOT LIKE '%_pharmacy_product_is_medicine%' THEN
    RAISE EXCEPTION '1355 postcheck: a customer view does not exclude pharmacies/medicine';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '1355 postcheck: a 471 policy pin drifted (re-pin missing or incomplete)';
  END IF;
  IF EXISTS (SELECT 1 FROM public.products p
              WHERE p.is_medicine
                AND NOT public._pharmacy_license_approved(p.merchant_id)) THEN
    RAISE EXCEPTION '1355 postcheck: a medicine product exists without an approved license';
  END IF;
END $post1355$;
