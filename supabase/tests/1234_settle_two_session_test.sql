-- 1234_settle_two_session_test.sql
--
-- THE RACE THE SETTLE'S ORDER-ROW LOCK EXISTS FOR, STAGED IN TWO SESSIONS.
--
-- The mechanism this file tests, read off the body at 1234_order_refund_invariant.sql:
--   :136  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
--   :144  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
--          WHERE order_id = p_order_id AND kind = 'refund_payout' ...;
--   :147  IF v_prev IS NOT NULL THEN RETURN ... 'already', true ...
-- The lock comes first, and the idempotency read sits behind it, so a second settle for the same
-- order waits at :136 until the first commits, then reads the ledger row the first wrote, and
-- answers already:true with the amount that was refunded.
--
-- WHAT THE RED WORLD ACTUALLY IS, measured rather than assumed, because the description this file
-- was written from claimed something the body does not do. It said that without the order lock the
-- second session reads no ledger row, debits, and dies on the (order_id, kind) conflict with
-- REFUND_LEDGER_ROW_MISSING. On the body at 1234 it does not: the wallet-credit guard at :182 runs
-- BEFORE the debit, and the account row is locked at :159, so the second session waits there and
-- then refuses. Measured on 2026-12-22 against a harness carrying the real body with only the
-- :136 FOR UPDATE removed: with the account at 1000 the second session answered REFUND_ALREADY_
-- CREDITED; with the account at 100 - this file's fixture - it answered INSUFFICIENT_INSURANCE,
-- because the first debit had already taken the balance below the amount. Neither is a double
-- debit and neither is REFUND_LEDGER_ROW_MISSING. So the order lock is not the only thing between
-- this order and a second debit; what it changes is the ANSWER, from a refusal that reads like a
-- failure to already:true, which is the idempotent answer the door promises.
--
-- The consequence for this file: B4 is the discriminating assertion. B2's wait_event_type = 'Lock'
-- proves the interleaving happened but does NOT prove which row the second session waited on - the
-- account row lock at :159 produces the same wait_event_type in the red world, which is how the
-- measurement above was made. Read B2 as "the two sessions really overlapped" and B4 as "the lock
-- in front of the idempotency read did its job".
--
-- WHAT MAKES THIS A RACE RATHER THAN A SEQUENCE. Session B must be in flight AND the server must
-- report it waiting on a lock while A still holds the transaction open. Both are asserted. Busy
-- alone would pass while B was blocked on anything; wait_event_type = 'Lock' is the observation
-- that the interleaving actually happened, and it is asserted against pg_stat_activity by pid,
-- not inferred from timing.
--
-- THE FIXTURE IS COMMITTED, because the second connection has to see it. That is why this file
-- does not wrap itself in BEGIN ... ROLLBACK: a fixture inside an open transaction is invisible to
-- the other backend, and a race test whose second session cannot see the order is testing nothing.
-- Every row carries a fixed 1234 id, the setup refuses to start on a database that still carries
-- an earlier run (DIRTY1234RACE), and the cleanup at the end removes every table both calls write.
--
-- IF THE SECOND CONNECTION CANNOT BE OPENED the file fails rather than passing quietly. The second
-- session has its own throwaway login for the reason 1338's and 1405's files state: pg_hba demands
-- a password on every route, and the only password in reach is the harness's own, which a SQL file
-- cannot read. The role is granted `authenticated` so the door is executable by it - 1228:203
-- grants EXECUTE on the settle to `authenticated` - and carries a lock_timeout so a staging
-- mistake fails named instead of hanging the job. CI drops leftover zz_*_probe logins after the
-- suite whether this file passed or failed.
--
-- THE FIRST CI RUN BROKE FIVE OTHER FILES, AND THE FIX IS IN THIS FILE. pgtap-rls run 51129676423,
-- job 157897075297: this file passed (plan 10, ok 10, not_ok 0) and five later files errored behind
-- it - 853_platform_switches_and_insurance_complete_test.sql and four driver-insurance files, each
-- on a duplicate key in driver_insurance_accounts, each preceded by WARNING
-- INSURANCE_SHORTFALL_ON_INSERT. The cause was this file: 749's insurance switch defaults OFF by
-- owner ruling, the settle returns insurance_disabled while it is off, so this file turned both
-- switches ON and committed them and never put them back. With insurance on, the settle path
-- creates a driver's insurance account where a later file's fixture was about to insert one, and
-- 853's flip log counted one row too many because a flip that was already on logs nothing. A test
-- may leave no rows AND no committed state: the switches and the platform_features rows 1227's sync
-- trigger moves are snapshotted before the flip and restored at the end, under
-- session_replication_role = replica so the restore does not log a second set of moves, and a row
-- this file created is deleted rather than left behind. The session's claim GUCs are cleared for
-- the same reason - they were set with is_local = false and a session that runs more than one file
-- would carry them into the next one.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. It was written on 2026-12-22 against
-- origin/master at cfbd71fe7. The two-session mechanism it stages was run that evening against a
-- local PostgreSQL 16 with the two functions copied VERBATIM from 1234 and the permission and
-- region surface stubbed, because the supabase stack the suite uses needs docker and a CLI this
-- environment does not have: there, session B reported wait_event_type = 'Lock' on wait_event
-- 'transactionid', and after A committed it answered {"ok": true, "already": true, "refunded":
-- 60.00}, with the insurance balance at 40, exactly one refund_payout row at -60, exactly one
-- wallet credit of 60 under ('refund', order), and the order still paid. THIS FILE ITSELF HAS
-- NEVER EXECUTED against a chain-built database: the fixture below is modelled on
-- 1234_order_refund_invariant_test.sql's, which does run in CI, but CI is this file's first real
-- reader and it is not claimed green.
--
-- SINCE THEN it HAS run in CI once: pgtap-rls run 51129676423, job 157897075297, plan 10, ok 10,
-- not_ok 0, mismatch 0 - and it broke five files behind it, which is the paragraph above. The
-- snapshot-and-restore fix has been exercised on its own (the switches and the features return to
-- their prior values, the claim is cleared) but the file as a whole has not been re-run since.

