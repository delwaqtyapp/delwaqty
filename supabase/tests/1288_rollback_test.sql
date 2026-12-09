-- 1288_rollback_test.sql
--
-- The rollback of 1288 must RUN, not read well. Until this file, nothing in CI executed it:
-- check_rollback_file.py pairs by filename stem, check_rollback_sql.py parses, and
-- check_rollback_coverage.py compares created objects - none of the three reads an md5 pin or
-- runs a file. Two pins that matched no installed body were green on every commit of the branch.
--
-- It runs the real file with psql's \i from the post-1288 state the chain leaves behind, and it
-- seeds the one row shape the file could not see: a NULL in the retired column, which 1288 made
-- nullable, and which would have stopped SET NOT NULL before the rest of the rollback ran.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(11);

-- ── the state 1288 left ──────────────────────────────────────────────────
SELECT ok(NOT EXISTS (SELECT 1 FROM information_schema.columns
                       WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                         AND column_name = 'delivery_commission_pct'),
  'pre-rollback: delivery_commission_pct is gone, so there is something to roll back');

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                     AND column_name = 'retired_delivery_commission_pct'
                     AND is_nullable = 'YES' AND column_default IS NULL),
  'pre-rollback: the retired column is present, nullable and carries no default');

SELECT ok(EXISTS (SELECT 1 FROM public.merchant_wallet_settings WHERE id = 1),
  'pre-rollback: the singleton settings row exists, so the NULL case below is a real row');

-- The pins the rollback carries must be the bodies 1288 installs. Asserted here as well as in
-- the rollback so a re-derived pin that is wrong fails as a test, not as a rollback exception
-- nobody reads.
SELECT is((SELECT md5(prosrc) FROM pg_proc
            WHERE oid = 'public.owner_get_wallet_settings()'::regprocedure),
  'a9493db32e2a3697d3252c725b0f76e1',
  'pre-rollback: owner_get_wallet_settings is the body 1288 installed');

SELECT is((SELECT md5(prosrc) FROM pg_proc
            WHERE oid = 'public.owner_update_wallet_settings(jsonb)'::regprocedure),
  'a13f90bf14169352b7510446e20b9276',
  'pre-rollback: owner_update_wallet_settings is the body 1288 installed');

-- ── the row shape that would stop the rollback ───────────────────────────
UPDATE public.merchant_wallet_settings
   SET retired_delivery_commission_pct = NULL
 WHERE id = 1;

SELECT is((SELECT retired_delivery_commission_pct FROM public.merchant_wallet_settings WHERE id = 1),
  NULL::numeric,
  'fixture: the retired column holds NULL, which 1288 makes legal');

-- ── the real file, not a copy of it ──────────────────────────────────────
\i supabase/rollback/1288_retire_delivery_commission_pct_rollback.sql

SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                     AND column_name = 'delivery_commission_pct' AND is_nullable = 'NO'),
  'rollback ran and left delivery_commission_pct back as NOT NULL');

SELECT is((SELECT column_default::numeric FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
              AND column_name = 'delivery_commission_pct'),
  5::numeric,
  'rollback restored the DEFAULT 5');

SELECT is((SELECT delivery_commission_pct FROM public.merchant_wallet_settings WHERE id = 1),
  5::numeric,
  'rollback filled the NULL row with 5 instead of stopping at SET NOT NULL');

SELECT is((SELECT md5(prosrc) FROM pg_proc
            WHERE oid = 'public.owner_get_wallet_settings()'::regprocedure),
  'cbe1541634f54ebbeb7299cf4a77d99f',
  'rollback restored 533''s owner_get_wallet_settings, not a rewrite of it');

SELECT is((SELECT md5(prosrc) FROM pg_proc
            WHERE oid = 'public.owner_update_wallet_settings(jsonb)'::regprocedure),
  '36d4ce2afe0d81262105775b01924e36',
  'rollback restored 533''s owner_update_wallet_settings, not a rewrite of it');

SELECT * FROM finish();
ROLLBACK;
