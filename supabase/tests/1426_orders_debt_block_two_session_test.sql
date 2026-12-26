-- 1426_orders_debt_block_two_session_test.sql
--
-- Two sessions, one order: the delivery-debt block must not be walkable.
--
-- WHAT THIS MEASURES. 1426 adds one statement to each of two functions - a FOR UPDATE on the
-- customer's public.users row, before _orders_refuse_while_indebted reads the open debts and before
-- _refusal_reason_effects writes one. The claim the fix makes is narrow: an order inserted while a
-- debt is being created must not slip through the window between that read and that write. This file
-- stages the writer in both worlds and watches the order.
--
-- HOW. Session A (dblink) is the writer. Phase 1 stages it taking no explicit lock at all - the debt
-- row inserted, nothing held but the FOR KEY SHARE its own foreign key takes - and the order still
-- blocks, because 1426's guard now takes FOR UPDATE where it used to take nothing. Phase 2 shows the
-- block is a FOR UPDATE on that row and not any lock at all. Phase 3 runs the writer as 1426 leaves
-- it, end to end, and the order is refused once the debt commits.
--
-- WHAT THIS FILE CANNOT SHOW. The defect itself. Once 1426 is applied the guard's FOR UPDATE is what
-- closes the window, so the pre-fix outcome ('inserted') is unreachable here; it belongs to a
-- pre-1426 chain. The first CI run asserted it and got 'blocked', which is this file being wrong
-- about what a fixed database can demonstrate.
--
-- WHY THE BLOCK IS THE GUARD'S LOCK AND NOT THE FOREIGN KEY'S. An INSERT INTO orders takes FOR KEY
-- SHARE on the referenced users row through its foreign key, and FOR KEY SHARE does not conflict
-- with itself, so the FK cannot be what lets B through in phase 1. Phase 2 is the discriminator: A
-- holds FOR NO KEY UPDATE, which FOR KEY SHARE does NOT conflict with but FOR UPDATE does, and B
-- blocks - so what B waits on is a FOR UPDATE on that row. Phase 3 then holds the mode 1426 adds and
-- shows the refusal landing once the debt commits.
--
-- NOT RUN YET. Written 22 Dec 2026 against master d9fe3d592; CI is its first reader. The lock modes
-- it relies on are the documented conflict matrix, not a measurement made here.

SELECT plan(8);

CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's login ───────────────────────────────────────────────────────────────
DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1426_probe') THEN
    CREATE ROLE zz_1426_probe LOGIN PASSWORD 'zz_1426_probe';
  ELSE
    ALTER ROLE zz_1426_probe LOGIN PASSWORD 'zz_1426_probe';
  END IF;
  -- The probe is not a client. Its whole job is to hold a lock on one row, so it must be able to SEE
  -- that row: under RLS it would lock nothing and the test would be measuring an empty set. It is
  -- given BYPASSRLS and the two grants it needs, and nothing else.
  -- A granted table privilege is a dependency: DROP ROLE fails while one exists, and the CI
  -- cleanup step drops this login with no || true on purpose. So the grants are taken back at the
  -- end of this file, in the cleanup block, before the role is dropped there.

  ALTER ROLE zz_1426_probe BYPASSRLS;
  GRANT SELECT, UPDATE ON public.users TO zz_1426_probe;
  GRANT SELECT, INSERT ON public.customer_delivery_debts TO zz_1426_probe;
END
$role$;

-- ─── refuse to run on a database still carrying an earlier run ────────────────────────────────
DO $dirty$
DECLARE
  v_dirty text := '';
  v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.orders WHERE id IN
    ('14170000-0000-4000-8000-000000000006','14170000-0000-4000-8000-000000000008',
     '14170000-0000-4000-8000-000000000009','14170000-0000-4000-8000-000000000010');
  IF v_n > 0 THEN v_dirty := v_dirty || 'orders '; END IF;
  SELECT count(*) INTO v_n FROM public.customer_delivery_debts
   WHERE user_id = '14170000-0000-4000-8000-000000000002';
  IF v_n > 0 THEN v_dirty := v_dirty || 'customer_delivery_debts '; END IF;
  SELECT count(*) INTO v_n FROM public.users WHERE id IN
    ('14170000-0000-4000-8000-000000000002','14170000-0000-4000-8000-000000000003');
  IF v_n > 0 THEN v_dirty := v_dirty || 'users '; END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = '14170000-0000-4000-8000-000000000004';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchants '; END IF;
  IF v_dirty <> '' THEN
    RAISE EXCEPTION 'DIRTY1426RACE: fixtures from an earlier run are still present in: %. A run on this database would measure the previous run''s rows, so nothing was inserted. The cleanup at the end of this file is the remedy; run it and run again.', btrim(v_dirty);
  END IF;