SELECT plan(10);

CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's login ───────────────────────────────────────────────────────────────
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

-- ─── refuse to run on a database still carrying an earlier run ────────────────────────────────
DO $dirty$
DECLARE
  v_dirty text := '';
  v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.orders WHERE id = '12340000-0000-4000-8000-000000000005';
  IF v_n > 0 THEN v_dirty := v_dirty || 'orders '; END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = '12340000-0000-4000-8000-000000000003';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchants '; END IF;
  SELECT count(*) INTO v_n FROM auth.users WHERE id IN ('12340000-0000-4000-8000-000000000001',
    '12340000-0000-4000-8000-000000000002','12340000-0000-4000-8000-000000000004');
  IF v_n > 0 THEN v_dirty := v_dirty || 'auth.users '; END IF;
  -- The switches are the leftover this file can leave that no row-level cleanup can find. They are
  -- checked here and named, not folded into the row list, because "insurance_enabled is on" is a
  -- different instruction to the person reading the red than "merchants has a fixture row".
  SELECT count(*) INTO v_n FROM public.insurance_settings
   WHERE id = 1 AND (insurance_enabled OR merchant_insurance_enabled);
  IF v_n > 0 THEN
    RAISE EXCEPTION 'DIRTY1234RACE: the insurance switches are ON (insurance_settings id = 1 has insurance_enabled and/or merchant_insurance_enabled true), and 749 ships both OFF. A previous run of this file left them on - it turns them on to make the settle reachable and restores them at the end, so a crash between those two points leaves this behind. Nothing was inserted. Restore the switches (UPDATE public.insurance_settings SET insurance_enabled = false, merchant_insurance_enabled = false WHERE id = 1) or reset the database, then run again. This refusal is about this file''s leftovers, not about a defect in the file that is running.';
  END IF;

  IF v_dirty <> '' THEN
    RAISE EXCEPTION 'DIRTY1234RACE: fixtures from an earlier run are still present in: %. A run on this database would measure the previous run''s balances, so nothing was inserted. The cleanup at the end of this file is the remedy; run it and run again.', btrim(v_dirty);
  END IF;
END
$dirty$;

