-- 1338 (code-review HOLD H4 on #1899), the race: a customer cancel that
-- reads the ride as 'matched' must not cancel a ride that arrives while
-- the cancel is in flight.
--
-- WHAT THIS FILE PROVES. 1338's CAPTAIN_ARRIVED guard in cancel_order read
-- rides with a plain EXISTS and no lock, while driver_arrive locks only
-- the ride row. A cancel that read 'matched' and reached the finalizer
-- after the arrival committed cancelled a ride that had arrived, with a
-- customer refund - the captain travelled and nobody pays. The guard now
-- locks the order's ride rows FOR UPDATE before reading arrival, so cancel
-- and arrival serialise: the cancel either sees the arrival, or waits for
-- it and then sees it.
--
-- HOW THE INTERLEAVING IS STAGED, in two sessions because that is the only
-- shape that can produce it (the 1328 race file's shape). Session A (this
-- one) takes the ride row FOR UPDATE, standing in for driver_arrive
-- mid-flight. Session B (dblink) calls cancel_order as the customer: it
-- locks the order, passes every check, and then blocks - on the ride lock
-- at the guard (fixed shape) or on the ride lock at the finalizer's ride
-- update (old shape). A then commits the arrival (status 'arrived',
-- arrived_at set - the two columns driver_arrive's update writes) and
-- releases the lock. B unblocks: with the lock at the guard, its EXISTS
-- re-reads and answers CAPTAIN_ARRIVED; without it, the finalizer's ride
-- update re-evaluates against the arrived row ('arrived' is not in
-- ('completed','cancelled')) and cancels it. The assertion that B was
-- blocked on a lock before A wrote is what makes this a race and not a
-- sequence.
--
-- THE FIXTURE IS COMMITTED, so the second connection can see it, which is
-- why this file does not wrap itself in BEGIN ... ROLLBACK. Everything it
-- creates is deleted at the end, by id.
--
-- IF THE SECOND CONNECTION CANNOT BE OPENED the file fails rather than
-- passing quietly. The second session has its own throwaway login for the
-- reason 1328's file states: pg_hba demands a password on every route, and
-- the only password in reach is the harness's own, which a SQL file cannot
-- read. The role is granted `authenticated` so the door is executable by
-- it, and carries a lock_timeout so a staging mistake fails named instead
-- of hanging the job.

CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's own login ──────────────────────────────────────────────────────────────
DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1338_probe') THEN
    CREATE ROLE zz_1338_probe LOGIN PASSWORD 'zz_1338_probe';
  ELSE
    ALTER ROLE zz_1338_probe LOGIN PASSWORD 'zz_1338_probe';
  END IF;
  GRANT authenticated TO zz_1338_probe;
END
$role$;

-- ─── the fixture, committed ──────────────────────────────────────────────────────────────────────
DO $fx$
DECLARE
  cu constant uuid := '22222222-2222-4222-8222-222222221338';
  mo constant uuid := '33333333-3333-4333-8333-333333331338';
  du constant uuid := '44444444-4444-4444-8444-444444441338';
  m  constant uuid := '77777777-7777-4777-8777-777777771338';
  d  constant uuid := '88888888-8888-4888-8888-888888881338';
  o  constant uuid := '99999999-9999-4999-8999-999999991338';
  r  constant uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa1338';
BEGIN
  DELETE FROM public.notifications WHERE user_id IN (cu, mo, du)
     OR data->>'order_id' = o::text;
  DELETE FROM public.rides WHERE id = r;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.drivers WHERE id = d;
  DELETE FROM public.merchants WHERE id = m;
  DELETE FROM public.users WHERE id IN (cu, mo, du);
  DELETE FROM auth.users WHERE id IN (cu, mo, du);

  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du]) z;
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C38R', '+201093300001'),
           (mo, mo::text || '@example.invalid', 'merchant', 'M38R', '+201093300002'),
           (du, du::text || '@example.invalid', 'driver',   'D38R', '+201093300003')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1338 race', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1338 race', 'online', true, true, true);
  -- 'preparing' is a state the customer may still cancel from; the ride is
  -- 'matched' with no arrival: that is what makes the guard read pass and
  -- the lock the only thing that can stop the cancel.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o, cu, m, d, 'preparing', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id)
    VALUES (r, cu, m, o, 'food_delivery', 'motorcycle', 'matched',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, d);
END
$fx$;

-- ─── the two sessions ────────────────────────────────────────────────────────────────────────────
CREATE TEMP TABLE zz_1338_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1338_race(k, v) VALUES
  ('o',    '99999999-9999-4999-8999-999999991338'),
  ('r',    'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa1338'),
  ('cu',   '22222222-2222-4222-8222-222222221338'),
  ('conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
           || ' port=' || current_setting('port')
           || ' dbname=' || current_database()
           || ' user=zz_1338_probe password=zz_1338_probe');

SELECT dblink_connect('zz1338', (SELECT v FROM zz_1338_race WHERE k = 'conn'));

-- Session B is prepared before the lock is taken, so that nothing but the
-- ride lock itself can be what blocks: the claim that makes cancel_order
-- treat this caller as the customer who owns the order, and a bound on how
-- long it may wait for the row.
SELECT dblink_exec('zz1338', format('SET request.jwt.claim.sub = %L', (SELECT v FROM zz_1338_race WHERE k = 'cu')));
SELECT dblink_exec('zz1338', format('SET request.jwt.claims = %L',
  json_build_object('sub', (SELECT v FROM zz_1338_race WHERE k = 'cu'), 'role', 'authenticated')::text));
