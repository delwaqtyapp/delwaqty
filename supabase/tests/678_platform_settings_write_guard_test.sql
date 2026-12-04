-- Run after 393 + 672 + 678. Fixtures rolled back.
-- Verifies (R4-08 / V1-025):
--   A. the hole, closed: a country admin WITHOUT SETTINGS_EDIT can no longer
--      PATCH maintenance_mode, app_name or support_email through a direct
--      table write (367's policy admits them; no trigger used to judge them);
--   B. the operational pair stays editable for a SETTINGS_EDIT holder at
--      platform scope (the two fields the settings page leaves open to
--      non-owner admins): support_email and max_drivers_per_zone;
--   C. even a SETTINGS_EDIT holder cannot touch the owner-only fields
--      (maintenance_mode, app_name) - the Round 4 test-admin profile, which
--      holds every code, is refused there;
--   D. the radius is untouched by 678: the SETTINGS_EDIT holder's direct
--      radius write still passes (672's own gate), the no-code admin's
--      still fails (672's gate);
--   E. the owner path is unchanged: the owner can change anything;
--   F. the guards and triggers are in place (393, 672, 678).
BEGIN;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT 'P0001') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  own_u  uuid := gen_random_uuid();
  a1     uuid := gen_random_uuid();
  a2     uuid := gen_random_uuid();
  root_r uuid;
  leaf_r uuid := gen_random_uuid();
  v_bool boolean;
  v_text text;
  v_int  int;
  v_km   numeric;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own_u,a1,a2]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer' FROM unnest(ARRAY[own_u,a1,a2]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id = own_u;
  UPDATE public.users SET role='admin' WHERE id IN (a1, a2);

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    root_r := gen_random_uuid();
    INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (root_r,'ZZ678ROOT','country','678 root',NULL);
  END IF;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
  VALUES (leaf_r,'ZZ678LEAF','area','678 leaf','zz678leaf',root_r);

  -- Both are country admins (root region, scope descendants); only a1 holds
  -- SETTINGS_EDIT, and only at the root region.
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (a1, own_u, true), (a2, own_u, true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (a1, root_r, 'descendants'),
         (a2, root_r, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
  VALUES (a1,'SETTINGS_EDIT',root_r,own_u);

  -- ─── A. no-code country admin: every direct write refused ─────────────
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a2,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET maintenance_mode = true WHERE id = ''default''',
    'A1: no-code admin toggles maintenance_mode');
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET app_name = ''zz678'' WHERE id = ''default''',
    'A2: no-code admin renames the app');
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET support_email = ''zz678@x.invalid'' WHERE id = ''default''',
    'A3: no-code admin changes the support email');
  PERFORM set_config('role','none',true);

  -- ─── B. SETTINGS_EDIT holder: the operational pair passes ─────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a1,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.platform_settings SET support_email = 'zz678-b@x.invalid' WHERE id = 'default';
  SELECT support_email INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = 'zz678-b@x.invalid', format('678 B1: SETTINGS_EDIT holder could not change support_email (%s)', coalesce(v_text,'<null>'));
  UPDATE public.platform_settings SET max_drivers_per_zone = 42 WHERE id = 'default';
  SELECT max_drivers_per_zone INTO v_int FROM public.platform_settings WHERE id = 'default';
  ASSERT v_int = 42, format('678 B2: SETTINGS_EDIT holder could not change max_drivers_per_zone (%s)', coalesce(v_int::text,'<null>'));

  -- ─── C. even the SETTINGS_EDIT holder cannot touch owner-only fields ──
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET maintenance_mode = true WHERE id = ''default''',
    'C1: SETTINGS_EDIT holder toggles maintenance_mode');
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET app_name = ''zz678'' WHERE id = ''default''',
    'C2: SETTINGS_EDIT holder renames the app');

  -- ─── D. the radius keeps its own 672 gate ─────────────────────────────
  UPDATE public.platform_settings SET default_max_delivery_radius_km = 16 WHERE id = 'default';
  SELECT default_max_delivery_radius_km INTO v_km FROM public.platform_settings WHERE id = 'default';
  ASSERT v_km = 16, format('678 D1: SETTINGS_EDIT holder lost the radius write (%s)', coalesce(v_km::text,'<null>'));
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a2,'role','authenticated')::text, true);
  PERFORM pg_temp.must_fail(
    'UPDATE public.platform_settings SET default_max_delivery_radius_km = 17 WHERE id = ''default''',
    'D2: no-code admin changes the radius');
  PERFORM set_config('role','none',true);

  -- ─── E. the owner can still change anything ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.platform_settings SET maintenance_mode = true, app_name = 'zz678-owner' WHERE id = 'default';
  SELECT maintenance_mode, app_name INTO v_bool, v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_bool IS TRUE AND v_text = 'zz678-owner',
    format('678 E: owner could not change maintenance_mode/app_name (%s/%s)', coalesce(v_bool::text,'<null>'), coalesce(v_text,'<null>'));
  PERFORM set_config('role','none',true);

  -- ─── F. guards and triggers in place ──────────────────────────────────
  ASSERT to_regprocedure('public.guard_platform_settings_write()') IS NOT NULL,
    '678 F1: the write guard function is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_platform_settings_write'),
    '678 F2: the write guard trigger is missing';
  ASSERT to_regprocedure('public.guard_platform_settings_owner_fields()') IS NOT NULL,
    '678 F3: the 393 owner-fields guard is gone';
  ASSERT to_regprocedure('public.guard_default_delivery_radius()') IS NOT NULL,
    '678 F4: the 672 radius guard is gone';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_default_delivery_radius'),
    '678 F5: the 672 radius trigger is gone';
  ASSERT NOT has_function_privilege('authenticated', 'public.guard_platform_settings_write()', 'EXECUTE'),
    '678 F6: authenticated can call the guard directly';
END $$;

ROLLBACK;