-- ─── the fixture, committed ───────────────────────────────────────────────────────────────────
INSERT INTO auth.users (id, email) VALUES
  ('12340000-0000-4000-8000-000000000001','1234-owner@example.test'),
  ('12340000-0000-4000-8000-000000000002','1234-customer@example.test'),
  ('12340000-0000-4000-8000-000000000004','1234-merchant@example.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('12340000-0000-4000-8000-000000000001','1234-owner@example.test','1234 owner','owner','admin'),
  ('12340000-0000-4000-8000-000000000002','1234-customer@example.test','1234 customer','customer','customer'),
  ('12340000-0000-4000-8000-000000000004','1234-merchant@example.test','1234 merchant owner','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('12340000-0000-4000-8000-000000000003','12340000-0000-4000-8000-000000000004','1234 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;

INSERT INTO public.merchant_insurance_accounts (merchant_id, balance)
VALUES ('12340000-0000-4000-8000-000000000003', 100)
ON CONFLICT (merchant_id) DO UPDATE SET balance = 100;

INSERT INTO public.wallets (user_id, balance)
VALUES ('12340000-0000-4000-8000-000000000002', 0)
ON CONFLICT (user_id) DO UPDATE SET balance = 0;

-- ─── snapshot the switches before touching them ──────────────────────────────────────────────
-- The settle returns insurance_disabled when the merchant switch is off, and 749's default is OFF
-- by owner ruling, so this file has to turn it on - and turning it on is a change to committed
-- state that every later file in the run inherits. The first CI run of this file proved that the
-- expensive way: four later files collided on driver_insurance_accounts, because with insurance on
-- the settle path creates the account its own fixture was about to insert, and 853 counted one log
-- row too many. So the switches are snapshotted here and restored at the end, including the
-- platform_features rows 1227's sync trigger moves.
CREATE TEMP TABLE zz_1234_saved_settings AS
  SELECT id, insurance_enabled, merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1;
CREATE TEMP TABLE zz_1234_saved_features AS
  SELECT key, enabled, updated_by, updated_at FROM public.platform_features
   WHERE key IN ('insurance', 'insurance_captain', 'insurance_merchant');

DO $sw$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.insurance_settings WHERE id = 1) THEN
    INSERT INTO public.insurance_settings (id) VALUES (1);
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_enabled = true, insurance_enabled = true WHERE id = 1;
END $sw$;

-- 100 paid, and 60 of it refunded: a partial, so the order stays paid and the flip branch of the
-- settle is not what this file is measuring.
INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, subtotal, total_amount, delivery_fee)
VALUES ('12340000-0000-4000-8000-000000000005','12340000-0000-4000-8000-000000000002',
        '12340000-0000-4000-8000-000000000003','delivered','paid',100,100,0);

-- ─── session B, connected and prepared before A takes anything ────────────────────────────────
CREATE TEMP TABLE zz_1234_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1234_race(k, v) VALUES
  ('order', '12340000-0000-4000-8000-000000000005'),
  ('owner', '12340000-0000-4000-8000-000000000001'),
  ('conn',  'host=' || coalesce(host(inet_server_addr()), 'localhost')
            || ' port=' || current_setting('port')
            || ' dbname=' || current_database()
            || ' user=zz_1234_probe password=zz_1234_probe');

SELECT dblink_connect('zz1234', (SELECT v FROM zz_1234_race WHERE k = 'conn'));

SELECT dblink_exec('zz1234', format('SET request.jwt.claim.sub = %L', (SELECT v FROM zz_1234_race WHERE k = 'owner')));
SELECT dblink_exec('zz1234', format('SET request.jwt.claims = %L',
  json_build_object('sub', (SELECT v FROM zz_1234_race WHERE k = 'owner'), 'role', 'authenticated')::text));
SELECT dblink_exec('zz1234', 'SET ROLE authenticated');
SELECT dblink_exec('zz1234', 'SET lock_timeout = ''20s''');
SELECT dblink_exec('zz1234', 'SET statement_timeout = ''25s''');
INSERT INTO zz_1234_race(k, v)
SELECT 'bpid', pid::text FROM dblink('zz1234', 'select pg_backend_pid()') AS t(pid int);

-- ─── session A: the first settle, and it holds the order row until COMMIT ─────────────────────
SELECT set_config('request.jwt.claim.sub', (SELECT v FROM zz_1234_race WHERE k = 'owner'), false);
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT v FROM zz_1234_race WHERE k = 'owner'), 'role', 'authenticated')::text, false);

