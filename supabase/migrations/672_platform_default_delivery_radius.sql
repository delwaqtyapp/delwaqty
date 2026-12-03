-- 672: a platform-wide default delivery reach, so create_order cannot accept an
--      undeliverable destination when the merchant declares no reach of its own.
--
-- The hole (simulation finding, main decision 2026-12-03): create_order only
-- enforced reach when the merchant declared one - an active delivery_zones row,
-- or merchant_profiles.max_delivery_radius_km. A merchant with neither had NO
-- limit at all, so an order to London was accepted. All six live merchants are
-- in exactly that state: no delivery_zones rows (read live, 2026-12-03) and no
-- merchant_profiles radius. Five of the six carry coordinates, so the platform
-- default now binds them; the sixth has NULL latitude/longitude and stays
-- unbounded until someone sets them (see the residual gap below).
--
-- What this file does
--   1. platform_settings.default_max_delivery_radius_km numeric(6,2) NOT NULL
--      DEFAULT 15, CHECK 1..200. The singleton row (id='default') is the
--      platform's default reach.
--   2. create_order's reach check falls back to that value and always runs.
--      Precedence is unchanged and explicit: the merchant's active
--      delivery_zones radius (max), then merchant_profiles.max_delivery_radius_km,
--      then the platform default. A merchant's own numbers always win; the
--      default only decides for merchants that declare nothing.
--   3. admin_set_default_delivery_radius(p_km numeric): the admin-panel setter.
--      It requires SETTINGS_EDIT plus owner/country-level scope, because the
--      value is platform-wide and not a regional setting. It validates 1..200,
--      writes an audit row and returns the stored value.
--   4. guard_default_delivery_radius: a BEFORE UPDATE trigger on
--      platform_settings that requires the same pair as the setter - SETTINGS_EDIT
--      held at platform scope (owner or country level) - for a change to this
--      column. The row's UPDATE policy is 367's _is_country_admin_uid(auth.uid()),
--      so a region-scoped admin's write already matches no row and changes
--      nothing. The case the trigger actually closes is the country-level admin
--      WITHOUT SETTINGS_EDIT: the policy admits them, the permission does not, and
--      SETTINGS_EDIT is not in the default admin matrix, so without the trigger a
--      direct PostgREST UPDATE would set a platform-wide value with no permission
--      at all. The scope half is kept as well, because single-argument
--      has_permission() accepts a grant held in any one region: with both halves
--      the trigger is never the looser of the two doors, even if the policy is
--      widened later. The RPC stays the intended path.
--
-- Residual gap, stated plainly: the distance check needs the merchant's own
-- coordinates AND the delivery's coordinates. With either side missing no
-- distance can be computed, so no limit is enforced. That is a merchant-data
-- gap (a merchant approved without coordinates), not something create_order can
-- guess a center for; the fix belongs to merchant approval, not here. Every
-- merchant that has coordinates is covered, which is the case that let the
-- London order through.
--
-- Apply order: independent of 667/660/659/657/653. It adds a column, replaces
-- one function body by anchor, and adds a function and a trigger; it touches no
-- grant, no publication and no policy, so it neither depends on nor changes the
-- outcome of any of those files. The function is replaced with CREATE OR
-- REPLACE, so its owner, its SECURITY DEFINER flag and its EXECUTE grants are
-- preserved (no DROP, no ACL snapshot needed).
--
-- Rollback: supabase/rollback/672_platform_default_delivery_radius_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
DECLARE
  v_oid  oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def  text;
  v_new  text;
  v_hits int;
  v_old_c text := E'  -- the fallback. A merchant with neither declares no reach, so no limit is\n  -- enforced for them.\n';
  v_new_c text := E'  -- the fallback. A merchant with neither used to have no limit at all; 672 makes\n  -- platform_settings.default_max_delivery_radius_km the last fallback, so every\n  -- merchant with coordinates now has an enforced reach.\n';
  v_old_r text := E'    if v_max_radius_km is not null then\n      v_distance_km := 6371.0 * 2.0 * asin(sqrt(';
  v_new_r text := E'    -- 672: platform-wide fallback. A merchant that declares no reach of its own\n'
               || E'    -- is bounded by platform_settings.default_max_delivery_radius_km instead of\n'
               || E'    -- being unbounded, and the check below therefore always runs.\n'
               || E'    if v_max_radius_km is null then\n'
               || E'      select coalesce(s.default_max_delivery_radius_km, 15) into v_max_radius_km\n'
               || E'      from public.platform_settings s where s.id = ''default'';\n'
               || E'    end if;\n'
               || E'    v_max_radius_km := coalesce(v_max_radius_km, 15);\n'
               || E'    if v_max_radius_km is not null then\n'
               || E'      v_distance_km := 6371.0 * 2.0 * asin(sqrt(';
