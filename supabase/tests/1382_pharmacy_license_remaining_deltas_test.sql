-- 1382: the three #1901 deltas the merged chain still lacks.
--
-- Founder decision 2026-12-12 11:27 EET: «أيوه — صيدلية مرخصة بس
-- وبإثبات ترخيص». Master da1540f4 (1355+1356+1366) achieves every
-- #1901 guarantee except: G1 the decide predicate has no region
-- footprint (648/655 row rule), G2 the Arabic search bodies return
-- pharmacies and medicine (grant-closed by 588, body-open), G3 the
-- license event history is append-only by grant only (no trigger
-- refuses a privileged UPDATE/DELETE/TRUNCATE).
--
-- Each section proves its gap closed on the 1382 bodies and red on
-- the pre-image body: the pre-image is installed inside the test
-- transaction, the probe must show the gap open, the 1382 body is
-- restored from pg_get_functiondef, and the probe must show it
-- closed. A check that cannot fail on the pre-image proves
-- nothing, so the red half is asserted, not narrated. Grocery and
-- owner controls pass on both sides. Fixtures roll back.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

CREATE TEMP TABLE _f1382(msg text);
GRANT INSERT, SELECT ON TABLE _f1382 TO anon, authenticated;
CREATE FUNCTION pg_temp.f1382(p_msg text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  INSERT INTO _f1382(msg) VALUES (p_msg);
END $f$;

DO $t1382$
DECLARE
  v_owner uuid := gen_random_uuid();        -- platform owner
  v_shop uuid := gen_random_uuid();         -- merchant owner
  v_noassign uuid := gen_random_uuid();     -- delegate: unscoped grant, no assignment
  v_assign uuid := gen_random_uuid();       -- delegate: unscoped grant + covering assignment
  v_wrong uuid := gen_random_uuid();        -- delegate: unscoped grant + non-covering assignment
  v_scoped uuid := gen_random_uuid();       -- delegate: region grant + covering assignment
  v_plain uuid := gen_random_uuid();        -- active admin, assignment, no grant
  v_leaf uuid := gen_random_uuid();         -- fixture region covering nothing seeded
  v_geo uuid := gen_random_uuid();          -- grocery merchant, resolvable region
  v_nogeo uuid := gen_random_uuid();        -- grocery merchant, unresolved region
  v_pharm uuid := gen_random_uuid();        -- pharmacy-typed merchant
  v_self uuid := gen_random_uuid();         -- shop owned by v_assign
  v_region uuid;                           -- seeded region of v_geo
  v_med_name uuid := gen_random_uuid();     -- medicine by name, grocery shop
  v_med_cat uuid := gen_random_uuid();      -- medicine by category, clean name
  v_pharm_groc uuid := gen_random_uuid();   -- grocery product on the pharmacy
  v_groc uuid := gen_random_uuid();         -- grocery control product
  v_event bigint;
  v_err text;
  v_n int;
  v_def text;
  v_def2 text;
BEGIN
  -- ── fixtures ──────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@example.invalid'),
    (v_shop, v_shop::text || '@example.invalid'),
    (v_noassign, v_noassign::text || '@example.invalid'),
    (v_assign, v_assign::text || '@example.invalid'),
    (v_wrong, v_wrong::text || '@example.invalid'),
    (v_scoped, v_scoped::text || '@example.invalid'),
    (v_plain, v_plain::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'customer', 'active' FROM auth.users
     WHERE id IN (v_owner, v_shop, v_noassign, v_assign, v_wrong, v_scoped, v_plain)
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin'
   WHERE id IN (v_noassign, v_assign, v_wrong, v_scoped, v_plain);
  UPDATE public.users SET role = 'merchant' WHERE id = v_shop;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v_noassign, v_owner, true, v_owner),
           (v_assign, v_owner, true, v_owner),
           (v_wrong, v_owner, true, v_owner),
           (v_scoped, v_owner, true, v_owner),
           (v_plain, v_owner, true, v_owner);
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES (v_leaf, 'T1382LEAF', 'district', 'اختبار ١٣٨٢', 'T1382 leaf');
  INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open, latitude, longitude)
    VALUES (v_geo, v_shop, 'zz1382-grocery', 'grocery', 'active', true, 30.0, 31.0),
           (v_nogeo, v_shop, 'zz1382-nogeo', 'grocery', 'active', true, NULL, NULL),
           (v_pharm, v_shop, 'zz1382-pharmacy', 'pharmacy', 'active', true, 30.0, 31.0),
           (v_self, v_assign, 'zz1382-selfshop', 'grocery', 'active', true, 30.0, 31.0);
  v_region := public._merchant_region_id(v_geo);
  IF v_region IS NULL THEN
    PERFORM pg_temp.f1382('fixture: the geo merchant region did not resolve - G1 probes cannot run');
  END IF;
  IF public._merchant_region_id(v_nogeo) IS NOT NULL THEN
    PERFORM pg_temp.f1382('fixture: the no-coordinate merchant resolved a region - NULL-region probes cannot run');
  END IF;
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_assign, v_region, 'descendants', v_owner),
           (v_scoped, v_region, 'descendants', v_owner),
           (v_plain, v_region, 'descendants', v_owner),
           (v_wrong, v_leaf, 'descendants', v_owner);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (v_noassign, 'PHARMACY_LICENSE_APPROVE', v_owner, NULL),
           (v_assign, 'PHARMACY_LICENSE_APPROVE', v_owner, NULL),
           (v_wrong, 'PHARMACY_LICENSE_APPROVE', v_owner, NULL),
           (v_scoped, 'PHARMACY_LICENSE_APPROVE', v_owner, v_region);
  ASSERT public._is_owner_uid(v_owner), '1382 fixture: platform owner must read as owner';
  ASSERT public._is_active_admin_uid(v_noassign), '1382 fixture: delegate must read as active admin';

  -- Medicine rows the guard would refuse for unapproved shops,
  -- inserted with the guard disabled exactly as the 1355/1366
  -- legacy fixtures do: the search probes read rows, not doors.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available, is_medicine)
    VALUES (v_med_name, v_geo, 'zz1382 pills', 'برشام zz1382', 'grocery', 50, 10, true, false),
           (v_med_cat, v_geo, 'zz1382 clean', 'صنف zz1382', 'أدوية', 60, 10, true, false),
           (v_pharm_groc, v_pharm, 'zz1382 berry', 'توت zz1382', 'grocery', 20, 10, true, false),
           (v_groc, v_geo, 'zz1382 rice', 'أرز zz1382', 'grocery', 30, 10, true, false);
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;

  -- ── G1: the decide predicate demands footprint ────────────────────
  IF NOT public._pharmacy_license_can_decide(v_owner, v_geo) THEN
    PERFORM pg_temp.f1382('G1 control: the platform owner cannot decide');
  END IF;
  IF public._pharmacy_license_can_decide(v_plain, v_geo) THEN
    PERFORM pg_temp.f1382('G1 control: an admin with no explicit grant can decide');
  END IF;
  IF NOT public._pharmacy_license_can_decide(v_assign, v_geo) THEN
    PERFORM pg_temp.f1382('G1 control: a granted delegate with covering assignment cannot decide a resolvable-region shop');
  END IF;
  IF NOT public._pharmacy_license_can_decide(v_scoped, v_geo) THEN
    PERFORM pg_temp.f1382('G1 control: a region-granted delegate with covering assignment cannot decide');
  END IF;
  IF NOT public._pharmacy_license_can_decide(v_assign, v_nogeo) THEN
    PERFORM pg_temp.f1382('G1 control: an unscoped granted delegate with an assignment cannot decide an unresolved-region shop');
  END IF;
  IF public._pharmacy_license_can_decide(v_noassign, v_geo) THEN
    PERFORM pg_temp.f1382('G1: a delegate with an unscoped grant but no region assignment can decide (footprint missing)');
  END IF;
  IF public._pharmacy_license_can_decide(v_noassign, v_nogeo) THEN
    PERFORM pg_temp.f1382('G1: a delegate with an unscoped grant but no assignment can decide an unresolved-region shop (655 NULL arm missing)');
  END IF;
  IF public._pharmacy_license_can_decide(v_wrong, v_geo) THEN
    PERFORM pg_temp.f1382('G1: a delegate whose assignments do not cover the merchant region can decide');
  END IF;
  IF public._pharmacy_license_can_decide(v_assign, v_self) THEN
    PERFORM pg_temp.f1382('G1 control: a delegate can decide his own shop');
  END IF;
  -- Red: the 1355 pre-image lets the no-assignment delegate decide.
  v_def := pg_get_functiondef(to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)'));
  EXECUTE $pre1382$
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
    ELSE EXISTS (SELECT 1 FROM public.admin_permission_grants g
                  WHERE g.admin_id = p_actor
                    AND g.permission = 'PHARMACY_LICENSE_APPROVE'
                    AND (g.region_id IS NULL
                         OR (public._merchant_region_id(p_merchant_id) IS NOT NULL
                             AND public._region_within(g.region_id,
                                   public._merchant_region_id(p_merchant_id)))))
  END;
