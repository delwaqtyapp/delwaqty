-- 750_ready_order_close_fix_test.sql — pgTAP suite for migration 750 (ADR-175).
--
-- Round 5 critical finding R5-OF-02: a `ready` order could be closed by
-- nobody except the customer or an admin, and the admin path recorded the
-- cancel as the CUSTOMER's (R5-N02). Migration 750: (a) merchant_reject_order
-- works from pending/confirmed/preparing/ready; (b) NEW admin_cancel_order
-- (admin-only, always cancelled_by='admin', accepts a reason); (c)
-- update_order_status cancel branch routes to admin_cancel_order; (d)
-- cancel_order's customer policy applies whenever the caller IS the customer.
--
-- Style follows supabase/tests/749_settlement_fix_test.sql (DT-19 split):
-- BEGIN / SELECT plan(13) / one lives_ok() DO block PER SECTION with RAISE
-- EXCEPTION assertions / SELECT * FROM finish() / ROLLBACK. Every fixture
-- rolls back. Fixture ids are shared via temp table _750_fx. Actor RPCs are
-- called with request.jwt.claim.sub set to the actor and role 'authenticated'
-- (531/613 pattern); direct table reads/assertions run as the session role
-- (set_config('role','none',true)).
-- File in the repo: supabase/tests/750_ready_order_close_fix_test.sql
BEGIN;
SELECT plan(13);
SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  mu2 uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  dr uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  o_pending uuid := gen_random_uuid();
  o_confirmed uuid := gen_random_uuid();
  o_preparing uuid := gen_random_uuid();
  o_ready uuid := gen_random_uuid();
  o_ready_paid uuid := gen_random_uuid();
  o_delivering uuid := gen_random_uuid();
  o_delivered uuid := gen_random_uuid();
  o_cancelled uuid := gen_random_uuid();
  o_m2_ready uuid := gen_random_uuid();
  o_admin_ready uuid := gen_random_uuid();
  o_admin_self uuid := gen_random_uuid();
  o_counter uuid := gen_random_uuid();
  o_self3 uuid := gen_random_uuid();
  o_forbid uuid := gen_random_uuid();
  o_fwd uuid := gen_random_uuid();
  o_prior1 uuid := gen_random_uuid();
  o_prior2 uuid := gen_random_uuid();
  root uuid;
BEGIN
-- ══════════ SETUP ══════════
-- 750 objects must exist (migration applied before this test runs).
IF to_regprocedure('public.admin_cancel_order(uuid,text)') IS NULL THEN
  RAISE EXCEPTION '750: admin_cancel_order(uuid,text) missing — apply migration 750 first';
END IF;
IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '750: merchant_reject_order has no 750 marker — apply migration 750 first';
END IF;
IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '750: cancel_order has no 750 marker — apply migration 750 first';
END IF;
IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '750: update_order_status has no 750 marker — apply migration 750 first';
END IF;
SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
IF root IS NULL THEN RAISE EXCEPTION '750 SETUP: no root region'; END IF;
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,mu,mu2,cu,dr]) z;
INSERT INTO public.users(id,email,role)
SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,mu,mu2,cu,dr]) z ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=ow;
UPDATE public.users SET role='admin' WHERE id=ad;
UPDATE public.users SET role='merchant' WHERE id IN (mu,mu2);
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ad,root,'descendants');
INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad,'ORDER_CANCEL');
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
VALUES (m1,mu,'750 store 1','active',true,30.0,31.0,15),
       (m2,mu2,'750 store 2','active',true,30.0,31.0,15);
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
VALUES (d1,dr,'750 captain 1',true,true,'verified');
-- p1 stock 98 = 100 minus the 2 units o_ready claims as taken; p2 stock 99 =
-- 100 minus the 1 unit o_ready_paid claims as taken. A correct restock
-- returns both to 100.
INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
VALUES (p1,m1,'750 product 1',25,true,98),
       (p2,m1,'750 product 2',25,true,99);
