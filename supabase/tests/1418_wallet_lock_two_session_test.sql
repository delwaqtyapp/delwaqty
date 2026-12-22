-- 1418_wallet_lock_two_session_test.sql
--
-- Two sessions, one merchant: the wallet lock must hold the row it reads the state from.
--
-- WHAT THIS MEASURES. _trg_wallet_lock_merchant_write reads the merchant's lock state from
-- public.merchant_commission_accounts and then refuses (or allows) the write. Before 1418 nothing
-- held that row, so a charge moving the balance could land between the read and the write. 1418 adds
-- a FOR SHARE on the account row before the state read. This file proves the lock is there, that it
-- is taken on the statement boundary it claims, and that it did not close the path a locked merchant
-- still needs.
--
-- HOW THE BLOCK IS ATTRIBUTED. A charge moves balance with a non-key UPDATE, which takes FOR NO KEY
-- UPDATE. Phase 1 holds that mode on the account row and the merchant's price edit blocks. Phase 2
-- holds FOR KEY SHARE instead, which does NOT conflict with FOR SHARE, and the same edit goes
-- through - so phase 1's block is the trigger's lock and not simply "someone touched the row".
-- Phase 3 holds FOR NO KEY UPDATE again and a stock-only edit goes through, because the stock-only
-- return sits above the lock: the fix must not stop a locked merchant trading.
--
-- WHY THE CHECKS AT THE FOOT ARE BY LINE. The first cut of 1418 wrote this lock text with doubled
-- backslashes; the newlines arrived literally, the three comment lines and the statement collapsed
-- into one comment, and that comment swallowed the state assignment under it. v_state stayed NULL,
-- nothing was refused, and 533's menu edit went through. A substring search for 'FOR SHARE' passed
-- the whole time, because the text was there - in a comment. So this file looks for the statements
-- as whole lines, and refuses if the lock is sitting inside a comment.
--
-- NOT RUN YET. Written 22 Dec 2026 against master d9fe3d592; CI is its first reader.

SELECT plan(5);

CREATE EXTENSION IF NOT EXISTS dblink;

-- ─── the second session's login ───────────────────────────────────────────────────────────────
DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1418_probe') THEN
    CREATE ROLE zz_1418_probe LOGIN PASSWORD 'zz_1418_probe';
  ELSE
    ALTER ROLE zz_1418_probe LOGIN PASSWORD 'zz_1418_probe';
  END IF;
  -- The probe is not a client. Its whole job is to hold a lock on one row, so it must be able to SEE
  -- that row: under RLS it would lock nothing and the test would be measuring an empty set. It is
  -- given BYPASSRLS and the one grant it needs, and nothing else.
  ALTER ROLE zz_1418_probe BYPASSRLS;
  GRANT SELECT, UPDATE ON public.merchant_commission_accounts TO zz_1418_probe;
END
$role$;

-- ─── refuse to run on a database still carrying an earlier run ────────────────────────────────
DO $dirty$
DECLARE
  v_dirty text := '';
  v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = '14180000-0000-4000-8000-000000000001';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchants '; END IF;
  SELECT count(*) INTO v_n FROM public.products WHERE id = '14180000-0000-4000-8000-000000000003';
  IF v_n > 0 THEN v_dirty := v_dirty || 'products '; END IF;
  SELECT count(*) INTO v_n FROM public.users WHERE id = '14180000-0000-4000-8000-000000000002';
  IF v_n > 0 THEN v_dirty := v_dirty || 'users '; END IF;
  IF v_dirty <> '' THEN
    RAISE EXCEPTION 'DIRTY1418RACE: fixtures from an earlier run are still present in: %. A run on this database would measure the previous run''s rows, so nothing was inserted. The cleanup at the end of this file is the remedy; run it and run again.', btrim(v_dirty);
  END IF;
END
$dirty$;