$function$;

$pre1382$;
  IF NOT public._pharmacy_license_can_decide(v_noassign, v_geo) THEN
    PERFORM pg_temp.f1382('G1 red proof broken: the 1355 pre-image already refuses the no-assignment delegate, so the G1 probe cannot fail');
  END IF;
  EXECUTE v_def;
  IF public._pharmacy_license_can_decide(v_noassign, v_geo) THEN
    PERFORM pg_temp.f1382('G1: restoring the 1382 body did not close the footprint gap again');
  END IF;

  -- ── G2: the search bodies exclude pharmacies and medicine ─────────
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_med_name;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1382('G2: search_products_ar returns a medicine-named product');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_med_cat;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1382('G2: search_products_ar returns a category-medicine product');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_pharm_groc;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1382('G2: search_products_ar returns a pharmacy merchant product');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_groc;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1382('G2 control: search_products_ar lost the grocery product');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1382', 50) s WHERE s.id = v_pharm;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1382('G2: search_merchants_ar returns a pharmacy merchant');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1382', 50) s WHERE s.id = v_geo;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1382('G2 control: search_merchants_ar lost the grocery merchant');
  END IF;
  -- Red: the baseline bodies return the medicine row and pharmacy.
  v_def := pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'));
  v_def2 := pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'));
  EXECUTE $pre1382$
