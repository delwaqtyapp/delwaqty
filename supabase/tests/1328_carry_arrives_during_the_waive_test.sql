-- 1328, the race: a carry that arrives while the waive is writing.
--
-- WHAT THIS FILE PROVES, AND WHY IT IS A SECOND FILE. `admin_waive_obligation` reads the row's
-- carried_at, refuses when it is set, and then writes. The refusal is a property of the moment it
-- READ, so a carry set between the read and the write used to be waived - the one outcome 1328
-- exists to prevent. The fix repeats the condition on the write itself
-- (`AND status IN ('open','disputed') AND carried_at IS NULL`), so the write matches no row and
-- nothing happens. The other 1328 test proves the refusal for a carry that is already there when
-- the call starts; this file proves the ordering, by actually staging the interleaving.
--
-- HOW THE INTERLEAVING IS STAGED, and it needs two sessions because that is the only shape that can
-- produce it. Session A (this one) opens a transaction and takes a row lock on the obligation.
-- Session B (dblink) calls the function: its guard read sees carried_at NULL, because the carry is
-- not there yet, and then its UPDATE blocks on A's row lock. A then sets carried_at and commits,
-- releasing the lock. B's UPDATE unblocks, re-checks its own WHERE against the committed row, finds
-- the carry, matches no row, and the function answers CARRIED_SHORTFALL_NOT_WAIVED with its own
-- audit row. The assertion that B was actually blocked before A wrote is what makes this a race and
-- not a sequence: without it the file could pass while staging nothing.
--
-- THE FIXTURE IS COMMITTED, so a second connection can see it, which is why this file does not wrap
-- itself in BEGIN ... ROLLBACK the way the other one does. The cost of that is cleanup: everything
-- this file creates is deleted at the end, by id, so it leaves nothing behind for the files that run
-- after it. A committed fixture that is not cleaned up would leak rows into every later test file.
--
-- IF THE SECOND CONNECTION CANNOT BE OPENED the file fails rather than passing quietly: a version of
-- this test that skipped itself when dblink was missing would be a green that proves nothing, and a
-- red that names the connection error is the honest answer. 1190 has the same second-connection
-- shape and swallows the error into a status string, so its negative control has never run here;
-- this file does not do that.
--
-- WHY THE SECOND SESSION HAS ITS OWN ROLE. pg_hba demands a password on every route into this
-- database - the TCP route and the unix socket both answer 'password or GSSAPI delegated
-- credentials required' - and the only password in reach is the one inside the harness's own
-- connection URL, which a SQL file cannot read. So the file creates a throwaway login for the
-- second session and gives it a password it invents here, then drops it. That is not a secret and
-- not the harness's credential: it exists for the length of this file and authenticates nothing
-- else. The role is granted `authenticated` so the door is executable by it, which is the grant
-- every real caller has. Session B also carries a lock_timeout, so a
-- staging mistake fails with a named error instead of hanging the job.
--
-- UNEXECUTED. Nothing in this file has been run.

-- The harness installs pgTAP and does not install dblink; it only reports whether the extension is
-- available. This file needs a second session, so it creates the extension it needs rather than
-- assuming someone else did, the way a test that needs pgtap creates it.
CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's own login ──────────────────────────────────────────────────────────────
-- Created before the fixture and dropped at the end. It owns nothing, so a run that aborts before
-- the cleanup leaves a login that the next run alters rather than one that breaks it.
DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1328_probe') THEN
    CREATE ROLE zz_1328_probe LOGIN PASSWORD 'zz_1328_probe';
  ELSE
    ALTER ROLE zz_1328_probe LOGIN PASSWORD 'zz_1328_probe';
  END IF;
  GRANT authenticated TO zz_1328_probe;
END
$role$;

-- ─── the fixture, committed ──────────────────────────────────────────────────────────────────────
DO $fx$
DECLARE
  rg constant uuid := '00000000-0000-0000-0000-000000000001';
  cu constant uuid := '22222222-2222-4222-8222-222222222328';
  mo constant uuid := '33333333-3333-4333-8333-333333333328';
  du constant uuid := '44444444-4444-4444-8444-444444444328';
  ow constant uuid := '55555555-5555-4555-8555-555555555328';
  ad constant uuid := '66666666-6666-4666-8666-666666666328';
  m  constant uuid := '77777777-7777-4777-8777-777777777328';
  d  constant uuid := '88888888-8888-4888-8888-888888888328';
  o  constant uuid := '99999999-9999-4999-8999-999999999328';
  ob constant uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaa328';