-- Orders are inserted directly at their target status (session role bypasses
-- the orders_guard_sensitive trigger, which only restricts authenticated /
-- anon writes). Each order is used by exactly one section unless noted.
-- Explicit ids: created_at ties would make a row_number() tagging flaky.
INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount,delivery_latitude,delivery_longitude,stock_decremented)
VALUES
  (o_pending,cu,m1,'pending','pending',50,65,30.1,31.1,false),
  (o_confirmed,cu,m1,'confirmed','pending',50,65,30.1,31.1,false),
  (o_preparing,cu,m1,'preparing','pending',50,65,30.1,31.1,false),
  (o_ready,cu,m1,'ready','pending',50,65,30.1,31.1,true),
  (o_ready_paid,cu,m1,'ready','paid',50,65,30.1,31.1,true),
  (o_delivering,cu,m1,'delivering','pending',50,65,30.1,31.1,true),
  (o_delivered,cu,m1,'delivered','pending',50,65,30.1,31.1,false),
  (o_cancelled,cu,m1,'cancelled','pending',50,65,30.1,31.1,false),
  (o_m2_ready,cu,m2,'ready','pending',50,65,30.1,31.1,false),
  (o_admin_ready,cu,m1,'ready','pending',50,65,30.1,31.1,false),
  (o_admin_self,cu,m1,'ready','pending',50,65,30.1,31.1,false),
  (o_counter,cu,m1,'ready','pending',50,65,30.1,31.1,false),
  (o_self3,cu,m1,'ready','pending',50,65,30.1,31.1,false),
  (o_forbid,cu,m1,'ready','pending',50,65,30.1,31.1,false),
  (o_fwd,cu,m1,'pending','pending',50,65,30.1,31.1,false),
  (o_prior1,cu,m1,'cancelled','pending',50,65,30.1,31.1,false),
  (o_prior2,cu,m1,'cancelled','pending',50,65,30.1,31.1,false);
CREATE TEMP TABLE _750_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _750_fx (k, v) VALUES
  ('o_pending', o_pending), ('o_confirmed', o_confirmed),
  ('o_preparing', o_preparing), ('o_ready', o_ready),
  ('o_ready_paid', o_ready_paid), ('o_delivering', o_delivering),
  ('o_delivered', o_delivered), ('o_cancelled', o_cancelled),
  ('o_m2_ready', o_m2_ready), ('o_admin_ready', o_admin_ready),
  ('o_admin_self', o_admin_self), ('o_counter', o_counter),
  ('o_self3', o_self3), ('o_forbid', o_forbid), ('o_fwd', o_fwd),
  ('o_prior1', o_prior1), ('o_prior2', o_prior2),
  ('ow', ow), ('ad', ad), ('mu', mu), ('mu2', mu2), ('cu', cu), ('dr', dr),
  ('m1', m1), ('m2', m2), ('d1', d1), ('p1', p1), ('p2', p2), ('root', root);
-- o_ready: 2 units of p1 taken; o_ready_paid: 1 unit of p2 taken.
INSERT INTO public.order_items(order_id,product_id,product_name,quantity,unit_price,total_price)
VALUES (o_ready, p1, '750 product 1', 2, 25, 50),
       (o_ready_paid, p2, '750 product 2', 1, 25, 25);
-- o_delivering rides with the captain; o_prior1/o_prior2 are the customer's
-- two self-cancels this month (the allowance is 2; the 3rd suspends).
UPDATE public.orders SET driver_id = d1 WHERE id = o_delivering;
UPDATE public.orders SET cancelled_by='customer', cancelled_at=now(), cancelled_reason='750 prior self-cancel'
 WHERE id IN (o_prior1, o_prior2);
-- o_admin_self belongs to the admin (the R5-N02 case: admin == customer).
UPDATE public.orders SET user_id = ad WHERE id = o_admin_self;
END $do$;
$setup$, '750 SETUP');
SELECT lives_ok($s01$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_pending');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: pending reject still works');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §1: merchant could not reject pending: %', v::text; END IF;
  IF (SELECT status FROM public.orders WHERE id=o) <> 'cancelled' THEN RAISE EXCEPTION '750 §1: pending order not cancelled'; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'merchant' THEN RAISE EXCEPTION '750 §1: cancelled_by is not merchant'; END IF;
