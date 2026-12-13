-- 754_scheduled_delivery_test.sql — pgTAP suite for migration 754 (ADR-180).
--
-- Idea: 'اطلب دلوقتي يوصلك في ميعادك' (order now, delivered at your time).
-- Design: ~/workspace/delwaqty-scheduled-orders/SPEC.md.
-- File in the repo: supabase/tests/754_scheduled_delivery_test.sql
--
-- Style follows supabase/tests/749_settlement_fix_test.sql, SPLIT per
-- DT-19: BEGIN / SELECT plan(17) / one lives_ok() DO block PER SECTION
-- with RAISE EXCEPTION assertions / SELECT * FROM finish() / ROLLBACK.
-- Every fixture rolls back. A failure names the design rule it broke.
-- Fixture ids are shared via temp table _754_fx, created at the end of
-- the SETUP block; each section DECLAREs the fixture vars it uses as
-- (SELECT v FROM _754_fx WHERE k = '...'). Scratch vars are
-- section-local. The merchant has NULL coordinates, so the 349/350
-- delivery-zone check is skipped (751 test pattern). The whole test runs
-- in ONE transaction, so now() is the transaction start; a due scheduled
-- order is made by UPDATE-ing scheduled_delivery_at to the past (the
-- guard trigger never sees a postgres direct UPDATE), which is how the
-- release/reminder sections simulate time passing.
-- Conventions: actor RPCs are called with request.jwt.claim.sub set to
-- the actor and role 'authenticated' (531 pattern); direct table reads
-- and assertions run as the session role.
BEGIN;
SELECT plan(17);

SELECT lives_ok($setup$
DO $do$
DECLARE
  cu uuid := gen_random_uuid();
  cu2 uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  cpn uuid := gen_random_uuid();
BEGIN
-- ══════════ SETUP ══════════
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[cu,cu2,mo]) z;
INSERT INTO public.users(id,email,full_name,role)
SELECT z, z::text||'@example.invalid','754 fixture','customer'
FROM unnest(ARRAY[cu,cu2,mo]) z ON CONFLICT(id) DO NOTHING;
INSERT INTO public.merchants(id,owner_user_id,name,type,status,delivery_fee)
VALUES (m,mo,'754 store','restaurant','active',15);
INSERT INTO public.products(id,merchant_id,category,name,price,is_available,stock_quantity)
VALUES (p1,m,'food','754 product 1',50,true,100),
       (p2,m,'food','754 product 2',30,true,100);
INSERT INTO public.coupons(id,code,discount_type,discount_value,merchant_id,is_active)
VALUES (cpn,'T754-CPN','percentage',20,m,true);
CREATE TEMP TABLE _754_fx(k text PRIMARY KEY, v uuid);
INSERT INTO _754_fx(k,v) VALUES
  ('cu',cu),('cu2',cu2),('mo',mo),('m',m),('p1',p1),('p2',p2),('cpn',cpn);
PERFORM set_config('role','authenticated',true);
PERFORM set_config('request.jwt.claim.sub',cu::text,true);
END $do$;
$setup$, '§SETUP: fixture (customer, second customer, merchant owner, store, products, coupon)');

SELECT lives_ok($s2$
DO $do$
DECLARE
  cu uuid := (SELECT v FROM _754_fx WHERE k='cu');
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
  v_oid uuid;
  v_status text;
  v_sched timestamptz;
  v_dispatch text;
BEGIN
-- ══════════ §2: ASAP order is byte-identical to today ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-asap',NULL,NULL)
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'asap order failed: %', v_res;
END IF;
IF (v_res->>'status') <> 'pending' THEN
  RAISE EXCEPTION 'asap return status: expected pending, got %', v_res->>'status';
END IF;
IF (v_res->>'scheduled_delivery_at') IS NOT NULL THEN
  RAISE EXCEPTION 'asap return scheduled_delivery_at: expected NULL, got %', v_res->>'scheduled_delivery_at';
END IF;
v_oid := (v_res->>'order_id')::uuid;
SELECT status, scheduled_delivery_at, dispatch_status INTO v_status, v_sched, v_dispatch
  FROM public.orders WHERE id = v_oid;
IF v_status <> 'pending' THEN
  RAISE EXCEPTION 'asap order status: expected pending, got %', v_status;
END IF;
IF v_sched IS NOT NULL THEN
  RAISE EXCEPTION 'asap scheduled_delivery_at: expected NULL, got %', v_sched;
END IF;
IF v_dispatch <> 'PENDING_DISPATCH' THEN
  RAISE EXCEPTION 'asap dispatch_status: expected PENDING_DISPATCH, got %', v_dispatch;
END IF;
INSERT INTO _754_fx(k,v) VALUES ('o_asap',v_oid);
END $do$;
$s2$, '§2: ASAP order unchanged (status pending, no scheduled time)');