CREATE OR REPLACE FUNCTION public.search_products_ar(p_query text, p_limit integer DEFAULT 20)
 RETURNS SETOF products
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p.*
    FROM products p
   WHERE
     (
       p.name_ar IS NOT NULL AND normalize_arabic(p.name_ar) LIKE '%' || normalize_arabic(p_query) || '%'
       OR p.description_ar IS NOT NULL AND normalize_arabic(p.description_ar) LIKE '%' || normalize_arabic(p_query) || '%'
       OR normalize_arabic(p.name) LIKE '%' || normalize_arabic(p_query) || '%'
       OR (similarity(normalize_arabic(COALESCE(p.name_ar, p.name)), normalize_arabic(p_query)) > 0.3)
     )
    ORDER BY
       GREATEST(
         similarity(normalize_arabic(COALESCE(p.name_ar, p.name)), normalize_arabic(p_query)),
         CASE WHEN normalize_arabic(COALESCE(p.name_ar, p.name)) LIKE normalize_arabic(p_query) || '%' THEN 1 ELSE 0 END
       ) DESC
    LIMIT p_limit;
$function$
;

$pre1382$;
  EXECUTE $pre1382$
CREATE OR REPLACE FUNCTION public.search_merchants_ar(p_query text, p_limit integer DEFAULT 20)
 RETURNS SETOF merchants
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT m.*
    FROM merchants m
   WHERE
     (
       normalize_arabic(m.name) LIKE '%' || normalize_arabic(p_query) || '%'
       OR normalize_arabic(m.description) LIKE '%' || normalize_arabic(p_query) || '%'
       OR similarity(normalize_arabic(m.name), normalize_arabic(p_query)) > 0.3
     )
    ORDER BY similarity(normalize_arabic(m.name), normalize_arabic(p_query)) DESC
    LIMIT p_limit;