END $do$;
$s01$, '750 §1 merchant rejects pending (regression)');
SELECT lives_ok($s02$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_confirmed');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: confirmed reject');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §2: merchant could not reject confirmed: %', v::text; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'merchant' THEN RAISE EXCEPTION '750 §2: cancelled_by is not merchant'; END IF;
END $do$;
$s02$, '750 §2 merchant rejects confirmed');
SELECT lives_ok($s03$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_preparing');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: preparing reject');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §3: merchant could not reject preparing: %', v::text; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'merchant' THEN RAISE EXCEPTION '750 §3: cancelled_by is not merchant'; END IF;
END $do$;
$s03$, '750 §3 merchant rejects preparing');
SELECT lives_ok($s04$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_ready');
  p uuid := (SELECT v FROM _750_fx WHERE k='p1');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: ready reject — R5-OF-02');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §4: merchant could not reject ready: %', v::text; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'merchant' THEN RAISE EXCEPTION '750 §4: cancelled_by is not merchant'; END IF;
  IF (SELECT stock_quantity FROM public.products WHERE id=p) <> 100 THEN RAISE EXCEPTION '750 §4: stock not restored to 100, got %', (SELECT stock_quantity FROM public.products WHERE id=p); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = (SELECT v FROM _750_fx WHERE k='cu')
                  AND type = 'order' AND data->>'order_id' = o::text AND data->>'status' = 'cancelled') THEN
    RAISE EXCEPTION '750 §4: customer got no cancellation notification for the ready order';
  END IF;
END $do$;
$s04$, '750 §4 merchant rejects ready (R5-OF-02) + stock restored + customer notified');
SELECT lives_ok($s05$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_ready_paid');
  p uuid := (SELECT v FROM _750_fx WHERE k='p2');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: paid ready reject');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §5: merchant could not reject paid ready: %', v::text; END IF;
  -- merchant_reject_order returns no 'refunded' field; assert the refund on
  -- the row (the shared finalizer sets payment_status='refunded').
  IF (SELECT payment_status FROM public.orders WHERE id=o) <> 'refunded' THEN RAISE EXCEPTION '750 §5: payment_status is not refunded'; END IF;
  IF (SELECT stock_quantity FROM public.products WHERE id=p) <> 100 THEN RAISE EXCEPTION '750 §5: stock not restored to 100'; END IF;
END $do$;
$s05$, '750 §5 merchant rejects paid ready — refund + stock restored');
SELECT lives_ok($s06$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_delivering');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o, '750 test: delivering reject must refuse');
  PERFORM set_config('role','none',true);
  IF (v->>'code') <> 'NOT_CANCELLABLE' THEN RAISE EXCEPTION '750 §6: delivering reject did not return NOT_CANCELLABLE: %', v::text; END IF;
  IF (SELECT status FROM public.orders WHERE id=o) <> 'delivering' THEN RAISE EXCEPTION '750 §6: delivering order changed status'; END IF;
END $do$;
$s06$, '750 §6 merchant cannot reject a delivering order');
SELECT lives_ok($s07$
DO $do$
DECLARE v jsonb;
  o1 uuid := (SELECT v FROM _750_fx WHERE k='o_delivered');
  o2 uuid := (SELECT v FROM _750_fx WHERE k='o_cancelled');
  o3 uuid := (SELECT v FROM _750_fx WHERE k='o_m2_ready');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o1, 'x');
  IF (v->>'code') <> 'NOT_CANCELLABLE' THEN RAISE EXCEPTION '750 §7: delivered reject did not return NOT_CANCELLABLE: %', v::text; END IF;
  v := public.merchant_reject_order(o2, 'x');
  IF (v->>'code') <> 'NOT_CANCELLABLE' THEN RAISE EXCEPTION '750 §7: cancelled reject did not return NOT_CANCELLABLE: %', v::text; END IF;
  v := public.merchant_reject_order(o3, 'x');
  PERFORM set_config('role','none',true);
  IF (v->>'code') <> 'FORBIDDEN' THEN RAISE EXCEPTION '750 §7: merchant could reject another merchant''s order: %', v::text; END IF;
