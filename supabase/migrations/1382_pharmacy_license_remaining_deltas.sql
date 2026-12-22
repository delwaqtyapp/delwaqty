-- 1382: the three #1901 deltas the merged master chain still lacks.
--
-- Number: 1382 by DB keeper assignment for the #1901 re-cut
-- (2026-12-14). Founder decision 2026-12-12 11:27 EET: «أيوه —
-- صيدلية مرخصة بس وبإثبات ترخيص» — a licensed pharmacy only, and
-- with license proof; medicine sales in the customer apps stay off.
--
-- What this file is: PR #1901 (muse/pharmacy-license-gate-server,
-- head f8f7cd6f) carried a second 1355 that edits the applied 1355,
-- so it cannot merge. Read against master da1540f4 (1355 + 1356 +
-- 1366 + 1363 + 1365 + 1374), the merged chain already achieves
-- every #1901 guarantee at equal or greater strength except three:
--
--   G1 the decide predicate has no region footprint. 1355's
--      _pharmacy_license_can_decide asks for an explicit
--      PHARMACY_LICENSE_APPROVE grant (unscoped, or _region_within
--      the merchant's region) and stops there. The platform's row
--      rule (648 has_permission, 655 admin_has_row_permission, 358
--      _region_in_scope) also demands footprint: an assigned admin
--      decides only regions his assignments cover, and an admin
--      with no assignment decides nothing. #1901's decider layered
--      admin_has_row_permission over the grant; this file folds the
--      same two conjuncts into _pharmacy_license_can_decide with
--      p_actor (the predicate takes the actor as a parameter, so it
--      cannot call the auth.uid()-reading helper). The default
--      matrix still never counts: PHARMACY_LICENSE_APPROVE is not
--      in has_permission's default set, and the explicit-grant
--      EXISTS above the footprint conjuncts is unchanged.
--
--   G2 the Arabic search bodies return pharmacies and medicine.
--      search_products_ar / search_merchants_ar are SECURITY
--      DEFINER SETOF whole-row reads with no pharmacy or medicine
--      exclusion (000_baseline). 588 revoked EXECUTE from PUBLIC,
--      anon and authenticated, so no customer can call them today;
--      the bodies still answer service_role callers with pharmacy
--      and medicine rows, and one future GRANT would reopen the
--      customer surface through them. #1901 excluded in the
--      bodies; this file does the same, reading the one medicine
--      definition (_product_is_medicine, flag-or-name-or-category).
--
--   G3 the license event history is append-only only by grant.
--      1355 revoked UPDATE/DELETE from service_role and every
--      client grant, but no trigger refuses a privileged UPDATE,
--      DELETE or TRUNCATE. #1901 refused all three by trigger for
--      every role; this file installs that trigger pair.
--
-- Production state this file is built for (declared, not assumed
-- silently): 1355 + 1356 applied, 1366 NOT applied (founder
-- decision; this file does not touch 1366's application). The
-- file therefore applies cleanly in both states:
--   * G1 pins the 1355 can_decide body, which 1366 never patches.
--   * G2 installs _medicine_category_match and _product_is_medicine
--     verbatim from 1366 (same prosrc pins) when 1366 is absent, so
--     the search exclusion reads one definition either way. It
--     does NOT install 1366's guards, policies, triggers or sale
--     patches: on production those six closures (1366 R1-R6) stay
--     absent until the founder/DB keeper applies 1366. Installing
--     the two pure definition functions closes nothing by itself;
--     if 1366 applies later its CREATE OR REPLACE re-emits the
--     identical bodies.
--   * G3 touches only the events table 1355 leaves live.
-- In the migration chain (1366 present) every section is a no-op
-- re-assertion of the same end state.
--
-- Depends on 1355 (can_decide, events, is_medicine, name match),
-- 358 (_region_in_scope), 554 (_region_within), 588 (search grant
-- closure the postcheck asserts). Declared in
-- supabase/migrations/DEPENDENCIES.txt.
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable: each
-- section checks its marker or pin before writing and refuses on
-- drift. Rollback: rollback/1382_pharmacy_license_remaining_deltas_rollback.sql.
-- Tests: tests/1382_pharmacy_license_remaining_deltas_test.sql
-- (each gap proven closed, and red on its pre-image body).

-- ── 0. preconditions: refuse on drift before any mutation ────────
DO $m1382_pre$
BEGIN
  IF to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)') IS NULL
     OR to_regprocedure('public._pharmacy_license_approved(uuid)') IS NULL
     OR to_regprocedure('public._medicine_name_match(text)') IS NULL
     OR to_regprocedure('public._medicine_name_normalize(text)') IS NULL
     OR to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL
     OR to_regprocedure('public._region_within(uuid,uuid)') IS NULL
     OR to_regprocedure('public._merchant_region_id(uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public.search_products_ar(text,integer)') IS NULL
     OR to_regprocedure('public.search_merchants_ar(text,integer)') IS NULL
     OR to_regclass('public.merchant_pharmacy_license_events') IS NULL
     OR to_regclass('public.admin_region_assignments') IS NULL THEN
    RAISE EXCEPTION '1382 aborted: a 1355/358/554 object this file patches is missing - apply 1355 first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'is_medicine') THEN
    RAISE EXCEPTION '1382 aborted: products.is_medicine is missing - apply 1355 first';
  END IF;
END $m1382_pre$;

-- ── 1. G1: the decide predicate gains the region footprint ───────
-- Pin: the live body must be the 1355 body (prosrc md5/length
-- measured from supabase/migrations/1355_pharmacy_license_gate.sql
-- at da1540f4; extraction proven against 1366's 477 pin) or this
-- file's own output. Anything else is drift and refuses.
DO $m1382_decider_pin$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)');
  IF position('/* 1382 */' in v_src) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF md5(v_src) <> 'd740ac6b91f4635879aa684fc87566cd' OR length(v_src) <> 757 THEN
    RAISE EXCEPTION '1382 aborted: _pharmacy_license_can_decide drifted from the 1355 body (md5 %, length %) - re-pin before patching',
      md5(v_src), length(v_src);
  END IF;
END $m1382_decider_pin$;

CREATE OR REPLACE FUNCTION public._pharmacy_license_can_decide(p_actor uuid, p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE
    WHEN p_actor IS NULL THEN false
    WHEN public._is_owner_uid(p_actor) THEN true
    WHEN NOT public._is_active_admin_uid(p_actor) THEN false
    WHEN EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = p_merchant_id AND m.owner_user_id = p_actor) THEN false
    WHEN NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g
                  WHERE g.admin_id = p_actor
                    AND g.permission = 'PHARMACY_LICENSE_APPROVE'
                    AND (g.region_id IS NULL
                         OR (public._merchant_region_id(p_merchant_id) IS NOT NULL
                             AND public._region_within(g.region_id,
                                   public._merchant_region_id(p_merchant_id))))) THEN false
    -- 1382 G1: the grant is necessary, not sufficient. The row rule
    -- (648/655) also demands footprint: a resolvable merchant
    -- region must sit inside the actor's assignments
    -- (_region_in_scope, 358), and an unresolved region demands an
    -- assignment at all (655's NULL arm; the grant above is then
    -- necessarily unscoped). The default matrix never counts: the
    -- explicit-grant EXISTS above is the only permission source.
    WHEN public._merchant_region_id(p_merchant_id) IS NOT NULL
         AND NOT public._region_in_scope(p_actor,
               public._merchant_region_id(p_merchant_id)) THEN false /* 1382 */
    WHEN public._merchant_region_id(p_merchant_id) IS NULL
         AND NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a
                          WHERE a.admin_id = p_actor) THEN false
    ELSE true
  END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_can_decide(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── 2. G2 definitions: the one medicine definition, verbatim ─────
-- Byte-identical to 1366 §1 (prosrc pins asserted in §5), so the
-- search exclusion below reads flag-or-name-or-category in both
-- the production state (1366 absent) and the chain state (1366
-- present, where these CREATE OR REPLACE statements re-emit the
-- identical bodies). The 721 auto-fill exemption rides along: a
-- pharmacy's grocery carrying category 'pharmacy' stays grocery.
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

-- ── 3. G2: the search bodies exclude pharmacies and medicine ─────
DO $m1382_searchp$
DECLARE
  v_def text;
  v_anchor constant text := $A$    FROM products p
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'));
  IF position('/* 1382 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1382 aborted: search_products_ar anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$    FROM products p
   WHERE NOT public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
     AND NOT EXISTS (SELECT 1 FROM public.merchants m1382 WHERE m1382.id = p.merchant_id AND m1382.type = 'pharmacy') /* 1382 */
     AND ($A$);
  IF position('_product_is_medicine' in
       pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'))) = 0 THEN
    RAISE EXCEPTION '1382 postcheck failed for search_products_ar';
  END IF;
END $m1382_searchp$;

DO $m1382_searchm$
DECLARE
  v_def text;
  v_anchor constant text := $A$    FROM merchants m
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'));
  IF position('/* 1382 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1382 aborted: search_merchants_ar anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, $A$    FROM merchants m
   WHERE m.type <> 'pharmacy' /* 1382 */
     AND ($A$);
  IF position('pharmacy' in
       pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'))) = 0 THEN
    RAISE EXCEPTION '1382 postcheck failed for search_merchants_ar';
  END IF;
END $m1382_searchm$;

-- ── 4. G3: the event history refuses UPDATE/DELETE/TRUNCATE ──────
-- A same-named trigger bound to another function is drift, not a
-- re-apply: refuse rather than silently replacing someone else's
-- guard.
DO $m1382_events_pin$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger t
              WHERE t.tgrelid = 'public.merchant_pharmacy_license_events'::regclass
                AND t.tgname IN ('trg_pharmacy_license_events_append_only',
                                 'trg_pharmacy_license_events_no_truncate')
                AND NOT t.tgisinternal
                AND t.tgfoid <> COALESCE(
                      to_regprocedure('public._pharmacy_license_events_append_only()')::oid, 0)) THEN
    RAISE EXCEPTION '1382 aborted: an events append-only trigger name is bound to another function - reconcile before patching';
  END IF;
END $m1382_events_pin$;

CREATE OR REPLACE FUNCTION public._pharmacy_license_events_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 1382 G3: the license decision history is evidence. 1355 closed
  -- it by grant (no client access, service_role UPDATE/DELETE
  -- revoked); this trigger closes it by refusal for every role,
  -- the table owner included, so no privileged path rewrites who
  -- approved what. INSERT stays open: the submit/decide/revoke
  -- doors append through it.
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

-- ── 5. postcheck: the file proves what it did ────────────────────
DO $m1382_post$
DECLARE
  v_src text;
BEGIN
  -- G1: footprint conjuncts present, predicate still fail-closed.
  IF position('_region_in_scope' in pg_get_functiondef(
       to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)'))) = 0
     OR position('admin_region_assignments' in pg_get_functiondef(
       to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)'))) = 0 THEN
    RAISE EXCEPTION '1382 postcheck: the decide predicate lost its footprint conjuncts (G1)';
  END IF;
  IF public._pharmacy_license_can_decide(NULL, '00000000-0000-0000-0000-000000000000'::uuid)
     OR public._pharmacy_license_can_decide(
          '00000000-0000-0000-0000-000000000000'::uuid,
          '00000000-0000-0000-0000-000000000000'::uuid) THEN
    RAISE EXCEPTION '1382 postcheck: the decide predicate is not fail-closed for unknown actors (G1)';
  END IF;
  -- G2: definition bodies are the 1366 bodies, byte for byte.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._medicine_category_match(text)');
  IF md5(v_src) <> '00ffff99776d3a52af66a3ae660e2b20' OR length(v_src) <> 914 THEN
    RAISE EXCEPTION '1382 postcheck: _medicine_category_match drifted from the 1366 body (G2)';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._product_is_medicine(uuid,boolean,text,text,text)');
  IF md5(v_src) <> '742509afe867eb7c567ab0591d6d1eb0' OR length(v_src) <> 1093 THEN
    RAISE EXCEPTION '1382 postcheck: _product_is_medicine drifted from the 1366 body (G2)';
  END IF;
  IF NOT public._medicine_category_match('أدوية')
     OR public._medicine_category_match('grocery')
     OR public._medicine_category_match(NULL) THEN
    RAISE EXCEPTION '1382 postcheck: _medicine_category_match truth table is wrong (G2)';
  END IF;
  -- G2: bodies exclude, and the 588 grant closure still holds (the
  -- body exclusion is the second wall, not a reason to reopen the
  -- first).
  IF position('_product_is_medicine' in pg_get_functiondef(
       to_regprocedure('public.search_products_ar(text,integer)'))) = 0
     OR position('pharmacy' in pg_get_functiondef(
       to_regprocedure('public.search_merchants_ar(text,integer)'))) = 0 THEN
    RAISE EXCEPTION '1382 postcheck: a search body lost its exclusion (G2)';
  END IF;
  IF has_function_privilege('anon', 'public.search_products_ar(text,integer)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.search_products_ar(text,integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.search_merchants_ar(text,integer)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.search_merchants_ar(text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1382 postcheck: a search RPC is client-executable - the 588 closure is open (G2)';
  END IF;
  -- G3: both triggers live, bound to the append-only function.
  IF (SELECT count(*) FROM pg_trigger t
       WHERE t.tgrelid = 'public.merchant_pharmacy_license_events'::regclass
         AND t.tgname IN ('trg_pharmacy_license_events_append_only',
                          'trg_pharmacy_license_events_no_truncate')
         AND NOT t.tgisinternal
         AND t.tgfoid = to_regprocedure('public._pharmacy_license_events_append_only()')::oid) <> 2 THEN
    RAISE EXCEPTION '1382 postcheck: the events append-only triggers are missing (G3)';
  END IF;
  IF pg_get_triggerdef((SELECT oid FROM pg_trigger
                         WHERE tgrelid = 'public.merchant_pharmacy_license_events'::regclass
                           AND tgname = 'trg_pharmacy_license_events_no_truncate'))
     NOT LIKE '%TRUNCATE%' THEN
    RAISE EXCEPTION '1382 postcheck: the events truncate guard does not fire on TRUNCATE (G3)';
  END IF;
END $m1382_post$;

NOTIFY pgrst, 'reload schema';