END
$dirty$;

-- ─── the fixture, committed: the dblink session cannot see uncommitted rows ──────────────────
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('14170000-0000-4000-8000-000000000002','1426-customer@example.test'),
  ('14170000-0000-4000-8000-000000000003','1426-merchant@example.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('14170000-0000-4000-8000-000000000002','1426-customer@example.test','1426 customer','customer','customer'),
  ('14170000-0000-4000-8000-000000000003','1426-merchant@example.test','1426 merchant owner','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('14170000-0000-4000-8000-000000000004','14170000-0000-4000-8000-000000000003','1426 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;
COMMIT;

-- ─── the order insert, reduced to an outcome ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION zz1426_insert(p_order uuid, p_timeout text) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('lock_timeout', p_timeout, true);
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, subtotal, total_amount, delivery_fee)
  VALUES (p_order, '14170000-0000-4000-8000-000000000002', '14170000-0000-4000-8000-000000000004',
          'delivered', 'paid', 100, 100, 0);
  RETURN 'inserted';
EXCEPTION
  WHEN lock_not_available THEN RETURN 'blocked';
  WHEN OTHERS THEN
    IF SQLERRM LIKE 'ORDER_BLOCKED_DELIVERY_DEBT%' THEN RETURN 'refused-debt'; END IF;
    RETURN 'error: ' || SQLSTATE || ' ' || SQLERRM;
END
$f$;

-- ─── what 1426 actually installed, checked as whole lines ────────────────────────────────────
-- A substring search cannot tell a statement from a comment: that is how 1418 shipped broken on the
-- same night. Both statements are looked for as lines of their own.
DO $struct$
DECLARE
  v_a text;
BEGIN
  SELECT pg_get_functiondef('public._orders_refuse_while_indebted()'::regprocedure) INTO v_a;
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) = 'PERFORM 1 FROM public.users WHERE id = NEW.user_id FOR UPDATE;') THEN
    RAISE EXCEPTION '1426: the guard does not take the customer row on a line of its own';
  END IF;
  SELECT pg_get_functiondef('public._refusal_reason_effects(uuid)'::regprocedure) INTO v_a;
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) = 'PERFORM 1 FROM public.users WHERE id = v_order.user_id FOR UPDATE;') THEN
    RAISE EXCEPTION '1426: the writer does not take the customer row on a line of its own';
  END IF;
END
$struct$;
SELECT ok(true, 'both functions carry the customer-row lock as a statement of their own');

-- NOTE ON THE dblink CALLS BELOW. dblink_exec refuses a statement that returns rows, and a bare
-- a bare SELECT on dblink fails too: it returns record and there is nowhere to put it. The form that
-- works is the set-returning one with the column declared. The row exists only to hold the lock.
--
-- ─── session A, connected ────────────────────────────────────────────────────────────────────
CREATE TEMP TABLE zz_1426_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1426_race(k, v) VALUES
  ('conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
           || ' port=' || current_setting('port')
           || ' dbname=' || current_database()
           || ' user=zz_1426_probe password=zz_1426_probe');
SELECT dblink_connect('zz1426', (SELECT v FROM zz_1426_race WHERE k = 'conn'));

-- ─── phase 0: a customer with no debt orders normally ────────────────────────────────────────
SELECT is(zz1426_insert('14170000-0000-4000-8000-000000000006','2s'), 'inserted',
  'baseline: an order for a customer with no debt is inserted');

-- ─── phase 1: the writer takes no explicit lock, and the order still waits ───────────────────
-- A creates the debt and takes no explicit lock, exactly as _refusal_reason_effects did before 1426.
-- It still holds something on the users row, and this is the point of the phase: customer_delivery_
-- debts.user_id is NOT NULL REFERENCES public.users(id), so the INSERT runs a referential check that
-- takes FOR KEY SHARE on that row. Before 1426 the guard took the same mode there through the
-- orders.user_id foreign key, FOR KEY SHARE does not conflict with itself, and the order went
-- through - that was the window. After 1426 the guard takes FOR UPDATE, which DOES conflict with
-- FOR KEY SHARE, so the same staging now blocks. The first CI run of this file asserted 'inserted'
-- here and got 'blocked'; that was this file's expectation being wrong, not the fix.
--
-- CONSEQUENCE, stated because it is the honest reading: the defect CANNOT be reproduced on a
-- database that already carries 1426. The 'inserted' outcome belongs to a pre-1426 chain. What is
-- testable here is the stronger property - the barrier does not need the writer's cooperation.
SELECT dblink_exec('zz1426','BEGIN');
SELECT dblink_exec('zz1426', $q$INSERT INTO public.customer_delivery_debts (user_id, order_id, amount)
  VALUES ('14170000-0000-4000-8000-000000000002','14170000-0000-4000-8000-000000000006', 25)$q$);
