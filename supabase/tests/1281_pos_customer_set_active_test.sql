-- Run after 1281. Synthetic, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1281: CUSTOMER_INACTIVE stops being a dead end. 1190's registry row said "NOT CLEARABLE at the till:
-- nothing in this schema reactivates a POS customer", and its note said pos_customers.is_active "is read
-- by four functions and updated by none, so this state cannot be cleared through any RPC and cannot be
-- set through one either".
--
-- WHAT THIS PROVES: the setter's door (owner and in-region admin allowed; out-of-region admin,
-- unassigned admin and customer refused FORBIDDEN; a customer id belonging to another shop is NOT_FOUND
-- rather than writable), that set and clear both round-trip through the column, that anon has no
-- EXECUTE, and that the registry row now names the RPC and no longer says NOT CLEARABLE.
--
-- WHAT IT DOES NOT PROVE, and this is the sentence main's rule for this file turns on: it does not drive
-- pos_create_sale to its CUSTOMER_INACTIVE line, so "the refusal fires, then the setter clears it, then
-- the sale goes through" is NOT proved here. The ordering that rule asks for - refusal first, setter
-- second - needs a full sale fixture: an active merchant, a cashier licence, an open shift, a priced
-- product with stock and a deferred item. That is its own job and the next thing to build. Until then
-- this file proves the setter and the state it writes, and nothing about the sale that reads it.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $setup$
DECLARE
  v_scope uuid; v_root uuid; v_out uuid;
BEGIN
  INSERT INTO public.users (id, email, full_name, role, account_status) VALUES
    ('ffff0000-0000-4000-8000-000000000001','t1281-out@fixture','T1281 admin out','admin','active'),
    ('ffff0000-0000-4000-8000-000000000002','t1281-in@fixture','T1281 admin in','admin','active'),
    ('ffff0000-0000-4000-8000-000000000003','t1281-none@fixture','T1281 admin unassigned','admin','active'),
    ('ffff0000-0000-4000-8000-000000000004','t1281-owner@fixture','T1281 merchant owner','merchant','active'),
    ('ffff0000-0000-4000-8000-000000000005','t1281-cust@fixture','T1281 customer','customer','active')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.admin_management (admin_id, supervisor_id, is_active) VALUES
    ('ffff0000-0000-4000-8000-000000000001','ffff0000-0000-4000-8000-000000000002', true),
    ('ffff0000-0000-4000-8000-000000000002','ffff0000-0000-4000-8000-000000000001', true),
    ('ffff0000-0000-4000-8000-000000000003','ffff0000-0000-4000-8000-000000000001', true)
  ON CONFLICT (admin_id) DO NOTHING;
  INSERT INTO public.merchants (id, owner_user_id, name, email, type, status, latitude, longitude) VALUES
    ('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000004','T1281 shop A','t1281a@fixture','restaurant','active',30.0444,31.2357),
    ('ffff0000-0000-4000-8000-000000000012','ffff0000-0000-4000-8000-000000000004','T1281 shop B','t1281b@fixture','restaurant','active',30.05,31.24)
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.pos_customers (id, merchant_id, name, phone) VALUES
    ('ffff0000-0000-4000-8000-000000000051','ffff0000-0000-4000-8000-000000000011','T1281 customer A','+201000000051'),
    ('ffff0000-0000-4000-8000-000000000052','ffff0000-0000-4000-8000-000000000012','T1281 customer B','+201000000052')
  ON CONFLICT (id) DO NOTHING;

  v_scope := public._ops_scope_region(public._merchant_region_id('ffff0000-0000-4000-8000-000000000011'));
  IF v_scope IS NULL THEN RAISE EXCEPTION 'test 1281: no scope region for the synthetic merchant; refusing rather than passing'; END IF;
  SELECT id INTO v_root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NULL THEN RAISE EXCEPTION 'test 1281: no root region; refusing rather than passing'; END IF;
  INSERT INTO public.regions (id, code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES ('ffff0000-0000-4000-8000-000000000032','T1281-OUT', v_root, 'EG','city','خارج','T1281 out of scope')
  ON CONFLICT (id) DO NOTHING;
  v_out := 'ffff0000-0000-4000-8000-000000000032';
  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope) VALUES
    ('ffff0000-0000-4000-8000-000000000001', v_out,  'self'),
    ('ffff0000-0000-4000-8000-000000000002', v_scope,'self')
  ON CONFLICT DO NOTHING;
  IF public._admin_covers_region('ffff0000-0000-4000-8000-000000000001', v_scope) THEN
    RAISE EXCEPTION 'test 1281: the out-of-scope admin covers the merchant region; the negative case would be vacuous';
  END IF;
END
$setup$;

DO $catalog$
DECLARE v_row record;
BEGIN
  IF to_regprocedure('public.pos_customer_set_active(uuid,uuid,boolean)') IS NULL THEN
    RAISE EXCEPTION '1281: pos_customer_set_active does not exist';
  END IF;
  ASSERT (SELECT prosecdef FROM pg_proc WHERE oid='public.pos_customer_set_active(uuid,uuid,boolean)'::regprocedure),
    'pos_customer_set_active is not SECURITY DEFINER';
  ASSERT NOT has_function_privilege('anon','public.pos_customer_set_active(uuid,uuid,boolean)','EXECUTE'),
    'anon can execute pos_customer_set_active';
  SELECT * INTO v_row FROM public.cashier_refusal_clearing WHERE code='CUSTOMER_INACTIVE' AND entry='pos_create_sale';
  ASSERT v_row.clears_with_rpc = 'pos_customer_set_active',
    'the registry row does not name the setter: ' || coalesce(v_row.clears_with_rpc,'null');
  ASSERT v_row.clears_with NOT LIKE 'NOT CLEARABLE%',
    'the registry row still says NOT CLEARABLE while naming an RPC';
END
$catalog$;

SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000004', true);
DO $owner$
DECLARE v_r jsonb;
BEGIN
  v_r := public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',false);
  ASSERT coalesce((v_r->>'ok')::boolean,false) AND (v_r->>'is_active')::boolean = false,
    'the owner could not deactivate the customer: ' || v_r::text;
  v_r := public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',true);
  ASSERT coalesce((v_r->>'ok')::boolean,false) AND (v_r->>'is_active')::boolean = true,
    'the owner could not reactivate the customer: ' || v_r::text;
  v_r := public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000052',false);
  ASSERT v_r->>'code' = 'NOT_FOUND',
    'a customer id from another shop was writable: ' || v_r::text;
END
$owner$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000002', true);
DO $inside$
DECLARE v_r jsonb;
BEGIN
  v_r := public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',false);
  ASSERT coalesce((v_r->>'ok')::boolean,false), 'an in-region admin could not set the flag: ' || v_r::text;
END
$inside$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000001', true);
DO $outside$
BEGIN
  ASSERT public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',false)->>'code' = 'FORBIDDEN',
    'an out-of-region admin was not refused';
END
$outside$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000003', true);
DO $unassigned$
BEGIN
  ASSERT public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',false)->>'code' = 'FORBIDDEN',
    'an unassigned admin was not refused';
END
$unassigned$;

SELECT set_config('request.jwt.claim.sub','ffff0000-0000-4000-8000-000000000005', true);
DO $customer$
BEGIN
  ASSERT public.pos_customer_set_active('ffff0000-0000-4000-8000-000000000011','ffff0000-0000-4000-8000-000000000051',true)->>'code' = 'FORBIDDEN',
    'a customer could set the flag';
END
$customer$;

RESET ROLE;
ROLLBACK;
