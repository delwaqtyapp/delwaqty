-- Run after 1279. Synthetic, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1279: the rest of the stock lane resolves an admin's write scope from the merchant's region, and
-- the one door that cannot be scoped is closed rather than kept.
--
-- WHAT THIS PROVES. Catalog: the four live function bodies carry the scoped helper and no longer call
-- is_admin() at all; the two policies carry the helper; the backfill log has no authenticated policy;
-- and no policy on any pos_% table names is_admin. Behaviour: for each of the four functions, an admin
-- whose assignment does not cover the merchant's region is refused with FORBIDDEN, and the admin whose
-- assignment does cover it is not refused with FORBIDDEN. The refusal is an exception, not a jsonb
-- code, so each call is made inside a sub-block that records SQLERRM and the assertion is on the
-- message: FORBIDDEN for the outside admin, anything-but-FORBIDDEN for the inside one, which is what
-- separates the door from every other reason a call can fail.
--
-- WHAT IT DOES NOT PROVE, stated here because a fixture that skips the thing under test proves the
-- expression parses and nothing else. The two policies (pos_stock_reconcile_read, pos_stock_flags_read)
-- do not exist on the from-empty chain this was proved against - the chain never created them - so
-- there was no pre-1279 policy for 1279 to replace, and this test cannot exercise their RLS behaviour
-- here. It asserts their definitions and nothing more. On a database that carries them, the missing
-- half is: insert one row per table as the owner, then read as the outside admin (0 rows), the inside
-- admin (1 row) and a customer (0 rows). That is the first thing to add, not the last.
-- The same limit applies to the region mapping: this proves the door's logic and not that production's
-- region tree maps any merchant where you think it does.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $catalog$
DECLARE
  v_bad text;
  v_fn  text;
  v_def text;
BEGIN
  SELECT string_agg(policyname || ' on ' || tablename, ', ') INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public' AND tablename LIKE 'pos_%'
     AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%is_admin%';
  ASSERT v_bad IS NULL, 'a pos_% policy still names is_admin: ' || coalesce(v_bad,'');

  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public'
                      AND tablename='pos_stock_backfill_log' AND policyname='pos_stock_backfill_log_admin'),
    'pos_stock_backfill_log_admin is still there, so the door that cannot be scoped is still open';

  SELECT string_agg(policyname || ' on ' || tablename, ', ') INTO v_bad
    FROM pg_policies
   WHERE schemaname='public'
     AND policyname IN ('pos_stock_reconcile_read','pos_stock_flags_read')
     AND (coalesce(qual,'') || coalesce(with_check,'')) NOT LIKE '%_merchant_owner_or_scoped_admin%';
  ASSERT v_bad IS NULL, 'a stock read policy does not use the scoped helper: ' || coalesce(v_bad,'');

  FOREACH v_fn IN ARRAY ARRAY['cashier_inventory_board','cashier_alert_dismiss','cashier_shortage_list','cashier_stock_reconcile_resolve'] LOOP
    v_def := pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname = v_fn AND pronamespace='public'::regnamespace));
    ASSERT position('_merchant_owner_or_scoped_admin(p_merchant_id)' in v_def) > 0,
      v_fn || ' does not authorise through the scoped helper';
    ASSERT position('is_admin()' in v_def) = 0, v_fn || ' still calls is_admin()';
  END LOOP;
END
$catalog$;

-- the same identities and region shape as 1278's test: outside, inside, unassigned, owner, customer
DO $setup$
DECLARE
  v_scope uuid;
  v_root  uuid;
  v_out   uuid;