SELECT dblink_exec('zz1338', 'SET ROLE authenticated');
SELECT dblink_exec('zz1338', 'SET lock_timeout = ''20s''');
SELECT dblink_exec('zz1338', 'SET statement_timeout = ''25s''');
INSERT INTO zz_1338_race(k, v)
SELECT 'bpid', pid::text FROM dblink('zz1338', 'select pg_backend_pid()') AS t(pid int);

-- Session A takes the ride row and holds it, as driver_arrive does.
BEGIN;
SELECT 1 FROM public.rides
 WHERE id = (SELECT v::uuid FROM zz_1338_race WHERE k = 'r') FOR UPDATE;

-- Session B runs the cancel. Its guard read passes, because the arrival is
-- not there yet; the ride lock is what will wait.
SELECT dblink_send_query('zz1338', format(
  'SELECT public.cancel_order(%L::uuid, %L)::text',
  (SELECT v FROM zz_1338_race WHERE k = 'o'),
  'race: the captain arrived while the cancel was in flight'));

SELECT pg_sleep(1);

-- THE ASSERTION THAT MAKES THIS A RACE: B is in flight, and the server
-- reports that backend as waiting on a lock.
DO $busy$
DECLARE
  v_bpid integer;
  v_wait_type text;
  v_wait_event text;
BEGIN
  SELECT v::integer INTO v_bpid FROM zz_1338_race WHERE k = 'bpid';
  ASSERT dblink_is_busy('zz1338') = 1,
    'the second session is not even in flight, so this file did not stage the interleaving it claims to stage; every assertion below would be about a sequence, not a race';
  SELECT wait_event_type, wait_event INTO v_wait_type, v_wait_event
    FROM pg_stat_activity WHERE pid = v_bpid;
  ASSERT v_wait_type = 'Lock',
    format('the second session is in flight but is not waiting on a lock (wait_event_type %s, wait_event %s), so this file did not stage the interleaving it claims to stage',
           coalesce(v_wait_type, '<no row for that backend>'), coalesce(v_wait_event, '<none>'));
END
$busy$;

-- The arrival commits now, between B's read and B's write, and the lock is
-- released. These are the two columns driver_arrive's update writes.
UPDATE public.rides
   SET status = 'arrived', arrived_at = now(), driver_arrived_confirmed = true
 WHERE id = (SELECT v::uuid FROM zz_1338_race WHERE k = 'r');
COMMIT;

-- Bounded wait: the staging above is the only thing that should ever release B.
DO $wait$
DECLARE i integer := 0;
BEGIN
  WHILE dblink_is_busy('zz1338') = 1 AND i < 60 LOOP
    PERFORM pg_sleep(0.5);
    i := i + 1;
  END LOOP;
  ASSERT dblink_is_busy('zz1338') = 0,
    'the second session never came back within 30 seconds, so the ruling cannot be read and this test proves nothing';
END
$wait$;

CREATE TEMP TABLE zz_1338_answer AS
  SELECT result FROM dblink_get_result('zz1338') AS t(result text);

SELECT dblink_disconnect('zz1338');

-- ─── what the cancel did ─────────────────────────────────────────────────────────────────────────
DO $check$
DECLARE
  v text;
  o constant uuid := '99999999-9999-4999-8999-999999991338';
  r constant uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa1338';
BEGIN
  SELECT result INTO v FROM zz_1338_answer;
  ASSERT v IS NOT NULL,
    'the second session returned no row at all, so the call it was asked to make did not complete';
  ASSERT position('CAPTAIN_ARRIVED' in v) > 0,
    format('the cancel did not refuse the arrival that committed while it was in flight: it answered %s. Without the ride lock at the guard this is where the arrived ride is cancelled', v);
  ASSERT (SELECT status FROM public.orders WHERE id = o) = 'preparing',
    format('the order is %s after the race: the arrival committed before the cancel finished and the order must not be cancelled',
           (SELECT status FROM public.orders WHERE id = o));
  ASSERT (SELECT status FROM public.rides WHERE id = r) = 'arrived',
    format('the ride is %s after the race: a ride that arrived must not be cancelled by a cancel that started before it',
           (SELECT status FROM public.rides WHERE id = r));
  ASSERT (SELECT cancelled_by FROM public.rides WHERE id = r) IS NULL,
    'the arrived ride carries a canceller: the race cancelled it';
END
$check$;

-- ─── cleanup ─────────────────────────────────────────────────────────────────────────────────────
DO $clean$
DECLARE
  cu constant uuid := '22222222-2222-4222-8222-222222221338';
  mo constant uuid := '33333333-3333-4333-8333-333333331338';
  du constant uuid := '44444444-4444-8444-8444-444444441338';
  m  constant uuid := '77777777-7777-4777-8777-777777771338';
  d  constant uuid := '88888888-8888-4888-8888-888888881338';
  o  constant uuid := '99999999-9999-4999-8999-999999991338';
  r  constant uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa1338';
BEGIN
  DELETE FROM public.notifications WHERE user_id IN (cu, mo, du)
     OR data->>'order_id' = o::text;
  DELETE FROM public.rides WHERE id = r;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.drivers WHERE id = d;
  DELETE FROM public.merchants WHERE id = m;
  DELETE FROM public.users WHERE id IN (cu, mo, du);
  DELETE FROM auth.users WHERE id IN (cu, mo, du);
END
$clean$;

DROP TABLE zz_1338_answer;
DROP TABLE zz_1338_race;

-- ─── the second session's login goes with it ────────────────────────────────────────────────────
DO $droprole$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1338_probe') THEN
    DROP ROLE zz_1338_probe;
  END IF;
END
$droprole$;
