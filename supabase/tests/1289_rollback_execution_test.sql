-- 1289 rollback, executed once: the read-backs are taken from the run, not from the file.
--
-- The rollback for 1289 had never been run anywhere until this file existed, and nothing else in
-- the tree runs it: the filename appears in exactly two places, the include below and the ROLLBACK:
-- pointer in 1289's own migration, and a pointer does not execute. It is 288 lines of anchored body
-- surgery, two function drops, one function create, seven constraint drops and ten column drops, and
-- until it runs the only thing known about it is that it reads correctly. This file runs it, against
-- a database the chain built, inside one transaction, and then asks the catalog and the table what
-- the database actually looks like.
--
-- Why the read-backs are written here rather than in the rollback file: the rollback file's own pin
-- block proves the body it just created, which is a proof of the text it wrote. It cannot prove the
-- columns went, that the census function is gone with them, or that the closure rule is really
-- absent rather than renamed. Those are the questions a rollback is asked, and they are asked here
-- by reading the catalog after the file has run.
--
-- The behavioural pair is the point of the file: a settled row with a difference and no resolution
-- is refused before the rollback and accepted after it. A constraint that is dropped and one that
-- is merely renamed look identical to a name lookup, and only the behaviour tells them apart.
--
-- "Had never been run anywhere until this file existed" is history, not status. This file has run on
-- every CI run since it landed, because the pgTAP job runs every .sql file under supabase/tests that
-- exists, and it executes the rollback at the include below. A reader who takes the line above as a
-- statement about now is reading a rollback that executes on every pull request.
--
-- Everything below rolls back, so this file leaves the database as it found it.

BEGIN;

SELECT plan(20);

CREATE TEMP TABLE zz1289rb ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner, gen_random_uuid() AS shop_owner, gen_random_uuid() AS drv_user,
       gen_random_uuid() AS shop, gen_random_uuid() AS driver, NULL::uuid AS ob;

CREATE TEMP TABLE zz1289rb_pre (refused boolean) ON COMMIT DROP;
INSERT INTO zz1289rb_pre VALUES (false);

-- The fixture: one merchant, one captain and one open 100 goods obligation, written the way the
-- rest of this suite writes them. handle_new_user fires on the auth.users insert and writes the
-- public.users row, so the fields are set with UPDATE and the ids are read back from the table.
INSERT INTO auth.users(id, email)
SELECT owner, 'zz1289rb.owner@example.invalid' FROM zz1289rb
UNION ALL SELECT shop_owner, 'zz1289rb.shop@example.invalid' FROM zz1289rb
UNION ALL SELECT drv_user, 'zz1289rb.driver@example.invalid' FROM zz1289rb;

UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
       username = 'zz1289rbshop', account_status = 'active'
 WHERE id = (SELECT shop_owner FROM zz1289rb);
UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
       username = 'zz1289rbdrv', account_status = 'active'
 WHERE id = (SELECT drv_user FROM zz1289rb);

INSERT INTO public.merchants(id, name, owner_user_id, type, status)
SELECT shop, 'zz1289-rb-shop', shop_owner, 'cafe', 'active' FROM zz1289rb;
INSERT INTO public.drivers(id, user_id, full_name)
SELECT driver, drv_user, 'zz1289 rollback captain' FROM zz1289rb;

WITH ins AS (
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT gen_random_uuid(), driver, shop, 'goods', 100, 'merchant', now() + interval '1 day', 'EGP'
    FROM zz1289rb
  RETURNING id)
UPDATE zz1289rb SET ob = (SELECT id FROM ins);

SELECT ok((SELECT ob IS NOT NULL FROM zz1289rb),
  'fixture: the open 100 goods obligation this file rolls back around was not created');

-- ── the state the rollback is run against, read before it runs ──
SELECT ok(to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NOT NULL,
  'before: the nine-argument primitive that 1289 created is installed');

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                     AND column_name = 'shortfall_resolution'),
  'before: driver_obligations.shortfall_resolution is a column');

SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_obligations_closure_attribution_check'),
  'before: the closure attribution constraint is installed');

SELECT ok(to_regprocedure('public._1289_closure_census()') IS NOT NULL,
  'before: the census function is installed');

-- The behavioural half of the pair: with 1289 applied, a settled row that carries a difference and
-- names no resolution is refused. If this ever stops being refused, the post-rollback assertion
-- below proves nothing, because it would be the same answer on both sides.
DO $$
BEGIN
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_rb', settled_amount = 60
     WHERE id = (SELECT ob FROM zz1289rb);
  EXCEPTION WHEN check_violation THEN
    UPDATE zz1289rb_pre SET refused = true;
  END;
  UPDATE public.driver_obligations SET status = 'open' WHERE id = (SELECT ob FROM zz1289rb);
