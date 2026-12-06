-- 915: every pull is recorded, a blank code is still an attempt, and a code
-- only ever settles the order it belongs to.
--
-- The hole this file exists to close was found while writing it: 896's
-- assignment check read `o.driver_id <> v_d`, which is NULL when the order has
-- no captain, so the branch never fired and the code of an unassigned order was
-- accepted and consumed by whoever asked for it. 915 uses IS DISTINCT FROM and
-- the unassigned case below is the assertion that keeps it that way.
--
-- The blank-code case is the other one: a blank submission wrote a code_wrong
-- row with no hash, the shape CHECK raised, and the attempt counter rolled back
-- with the insert, so a captain could try blank codes for ever uncounted.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(29);

-- Fixture ids, so the assertions can name a ride or an order without repeating
-- the uuid in every call.
CREATE TEMP TABLE fx (k text PRIMARY KEY, v uuid) ON COMMIT DROP;
-- One row per function answer, so an answer is called once and asserted on
-- several times.
CREATE TEMP TABLE res (k text PRIMARY KEY, r jsonb) ON COMMIT DROP;

DO $fixture$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,du2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010009'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du,du2]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '915 Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr,  du,  '915 Captain',   'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, '915 Captain 2', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  -- o1 carries the blank-code and lock cases, o2 belongs to the other captain,
  -- o3 is the clean success, o4 has no captain at all.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,delivery_code)
    VALUES (o1,c,m1,'915 Fixture',dr, 'delivering','pending','cash',100,20,120,'123456'),
           (o2,c,m1,'915 Fixture',dr2,'delivering','pending','cash',100,20,120,'654321'),
           (o3,c,m1,'915 Fixture',dr, 'delivering','pending','cash',100,20,120,'111222'),
           (o4,c,m1,'915 Fixture',NULL,'ready',    'pending','cash',100,20,120,'999888');
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,status,payment_status,payment_method,fare,
                            pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (r1,c,dr, o1,'in_progress','pending','cash',20,30.0,31.0,30.1,31.1),
           (r2,c,dr2,o2,'in_progress','pending','cash',20,30.0,31.0,30.1,31.1),
           (r3,c,dr, o3,'in_progress','pending','cash',20,30.0,31.0,30.1,31.1),
           (r4,c,NULL,o4,'searching','pending','cash',20,30.0,31.0,30.1,31.1);
  -- The real delivery path writes the goods obligation; a fixture that
  -- hand-writes it tests its own insert. 708 withholds a cash order's
  -- settlement until the collection stamp, so the stamp follows the transition.
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2, o3);
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2, o3);

  INSERT INTO fx VALUES ('c',c),('mo',mo),('du',du),('du2',du2),('dr',dr),('dr2',dr2),
                        ('o1',o1),('o2',o2),('o3',o3),('o4',o4),
                        ('r1',r1),('r2',r2),('r3',r3),('r4',r4);
  -- No role switch: the assertions read the fixture back as the test role, and
  -- RLS on orders would hide the rows they assert on. auth.uid() reads the
  -- claim, which is all the functions under test look at.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
END $fixture$;

-- ══ a blank code is an attempt, and it is recorded ═════════════════════════
INSERT INTO res
SELECT 'blank', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r1'), '');

SELECT ok((SELECT (r->>'code') FROM res WHERE k='blank') = 'INVALID_CODE',
  'a blank code is refused');

SELECT ok((SELECT delivery_code_attempts FROM public.orders WHERE id = (SELECT v FROM fx WHERE k='o1')) = 1,
  'the blank attempt is counted, not rolled back with its evidence row');

SELECT ok(EXISTS (SELECT 1 FROM public.order_delivery_pulls
                   WHERE order_id = (SELECT v FROM fx WHERE k='o1')
                     AND outcome = 'code_wrong'
                     AND code_hash = encode(extensions.digest(convert_to('','UTF8'),'sha256'),'hex')),
  'the blank submission is recorded with the hash of what was submitted');

-- ══ three more wrong codes, then the fifth locks the order ════════════════
DO $wrong$
DECLARE i integer;
BEGIN
  FOR i IN 2..4 LOOP
    PERFORM public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r1'), '000000');
  END LOOP;
END $wrong$;
INSERT INTO res
SELECT 'lock', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r1'), '000000');

SELECT ok((SELECT count(*) FROM public.order_delivery_pulls
            WHERE order_id = (SELECT v FROM fx WHERE k='o1') AND outcome = 'code_wrong') = 5,
  'every wrong attempt is its own row, five of them');

SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_delivery_pulls
                       WHERE order_id = (SELECT v FROM fx WHERE k='o1') AND code_hash IS NULL),
  'no attempt row says an attempt happened without saying what was attempted');

SELECT ok((SELECT (r->>'code') FROM res WHERE k='lock') = 'LOCKED'
          AND (SELECT (r->>'attempts')::int FROM res WHERE k='lock') = 5
          AND (SELECT delivery_code_locked_until FROM public.orders WHERE id = (SELECT v FROM fx WHERE k='o1')) > now(),
  'the fifth wrong attempt locks the order and says it was the fifth');