BEGIN;

CREATE TEMP TABLE zz_1234_a AS
  SELECT public.admin_settle_customer_refund_from_merchant_insurance(
           (SELECT v::uuid FROM zz_1234_race WHERE k = 'order'), 60, '1234 race: session A') AS a;

-- A's own call has to have done the work; if it refused, B would be racing nothing.
SELECT ok(
  (SELECT (a ->> 'ok')::boolean AND NOT coalesce((a ->> 'already')::boolean, false) AND (a ->> 'refunded')::numeric = 60
     FROM zz_1234_a),
  format('A1: session A''s own settle did not refund 60 as a first call, so there is nothing for B to race: %s',
         (SELECT a::text FROM zz_1234_a)));

-- ─── session B: the same settle, for the same order, while A is still open ────────────────────
SELECT dblink_send_query('zz1234', format(
  'SELECT public.admin_settle_customer_refund_from_merchant_insurance(%L::uuid, 60, %L)::text',
  (SELECT v FROM zz_1234_race WHERE k = 'order'),
  '1234 race: session B'));

SELECT pg_sleep(1);

-- THE TWO ASSERTIONS THAT MAKE THIS A RACE. B is in flight, and the server reports that backend
-- waiting on a lock. Without the second one this file would pass on a path that debited twice.
SELECT ok(dblink_is_busy('zz1234') = 1,
  'B1: the second session is not in flight, so this file did not stage the interleaving it claims to stage and every assertion below would be about a sequence');

SELECT ok(
  coalesce((SELECT wait_event_type = 'Lock' FROM pg_stat_activity
             WHERE pid = (SELECT v::integer FROM zz_1234_race WHERE k = 'bpid')), false),
  format('B2: the second session is in flight but is not waiting on a lock (wait_event_type %s, wait_event %s), so the interleaving this file claims to stage did not happen - and a settle that does not wait is one that read no ledger row',
         coalesce((SELECT wait_event_type FROM pg_stat_activity
                    WHERE pid = (SELECT v::integer FROM zz_1234_race WHERE k = 'bpid')), '<no row for that backend>'),
         coalesce((SELECT wait_event FROM pg_stat_activity
                    WHERE pid = (SELECT v::integer FROM zz_1234_race WHERE k = 'bpid')), '<none>')));

-- A lets go; B reads the ledger row A wrote and answers already.
COMMIT;

DO $wait$
DECLARE i integer := 0;
BEGIN
  WHILE dblink_is_busy('zz1234') = 1 AND i < 60 LOOP
    PERFORM pg_sleep(0.5);
    i := i + 1;
  END LOOP;
END
$wait$;

SELECT ok(dblink_is_busy('zz1234') = 0,
  'B3: the second session never came back within 30 seconds, so its answer cannot be read and this test proves nothing');

CREATE TEMP TABLE zz_1234_b (result text);
DO $read$
BEGIN
  IF dblink_is_busy('zz1234') = 0 THEN
    INSERT INTO zz_1234_b
      SELECT result FROM dblink_get_result('zz1234') AS t(result text);
  END IF;
END
$read$;

SELECT dblink_disconnect('zz1234');

SELECT ok(
  coalesce((SELECT (result::jsonb ->> 'ok')::boolean
                   AND (result::jsonb ->> 'already')::boolean
                   AND (result::jsonb ->> 'refunded')::numeric = 60
              FROM zz_1234_b), false),
  format('B4: the session that waited did not answer ok:true, already:true, refunded:60 - it answered %s. A settle that waits and then debits is worse than one that refuses',
         coalesce((SELECT result FROM zz_1234_b), '<no row>')));

-- ─── the money, asserted after both sessions are done ─────────────────────────────────────────
SELECT is(
  (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id = '12340000-0000-4000-8000-000000000003'),
  40::numeric,
  'M1: the insurance balance is not 40 - 100 debited once by 60. Two debits would leave 0');

SELECT is(
  (SELECT count(*)::int FROM public.merchant_insurance_ledger
    WHERE order_id = '12340000-0000-4000-8000-000000000005' AND kind = 'refund_payout'),
  1,
  'M2: there is not exactly one refund_payout ledger row for the order');