END $$;

SELECT ok((SELECT refused FROM zz1289rb_pre),
  'before: the closure constraint refuses a settled row with a difference and no resolution');

-- ── the rollback, run for the first time ──
\i supabase/rollback/1289_obligation_closure_attribution_rollback.sql

-- ── what the database looks like afterwards, read from the catalog and the table ──
SELECT is(
  (SELECT count(*)::int FROM pg_proc
    WHERE proname = '_749_settle_obligation' AND pronamespace = 'public'::regnamespace),
  1,
  'after: exactly one _749_settle_obligation overload remains, so no six-argument call is ambiguous');

SELECT ok(to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NULL,
  'after: the nine-argument primitive is gone');

SELECT ok(to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NOT NULL,
  'after: the six-argument 749 primitive is restored');

SELECT ok((SELECT prosecdef FROM pg_proc
            WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure),
  'after: the restored primitive is SECURITY DEFINER');

SELECT ok((SELECT EXISTS (SELECT 1 FROM unnest(proconfig) c WHERE split_part(c, '=', 1) = 'search_path')
             FROM pg_proc
            WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure),
  'after: the restored primitive carries a search_path pin');

SELECT is(
  (SELECT CASE WHEN proacl IS NULL THEN 1 ELSE (
            SELECT count(*)::int FROM aclexplode(proacl) a
             WHERE a.privilege_type = 'EXECUTE'
               AND (a.grantee = 0
                    OR a.grantee IN (SELECT r.oid FROM pg_roles r WHERE r.rolname IN ('anon', 'authenticated'))))
          END
     FROM pg_proc
    WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure),
  0,
  'after: the restored primitive carries no open EXECUTE grant for PUBLIC, anon or authenticated');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'driver_obligations'
      AND column_name IN ('shortfall_resolution', 'shortfall_audit_id', 'shortfall_ledger_id',
                          'shortfall_carry_id', 'carried_from_obligation_id', 'prior_settled_at',
                          'prior_settled_via', 'prior_settled_amount', 'reopened_at',
                          'reopened_satisfied_amount')),
  0,
  'after: all ten columns 1289 added are gone');

SELECT is(
  (SELECT count(*)::int FROM pg_constraint
    WHERE conname IN ('driver_obligations_closure_attribution_check',
                      'driver_obligations_shortfall_vocabulary_check',
                      'driver_obligations_reopen_record_check',
                      'driver_obligations_shortfall_audit_fkey',
                      'driver_obligations_shortfall_ledger_fkey',
                      'driver_obligations_shortfall_carry_fkey',
                      'driver_obligations_carried_from_fkey')),
  0,
  'after: the seven constraints 1289 added are gone');

SELECT ok(NOT EXISTS (SELECT 1 FROM pg_indexes
                       WHERE schemaname = 'public' AND indexname = 'driver_obligations_carried_from_uidx'),
  'after: the carried_from unique index is gone');

SELECT ok(to_regprocedure('public._1289_closure_backfill()') IS NULL
      AND to_regprocedure('public._1289_closure_census()') IS NULL,
  'after: the backfill and census functions are gone, so nothing is left behind that reads a dropped column');

-- The behavioural half: the same statement that was refused above is accepted now. This is what
-- separates a dropped rule from a renamed one.
SELECT lives_ok($$
  UPDATE public.driver_obligations
     SET status = 'settled', settled_via = 'zz1289_rb', settled_amount = 60
   WHERE id = (SELECT ob FROM zz1289rb)
$$, 'after: a settled row with a difference and no resolution is accepted again, so the closure rule went with its constraint');

SELECT lives_ok($$
  WITH ins AS (
    INSERT INTO public.driver_obligations(id, driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
    SELECT gen_random_uuid(), driver, shop, 'goods', 50, 'merchant', now() + interval '1 day', 'EGP'
      FROM zz1289rb
    RETURNING id)
  UPDATE zz1289rb SET ob = (SELECT id FROM ins)
$$, 'after: a second obligation can be written on the rolled-back table');

-- And the restored primitive runs: the drop-and-create above could have produced a body that
-- references a column this file has just dropped, and a hash pin would not notice.
SELECT lives_ok($$
  SELECT public._749_settle_obligation((SELECT ob FROM zz1289rb), 'zz1289_rb', 50, 50, 0, 0)
$$, 'after: the restored six-argument primitive settles a row without raising');

SELECT is(
  (SELECT status FROM public.driver_obligations WHERE id = (SELECT ob FROM zz1289rb)),
  'settled',
  'after: the row the restored primitive was called on is settled');

SELECT * FROM finish();

ROLLBACK;
