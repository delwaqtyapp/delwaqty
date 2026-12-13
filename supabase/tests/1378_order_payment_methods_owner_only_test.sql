-- pgTAP: 1378 makes platform_settings.order_payment_methods owner-only.
-- Rollback-only synthetic accounts. No orders, no money.
--
-- A non-owner COUNTRY admin is the case that matters: the platform_settings
-- UPDATE policy admits a country admin (367), so the UPDATE reaches the guard
-- trigger and the guard is what refuses it. The refusal is asserted by its own
-- message, so an UPDATE that matched no row (the policy filtering it out before
-- the guard) fails this file instead of passing it. The owner, through the same
-- policy and the same role, changes the list. Behaviour only: no assertion reads
-- the guard's source text (AGENTS.md R13), and nothing here reads a clock.
BEGIN;
SELECT plan(7);

CREATE TEMP TABLE t1378 (
  owner_uid uuid, admin_uid uuid, region_id uuid,
  admin_outcome text, owner_outcome text, admin_other_outcome text
) ON COMMIT DROP;
INSERT INTO t1378(owner_uid, admin_uid, region_id)
VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

-- Fixtures, as postgres with no claim: the guard skips callers with no auth.uid().
INSERT INTO auth.users(id, email)
SELECT owner_uid, owner_uid::text || '@zz1378.example.invalid' FROM t1378
UNION ALL
SELECT admin_uid, admin_uid::text || '@zz1378.example.invalid' FROM t1378;
INSERT INTO public.users(id, email, role, role_key)
SELECT owner_uid, owner_uid::text || '@zz1378.example.invalid', 'owner', 'owner' FROM t1378
UNION ALL
SELECT admin_uid, admin_uid::text || '@zz1378.example.invalid', 'admin', 'operations_admin' FROM t1378
ON CONFLICT (id) DO UPDATE SET role = excluded.role, role_key = excluded.role_key;
-- The non-owner admin is a country admin: active, with a descendants
-- assignment on a top-level region (same fixture as 1317's admin2).
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
SELECT admin_uid, owner_uid, true FROM t1378
ON CONFLICT (admin_id) DO UPDATE SET is_active = true;
INSERT INTO public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
SELECT region_id, 'EG-1378-' || left(region_id::text, 8), NULL, 'EG', 'country',
       'مصر (اختبار 1378)', 'Egypt (1378 test)'
  FROM t1378
ON CONFLICT DO NOTHING;
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT admin_uid, region_id, 'descendants' FROM t1378
ON CONFLICT DO NOTHING;

UPDATE public.platform_settings SET order_payment_methods = '{cash}' WHERE id = 'default';

SELECT ok((SELECT public._is_country_admin_uid(admin_uid) AND NOT public._is_owner_uid(admin_uid) FROM t1378),
          'fixture: the admin is a country admin and not the owner');
SELECT ok((SELECT public._is_owner_uid(owner_uid) FROM t1378),
          'fixture: the owner is the owner');

DO $$
DECLARE
  v_admin uuid := (SELECT admin_uid FROM t1378);
  v_owner uuid := (SELECT owner_uid FROM t1378);
  v_outcome text;
  v_rows integer;
BEGIN
  -- 1. Non-owner admin writes the list: refused by the guard.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings SET order_payment_methods = '{cash,instapay}' WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'no error, rows=' || v_rows;
  EXCEPTION WHEN raise_exception THEN
    v_outcome := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  UPDATE t1378 SET admin_outcome = v_outcome;

  -- 2. Non-owner admin clears the list (NULL = every method on): refused too.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings SET order_payment_methods = NULL WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'no error, rows=' || v_rows;
  EXCEPTION WHEN raise_exception THEN
    v_outcome := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  UPDATE t1378 SET admin_other_outcome = v_outcome;

  -- 3. The owner writes the list: accepted, one row.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    UPDATE public.platform_settings SET order_payment_methods = '{cash,instapay}' WHERE id = 'default';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_outcome := 'rows=' || v_rows;
  EXCEPTION WHEN OTHERS THEN
    v_outcome := 'error: ' || SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE t1378 SET owner_outcome = v_outcome;
END $$;

SELECT is((SELECT admin_outcome FROM t1378),
          'Only the platform owner can change the order payment methods',
          'a non-owner country admin cannot switch a payment method on');
SELECT is((SELECT admin_other_outcome FROM t1378),
          'Only the platform owner can change the order payment methods',
          'a non-owner country admin cannot lift the restriction by clearing the list');
SELECT is((SELECT owner_outcome FROM t1378), 'rows=1',
          'the owner changes the list through the same policy and role');
SELECT is((SELECT order_payment_methods FROM public.platform_settings WHERE id = 'default'),
          '{cash,instapay}'::text[],
          'the list holds the owner''s value and none of the refused ones');
SELECT ok(public._order_payment_method_enabled('instapay'),
          'the owner''s change takes effect: instapay is allowed');

SELECT * FROM finish();
ROLLBACK;
