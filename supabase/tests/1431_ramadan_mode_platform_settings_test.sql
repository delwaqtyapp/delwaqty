-- pgTAP: 1431 adds Ramadan mode settings to platform_settings, default
-- off, owner-only. Rollback-only synthetic accounts. No orders, no money.
--
-- A non-owner COUNTRY admin is the case that matters: the platform_settings
-- UPDATE policy admits a country admin (367), so the UPDATE reaches the
-- guard trigger and the guard is what refuses it. The refusal is asserted
-- by its own message, so an UPDATE that matched no row (the policy
-- filtering it out before the guard) fails this file instead of passing
-- it. The owner, through the same policy and the same role, sets the
-- window. Behaviour only: no assertion reads the guard's source text
-- (AGENTS.md R13), and nothing here reads a clock; the Ramadan dates are
-- fixture values, not a claim about the real calendar.
BEGIN;
SELECT plan(9);

CREATE TEMP TABLE t1431 (
  owner_uid uuid, admin_uid uuid, region_id uuid,
  admin_toggle_outcome text, admin_dates_outcome text,
  owner_outcome text, bad_range_outcome text
) ON COMMIT DROP;
INSERT INTO t1431(owner_uid, admin_uid, region_id)
VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

-- Fixtures, as postgres with no claim: the guard skips callers with no auth.uid().
INSERT INTO auth.users(id, email)
SELECT owner_uid, owner_uid::text || '@zz1431.example.invalid' FROM t1431
UNION ALL
SELECT admin_uid, admin_uid::text || '@zz1431.example.invalid' FROM t1431;
INSERT INTO public.users(id, email, role, role_key)
SELECT owner_uid, owner_uid::text || '@zz1431.example.invalid', 'owner', 'owner' FROM t1431
UNION ALL
SELECT admin_uid, admin_uid::text || '@zz1431.example.invalid', 'admin', 'operations_admin' FROM t1431
ON CONFLICT (id) DO UPDATE SET role = excluded.role, role_key = excluded.role_key;
-- The non-owner admin is a country admin: active, with a descendants
-- assignment on a top-level region (same fixture as 1378's admin).
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
SELECT admin_uid, owner_uid, true FROM t1431
ON CONFLICT (admin_id) DO UPDATE SET is_active = true;
INSERT INTO public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
SELECT region_id, 'EG-1431-' || left(region_id::text, 8), NULL, 'EG', 'country',
       'مصر (اختبار 1431)', 'Egypt (1431 test)'
  FROM t1431
ON CONFLICT DO NOTHING;
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT admin_uid, region_id, 'descendants' FROM t1431
ON CONFLICT DO NOTHING;

-- Known starting point: mode off, nothing set.
UPDATE public.platform_settings
   SET ramadan_mode_enabled = false,
       ramadan_start_date = NULL,
       ramadan_end_date = NULL,
       ramadan_iftar_time = NULL,
       ramadan_suhoor_time = NULL
 WHERE id = 'default';

SELECT ok((SELECT public._is_country_admin_uid(admin_uid) AND NOT public._is_owner_uid(admin_uid) FROM t1431),
          'fixture: the admin is a country admin and not the owner');
SELECT ok((SELECT public._is_owner_uid(owner_uid) FROM t1431),
          'fixture: the owner is the owner');
SELECT ok((SELECT NOT ramadan_mode_enabled
              AND ramadan_start_date IS NULL AND ramadan_end_date IS NULL
              AND ramadan_iftar_time IS NULL AND ramadan_suhoor_time IS NULL
             FROM public.platform_settings WHERE id = 'default'),
          'Ramadan mode starts off with no dates or times set');

DO $$
DECLARE
  v_admin uuid := (SELECT admin_uid FROM t1431);
  v_owner uuid := (SELECT owner_uid FROM t1431);
  v_outcome text;
  v_rows integer;
BEGIN
  -- 1. Non-owner admin flips the switch: refused by the guard.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings SET ramadan_mode_enabled = true WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'no error, rows=' || v_rows;
  EXCEPTION WHEN raise_exception THEN
    v_outcome := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  UPDATE t1431 SET admin_toggle_outcome = v_outcome;

  -- 2. Non-owner admin sets the window without the switch: refused too.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings
       SET ramadan_start_date = DATE '2027-02-18',
           ramadan_iftar_time = TIME '17:58'
     WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'no error, rows=' || v_rows;
  EXCEPTION WHEN raise_exception THEN
    v_outcome := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  UPDATE t1431 SET admin_dates_outcome = v_outcome;

  -- 3. The owner sets the whole window: accepted, one row.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings
       SET ramadan_mode_enabled = true,
           ramadan_start_date = DATE '2027-02-18',
           ramadan_end_date = DATE '2027-03-19',
           ramadan_iftar_time = TIME '17:58',
           ramadan_suhoor_time = TIME '04:12'
     WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'rows=' || v_rows;
  EXCEPTION WHEN OTHERS THEN
    v_outcome := 'error: ' || SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE t1431 SET owner_outcome = v_outcome;

  -- 4. An end date before the start date is refused by the check
  -- constraint, whoever writes it.
  BEGIN
    UPDATE public.platform_settings
       SET ramadan_end_date = DATE '2027-02-01'
     WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'no error, rows=' || v_rows;
  EXCEPTION WHEN check_violation THEN
    v_outcome := 'check_violation';
  END;
  UPDATE t1431 SET bad_range_outcome = v_outcome;
END $$;

SELECT is((SELECT admin_toggle_outcome FROM t1431),
          'Only the platform owner can change Ramadan mode settings',
          'a non-owner country admin cannot switch Ramadan mode on');
SELECT is((SELECT admin_dates_outcome FROM t1431),
          'Only the platform owner can change Ramadan mode settings',
          'a non-owner country admin cannot set the Ramadan window either');
SELECT is((SELECT owner_outcome FROM t1431), 'rows=1',
          'the owner sets the window through the same policy and role');
SELECT ok((SELECT ramadan_mode_enabled
              AND ramadan_start_date = DATE '2027-02-18'
              AND ramadan_end_date = DATE '2027-03-19'
              AND ramadan_iftar_time = TIME '17:58'
              AND ramadan_suhoor_time = TIME '04:12'
             FROM public.platform_settings WHERE id = 'default'),
          'the row holds the owner''s window and none of the refused writes');
SELECT is((SELECT bad_range_outcome FROM t1431), 'check_violation',
          'an end date before the start date is refused');
SELECT ok((SELECT ramadan_end_date = DATE '2027-03-19'
             FROM public.platform_settings WHERE id = 'default'),
          'the refused range write changed nothing');

SELECT * FROM finish();
ROLLBACK;