-- ══ the lock answers before the code, and the answer is recorded ══════════
INSERT INTO res
SELECT 'duringlock', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r1'), '123456');

SELECT ok((SELECT (r->>'code') FROM res WHERE k='duringlock') = 'LOCKED',
  'the right code is refused while the lock holds');

SELECT ok((SELECT count(*) FROM public.order_delivery_pulls
            WHERE order_id = (SELECT v FROM fx WHERE k='o1') AND outcome = 'locked') = 1,
  'a locked attempt leaves a record');

SELECT ok((SELECT delivery_code_attempts FROM public.orders WHERE id = (SELECT v FROM fx WHERE k='o1')) = 5,
  'a locked attempt does not move the counter');

-- ══ a correct code on another captain's ride is refused, and writes nothing ═
INSERT INTO res
SELECT 'wrongride', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r2'), '654321');

SELECT ok((SELECT (r->>'ok')::boolean FROM res WHERE k='wrongride') IS FALSE,
  'a captain cannot confirm an order he is not carrying');
SELECT ok((SELECT (r->>'code') FROM res WHERE k='wrongride') = 'NOT_FOUND',
  'the refusal does not tell him the order exists');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_delivery_pulls WHERE order_id = (SELECT v FROM fx WHERE k='o2')),
  'no evidence row is written against an order the caller is not carrying');
SELECT ok((SELECT delivery_code_used_at FROM public.orders WHERE id = (SELECT v FROM fx WHERE k='o2')) IS NULL,
  'another captain''s code is not consumed');

-- ══ a correct code on an order with no captain is refused ════════════════
INSERT INTO res
SELECT 'unassigned', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r4'), '999888');

SELECT ok((SELECT (r->>'ok')::boolean FROM res WHERE k='unassigned') IS FALSE,
  'an order with no captain cannot be confirmed by whoever asks');
SELECT ok((SELECT (r->>'code') FROM res WHERE k='unassigned') = 'NOT_FOUND',
  'the unassigned refusal is the same answer as the wrong-captain one');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_delivery_pulls WHERE order_id = (SELECT v FROM fx WHERE k='o4')),
  'no evidence row is written against an unassigned order');
SELECT ok((SELECT delivery_code_used_at FROM public.orders WHERE id = (SELECT v FROM fx WHERE k='o4')) IS NULL,
  'an unassigned order''s code is not consumed');

-- ══ the right code settles once ══════════════════════════════════════════
INSERT INTO res
SELECT 'ok', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r3'), '111222');

SELECT ok((SELECT (r->>'ok')::boolean FROM res WHERE k='ok') IS TRUE,
  'the right code is accepted');
SELECT ok((SELECT (r->>'settled')::boolean FROM res WHERE k='ok') IS TRUE,
  'the code settles the goods obligation');
SELECT ok((SELECT status FROM public.driver_obligations
            WHERE order_id = (SELECT v FROM fx WHERE k='o3') AND kind = 'goods') = 'settled',
  'the obligation is settled in the table, not only in the answer');
SELECT ok((SELECT count(*) FROM public.platform_commissions
            WHERE reference_id = (SELECT v FROM fx WHERE k='o3')) = 2,
  'the code posts exactly one commission per party');
SELECT ok((SELECT count(*) FROM public.order_delivery_pulls
            WHERE order_id = (SELECT v FROM fx WHERE k='o3') AND outcome = 'code_ok') = 1,
  'the accepted code is recorded once');

-- ══ the second call settles nothing ══════════════════════════════════════
INSERT INTO res
SELECT 'second', public.captain_confirm_delivery_code_for_ride((SELECT v FROM fx WHERE k='r3'), '111222');

SELECT ok((SELECT (r->>'code') FROM res WHERE k='second') = 'CODE_ALREADY_USED',
  'the code does not work twice');
SELECT ok((SELECT NOT (r ? 'settled') FROM res WHERE k='second'),
  'the second call reports no settlement at all');
SELECT ok((SELECT count(*) FROM public.platform_commissions
            WHERE reference_id = (SELECT v FROM fx WHERE k='o3')) = 2,
  'the second call posts no commission');
SELECT ok((SELECT count(*) FROM public.driver_obligations
            WHERE order_id = (SELECT v FROM fx WHERE k='o3') AND kind = 'goods' AND status = 'settled') = 1,
  'exactly one settled goods obligation on the order');
SELECT ok((SELECT count(*) FROM public.order_delivery_pulls
            WHERE order_id = (SELECT v FROM fx WHERE k='o3') AND outcome = 'code_used') = 1,
  'a reused code leaves its own record');

-- ══ one identity: every pull row carries the ride of its order ═══════════
SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_delivery_pulls p
                       JOIN public.rides rr ON rr.id = p.ride_id
                      WHERE rr.order_id IS DISTINCT FROM p.order_id),
  'no pull row carries a ride that belongs to another order');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_delivery_pulls WHERE ride_id IS NULL),
  'every pull row carries the ride it belongs to');

SELECT * FROM finish();
ROLLBACK;