SELECT lives_ok($s3$
DO $do$
DECLARE
  cu uuid := (SELECT v FROM _754_fx WHERE k='cu');
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
  v_oid uuid;
  v_status text;
  v_sched timestamptz;
  v_dispatch text;
  v_want timestamptz := now() + interval '2 hours';
BEGIN
-- ══════════ §3: a scheduled order is created 'scheduled' ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-sched',NULL,v_want)
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'scheduled order failed: %', v_res;
END IF;
IF (v_res->>'status') <> 'scheduled' THEN
  RAISE EXCEPTION 'scheduled return status: expected scheduled, got %', v_res->>'status';
END IF;
IF (v_res->>'scheduled_delivery_at')::timestamptz <> v_want THEN
  RAISE EXCEPTION 'scheduled return time: expected %, got %', v_want, v_res->>'scheduled_delivery_at';
END IF;
v_oid := (v_res->>'order_id')::uuid;
SELECT status, scheduled_delivery_at, dispatch_status INTO v_status, v_sched, v_dispatch
  FROM public.orders WHERE id = v_oid;
IF v_status <> 'scheduled' THEN
  RAISE EXCEPTION 'scheduled order status: expected scheduled, got %', v_status;
END IF;
IF v_sched <> v_want THEN
  RAISE EXCEPTION 'scheduled column: expected %, got %', v_want, v_sched;
END IF;
IF v_dispatch <> 'PENDING_DISPATCH' THEN
  RAISE EXCEPTION 'scheduled dispatch_status: expected PENDING_DISPATCH, got %', v_dispatch;
END IF;
INSERT INTO _754_fx(k,v) VALUES ('o_sched',v_oid);
END $do$;
$s3$, '§3: scheduled creation (status scheduled, time stored, returned)');

SELECT lives_ok($s4$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
BEGIN
-- ══════════ §4: too soon (10 minutes) is refused ══════════
BEGIN
  SELECT public.create_order(m,
    jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
    'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-soon',NULL,now() + interval '10 minutes')
    INTO v_res;
  RAISE EXCEPTION 'too-soon order was created (should have raised SCHEDULED_TOO_SOON)';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM <> 'SCHEDULED_TOO_SOON' THEN RAISE; END IF;
END;
END $do$;
$s4$, '§4: scheduled time 10 minutes ahead is refused (SCHEDULED_TOO_SOON)');

SELECT lives_ok($s5$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
BEGIN
-- ══════════ §5: too far (8 days) is refused ══════════
BEGIN
  SELECT public.create_order(m,
    jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
    'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-far',NULL,now() + interval '8 days')
    INTO v_res;
  RAISE EXCEPTION 'too-far order was created (should have raised SCHEDULED_TOO_FAR)';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM <> 'SCHEDULED_TOO_FAR' THEN RAISE; END IF;
END;
END $do$;
$s5$, '§5: scheduled time 8 days ahead is refused (SCHEDULED_TOO_FAR)');

