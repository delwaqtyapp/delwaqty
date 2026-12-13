-- Run after 1278. Synthetic, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1278: the stock lane's admin door resolves the admin's write scope from the merchant's region,
-- the way 359 and 617 do everywhere else, instead of trusting bare is_admin().
--
-- Proves, for every door 1278 touched:
--   A. catalog: none of the five policies names is_admin, all five name
--      _merchant_owner_or_scoped_admin, and pos_stock_apply's live body carries the helper and no
--      is_admin() at all;
--   B. behaviour, outside: a region-scoped admin whose assignment does not cover the merchant's
--      region reads zero rows from each of the five tables and is refused FORBIDDEN by
--      pos_stock_apply;
--   C. behaviour, inside: the admin whose assignment does cover it reads the rows and is not
--      refused, and a receive through pos_stock_apply actually writes;
--   D. an active admin with no assignment at all is refused - this is the case 1239's is_admin()
--      gave away, because _admin_write_scope returns false for an unassigned admin;
--   E. the merchant owner and the platform owner are unaffected, and a plain customer is refused.
--
-- The fixture derives its "inside" region from the database rather than assuming one:
-- v_scope := _ops_scope_region(_merchant_region_id(synthetic merchant)). If the database cannot
-- produce a scope region, or if the "outside" admin turns out to cover it, the test raises instead
-- of passing vacuously.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $setup$
DECLARE
  v_scope uuid;
  v_root  uuid;
  v_out   uuid;
BEGIN
  -- identities
  INSERT INTO public.users (id, email, full_name, role, account_status) VALUES
    ('ffff0000-0000-4000-8000-000000000001','t1278-out@fixture','T1278 admin out','admin','active'),
    ('ffff0000-0000-4000-8000-000000000002','t1278-in@fixture','T1278 admin in','admin','active'),
    ('ffff0000-0000-4000-8000-000000000003','t1278-none@fixture','T1278 admin unassigned','admin','active'),
    ('ffff0000-0000-4000-8000-000000000004','t1278-owner@fixture','T1278 merchant owner','merchant','active'),
    ('ffff0000-0000-4000-8000-000000000005','t1278-stranger@fixture','T1278 customer','customer','active')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.admin_management (admin_id, supervisor_id, is_active) VALUES
    ('ffff0000-0000-4000-8000-000000000001','ffff0000-0000-4000-8000-000000000002', true),
    ('ffff0000-0000-4000-8000-000000000002','ffff0000-0000-4000-8000-000000000001', true),
    ('ffff0000-0000-4000-8000-000000000003','ffff0000-0000-4000-8000-000000000001', true)
  ON CONFLICT (admin_id) DO NOTHING;

  INSERT INTO public.merchants (id, owner_user_id, name, email, type, status, latitude, longitude)
  VALUES ('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000004',
          'T1278 shop','t1278@fixture','restaurant','active', 30.0444, 31.2357)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.products (id, merchant_id, name, price)
  VALUES ('ffff0000-0000-4000-8000-000000000021','ffff0000-0000-4000-8000-000000000011','T1278 product', 10)
  ON CONFLICT (id) DO NOTHING;

  -- the region the database itself resolves for that merchant, through the same helpers the door uses
  v_scope := public._ops_scope_region(public._merchant_region_id('ffff0000-0000-4000-8000-000000000011'));
  IF v_scope IS NULL THEN
    RAISE EXCEPTION 'test 1278: _ops_scope_region returned NULL for the synthetic merchant, so no scoped admin can be exercised; refusing rather than passing';
  END IF;

  SELECT r.id INTO v_root FROM public.regions r WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF v_root IS NULL THEN
    RAISE EXCEPTION 'test 1278: there is no root region, so an out-of-scope admin cannot be built; refusing rather than passing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE role = 'owner') THEN
    RAISE EXCEPTION 'test 1278: no owner account exists, so the owner half cannot be exercised; refusing rather than passing';
  END IF;

  -- a region that cannot cover v_scope: a fresh child of the root, since coverage runs downward
  INSERT INTO public.regions (id, code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES ('ffff0000-0000-4000-8000-000000000031','T1278-OUT', v_root, 'EG','city','خارج','T1278 out of scope')
  ON CONFLICT (id) DO NOTHING;
  v_out := 'ffff0000-0000-4000-8000-000000000031';

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope) VALUES
    ('ffff0000-0000-4000-8000-000000000001', v_out,  'self'),
    ('ffff0000-0000-4000-8000-000000000002', v_scope,'self')
  ON CONFLICT DO NOTHING;

  IF public._admin_covers_region('ffff0000-0000-4000-8000-000000000001', v_scope) THEN
    RAISE EXCEPTION 'test 1278: the out-of-scope admin covers the merchant region, so the negative case would be vacuous; refusing';
  END IF;
  IF NOT public._admin_covers_region('ffff0000-0000-4000-8000-000000000002', v_scope) THEN
    RAISE EXCEPTION 'test 1278: the in-scope admin does not cover the merchant region, so the positive case would be vacuous; refusing';
  END IF;

  -- one row behind each of the five doors, so a zero result means "filtered", not "empty table"
  INSERT INTO public.pos_stock_batches (merchant_id, product_id, batch_no)
  VALUES ('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000021','T1278-B');
  INSERT INTO public.pos_stock_receipts (merchant_id, supplier, total_cost)
  VALUES ('ffff0000-0000-4000-8000-000000000011','T1278 supplier', 1);
  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  SELECT b.id, b.product_id, 'store', 1 FROM public.pos_stock_batches b
   WHERE b.merchant_id = 'ffff0000-0000-4000-8000-000000000011';
  INSERT INTO public.pos_stock_ops (merchant_id, client_op_id, product_id, op, applied_by)
  VALUES ('ffff0000-0000-4000-8000-000000000011', gen_random_uuid(),
          'ffff0000-0000-4000-8000-000000000021','count','ffff0000-0000-4000-8000-000000000004');
  INSERT INTO public.pos_alert_dismissals (merchant_id, product_id, rule, dedupe_key, dismissed_by)
  VALUES ('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000021',
          'low_stock','T1278-key','ffff0000-0000-4000-8000-000000000004');