SELECT is(zz1426_insert('14170000-0000-4000-8000-000000000008','2s'), 'blocked',
  'the barrier needs no explicit lock from the writer: the debt insert''s own foreign-key FOR KEY SHARE is enough to stop the order');
SELECT dblink_exec('zz1426','ROLLBACK');

-- ─── phase 2: what B waits on is a FOR UPDATE on the users row ───────────────────────────────
-- A holds FOR NO KEY UPDATE: FOR KEY SHARE (the FK) does not conflict with it, FOR UPDATE does. B
-- blocking here is the proof that the insert path takes FOR UPDATE on that row - which is the
-- statement 1426 adds to the guard.
SELECT dblink_exec('zz1426','BEGIN');
SELECT * FROM dblink('zz1426', $q$SELECT 1 FROM public.users WHERE id = '14170000-0000-4000-8000-000000000002' FOR NO KEY UPDATE$q$) AS t(x integer);
SELECT is(zz1426_insert('14170000-0000-4000-8000-000000000009','2s'), 'blocked',
  'the order insert waits on a FOR UPDATE held on the customer row (FOR KEY SHARE alone would not conflict)');
SELECT dblink_exec('zz1426','ROLLBACK');

-- ─── phase 3: the same writer as 1426 leaves it, end to end ──────────────────────────────────
SELECT dblink_exec('zz1426','BEGIN');
SELECT * FROM dblink('zz1426', $q$SELECT 1 FROM public.users WHERE id = '14170000-0000-4000-8000-000000000002' FOR UPDATE$q$) AS t(x integer);
SELECT dblink_exec('zz1426', $q$INSERT INTO public.customer_delivery_debts (user_id, order_id, amount)
  VALUES ('14170000-0000-4000-8000-000000000002','14170000-0000-4000-8000-000000000006', 25)$q$);
SELECT is(zz1426_insert('14170000-0000-4000-8000-000000000010','3s'), 'blocked',
  'with the writer holding the customer row, the order insert cannot proceed');
SELECT dblink_exec('zz1426','COMMIT');
SELECT is(zz1426_insert('14170000-0000-4000-8000-000000000010','5s'), 'refused-debt',
  'once the debt commits, the same order is refused: the window is closed');

SELECT is((SELECT count(*)::int FROM public.customer_delivery_debts
            WHERE user_id = '14170000-0000-4000-8000-000000000002' AND status = 'open'), 1,
  'the refusal is caused by the committed open debt, and there is exactly one of them');

-- ─── cleanup ─────────────────────────────────────────────────────────────────────────────────
SELECT dblink_disconnect('zz1426');
REVOKE ALL ON public.users FROM zz_1426_probe;
REVOKE ALL ON public.customer_delivery_debts FROM zz_1426_probe;
DROP ROLE IF EXISTS zz_1426_probe;
DROP FUNCTION zz1426_insert(uuid, text);
DELETE FROM public.customer_delivery_debts WHERE user_id = '14170000-0000-4000-8000-000000000002';
DELETE FROM public.orders WHERE id IN
  ('14170000-0000-4000-8000-000000000006','14170000-0000-4000-8000-000000000008',
   '14170000-0000-4000-8000-000000000009','14170000-0000-4000-8000-000000000010');
DELETE FROM public.merchants WHERE id = '14170000-0000-4000-8000-000000000004';
DELETE FROM public.users WHERE id IN
  ('14170000-0000-4000-8000-000000000002','14170000-0000-4000-8000-000000000003');
DELETE FROM auth.users WHERE id IN
  ('14170000-0000-4000-8000-000000000002','14170000-0000-4000-8000-000000000003');

SELECT is(
  (SELECT count(*)::int FROM public.orders WHERE id::text LIKE '14170000-%')
  + (SELECT count(*)::int FROM public.customer_delivery_debts WHERE user_id::text LIKE '14170000-%')
  + (SELECT count(*)::int FROM public.users WHERE id::text LIKE '14170000-%')
  + (SELECT count(*)::int FROM public.merchants WHERE id::text LIKE '14170000-%'), 0,
  'nothing this file created is left behind');

SELECT * FROM finish();