$function$
;

$pre1382$;
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_med_name;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1382('G2 red proof broken: the baseline search body already excludes medicine, so the G2 probe cannot fail');
  END IF;
  SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1382', 50) s WHERE s.id = v_pharm;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1382('G2 red proof broken: the baseline merchant search already excludes pharmacies');
  END IF;
  EXECUTE v_def;
  EXECUTE v_def2;
  SELECT count(*) INTO v_n FROM public.search_products_ar('zz1382', 50) s WHERE s.id = v_med_name;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1382('G2: restoring the 1382 search bodies did not close the gap again');
  END IF;

  -- ── G3: the event history refuses privileged rewrites ─────────────
  INSERT INTO public.merchant_pharmacy_license_events(merchant_id, from_status, to_status, actor_id, reason)
    VALUES (v_geo, 'none', 'submitted', v_owner, '1382 fixture')
    RETURNING id INTO v_event;
  v_err := NULL;
  BEGIN
    UPDATE public.merchant_pharmacy_license_events SET reason = 'rewritten' WHERE id = v_event;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%append-only%' THEN
    PERFORM pg_temp.f1382(format('G3: an UPDATE rewrote license history (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    DELETE FROM public.merchant_pharmacy_license_events WHERE id = v_event;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%append-only%' THEN
    PERFORM pg_temp.f1382(format('G3: a DELETE erased license history (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    EXECUTE 'TRUNCATE public.merchant_pharmacy_license_events';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%append-only%' THEN
    PERFORM pg_temp.f1382(format('G3: a TRUNCATE erased license history (err: %s)', v_err));
  END IF;
  -- Control: appending still works (the doors write through INSERT).
  INSERT INTO public.merchant_pharmacy_license_events(merchant_id, from_status, to_status, actor_id, reason)
    VALUES (v_geo, 'submitted', 'approved', v_owner, '1382 fixture append');
  -- Red: without the triggers the UPDATE lands.
  DROP TRIGGER trg_pharmacy_license_events_append_only ON public.merchant_pharmacy_license_events;
  DROP TRIGGER trg_pharmacy_license_events_no_truncate ON public.merchant_pharmacy_license_events;
  v_err := NULL;
  BEGIN
    UPDATE public.merchant_pharmacy_license_events SET reason = 'red proof' WHERE id = v_event;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1382(format('G3 red proof broken: the UPDATE still refuses without the triggers (err: %s)', v_err));
  END IF;
  CREATE TRIGGER trg_pharmacy_license_events_append_only
    BEFORE UPDATE OR DELETE ON public.merchant_pharmacy_license_events
    FOR EACH ROW EXECUTE FUNCTION public._pharmacy_license_events_append_only();
  CREATE TRIGGER trg_pharmacy_license_events_no_truncate
    BEFORE TRUNCATE ON public.merchant_pharmacy_license_events
    FOR EACH STATEMENT EXECUTE FUNCTION public._pharmacy_license_events_append_only();
  v_err := NULL;
  BEGIN
    UPDATE public.merchant_pharmacy_license_events SET reason = 'rewritten again' WHERE id = v_event;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%append-only%' THEN
    PERFORM pg_temp.f1382('G3: recreating the triggers did not close the gap again');
  END IF;
END $t1382$;

DO $t1382_final$
DECLARE
  v_list text;
BEGIN
  SELECT string_agg(msg, E'\n  - ') INTO v_list FROM _f1382;
  IF v_list IS NOT NULL THEN
    RAISE EXCEPTION '1382 FAILURES:%', E'\n  - ' || v_list;
  END IF;
  RAISE NOTICE '1382: G1 footprint, G2 search bodies, G3 events append-only - all closed, reds proven';
END $t1382_final$;

ROLLBACK;