BEGIN
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.platform_settings'::regclass
                AND attname = 'default_max_delivery_radius_km'
                AND NOT attisdropped) THEN
    RAISE NOTICE '672: already applied';
    RETURN;
  END IF;

  -- ─── A0: pre-image ──────────────────────────────────────────────────────
  IF to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION 'A0: platform_settings missing';
  END IF;
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'A0: create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text) missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class
                  WHERE oid = 'public.platform_settings'::regclass AND relrowsecurity) THEN
    RAISE EXCEPTION 'A0: platform_settings has no row level security - pre-image changed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION 'A0: the platform_settings singleton row is missing';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('672: platform-wide fallback' in v_def) > 0 THEN
    RAISE EXCEPTION '672: create_order already carries the platform fallback';
  END IF;
  -- exact-count anchors: the body must be the shape this file patches
  v_hits := (length(v_def) - length(replace(v_def, v_old_c, ''))) / length(v_old_c);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'A0: create_order reach comment appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_r, ''))) / length(v_old_r);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'A0: create_order reach block appears % times (expected 1) - body drifted', v_hits;
  END IF;

  -- ─── 1. the setting ─────────────────────────────────────────────────────
  ALTER TABLE public.platform_settings
    ADD COLUMN default_max_delivery_radius_km numeric(6,2) NOT NULL DEFAULT 15;
  ALTER TABLE public.platform_settings
    ADD CONSTRAINT platform_settings_default_radius_check
    CHECK (default_max_delivery_radius_km >= 1 AND default_max_delivery_radius_km <= 200);

  -- ─── 2. create_order: fall back to the platform default, always check ────
  v_new := replace(replace(v_def, v_old_c, v_new_c), v_old_r, v_new_r);
  IF v_new = v_def THEN
    RAISE EXCEPTION '672: create_order body was not changed';
  END IF;
  EXECUTE v_new;

  -- ─── postchecks ─────────────────────────────────────────────────────────
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.platform_settings'::regclass
                    AND attname = 'default_max_delivery_radius_km'
                    AND attnotnull AND NOT attisdropped) THEN
    RAISE EXCEPTION '672: the radius column is missing or nullable';
  END IF;
  IF (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d
        JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
       WHERE d.adrelid = 'public.platform_settings'::regclass
         AND a.attname = 'default_max_delivery_radius_km') IS DISTINCT FROM '15' THEN
    RAISE EXCEPTION '672: the radius column default is not 15';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.platform_settings'::regclass
                    AND conname = 'platform_settings_default_radius_check') THEN
    RAISE EXCEPTION '672: the radius range check is missing';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '672: create_order lost the platform fallback';
  END IF;
  IF position('default_max_delivery_radius_km' in v_def) = 0 THEN
    RAISE EXCEPTION '672: create_order does not read the platform default';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '672: create_order lost the out-of-zone rejection';
  END IF;
  -- the merchant's own numbers must still be consulted first
  IF position('delivery_zones' in v_def) = 0
     OR position('max_delivery_radius_km' in v_def) = 0 THEN
    RAISE EXCEPTION '672: create_order lost the merchant radius precedence';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '672: authenticated lost EXECUTE on create_order';
  END IF;
END
$apply$;

-- ─── 3. the admin setter ──────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_set_default_delivery_radius(p_km numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_km numeric(6,2);
BEGIN
  -- SETTINGS_EDIT is not in the default admin matrix, so it reaches an admin
  -- only as a deliberate grant (or the owner, who holds every permission).
  IF NOT public.has_permission('SETTINGS_EDIT') THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT required';
  END IF;
  -- Platform-wide value, not a regional one: owner or a country-level admin.
  IF NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
    RAISE EXCEPTION 'insufficient_privilege: the default delivery radius is platform-wide (owner or country scope)';
  END IF;
  IF p_km IS NULL OR p_km < 1 OR p_km > 200 THEN
    RAISE EXCEPTION 'invalid_radius: must be between 1 and 200 km';
  END IF;

  v_km := round(p_km, 2);
  UPDATE public.platform_settings
     SET default_max_delivery_radius_km = v_km,
         updated_at = now()
   WHERE id = 'default';

  PERFORM public.write_audit(
    'PLATFORM_DELIVERY_RADIUS_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('default_max_delivery_radius_km', v_km,
                       'actor', auth.uid()::text));

  RETURN jsonb_build_object('default_max_delivery_radius_km', v_km);
END
$fn$;
REVOKE ALL ON FUNCTION public.admin_set_default_delivery_radius(numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_default_delivery_radius(numeric) TO authenticated, service_role;

-- ─── 4. the permission backstop on a direct table write ───────────────────
CREATE OR REPLACE FUNCTION public.guard_default_delivery_radius()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- Server-side writes (auth.uid() IS NULL: migrations, jobs, service role)
  -- pass; a client write of this column needs SETTINGS_EDIT.
  -- Same pair as admin_set_default_delivery_radius: SETTINGS_EDIT, held at
  -- platform scope. The UPDATE policy is 367's _is_country_admin_uid(), so this
  -- fires in practice for a country-level admin with no SETTINGS_EDIT - the one
  -- the policy admits and the permission does not. The scope half covers the
  -- other direction: has_permission('SETTINGS_EDIT') alone is satisfied by a
  -- grant held in any single region, and _admin_write_scope(_ops_scope_region
  -- (NULL)) alone is satisfied by any country-level admin regardless of
  -- permission, so neither half is enough on its own.
  IF auth.uid() IS NOT NULL
     AND NEW.default_max_delivery_radius_km IS DISTINCT FROM OLD.default_max_delivery_radius_km
     AND NOT (public.has_permission('SETTINGS_EDIT')
              AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change the default delivery radius';
  END IF;
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION public.guard_default_delivery_radius() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_guard_default_delivery_radius ON public.platform_settings;
CREATE TRIGGER trg_guard_default_delivery_radius
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_default_delivery_radius();

DO $post$
BEGIN
  IF to_regprocedure('public.admin_set_default_delivery_radius(numeric)') IS NULL THEN
    RAISE EXCEPTION '672: the admin setter is missing';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_set_default_delivery_radius(numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '672: authenticated cannot call the admin setter';
  END IF;
  IF has_function_privilege('anon', 'public.admin_set_default_delivery_radius(numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '672: anon can call the admin setter';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_default_delivery_radius') THEN
    RAISE EXCEPTION '672: the radius guard trigger is missing';
  END IF;
  IF (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id = 'default') <> 15 THEN
    RAISE EXCEPTION '672: the live default is not 15';
  END IF;
END
$post$;
