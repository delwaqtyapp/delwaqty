-- 1234: two sessions settling the same order must debit the merchant's insurance once.
--
-- WHAT THIS FILE PROVES, and why the ten single-session cases in
-- 1234_order_refund_invariant_test.sql cannot prove it. admin_settle_customer_refund_from_merchant_insurance
-- debits public.merchant_insurance_accounts and then inserts the refund_payout ledger row, and that
-- insert is ON CONFLICT DO NOTHING. Two concurrent calls used to both debit while one insert was
-- dropped, which is a double debit with a single ledger row - worse than either on its own, because
-- the ledger is what anyone would use to prove it did not happen. The fix is the order row lock the
-- function takes first (1234:136), the RETURNING checks on the debit (1234:206) and on the ledger
-- insert (1234:213-216), and the idempotency read of the ledger (1234:25-28). A single session can
-- show none of that: it cannot contend with itself.
--
-- HOW THE INTERLEAVING IS STAGED, in two sessions because that is the only shape that can produce it
-- (the 1328/1338 shape). Session A (this one) calls the settle for 60 of a 100 invoice and holds the
-- transaction open, which is the state a second call finds in production. Session B (dblink) calls
-- the same settle for the same order: it blocks on the order row lock, and the assertion that it is
-- waiting on a Lock is what makes this a race rather than a sequence. A commits, B unblocks, and B
-- must answer already with the amount A settled.
--
-- THE ASSERTIONS ARE ON THE MONEY, not on the call: the insurance balance moved by exactly 60, there
-- is exactly one refund_payout ledger row, there is exactly one wallet credit for (refund, order),
-- and the order is still 'paid' because 60 of 100 is a partial.
--
-- THE FIXTURE IS COMMITTED, so the second connection can see it, which is why this file does not
-- wrap itself in BEGIN ... ROLLBACK. Everything it creates is deleted at the end, by id, and the
-- insurance switch it flips is restored from the value it found.

CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's own login ──────────────────────────────────────────────────────────────
DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1234_probe') THEN
    CREATE ROLE zz_1234_probe LOGIN PASSWORD 'zz_1234_probe';
  ELSE
    ALTER ROLE zz_1234_probe LOGIN PASSWORD 'zz_1234_probe';
  END IF;
  GRANT authenticated TO zz_1234_probe;
END
$role$;

-- ─── the fixture, committed ──────────────────────────────────────────────────────────────────────
CREATE TEMP TABLE zz_1234 (k text PRIMARY KEY, v text);
INSERT INTO zz_1234(k, v) VALUES
  ('ow', '55555555-5555-4555-8555-555555551234'),
  ('cu', '66666666-6666-4666-8666-666666661234'),
  ('m',  '77777777-7777-4777-8777-777777771234'),
  ('o',  '88888888-8888-4888-8888-888888881234');

DO $fx$
DECLARE
  ow uuid := '55555555-5555-4555-8555-555555551234';
  cu uuid := '66666666-6666-4666-8666-666666661234';
  m  uuid := '77777777-7777-4777-8777-777777771234';
  o  uuid := '88888888-8888-4888-8888-888888881234';
  v_before boolean;
BEGIN
  -- remember the switch before touching it
  SELECT merchant_insurance_enabled INTO v_before FROM public.insurance_settings WHERE id = 1;
  INSERT INTO zz_1234(k, v) VALUES ('switch_before', coalesce(v_before::text, 'null'))
    ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v;

  DELETE FROM public.notifications WHERE user_id IN (ow, cu) OR data->>'order_id' = o::text;
  DELETE FROM public.refund_requests WHERE order_id = o;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.merchant_insurance_accounts WHERE merchant_id = m;
  DELETE FROM public.merchants WHERE id = m;

  INSERT INTO auth.users(id, email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[ow, cu]) z
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.users(id, email, role, full_name, phone)
    VALUES (ow, ow::text || '@example.invalid', 'owner',    'O1234', '+201093400001'),
           (cu, cu::text || '@example.invalid', 'customer', 'C1234', '+201093400002')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, ow, 'Fixture Shop 1234 race', 'active', 20, 30.0, 31.0);
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance, updated_at)
    VALUES (m, 100, now())
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 100, updated_at = now();

  -- a paid 100 invoice: the settle caps at the order total and only a paid order can be refunded
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, subtotal, delivery_fee,
                            discount, total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o, cu, m, 'delivered', 'paid', 100, 0, 0, 100, 'cash', 30.1, 31.1);

  INSERT INTO public.insurance_settings(id, merchant_insurance_enabled)
    VALUES (1, true)
    ON CONFLICT (id) DO UPDATE SET merchant_insurance_enabled = true;