END
$setup$;

-- ─── A. catalog ─────────────────────────────────────────────────────────────
DO $catalog$
DECLARE
  v_bad text;
  v_def text;
BEGIN
  SELECT string_agg(policyname, ', ') INTO v_bad FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename IN ('pos_stock_batches','pos_stock_receipts','pos_stock_levels','pos_stock_ops','pos_alert_dismissals')
     AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%is_admin%';
  ASSERT v_bad IS NULL, 'a stock policy still names is_admin: ' || coalesce(v_bad,'');

  SELECT string_agg(policyname, ', ') INTO v_bad FROM pg_policies
   WHERE schemaname = 'public'
     AND policyname IN ('pos_stock_batches_owner','pos_stock_receipts_owner','pos_stock_levels_owner',
                        'pos_stock_ops_owner','pos_alert_dismissals_owner')
     AND (coalesce(qual,'') || coalesce(with_check,'')) NOT LIKE '%_merchant_owner_or_scoped_admin%';
  ASSERT v_bad IS NULL, 'a stock policy does not use the scoped helper: ' || coalesce(v_bad,'');

  v_def := pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname = 'pos_stock_apply'
                                AND pronamespace = 'public'::regnamespace));
  ASSERT position('_merchant_owner_or_scoped_admin(p_merchant_id)' in v_def) > 0,
    'pos_stock_apply does not authorise through the scoped helper';
  ASSERT position('is_admin()' in v_def) = 0, 'pos_stock_apply still calls is_admin()';
END
$catalog$;

-- ─── B. outside the region ──────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000001', true);

DO $outside$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.pos_stock_batches WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'an out-of-region admin reads pos_stock_batches rows (' || v_n || ')';
  SELECT count(*) INTO v_n FROM public.pos_stock_receipts WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'an out-of-region admin reads pos_stock_receipts rows (' || v_n || ')';
  SELECT count(*) INTO v_n FROM public.pos_stock_levels l JOIN public.pos_stock_batches b ON b.id = l.batch_id
   WHERE b.merchant_id = v_m;
  ASSERT v_n = 0, 'an out-of-region admin reads pos_stock_levels rows (' || v_n || ')';
  SELECT count(*) INTO v_n FROM public.pos_stock_ops WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'an out-of-region admin reads pos_stock_ops rows (' || v_n || ')';
  SELECT count(*) INTO v_n FROM public.pos_alert_dismissals WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'an out-of-region admin reads pos_alert_dismissals rows (' || v_n || ')';

  ASSERT public.pos_stock_apply(v_m, v_p, 'receive', 5) ->> 'code' = 'FORBIDDEN',
    'pos_stock_apply did not refuse an out-of-region admin: ' || public.pos_stock_apply(v_m, v_p, 'receive', 5)::text;