BEGIN
  INSERT INTO public.users (id, email, full_name, role, account_status) VALUES
    ('ffff0000-0000-4000-8000-000000000001','t1279-out@fixture','T1279 admin out','admin','active'),
    ('ffff0000-0000-4000-8000-000000000002','t1279-in@fixture','T1279 admin in','admin','active'),
    ('ffff0000-0000-4000-8000-000000000004','t1279-owner@fixture','T1279 merchant owner','merchant','active'),
    ('ffff0000-0000-4000-8000-000000000005','t1279-stranger@fixture','T1279 customer','customer','active')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.admin_management (admin_id, supervisor_id, is_active) VALUES
    ('ffff0000-0000-4000-8000-000000000001','ffff0000-0000-4000-8000-000000000002', true),
    ('ffff0000-0000-4000-8000-000000000002','ffff0000-0000-4000-8000-000000000001', true)
  ON CONFLICT (admin_id) DO NOTHING;
  INSERT INTO public.merchants (id, owner_user_id, name, email, type, status, latitude, longitude)
  VALUES ('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000004',
          'T1279 shop','t1279@fixture','restaurant','active', 30.0444, 31.2357)
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.products (id, merchant_id, name, price)
  VALUES ('ffff0000-0000-4000-8000-000000000021','ffff0000-0000-4000-8000-000000000011','T1279 product', 10)
  ON CONFLICT (id) DO NOTHING;

  v_scope := public._ops_scope_region(public._merchant_region_id('ffff0000-0000-4000-8000-000000000011'));
  IF v_scope IS NULL THEN RAISE EXCEPTION 'test 1279: no scope region for the synthetic merchant; refusing rather than passing'; END IF;
  SELECT id INTO v_root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NULL THEN RAISE EXCEPTION 'test 1279: no root region; refusing rather than passing'; END IF;
  INSERT INTO public.regions (id, code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES ('ffff0000-0000-4000-8000-000000000031','T1279-OUT', v_root, 'EG','city','خارج','T1279 out of scope')
  ON CONFLICT (id) DO NOTHING;
  v_out := 'ffff0000-0000-4000-8000-000000000031';
  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope) VALUES
    ('ffff0000-0000-4000-8000-000000000001', v_out,  'self'),
    ('ffff0000-0000-4000-8000-000000000002', v_scope,'self')
  ON CONFLICT DO NOTHING;
  IF public._admin_covers_region('ffff0000-0000-4000-8000-000000000001', v_scope) THEN
    RAISE EXCEPTION 'test 1279: the out-of-scope admin covers the merchant region; the negative case would be vacuous';
  END IF;
END
$setup$;

SET LOCAL ROLE authenticated;

-- ─── outside the region: every one of the four doors must say FORBIDDEN ─────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000001', true);
DO $outside$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_msg text;
  v_r jsonb;
BEGIN
  v_msg := NULL;
  BEGIN PERFORM public.cashier_inventory_board(v_m, 5, 30); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', 'cashier_inventory_board did not refuse an out-of-region admin (got: ' || coalesce(v_msg,'no error') || ')';

  v_msg := NULL;
  BEGIN PERFORM public.cashier_alert_dismiss(v_m, v_p, 'low_stock', 'T1279', gen_random_uuid()); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', 'cashier_alert_dismiss did not refuse an out-of-region admin (got: ' || coalesce(v_msg,'no error') || ')';

  v_msg := NULL;
  BEGIN PERFORM public.cashier_shortage_list(v_m, 5); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', 'cashier_shortage_list did not refuse an out-of-region admin (got: ' || coalesce(v_msg,'no error') || ')';

  -- this one answers with a code instead of raising: two refusal shapes in one lane, both asserted
  v_r := public.cashier_stock_reconcile_resolve(v_m, v_p, 'set_zero', 0);
  ASSERT v_r ->> 'code' = 'FORBIDDEN', 'cashier_stock_reconcile_resolve did not refuse an out-of-region admin (got: ' || v_r::text || ')';
END
$outside$;

-- ─── inside the region: the door must not be what refuses them ─────────────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000002', true);
DO $inside$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_msg text;
  v_r jsonb;
BEGIN
  v_msg := NULL;
  BEGIN PERFORM public.cashier_inventory_board(v_m, 5, 30); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NULL OR v_msg NOT LIKE '%Not authorized%', 'cashier_inventory_board refused an in-region admin: ' || coalesce(v_msg,'');

  v_msg := NULL;
  BEGIN PERFORM public.cashier_alert_dismiss(v_m, v_p, 'low_stock', 'T1279-in', gen_random_uuid()); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NULL OR v_msg NOT LIKE '%Not authorized%', 'cashier_alert_dismiss refused an in-region admin: ' || coalesce(v_msg,'');

  v_msg := NULL;
  BEGIN PERFORM public.cashier_shortage_list(v_m, 5); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NULL OR v_msg NOT LIKE '%Not authorized%', 'cashier_shortage_list refused an in-region admin: ' || coalesce(v_msg,'');

  v_r := public.cashier_stock_reconcile_resolve(v_m, v_p, 'set_zero', 0);
  ASSERT v_r ->> 'code' IS DISTINCT FROM 'FORBIDDEN', 'cashier_stock_reconcile_resolve refused an in-region admin: ' || v_r::text;
END
$inside$;

-- ─── the merchant owner still gets in, and a customer still does not ───────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000004', true);
DO $owner$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_msg text;
BEGIN
  v_msg := NULL;
  BEGIN PERFORM public.cashier_inventory_board(v_m, 5, 30); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NULL OR v_msg NOT LIKE '%Not authorized%', 'cashier_inventory_board refused the merchant owner: ' || coalesce(v_msg,'');
END
$owner$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000005', true);
DO $stranger$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_msg text;
BEGIN
  v_msg := NULL;
  BEGIN PERFORM public.cashier_inventory_board(v_m, 5, 30); EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', 'cashier_inventory_board did not refuse a customer (got: ' || coalesce(v_msg,'no error') || ')';
END
$stranger$;

RESET ROLE;
ROLLBACK;