SELECT is(
  (SELECT coalesce(sum(amount), 0)::numeric FROM public.merchant_insurance_ledger
    WHERE order_id = '12340000-0000-4000-8000-000000000005' AND kind = 'refund_payout'),
  (-60)::numeric,
  'M3: the refund_payout ledger row is not -60');

SELECT is(
  (SELECT count(*)::int FROM public.wallet_transactions
    WHERE reference_type = 'refund' AND reference_id = '12340000-0000-4000-8000-000000000005' AND type = 'credit'),
  1,
  'M4: the customer is not credited exactly once for the order');

SELECT is(
  (SELECT payment_status FROM public.orders WHERE id = '12340000-0000-4000-8000-000000000005'),
  'paid',
  'M5: 60 of 100 is a partial, so the order must still be paid');

SELECT * FROM finish();

-- ─── cleanup: every table the two calls write, then the fixture ───────────────────────────────
-- session_replication_role = replica for the length of this block because the insurance ledger is
-- append-only by trigger; those triggers are right and these rows are fixtures on a throwaway
-- database, which is the one place that trade is allowed (1405's file makes the same one).
SET session_replication_role = replica;
DELETE FROM public.wallet_transactions
 WHERE reference_type = 'refund' AND reference_id = '12340000-0000-4000-8000-000000000005';
DELETE FROM public.merchant_insurance_ledger
 WHERE order_id = '12340000-0000-4000-8000-000000000005';
DELETE FROM public.refund_requests
 WHERE order_id = '12340000-0000-4000-8000-000000000005';
DELETE FROM public.notifications
 WHERE user_id IN ('12340000-0000-4000-8000-000000000004','12340000-0000-4000-8000-000000000002')
   AND (data ->> 'order_id') = '12340000-0000-4000-8000-000000000005';
DELETE FROM public.orders WHERE id = '12340000-0000-4000-8000-000000000005';
DELETE FROM public.merchant_insurance_accounts WHERE merchant_id = '12340000-0000-4000-8000-000000000003';
DELETE FROM public.wallets WHERE user_id = '12340000-0000-4000-8000-000000000002';
DELETE FROM public.merchants WHERE id = '12340000-0000-4000-8000-000000000003';
DELETE FROM public.users WHERE id IN ('12340000-0000-4000-8000-000000000001',
  '12340000-0000-4000-8000-000000000002','12340000-0000-4000-8000-000000000004');
DELETE FROM auth.users WHERE id IN ('12340000-0000-4000-8000-000000000001',
  '12340000-0000-4000-8000-000000000002','12340000-0000-4000-8000-000000000004');
-- ─── restore the switches, and the session state with them ────────────────────────────────────
-- Restored under session_replication_role = replica so 1227's sync trigger does not fire again and
-- write a second set of platform_features moves; the point is to leave the database as it was
-- found, not to log the leaving. A row this file created is deleted rather than left behind.
DO $restore$
DECLARE r record; f record;
BEGIN
  SELECT * INTO r FROM zz_1234_saved_settings LIMIT 1;
  IF r.id IS NULL THEN
    DELETE FROM public.insurance_settings WHERE id = 1;
  ELSE
    UPDATE public.insurance_settings
       SET insurance_enabled = r.insurance_enabled,
           merchant_insurance_enabled = r.merchant_insurance_enabled
     WHERE id = 1;
  END IF;

  FOR f IN SELECT * FROM zz_1234_saved_features LOOP
    UPDATE public.platform_features
       SET enabled = f.enabled, updated_by = f.updated_by, updated_at = f.updated_at
     WHERE key = f.key;
  END LOOP;
  DELETE FROM public.platform_features p
   WHERE p.key IN ('insurance', 'insurance_captain', 'insurance_merchant')
     AND NOT EXISTS (SELECT 1 FROM zz_1234_saved_features s WHERE s.key = p.key);

  -- the claim GUCs this file set with is_local = false are session-scoped, and a session that runs
  -- more than one file would carry them into the next one. Cleared, not left to the next SET.
  PERFORM set_config('request.jwt.claim.sub', '', false);
  PERFORM set_config('request.jwt.claims', '', false);
END
$restore$;

SET session_replication_role = DEFAULT;