END
$fx$;

-- ─── the two sessions ────────────────────────────────────────────────────────────────────────────
INSERT INTO zz_1234(k, v)
SELECT 'conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
       || ' port=' || current_setting('port')
       || ' dbname=' || current_database()
       || ' user=zz_1234_probe password=zz_1234_probe';

SELECT dblink_connect('zz1234', (SELECT v FROM zz_1234 WHERE k = 'conn'));
SELECT dblink_exec('zz1234', format('SET request.jwt.claim.sub = %L', (SELECT v FROM zz_1234 WHERE k = 'ow')));
SELECT dblink_exec('zz1234', format('SET request.jwt.claims = %L',
  json_build_object('sub', (SELECT v FROM zz_1234 WHERE k = 'ow'), 'role', 'authenticated')::text));
SELECT dblink_exec('zz1234', 'SET ROLE authenticated');
SELECT dblink_exec('zz1234', 'SET lock_timeout = ''20s''');
SELECT dblink_exec('zz1234', 'SET statement_timeout = ''25s''');
INSERT INTO zz_1234(k, v)
SELECT 'bpid', pid::text FROM dblink('zz1234', 'select pg_backend_pid()') AS t(pid int);

-- Session A settles 60 and holds the transaction open, exactly as a first call does in production.
SET request.jwt.claim.sub = '55555555-5555-4555-8555-555555551234';
SET request.jwt.claims = '{"sub":"55555555-5555-4555-8555-555555551234","role":"authenticated"}';
BEGIN;
SELECT public.admin_settle_customer_refund_from_merchant_insurance(
         '88888888-8888-4888-8888-888888881234'::uuid, 60, 'race A')::text;

-- Session B asks for the same order, uncommitted A still holding the row.
SELECT dblink_send_query('zz1234', format(
  'SELECT public.admin_settle_customer_refund_from_merchant_insurance(%L::uuid, 60, %L)::text',
  (SELECT v FROM zz_1234 WHERE k = 'o'), 'race B'));

SELECT pg_sleep(1);

-- THE ASSERTION THAT MAKES THIS A RACE: B is in flight and the server reports that backend waiting
-- on a lock. Without it everything below would be a sequence, not a race.
DO $busy$
DECLARE
  v_bpid integer;
  v_wait_type text;
  v_wait_event text;
BEGIN
  SELECT v::integer INTO v_bpid FROM zz_1234 WHERE k = 'bpid';
  ASSERT dblink_is_busy('zz1234') = 1,
    'the second session is not in flight, so this file did not stage the interleaving it claims to stage';
  SELECT wait_event_type, wait_event INTO v_wait_type, v_wait_event
    FROM pg_stat_activity WHERE pid = v_bpid;
  ASSERT v_wait_type = 'Lock',
    format('the second session is in flight but not waiting on a lock (wait_event_type %s, wait_event %s), so this file did not stage the interleaving it claims to stage',
           coalesce(v_wait_type, '<no row for that backend>'), coalesce(v_wait_event, '<none>'));
END
$busy$;

COMMIT;

-- Bounded wait: the commit above is the only thing that should release B.
DO $wait$
DECLARE i integer := 0;
BEGIN
  WHILE dblink_is_busy('zz1234') = 1 AND i < 60 LOOP
    PERFORM pg_sleep(0.5);
    i := i + 1;
  END LOOP;
  ASSERT dblink_is_busy('zz1234') = 0,
    'the second session never came back within 30 seconds, so the ruling cannot be read and this test proves nothing';
END
$wait$;

CREATE TEMP TABLE zz_1234_answer AS
  SELECT result FROM dblink_get_result('zz1234') AS t(result text);

SELECT dblink_disconnect('zz1234');

-- ─── the money ──────────────────────────────────────────────────────────────────────────────────
DO $check$
DECLARE
  v text;
  cu constant uuid := '66666666-6666-4666-8666-666666661234';
  m  constant uuid := '77777777-7777-4777-8777-777777771234';
  o  constant uuid := '88888888-8888-4888-8888-888888881234';
  v_bal numeric;
  v_ledger integer;
  v_credit numeric;
  v_credits integer;
