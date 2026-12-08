-- 1153: a sale lands on the shift it names, even when another shift is open for the same cashier
-- at the same instant.
--
-- What this file pins, one assertion per promise:
--   1  a sale that names its shift by the shift_open op id is accepted
--   2  and lands on the shift it named
--   3  a second sale naming the other shift is accepted
--   4  and lands on the other shift
--   5  a sale naming nothing is still refused, with the count of open shifts named
--
-- WHY 1 TO 4 FAIL ON THE BODY BEFORE 1153, which is the run this file was written for: the push
-- resolves a sale's shift from `payload.shift_id`, and the till rewrites that field to the server
-- id the moment the open is acknowledged. A sale queued OFFLINE is pushed before that swap, so it
-- arrives carrying a local op id the server has never seen; the claim is discarded as "not a shift
-- of this merchant" and the resolution falls back to cashier + created_offline_at. With two shifts
-- open for one cashier at that instant the fallback must refuse rather than pick one, so both
-- sales come back SHIFT_UNKNOWN:2. Assertion 5 passes before and after: the refusal for a sale
-- that names nothing is the behaviour that must survive.
--
-- The name the server can always match is the shift_open op's own id, which it stores verbatim as
-- pos_shifts.client_op_id (unique per merchant since 340) and which exists from the moment the
-- shift opens, synced or not. The sale carries it as payload.shift_client_op_id.
--
-- Two tills, one login is not a hypothetical: pos_shifts_one_open_per_staff_uq is keyed on
-- opened_by_staff, and a shift opened with opened_by alone leaves that NULL, which the partial
-- index excludes. So the fixture below is a state the schema permits.
--
-- The pushes happen in DO blocks because each needs its own local variables; the assertions are
-- top level `SELECT ok(...)`/`is(...)` on purpose. A pgTAP assertion made with PERFORM inside a
-- DO block still counts - finish() reports it - but it prints nothing, so the CI harness sees zero
-- ok/not-ok lines, reports a plan mismatch, and stays red even once the behaviour is right. The
-- block records its outcome in t1153 and the assertion is made where it can be read.
--
-- Fixtures are synthetic and everything rolls back.

BEGIN;
SELECT plan(5);

CREATE TEMP TABLE t1153 (k text primary key, v text) ON COMMIT DROP;

DO $f$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_s1 uuid := gen_random_uuid();
  v_s2 uuid := gen_random_uuid();
  v_c1 uuid := gen_random_uuid();   -- the op id of the shift_open that made v_s1
  v_c2 uuid := gen_random_uuid();   -- and of the one that made v_s2
  v_t timestamptz := '2026-12-08 09:00:00+00';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1153.cashier@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1153-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1153-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, base_unit_kind)
    VALUES (v_p, v_m, 'علبة', 50, 100, 'piece');
  -- Both tills opened a shift, at the same instant, on one cashier login, and neither has closed.
  INSERT INTO public.pos_shifts(id, merchant_id, client_op_id, opened_by, opened_at, opening_float)
    VALUES (v_s1, v_m, v_c1, v_owner, v_t - interval '1 hour', 0),
           (v_s2, v_m, v_c2, v_owner, v_t - interval '1 hour', 0);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  INSERT INTO t1153 VALUES ('m', v_m::text), ('p', v_p::text), ('s1', v_s1::text),
    ('s2', v_s2::text), ('c1', v_c1::text), ('c2', v_c2::text);
END $f$;

-- 1-2: the first till's sale, naming the first shift's op id
DO $a$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1153 WHERE k = 'm');
  v_p uuid := (SELECT v::uuid FROM t1153 WHERE k = 'p');
  v_c1 text := (SELECT v FROM t1153 WHERE k = 'c1');
  v_op uuid := gen_random_uuid();
  v_r jsonb;
  v_sale uuid;
  v_shift uuid;
BEGIN
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at','2026-12-08 09:00:00+00',
    'payload', jsonb_build_object(
      'shift_client_op_id', v_c1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',50)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',50))))));
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = v_op::text;
  IF v_sale IS NOT NULL THEN
    SELECT shift_id INTO v_shift FROM public.pos_sales WHERE id = v_sale;
  END IF;
  INSERT INTO t1153 VALUES
    ('a_ok', COALESCE(v_r->'results'->0->>'ok', 'false')),
    ('a_reason', COALESCE(v_r->'results'->0->>'reason', 'no reason given')),
    ('a_shift', v_shift::text);
END $a$;

SELECT ok((SELECT v FROM t1153 WHERE k = 'a_ok')::boolean,
  '1153: a sale that names its shift by the shift_open op id is accepted ('
  || (SELECT v FROM t1153 WHERE k = 'a_reason') || ')');

SELECT is((SELECT v FROM t1153 WHERE k = 'a_shift')::uuid,
          (SELECT v FROM t1153 WHERE k = 's1')::uuid,
  '1153: and it lands on the shift it named');

-- 3-4: the second till's sale, naming the second shift's op id
DO $b$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1153 WHERE k = 'm');
  v_p uuid := (SELECT v::uuid FROM t1153 WHERE k = 'p');
  v_c2 text := (SELECT v FROM t1153 WHERE k = 'c2');
  v_op uuid := gen_random_uuid();
  v_r jsonb;
  v_sale uuid;
  v_shift uuid;
BEGIN
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at','2026-12-08 09:00:00+00',
    'payload', jsonb_build_object(
      'shift_client_op_id', v_c2,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',50)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',50))))));
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = v_op::text;
  IF v_sale IS NOT NULL THEN
    SELECT shift_id INTO v_shift FROM public.pos_sales WHERE id = v_sale;
  END IF;
  INSERT INTO t1153 VALUES
    ('b_ok', COALESCE(v_r->'results'->0->>'ok', 'false')),
    ('b_reason', COALESCE(v_r->'results'->0->>'reason', 'no reason given')),
    ('b_shift', v_shift::text);
END $b$;

SELECT ok((SELECT v FROM t1153 WHERE k = 'b_ok')::boolean,
  '1153: a sale naming the other shift is accepted ('
  || (SELECT v FROM t1153 WHERE k = 'b_reason') || ')');

SELECT is((SELECT v FROM t1153 WHERE k = 'b_shift')::uuid,
          (SELECT v FROM t1153 WHERE k = 's2')::uuid,
  '1153: and it lands on the other shift, not on the first one');

-- 5: a sale that names nothing keeps today's refusal, count and all
DO $c$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1153 WHERE k = 'm');
  v_p uuid := (SELECT v::uuid FROM t1153 WHERE k = 'p');
  v_r jsonb;
BEGIN
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at','2026-12-08 09:00:00+00',
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',50)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',50))))));
  INSERT INTO t1153 VALUES
    ('c_ok', COALESCE(v_r->'results'->0->>'ok', 'true')),
    ('c_reason', COALESCE(v_r->'results'->0->>'reason', ''));
END $c$;

SELECT ok((SELECT v FROM t1153 WHERE k = 'c_ok')::boolean = false
          AND (SELECT v FROM t1153 WHERE k = 'c_reason') LIKE 'SHIFT_UNKNOWN:2%',
  '1153: a sale naming nothing is still refused, with both open shifts counted ('
  || (SELECT v FROM t1153 WHERE k = 'c_reason') || ')');

SELECT * FROM finish();
ROLLBACK;