END $do$;
$s07$, '750 §7 merchant reject: terminal states + other merchant forbidden');
SELECT lives_ok($s08$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_admin_ready');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='ad'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_cancel_order(o, '750 test: admin cancel with a reason');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §8: admin could not cancel ready: %', v::text; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'admin' THEN RAISE EXCEPTION '750 §8: cancelled_by is not admin'; END IF;
  IF (SELECT cancelled_reason FROM public.orders WHERE id=o) <> '750 test: admin cancel with a reason' THEN RAISE EXCEPTION '750 §8: reason not stored'; END IF;
END $do$;
$s08$, '750 §8 admin_cancel_order on ready — actor admin + reason stored');
SELECT lives_ok($s09$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_admin_self');
BEGIN
  -- The admin IS the order's customer (the R5-N02 case). The old code
  -- recorded this as cancelled_by='customer' via update_order_status.
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='ad'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.update_order_status(o, 'cancelled');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §9: admin could not cancel own order via update_order_status: %', v::text; END IF;
  IF (SELECT cancelled_by FROM public.orders WHERE id=o) <> 'admin' THEN RAISE EXCEPTION '750 §9: admin==customer cancel recorded as % instead of admin', (SELECT cancelled_by FROM public.orders WHERE id=o); END IF;
END $do$;
$s09$, '750 §9 admin cancels own order via update_order_status — recorded as admin (R5-N02)');
SELECT lives_ok($s10$
DO $do$
DECLARE v jsonb;
  oc uuid := (SELECT v FROM _750_fx WHERE k='o_counter');
  os uuid := (SELECT v FROM _750_fx WHERE k='o_self3');
  cuu uuid := (SELECT v FROM _750_fx WHERE k='cu');
  n integer;
BEGIN
  -- The customer already has 2 self-cancels this month (o_prior1/o_prior2).
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='ad'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_cancel_order(oc, '750 test: admin cancel must not count');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §10: admin could not cancel for the counter test: %', v::text; END IF;
  SELECT count(*) INTO n FROM public.orders
   WHERE user_id = cuu AND cancelled_by = 'customer'
     AND cancelled_at >= date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo';
  IF n <> 2 THEN RAISE EXCEPTION '750 §10: admin cancel polluted the self-cancel counter (count=%)', n; END IF;
  -- The customer's own 3rd cancel still executes and suspends (393 behaviour
  -- intact): this proves the counter still works for genuine self-cancels.
  PERFORM set_config('request.jwt.claim.sub', cuu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.cancel_order(os, '750 test: third self-cancel');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §10: customer 3rd cancel failed: %', v::text; END IF;
  IF (v->>'suspended')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION '750 §10: 3rd self-cancel did not suspend: %', v::text; END IF;
END $do$;
$s10$, '750 §10 admin cancel leaves the self-cancel counter alone; 3rd self-cancel still suspends');
SELECT lives_ok($s11$
DO $do$
DECLARE v jsonb; o uuid := (SELECT v FROM _750_fx WHERE k='o_forbid');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='cu'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_cancel_order(o, 'x');
  IF (v->>'code') <> 'FORBIDDEN' THEN RAISE EXCEPTION '750 §11: customer could admin-cancel: %', v::text; END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  v := public.admin_cancel_order(o, 'x');
  PERFORM set_config('role','none',true);
  IF (v->>'code') <> 'FORBIDDEN' THEN RAISE EXCEPTION '750 §11: merchant owner could admin-cancel: %', v::text; END IF;
  IF (SELECT status FROM public.orders WHERE id=o) <> 'ready' THEN RAISE EXCEPTION '750 §11: order changed after forbidden calls'; END IF;
END $do$;
$s11$, '750 §11 admin_cancel_order forbidden for customer and merchant');
SELECT lives_ok($s12$
DO $do$
DECLARE v jsonb;
  o1 uuid := (SELECT v FROM _750_fx WHERE k='o_delivered');
  o2 uuid := (SELECT v FROM _750_fx WHERE k='o_cancelled');
  ofwd uuid := (SELECT v FROM _750_fx WHERE k='o_fwd');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='ad'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_cancel_order(o1, 'x');
  IF (v->>'code') <> 'NOT_CANCELLABLE' THEN RAISE EXCEPTION '750 §12: admin cancel of delivered did not return NOT_CANCELLABLE: %', v::text; END IF;
  v := public.admin_cancel_order(o2, 'x');
  IF (v->>'code') <> 'NOT_CANCELLABLE' THEN RAISE EXCEPTION '750 §12: admin cancel of cancelled did not return NOT_CANCELLABLE: %', v::text; END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _750_fx WHERE k='mu'), true);
  v := public.update_order_status(ofwd, 'confirmed');
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §12: forward step pending->confirmed broke: %', v::text; END IF;
  v := public.update_order_status(ofwd, 'preparing');
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §12: forward step confirmed->preparing broke: %', v::text; END IF;
  v := public.update_order_status(ofwd, 'ready');
  PERFORM set_config('role','none',true);
  IF NOT (v->'ok')::boolean THEN RAISE EXCEPTION '750 §12: forward step preparing->ready broke: %', v::text; END IF;
END $do$;
$s12$, '750 §12 admin cancel terminal states + forward steps intact (regression)');
SELECT * FROM finish();
ROLLBACK;