BEGIN
  DELETE FROM public.audit_log WHERE resource_id = ob::text;
  DELETE FROM public.driver_obligations WHERE id = ob;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.drivers WHERE id = d;
  DELETE FROM public.merchants WHERE id = m;
  DELETE FROM public.admin_region_assignments WHERE admin_id = ad;
  DELETE FROM public.admin_management WHERE admin_id = ad;
  DELETE FROM public.users WHERE id IN (cu, mo, du, ow, ad);
  DELETE FROM auth.users WHERE id IN (cu, mo, du, ow, ad);

  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C28R', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'M28R', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (du, du::text || '@example.invalid', 'driver',   'D28R', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ow, ow::text || '@example.invalid', 'owner',    'O28R', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'A28R', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name, region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'descendants');

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1328 race', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1328 race', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  -- The row starts with NO carry: that is what makes the guard read pass and the write the only
  -- thing that can stop it.
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob, d, m, o, 'goods', 100, 'EGP', 'merchant', 'open', now() + interval '20 hours', NULL);

  -- Authority first: the door answers FORBIDDEN for a caller who is not a country admin, and a file
  -- that read that as the refusal it is testing would prove nothing about the write.
  IF NOT public._is_country_admin_uid(ad) THEN
    RAISE EXCEPTION '1328 race fixture: the admin in this fixture is not a country admin, so any refusal below could be a FORBIDDEN';
  END IF;
END
$fx$;

-- ─── the two sessions ────────────────────────────────────────────────────────────────────────────
CREATE TEMP TABLE zz_1328_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1328_race(k, v) VALUES
  ('ob',   'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaa328'),
  ('ad',   '66666666-6666-4666-8666-666666666328'),
  ('conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
           || ' port=' || current_setting('port')
           || ' dbname=' || current_database()
           || ' user=zz_1328_probe password=zz_1328_probe');

SELECT dblink_connect('zz1328', (SELECT v FROM zz_1328_race WHERE k = 'conn'));

-- Session B is prepared before the lock is taken, so that nothing but the write itself can be what
-- blocks: the claim that makes the function treat this caller as the admin, and a bound on how long
-- it may wait for the row.
SELECT dblink_exec('zz1328', format('SET request.jwt.claim.sub = %L', (SELECT v FROM zz_1328_race WHERE k = 'ad')));
SELECT dblink_exec('zz1328', format('SET request.jwt.claims = %L',
  json_build_object('sub', (SELECT v FROM zz_1328_race WHERE k = 'ad'), 'role', 'authenticated')::text));
-- Session B is the caller the door is granted to, not the owner: a superuser connection would test
-- a path the application never takes.
SELECT dblink_exec('zz1328', 'SET ROLE authenticated');
SELECT dblink_exec('zz1328', 'SET lock_timeout = ''20s''');
SELECT dblink_exec('zz1328', 'SET statement_timeout = ''25s''');
-- The second session's backend id, so the assertion below can ask the server what that backend is
-- waiting on rather than inferring it from the call still being in flight.
INSERT INTO zz_1328_race(k, v)
SELECT 'bpid', pid::text FROM dblink('zz1328', 'select pg_backend_pid()') AS t(pid int);

-- Session A takes the row and holds it.
BEGIN;
SELECT 1 FROM public.driver_obligations
 WHERE id = (SELECT v::uuid FROM zz_1328_race WHERE k = 'ob') FOR UPDATE;

-- Session B runs the door. Its guard read passes, because the carry is not there yet; its write is
-- the statement that will wait.
SELECT dblink_send_query('zz1328', format(
  'SELECT public.admin_waive_obligation(%L::uuid, %L)::text',
  (SELECT v FROM zz_1328_race WHERE k = 'ob'),
  'race: the carry arrived while the waive was writing'));

SELECT pg_sleep(1);

-- THE ASSERTION THAT MAKES THIS A RACE. Two claims, because one is not enough: B is still in
-- flight, and the server reports that backend as waiting on a lock. If B is not blocked, it either
-- finished already or never started, and everything below would be a statement about a sequence
-- rather than about the write.
DO $busy$
DECLARE
  v_bpid integer;
  v_wait_type text;
  v_wait_event text;
BEGIN
  SELECT v::integer INTO v_bpid FROM zz_1328_race WHERE k = 'bpid';
  ASSERT dblink_is_busy('zz1328') = 1,
    'the second session is not even in flight, so this file did not stage the interleaving it claims to stage; every assertion below would be about a sequence, not a race';
  -- In flight is not the same claim as blocked. A call that had already finished would also read 0,
  -- but a call that was merely slow would read 1 while holding no lock at all, and the file would
  -- pass while proving nothing about the order. The server says which it is.
  SELECT wait_event_type, wait_event INTO v_wait_type, v_wait_event
    FROM pg_stat_activity WHERE pid = v_bpid;
  ASSERT v_wait_type = 'Lock',
    format('the second session is in flight but is not waiting on a lock (wait_event_type %s, wait_event %s), so this file did not stage the interleaving it claims to stage',
           coalesce(v_wait_type, '<no row for that backend>'), coalesce(v_wait_event, '<none>'));