-- ─── the fixture, committed: the dblink session cannot see uncommitted rows ──────────────────
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('14180000-0000-4000-8000-000000000002','1418-merchant@example.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('14180000-0000-4000-8000-000000000002','1418-merchant@example.test','1418 merchant owner','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('14180000-0000-4000-8000-000000000001','14180000-0000-4000-8000-000000000002','1418 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;

INSERT INTO public.products (id, merchant_id, name, price, stock_quantity)
VALUES ('14180000-0000-4000-8000-000000000003','14180000-0000-4000-8000-000000000001','1418 item',10,5)
ON CONFLICT DO NOTHING;

-- the row the state is read from, in a state that is NOT locked: this file measures the lock, not the
-- refusal - 533 owns the refusal, and it is the file that caught this fix going wrong.
INSERT INTO public.merchant_commission_accounts (merchant_id, balance)
VALUES ('14180000-0000-4000-8000-000000000001', 1000)
ON CONFLICT (merchant_id) DO UPDATE SET balance = 1000;
COMMIT;

-- ─── the two product writes, each reduced to an outcome ─────────────────────────────────────
CREATE OR REPLACE FUNCTION zz1418_edit_price(p_price numeric, p_timeout text) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('lock_timeout', p_timeout, true);
  UPDATE public.products SET price = p_price WHERE id = '14180000-0000-4000-8000-000000000003';
  RETURN 'updated';
EXCEPTION
  WHEN lock_not_available THEN RETURN 'blocked';
  WHEN OTHERS THEN RETURN 'error: ' || SQLSTATE || ' ' || SQLERRM;
END
$f$;

CREATE OR REPLACE FUNCTION zz1418_edit_stock(p_delta integer, p_timeout text) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('lock_timeout', p_timeout, true);
  UPDATE public.products SET stock_quantity = stock_quantity + p_delta
   WHERE id = '14180000-0000-4000-8000-000000000003';
  RETURN 'updated';
EXCEPTION
  WHEN lock_not_available THEN RETURN 'blocked';
  WHEN OTHERS THEN RETURN 'error: ' || SQLSTATE || ' ' || SQLERRM;
END
$f$;

-- ─── what 1418 actually installed, checked as whole lines ───────────────────────────────────
DO $struct$
DECLARE
  v_a text;
BEGIN
  SELECT pg_get_functiondef('public._trg_wallet_lock_merchant_write()'::regprocedure) INTO v_a;
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) = 'PERFORM 1 FROM public.merchant_commission_accounts WHERE merchant_id = v_m FOR SHARE;') THEN
    RAISE EXCEPTION '1418: the account-row lock is not a statement of its own - it is commented out or inside a string';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) LIKE 'v_state := public._merchant_lock_state(v_m)%') THEN
    RAISE EXCEPTION '1418: the state assignment is not a statement of its own - the lock swallowed it';
  END IF;
  IF EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
              WHERE btrim(line) LIKE '--%' AND position('PERFORM 1 FROM public.merchant_commission_accounts' in line) > 0) THEN
    RAISE EXCEPTION '1418: the account-row lock is sitting inside a comment line';
  END IF;
END
$struct$;
SELECT ok(true, 'the trigger takes the account row on a statement of its own, and the state read survived it');

-- ─── session A, connected ────────────────────────────────────────────────────────────────────
CREATE TEMP TABLE zz_1418_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1418_race(k, v) VALUES
  ('conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
           || ' port=' || current_setting('port')
           || ' dbname=' || current_database()
           || ' user=zz_1418_probe password=zz_1418_probe');
SELECT dblink_connect('zz1418', (SELECT v FROM zz_1418_race WHERE k = 'conn'));

-- ─── phase 1: a charge in flight holds the row the state is read from ────────────────────────
SELECT dblink_exec('zz1418','BEGIN');
SELECT dblink_exec('zz1418', $q$SELECT 1 FROM public.merchant_commission_accounts
  WHERE merchant_id = '14180000-0000-4000-8000-000000000001' FOR NO KEY UPDATE$q$);
SELECT is(zz1418_edit_price(12, '2s'), 'blocked',
  'a price edit waits while a charge holds the account row FOR NO KEY UPDATE');
SELECT dblink_exec('zz1418','ROLLBACK');

-- ─── phase 2: the same row, a mode that does not conflict with FOR SHARE ─────────────────────
-- FOR KEY SHARE is compatible with FOR SHARE, so the edit goes through: the block in phase 1 is the
-- trigger's lock, not the fact that another session touched the row.
SELECT dblink_exec('zz1418','BEGIN');
SELECT dblink_exec('zz1418', $q$SELECT 1 FROM public.merchant_commission_accounts
  WHERE merchant_id = '14180000-0000-4000-8000-000000000001' FOR KEY SHARE$q$);
SELECT is(zz1418_edit_price(13, '2s'), 'updated',
  'the same edit goes through under FOR KEY SHARE, so the block above is the trigger''s FOR SHARE');
SELECT dblink_exec('zz1418','ROLLBACK');

-- ─── phase 3: the stock path still passes while the charge holds the row ─────────────────────
SELECT dblink_exec('zz1418','BEGIN');
SELECT dblink_exec('zz1418', $q$SELECT 1 FROM public.merchant_commission_accounts
  WHERE merchant_id = '14180000-0000-4000-8000-000000000001' FOR NO KEY UPDATE$q$);
SELECT is(zz1418_edit_stock(-1, '2s'), 'updated',
  'a stock-only edit still passes while the account row is held: the lock did not close the shop');
SELECT dblink_exec('zz1418','ROLLBACK');

-- ─── cleanup ─────────────────────────────────────────────────────────────────────────────────
SELECT dblink_disconnect('zz1418');
DROP FUNCTION zz1418_edit_price(numeric, text);
DROP FUNCTION zz1418_edit_stock(integer, text);
DELETE FROM public.products WHERE id = '14180000-0000-4000-8000-000000000003';
DELETE FROM public.merchant_commission_accounts WHERE merchant_id = '14180000-0000-4000-8000-000000000001';
DELETE FROM public.merchants WHERE id = '14180000-0000-4000-8000-000000000001';
DELETE FROM public.users WHERE id = '14180000-0000-4000-8000-000000000002';
DELETE FROM auth.users WHERE id = '14180000-0000-4000-8000-000000000002';

SELECT is(
  (SELECT count(*)::int FROM public.products WHERE id::text LIKE '14180000-%')
  + (SELECT count(*)::int FROM public.merchants WHERE id::text LIKE '14180000-%')
  + (SELECT count(*)::int FROM public.merchant_commission_accounts WHERE merchant_id::text LIKE '14180000-%')
  + (SELECT count(*)::int FROM public.users WHERE id::text LIKE '14180000-%'), 0,
  'nothing this file created is left behind');

SELECT * FROM finish();