END
$outside$;

-- ─── C. inside the region ───────────────────────────────────────────────────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000002', true);

DO $inside$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_n int;
  v_r jsonb;
BEGIN
  SELECT count(*) INTO v_n FROM public.pos_stock_batches WHERE merchant_id = v_m;
  ASSERT v_n > 0, 'an in-region admin cannot read pos_stock_batches';
  SELECT count(*) INTO v_n FROM public.pos_stock_receipts WHERE merchant_id = v_m;
  ASSERT v_n > 0, 'an in-region admin cannot read pos_stock_receipts';
  SELECT count(*) INTO v_n FROM public.pos_stock_levels l JOIN public.pos_stock_batches b ON b.id = l.batch_id
   WHERE b.merchant_id = v_m;
  ASSERT v_n > 0, 'an in-region admin cannot read pos_stock_levels';
  SELECT count(*) INTO v_n FROM public.pos_stock_ops WHERE merchant_id = v_m;
  ASSERT v_n > 0, 'an in-region admin cannot read pos_stock_ops';
  SELECT count(*) INTO v_n FROM public.pos_alert_dismissals WHERE merchant_id = v_m;
  ASSERT v_n > 0, 'an in-region admin cannot read pos_alert_dismissals';

  v_r := public.pos_stock_apply(v_m, v_p, 'receive', 5);
  ASSERT v_r ->> 'code' IS DISTINCT FROM 'FORBIDDEN', 'pos_stock_apply refused an in-region admin';
  ASSERT coalesce((v_r ->> 'ok')::boolean, false), 'an in-region admin could not receive stock: ' || v_r::text;
END
$inside$;

-- ─── D. an active admin with no assignment ──────────────────────────────────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000003', true);

DO $unassigned$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.pos_stock_batches WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'an unassigned admin reads pos_stock_batches rows (' || v_n || ')';
  ASSERT public.pos_stock_apply(v_m, v_p, 'receive', 5) ->> 'code' = 'FORBIDDEN',
    'pos_stock_apply did not refuse an unassigned admin';
END
$unassigned$;

-- ─── E. the merchant owner, the platform owner, a plain customer ────────────
SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000004', true);
DO $owner$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.pos_stock_batches WHERE merchant_id = v_m;
  ASSERT v_n > 0, 'the merchant owner cannot read their own pos_stock_batches';
  ASSERT public.pos_stock_apply(v_m, v_p, 'receive', 5) ->> 'code' IS DISTINCT FROM 'FORBIDDEN',
    'pos_stock_apply refused the merchant owner';
END
$owner$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000005', true);
DO $stranger$
DECLARE
  v_m uuid := 'ffff0000-0000-4000-8000-000000000011';
  v_p uuid := 'ffff0000-0000-4000-8000-000000000021';
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.pos_stock_batches WHERE merchant_id = v_m;
  ASSERT v_n = 0, 'a customer reads pos_stock_batches rows';
  ASSERT public.pos_stock_apply(v_m, v_p, 'receive', 5) ->> 'code' = 'FORBIDDEN',
    'pos_stock_apply did not refuse a customer';
END
$stranger$;

RESET ROLE;

-- the platform owner: whoever holds the owner role in this database
SELECT set_config('request.jwt.claim.sub',
                  (SELECT u.id::text FROM public.users u WHERE u.role = 'owner' ORDER BY u.created_at LIMIT 1),
                  true);
SET LOCAL ROLE authenticated;
DO $platform_owner$
BEGIN
  ASSERT public.pos_stock_apply('ffff0000-0000-4000-8000-000000000011',
                                'ffff0000-0000-4000-8000-000000000021','receive',5) ->> 'code'
         IS DISTINCT FROM 'FORBIDDEN', 'pos_stock_apply refused the platform owner';
END
$platform_owner$;

ROLLBACK;