BEGIN
  SELECT result INTO v FROM zz_1234_answer;
  ASSERT v IS NOT NULL, 'the second session returned no row, so the call it was asked to make did not complete';
  -- THIS is the assertion the order lock buys. Without the lock the second call reads no ledger row
  -- (the first has not committed), debits, and then dies on the (order_id, kind) conflict with
  -- REFUND_LEDGER_ROW_MISSING - so it answers nothing, or on a shape without that conflict it debits
  -- twice. It only answers 'already' if it waited for the first transaction and then read its row.
  ASSERT (v::jsonb ->> 'ok') = 'true',
    format('the second settle did not succeed: it answered %s', v);
  ASSERT (v::jsonb ->> 'already') = 'true',
    format('the second settle did not answer already: it answered %s', v);
  ASSERT (v::jsonb ->> 'refunded')::numeric = 60,
    format('the second settle reports refunded %s, not the 60 the first one settled', v::jsonb ->> 'refunded');

  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = m;
  ASSERT v_bal = 40,
    format('the insurance balance is %s after two settles of 60 on one order; it must be 40 - a second debit is the defect this file exists for', v_bal);

  SELECT count(*) INTO v_ledger FROM public.merchant_insurance_ledger
   WHERE order_id = o AND kind = 'refund_payout';
  ASSERT v_ledger = 1,
    format('%s refund_payout ledger row(s) exist for one order; a debit with no row is the double debit nobody can prove', v_ledger);
  ASSERT (SELECT sum(amount) FROM public.merchant_insurance_ledger WHERE order_id = o AND kind = 'refund_payout') = -60,
    'the ledger does not carry exactly one debit of 60';

  SELECT count(*), coalesce(sum(amount), 0) INTO v_credits, v_credit FROM public.wallet_transactions
   WHERE user_id = cu AND reference_type = 'refund' AND reference_id = o AND type = 'credit';
  ASSERT v_credits = 1,
    format('%s wallet credit(s) exist for (refund, order); the customer must be paid once', v_credits);
  ASSERT v_credit = 60,
    format('the customer was credited %s, not the 60 the first settle refunded', v_credit);

  ASSERT (SELECT payment_status FROM public.orders WHERE id = o) = 'paid',
    format('the order is %s: a partial refund of 60 of 100 must leave it paid, or the remaining 40 is locked out',
           (SELECT payment_status FROM public.orders WHERE id = o));
END
$check$;

-- ─── cleanup ─────────────────────────────────────────────────────────────────────────────────────
DO $clean$
DECLARE
  ow uuid := '55555555-5555-4555-8555-555555551234';
  cu uuid := '66666666-6666-4666-8666-666666661234';
  m  uuid := '77777777-7777-4777-8777-777777771234';
  o  uuid := '88888888-8888-4888-8888-888888881234';
  v_before text;
BEGIN
  DELETE FROM public.notifications WHERE user_id IN (ow, cu) OR data->>'order_id' = o::text;
  DELETE FROM public.refund_requests WHERE order_id = o;
  DELETE FROM public.orders WHERE id = o;
  DELETE FROM public.merchant_insurance_accounts WHERE merchant_id = m;
  DELETE FROM public.merchants WHERE id = m;
  -- The users stay. The settle this file exercises writes an audit_log row
  -- naming each of them as the actor, and audit_log is deliberately not
  -- deletable, so removing the users would fail on audit_log_actor_fkey.
  -- The reference is created by the thing under test, which is why it cannot
  -- be cleaned up by deleting its subject.
  --
  -- Nothing later reads these rows by id, but role is read across the whole
  -- suite: 1395_handoff_followup_recut.sql:674 loops over every public.users
  -- row with role 'owner' and its test asserts the notice count that follows,
  -- so a fixture left standing as an owner breaks a file it has nothing to do
  -- with. This file runs before 1395 in suite order, so the owner is demoted
  -- here rather than left as one.
  UPDATE public.users SET role = 'customer' WHERE id IN (ow, cu);

  SELECT v INTO v_before FROM zz_1234 WHERE k = 'switch_before';
  UPDATE public.insurance_settings
     SET merchant_insurance_enabled = (v_before = 'true')
   WHERE id = 1 AND v_before IS NOT NULL AND v_before <> 'null';
END
$clean$;

RESET request.jwt.claim.sub;
RESET request.jwt.claims;

DROP TABLE zz_1234_answer;
DROP TABLE zz_1234;

DO $droprole$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1234_probe') THEN
    DROP ROLE zz_1234_probe;
  END IF;
END
$droprole$;
