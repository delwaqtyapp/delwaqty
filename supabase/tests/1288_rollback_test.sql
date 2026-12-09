-- 1288_rollback_test.sql
--
-- The rollback of 1288 must RUN, not read well. Until this file, nothing in CI executed it:
-- check_rollback_file.py pairs by filename stem, check_rollback_sql.py parses, and
-- check_rollback_coverage.py compares created objects - none of the three runs a file. Two pins
-- that matched no installed body were green on every commit of the branch.
--
-- It runs the real file with psql's \i from the post-1288 state the chain leaves behind, and it
-- seeds the one row shape the file could not see: a NULL in the retired column, which 1288 made
-- nullable, and which would have stopped SET NOT NULL before the rest of the rollback ran.
--
-- The functions are checked by CALLING them, not by hashing their source. A hash says a body is
-- some particular text; what the rollback promises is that the owner's client behaves the way it
-- did before 1288 - the retired setting is refused by name while 1288 is in force, and accepted
-- and handed back once the rollback has restored 533. A hash cannot tell those two apart from two
-- bodies that differ only in a comment, and check_test_source_assertions.py refuses a new one for
-- exactly that reason.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(12);

-- The owner the RPCs answer to. Both bodies gate on _is_owner_uid(auth.uid()), so each call below
-- is made as this user, with the role switched for the call and back afterwards.
CREATE TEMP TABLE zz1288rb ON COMMIT DROP AS
SELECT '00000000-0000-4000-8000-000000000188'::uuid AS ow;

INSERT INTO public.users(id, email, role, full_name, phone)
SELECT ow, 'zz1288rb.owner@example.invalid', 'owner', 'Fixture Owner', '+20100030188' FROM zz1288rb
ON CONFLICT (id) DO UPDATE SET role = 'owner';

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

-- What 1288 installed, observed instead of hashed: the retired key is refused by name.
WITH s AS MATERIALIZED (
  SELECT set_config('request.jwt.claim.sub', (SELECT ow::text FROM zz1288rb), true) AS sub,
         set_config('role', 'authenticated', true) AS r
)
SELECT is(public.owner_update_wallet_settings(jsonb_build_object('delivery_commission_pct', 7))->>'code',
  'RETIRED_DELIVERY_COMMISSION',
  'pre-rollback: the update RPC refuses the retired key by name')
FROM s;

-- And the getter does not hand it to the owner UI.
WITH s AS MATERIALIZED (
  SELECT set_config('request.jwt.claim.sub', (SELECT ow::text FROM zz1288rb), true) AS sub,
         set_config('role', 'authenticated', true) AS r
)
SELECT ok(NOT (public.owner_get_wallet_settings()->'settings' ? 'delivery_commission_pct'),
  'pre-rollback: the getter withholds the retired setting')
FROM s;

SELECT set_config('role', 'postgres', true);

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

-- What 533's bodies do, observed instead of hashed. This runs after the assertions above because
-- the update writes the column, which would change the value the NULL-fill assertion reads.
WITH s AS MATERIALIZED (
  SELECT set_config('request.jwt.claim.sub', (SELECT ow::text FROM zz1288rb), true) AS sub,
         set_config('role', 'authenticated', true) AS r
)
SELECT is(public.owner_update_wallet_settings(jsonb_build_object('delivery_commission_pct', 7))->>'ok',
  'true',
  'rollback restored 533''s update RPC: the retired key is accepted again instead of refused')
FROM s;

SELECT set_config('role', 'postgres', true);

SELECT is((SELECT delivery_commission_pct FROM public.merchant_wallet_settings WHERE id = 1),
  7::numeric,
  'rollback restored 533''s update RPC: the key it accepts writes the column');

WITH s AS MATERIALIZED (
  SELECT set_config('request.jwt.claim.sub', (SELECT ow::text FROM zz1288rb), true) AS sub,
         set_config('role', 'authenticated', true) AS r
)
SELECT is((public.owner_get_wallet_settings()->'settings'->>'delivery_commission_pct')::numeric,
  7::numeric,
  'rollback restored 533''s getter: the setting is handed back to the owner UI')
FROM s;

SELECT set_config('role', 'postgres', true);

SELECT * FROM finish();
ROLLBACK;