SELECT lives_ok($s6$
DO $do$
DECLARE
  mo uuid := (SELECT v FROM _754_fx WHERE k='mo');
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
  v_status text;
BEGIN
-- ══════════ §6: the merchant cannot confirm a scheduled order early ══════════
PERFORM set_config('request.jwt.claim.sub',mo::text,true);
SELECT public.update_order_status(o_sched,'confirmed') INTO v_res;
IF (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'merchant confirmed a scheduled order early: %', v_res;
END IF;
IF (v_res->>'code') <> 'INVALID_TRANSITION' THEN
  RAISE EXCEPTION 'merchant early confirm: expected INVALID_TRANSITION, got %', v_res;
END IF;
SELECT status INTO v_status FROM public.orders WHERE id = o_sched;
IF v_status <> 'scheduled' THEN
  RAISE EXCEPTION 'scheduled order status after early confirm: expected scheduled, got %', v_status;
END IF;
-- back to the customer for the next sections
PERFORM set_config('request.jwt.claim.sub',(SELECT v::text FROM _754_fx WHERE k='cu'),true);
END $do$;
$s6$, '§6: merchant cannot confirm early (INVALID_TRANSITION, stays scheduled)');

SELECT lives_ok($s7$
DO $do$
DECLARE
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_rides int;
  v_dispatch text;
BEGIN
-- ══════════ §7: no ride, no dispatch for a scheduled order ══════════
SELECT count(*) INTO v_rides FROM public.rides WHERE order_id = o_sched;
IF v_rides <> 0 THEN
  RAISE EXCEPTION 'scheduled order has % ride rows (expected 0)', v_rides;
END IF;
SELECT dispatch_status INTO v_dispatch FROM public.orders WHERE id = o_sched;
IF v_dispatch <> 'PENDING_DISPATCH' THEN
  RAISE EXCEPTION 'scheduled dispatch_status: expected PENDING_DISPATCH, got %', v_dispatch;
END IF;
END $do$;
$s7$, '§7: scheduled order creates no ride and is never dispatched');

SELECT lives_ok($s8$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
  v_oid uuid;
  v_rel jsonb;
  v_status text;
BEGIN
-- ══════════ §8: release flips due orders to pending, leaves the rest ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-due',NULL,now() + interval '2 hours')
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'due order failed: %', v_res;
END IF;
v_oid := (v_res->>'order_id')::uuid;
-- simulate time passing: the due order's time is now in the past
UPDATE public.orders SET scheduled_delivery_at = now() - interval '5 minutes' WHERE id = v_oid;
SELECT public.release_scheduled_orders() INTO v_rel;
IF NOT (v_rel->>'ok')::boolean THEN
  RAISE EXCEPTION 'release failed: %', v_rel;
END IF;
IF (v_rel->>'released')::int <> 1 THEN
  RAISE EXCEPTION 'release count: expected 1, got %', v_rel;
END IF;
SELECT status INTO v_status FROM public.orders WHERE id = v_oid;
IF v_status <> 'pending' THEN
  RAISE EXCEPTION 'released order status: expected pending, got %', v_status;
END IF;
SELECT status INTO v_status FROM public.orders WHERE id = o_sched;
IF v_status <> 'scheduled' THEN
  RAISE EXCEPTION 'not-due order status: expected scheduled, got %', v_status;
END IF;
INSERT INTO _754_fx(k,v) VALUES ('o_due',v_oid);
END $do$;
$s8$, '§8: release flips due orders to pending, leaves not-due scheduled');

SELECT lives_ok($s9$
DO $do$
DECLARE
  cu uuid := (SELECT v FROM _754_fx WHERE k='cu');
  mo uuid := (SELECT v FROM _754_fx WHERE k='mo');
  o_due uuid := (SELECT v FROM _754_fx WHERE k='o_due');
  v_m int;
  v_c int;
BEGIN
-- ══════════ §9: release notifies the merchant and the customer ══════════
SELECT count(*) INTO v_m FROM public.notifications
  WHERE idempotency_key = 'order-' || o_due::text || '-scheduled-released-m';
IF v_m <> 1 THEN
  RAISE EXCEPTION 'release merchant notification: expected 1, got %', v_m;
END IF;
SELECT count(*) INTO v_c FROM public.notifications
  WHERE idempotency_key = 'order-' || o_due::text || '-scheduled-released-c';
IF v_c <> 1 THEN
  RAISE EXCEPTION 'release customer notification: expected 1, got %', v_c;
END IF;
END $do$;
$s9$, '§9: release notifies merchant and customer (one each)');

SELECT lives_ok($s10$
DO $do$
DECLARE
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
  v_sched timestamptz;
  v_rem timestamptz;
  v_want timestamptz := now() + interval '3 hours';
BEGIN
-- ══════════ §10: the customer moves the scheduled time ══════════
SELECT public.reschedule_order_delivery(o_sched,v_want) INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'reschedule failed: %', v_res;
END IF;
IF (v_res->>'scheduled_delivery_at')::timestamptz <> v_want THEN
  RAISE EXCEPTION 'reschedule return time: expected %, got %', v_want, v_res->>'scheduled_delivery_at';
END IF;
SELECT scheduled_delivery_at, scheduled_reminder_sent_at INTO v_sched, v_rem
  FROM public.orders WHERE id = o_sched;
IF v_sched <> v_want THEN
  RAISE EXCEPTION 'rescheduled column: expected %, got %', v_want, v_sched;
END IF;
IF v_rem IS NOT NULL THEN
  RAISE EXCEPTION 'reschedule reminder flag: expected NULL, got %', v_rem;
END IF;
END $do$;
$s10$, '§10: reschedule moves the time and resets the reminder');

SELECT lives_ok($s11$
DO $do$
DECLARE
  o_asap uuid := (SELECT v FROM _754_fx WHERE k='o_asap');
  v_res jsonb;
BEGIN
-- ══════════ §11: an ASAP order cannot be rescheduled ══════════
SELECT public.reschedule_order_delivery(o_asap,now() + interval '2 hours') INTO v_res;
IF (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'ASAP order was rescheduled: %', v_res;
END IF;
IF (v_res->>'code') <> 'NOT_SCHEDULED' THEN
  RAISE EXCEPTION 'ASAP reschedule: expected NOT_SCHEDULED, got %', v_res;
END IF;
END $do$;
$s11$, '§11: rescheduling an ASAP order is refused (NOT_SCHEDULED)');

SELECT lives_ok($s12$
DO $do$
DECLARE
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
BEGIN
-- ══════════ §12: rescheduling to a too-soon time is refused ══════════
SELECT public.reschedule_order_delivery(o_sched,now() + interval '10 minutes') INTO v_res;
IF (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'reschedule to a too-soon time succeeded: %', v_res;
END IF;
IF (v_res->>'code') <> 'SCHEDULED_TOO_SOON' THEN
  RAISE EXCEPTION 'reschedule too soon: expected SCHEDULED_TOO_SOON, got %', v_res;
END IF;
END $do$;
$s12$, '§12: rescheduling to 10 minutes ahead is refused (SCHEDULED_TOO_SOON)');

SELECT lives_ok($s13$
DO $do$
DECLARE
  cu2 uuid := (SELECT v FROM _754_fx WHERE k='cu2');
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
BEGIN
-- ══════════ §13: only the order owner can reschedule ══════════
PERFORM set_config('request.jwt.claim.sub',cu2::text,true);
SELECT public.reschedule_order_delivery(o_sched,now() + interval '4 hours') INTO v_res;
IF (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'non-owner rescheduled the order: %', v_res;
END IF;
IF (v_res->>'code') <> 'FORBIDDEN' THEN
  RAISE EXCEPTION 'non-owner reschedule: expected FORBIDDEN, got %', v_res;
END IF;
PERFORM set_config('request.jwt.claim.sub',(SELECT v::text FROM _754_fx WHERE k='cu'),true);
END $do$;
$s13$, '§13: a non-owner cannot reschedule (FORBIDDEN)');

SELECT lives_ok($s14$
DO $do$
DECLARE
  o_sched uuid := (SELECT v FROM _754_fx WHERE k='o_sched');
  v_res jsonb;
  v_status text;
BEGIN
-- ══════════ §14: the customer can cancel a scheduled order ══════════
SELECT public.cancel_order(o_sched,'changed my mind') INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'cancel of a scheduled order failed: %', v_res;
END IF;
SELECT status INTO v_status FROM public.orders WHERE id = o_sched;
IF v_status <> 'cancelled' THEN
  RAISE EXCEPTION 'cancelled scheduled order status: expected cancelled, got %', v_status;
END IF;
END $do$;
$s14$, '§14: customer can cancel a scheduled order');

SELECT lives_ok($s15$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
  v_oid uuid;
  v_tick jsonb;
  v_rem timestamptz;
BEGIN
-- ══════════ §15: the 30-minute reminder fires exactly once ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-remind',NULL,now() + interval '2 hours')
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'reminder order failed: %', v_res;
END IF;
v_oid := (v_res->>'order_id')::uuid;
-- simulate time passing: the order is now 20 minutes from its time
UPDATE public.orders SET scheduled_delivery_at = now() + interval '20 minutes' WHERE id = v_oid;
SELECT public.scheduled_orders_tick() INTO v_tick;
IF NOT (v_tick->>'ok')::boolean THEN
  RAISE EXCEPTION 'tick failed: %', v_tick;
END IF;
IF (v_tick->>'reminded')::int <> 1 THEN
  RAISE EXCEPTION 'tick reminded: expected 1, got %', v_tick;
END IF;
SELECT scheduled_reminder_sent_at INTO v_rem FROM public.orders WHERE id = v_oid;
IF v_rem IS NULL THEN
  RAISE EXCEPTION 'reminder flag: expected set, got NULL';
END IF;
-- a second tick reminds nobody (the flag is set)
SELECT public.scheduled_orders_tick() INTO v_tick;
IF (v_tick->>'reminded')::int <> 0 THEN
  RAISE EXCEPTION 'second tick reminded: expected 0, got %', v_tick;
END IF;
INSERT INTO _754_fx(k,v) VALUES ('o_remind',v_oid);
END $do$;
$s15$, '§15: the 30-minute reminder fires once, never twice');

SELECT lives_ok($s16$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
  v_oid uuid;
BEGIN
-- ══════════ §16: a scheduled order still gets its coupon discount ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash','T754-CPN',NULL,'t754-cpn',NULL,now() + interval '2 hours')
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'coupon scheduled order failed: %', v_res;
END IF;
IF (v_res->>'status') <> 'scheduled' THEN
  RAISE EXCEPTION 'coupon scheduled return status: expected scheduled, got %', v_res->>'status';
END IF;
IF (v_res->>'discount')::numeric <> 10 THEN
  RAISE EXCEPTION 'coupon scheduled discount: expected 10, got %', v_res->>'discount';
END IF;
IF (v_res->>'total_amount')::numeric <> 55 THEN
  RAISE EXCEPTION 'coupon scheduled total: expected 55, got %', v_res->>'total_amount';
END IF;
v_oid := (v_res->>'order_id')::uuid;
INSERT INTO _754_fx(k,v) VALUES ('o_cpn',v_oid);
END $do$;
$s16$, '§16: scheduled + coupon composes (20% off, still scheduled)');

SELECT lives_ok($s17$
DO $do$
DECLARE
  m uuid := (SELECT v FROM _754_fx WHERE k='m');
  p1 uuid := (SELECT v FROM _754_fx WHERE k='p1');
  v_res jsonb;
  v_oid1 uuid;
  v_oid2 uuid;
  v_n int;
BEGIN
-- ══════════ §17: replaying the idempotency key returns the same scheduled order ══════════
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-replay',NULL,now() + interval '2 hours')
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'replay first call failed: %', v_res;
END IF;
v_oid1 := (v_res->>'order_id')::uuid;
SELECT public.create_order(m,
  jsonb_build_array(jsonb_build_object('product_id',p1,'quantity',1)),
  'Test St 1',30.05,31.25,'cash',NULL,NULL,'t754-replay',NULL,now() + interval '2 hours')
  INTO v_res;
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION 'replay second call failed: %', v_res;
END IF;
v_oid2 := (v_res->>'order_id')::uuid;
IF v_oid1 <> v_oid2 THEN
  RAISE EXCEPTION 'idempotency replay: expected same order %, got %', v_oid1, v_oid2;
END IF;
SELECT count(*) INTO v_n FROM public.orders WHERE idempotency_key = 't754-replay';
IF v_n <> 1 THEN
  RAISE EXCEPTION 'idempotency replay: expected 1 order with the key, got %', v_n;
END IF;
END $do$;
$s17$, '§17: idempotent replay returns the same scheduled order');

SELECT * FROM finish();
ROLLBACK;