END
$busy$;

-- The carry arrives now, between B's read and B's write, and the lock is released.
UPDATE public.driver_obligations
   SET carried_at = now()
 WHERE id = (SELECT v::uuid FROM zz_1328_race WHERE k = 'ob');
COMMIT;

-- Bounded wait: the staging above is the only thing that should ever release B.
DO $wait$
DECLARE i integer := 0;
BEGIN
  WHILE dblink_is_busy('zz1328') = 1 AND i < 60 LOOP
    PERFORM pg_sleep(0.5);
    i := i + 1;
  END LOOP;
  ASSERT dblink_is_busy('zz1328') = 0,
    'the second session never came back within 30 seconds, so the ruling cannot be read and this test proves nothing';
END
$wait$;

CREATE TEMP TABLE zz_1328_answer AS
  SELECT result FROM dblink_get_result('zz1328') AS t(result text);

SELECT dblink_disconnect('zz1328');

-- ─── what the ruling did ────────────────────────────────────────────────────────────────────────
DO $check$
DECLARE
  v text;
  r public.driver_obligations%ROWTYPE;
  n integer;
  ob constant text := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaa328';
  ad constant uuid := '66666666-6666-4666-8666-666666666328';
BEGIN
  SELECT result INTO v FROM zz_1328_answer;
  ASSERT v IS NOT NULL,
    'the second session returned no row at all, so the call it was asked to make did not complete';
  ASSERT position('CARRIED_SHORTFALL_NOT_WAIVED' in v) > 0,
    format('the write did not refuse the carry that arrived while it was writing: it answered %s. Without the condition on the UPDATE this is where the row is waived', v);
  ASSERT position('"ok": false' in replace(v, '"ok":false', '"ok": false')) > 0,
    format('the ruling did not report itself as refused, it answered %s', v);

  SELECT * INTO r FROM public.driver_obligations WHERE id = ob::uuid;
  ASSERT r.status = 'open',
    format('the obligation is %s after the race: the carry arrived before the write and the write must not have waived it', r.status);
  ASSERT r.carried_at IS NOT NULL,
    'the carry this test set is not on the row, so the row it is asserting about is not the row the race produced';

  SELECT count(*) INTO n FROM public.audit_log
   WHERE action = 'OBLIGATION_CARRY_NOT_WAIVED'
     AND resource_id = ob
     AND actor = ad
     AND after->>'caught_by' = 'the conditional write';
  ASSERT n = 1,
    format('the refusal left %s audit row(s) that say the conditional write caught the carry, expected exactly 1: a refusal that does not say which line caught it leaves a reader unable to tell the guard from the write', n);
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_WAIVED' AND resource_id = ob) = 0,
    'the race wrote an OBLIGATION_WAIVED audit line: it recorded a waive that must not have happened';
END
$check$;

-- ─── cleanup, from this session and from where the fixture lives ────────────────────────────────
DO $clean$
DECLARE
  rg constant uuid := '00000000-0000-0000-0000-000000000001';
  cu constant uuid := '22222222-2222-4222-8222-222222222328';
  mo constant uuid := '33333333-3333-4333-8333-333333333328';
  du constant uuid := '44444444-4444-4444-8444-444444444328';
  ow constant uuid := '55555555-5555-4555-8555-555555555328';
  ad constant uuid := '66666666-6666-4666-8666-666666666328';
  m  constant uuid := '77777777-7777-4777-8777-777777777328';
  d  constant uuid := '88888888-8888-4888-8888-888888888328';
  o  constant uuid := '99999999-9999-4999-8999-999999999328';
  ob constant uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaa328';
BEGIN
  DELETE FROM public.audit_log WHERE resource_id = ob::text OR actor = ad;
  DELETE FROM public.notifications WHERE user_id IN (du, mo, cu);
  DELETE FROM public.driver_obligations WHERE id = ob;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.drivers WHERE id = d;
  DELETE FROM public.merchants WHERE id = m;
  DELETE FROM public.admin_region_assignments WHERE admin_id = ad;
  DELETE FROM public.admin_management WHERE admin_id = ad;
  DELETE FROM public.users WHERE id IN (cu, mo, du, ow, ad);
  DELETE FROM auth.users WHERE id IN (cu, mo, du, ow, ad);
END
$clean$;

DROP TABLE zz_1328_answer;
DROP TABLE zz_1328_race;

-- ─── the second session's login goes with it ────────────────────────────────────────────────────
DO $droprole$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1328_probe') THEN
    DROP ROLE zz_1328_probe;
  END IF;
END
$droprole$;
