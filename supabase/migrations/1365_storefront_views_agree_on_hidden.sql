-- 1365: the two anon-readable storefront views hide the same merchants.
--
-- THE DEFECT. merchants_public filters
--     status = 'active' AND NOT (COALESCE(is_demo,false) AND COALESCE(is_demo_hidden,false))
-- while merchant_storefront filtered `status = 'active'` only. Both are anon-readable and both are
-- owned by postgres with no security_invoker, so both bypass RLS on merchants. A merchant flagged
-- is_demo_hidden was hidden in one and visible in the other, and whoever sets that flag believes it
-- hides them. A flag one reader honours and another ignores is not a policy. Measured on staging
-- 2026-12-11 10:54 EET: 9 active merchants, 0 of them hidden-demo, so the disagreement was real in
-- the code and unexercised in the data.
--
-- WHAT THIS FILE DOES NOT DO, and the first cut of it did. It does not touch merchants_public at all.
-- That view already carried the predicate, and the only other change contemplated for it - removing
-- `total_orders` - was withdrawn by main on 2026-12-11 11:24: a column removed from a view is a hard
-- break for every installed build that still selects it, not a graceful degradation, and the family
-- trial runs on builds that update from GitHub, so old builds persist on real phones. The privacy
-- intent stands and is not abandoned: total_orders is REMOVED IN THE RELEASE AFTER THE CLIENTS STOP
-- REQUESTING IT, TRACKED SEPARATELY, with the client projection in
-- lib/data/datasources/remote/supabase_merchant_data_source.dart (line 44 selects it, line 262 reads
-- it) updated first. A privacy improvement that breaks deployed clients is not free, and the cost is
-- not paid by the person who chose it.
--
-- AND IT DOES NOT TOUCH RELOPTIONS. The first cut re-created merchants_public without its WITH clause,
-- which silently drops `security_barrier = true` - set by 526, re-asserted by 673 and 726, and
-- asserted by the existing 449 test. Measured 2026-12-11 11:24 EET: production's merchants_public HAS
-- the barrier, staging's does NOT, and the tree requires it. So the first cut would have removed a live
-- barrier from an anon-reachable view on the one database that had it. This file only CREATE OR
-- REPLACEs merchant_storefront, whose reloptions are empty on production (measured the same minute), so
-- there is no option for a replace to drop - and the postcheck asserts that.
--
-- A LESSON WORTH THE PARAGRAPH, because it is how the barrier was missed: the pre-image of that view
-- was measured on staging, where it had already diverged from the tree, and the digest pin then
-- certified a restore that matched staging rather than the tree. A measurement of a working database is
-- not a measurement of the tree. The pre-images below are taken from the tree's own definitions -
-- merchant_storefront from 448/449 as last re-created, merchants_public from 726 at the first cut -
-- and the postcheck asserts the tree's properties, not a database's current state.
--
-- RE-CUT ON MASTER 78b319ee (2026-12-14, Lane B G-batch; predecessor #1836 head
-- 39d0be73). Three migrations merged around this one since the first cut, and each
-- was checked against this file before re-cutting:
--   - 1355 re-created merchants_public WITH (security_barrier = true), 23 columns
--     including total_orders, the demo predicate, and a pharmacy exclusion. Every
--     property this file's postcheck asserts of merchants_public still holds in
--     1355's shape, so the postcheck is unchanged.
--   - 1366, numbered above this file, re-creates merchant_storefront with the
--     pharmacy predicate added, and its pre-image pin accepts exactly two shapes:
--     the pre-1365 status-only definition and this file's definition (its
--     "shape B"). The CREATE below is therefore kept byte-identical to the first
--     cut - rewording it would move the normalized viewdef off shape B and 1366
--     would refuse the chain. Apply order is the protection in the other
--     direction too, and this file now enforces it: the pre-check below refuses
--     if the live view already carries 1366's pharmacy predicate, because
--     running 1365 after 1366 would silently drop R1 while every postcheck
--     here still passed.
--   - 1317 re-created app_public_config (appending
--     require_captain_vehicle_documents) still with no WHERE clause, so the
--     comment this file puts on it still describes the live shape.
--
-- THE TWO VIEWS THAT CARRY NO WHERE CLAUSE get a comment, not a filter: app_public_config reads one row
-- of platform_settings and service_reviews has no hidden, status or deleted column, so a filter today
-- would hide nothing and claim a risk that is not present. The risk is the shape - a second settings
-- row, or a moderation column added later, is anon-readable the day it is written - so the warning goes
-- on the object, where the person who adds the column will meet it.
--
-- ROLLBACK: supabase/rollback/1365_storefront_views_agree_on_hidden_rollback.sql, which pins BOTH sides:
-- it refuses unless the live definition is the one this file wrote, and it refuses after restoring
-- unless the definition it leaves is the recorded pre-image. One-sided pins cannot tell "nothing to
-- undo" from "someone changed this since".
--
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.

DO $pre1365$
DECLARE
  v_def text;
BEGIN
  -- Refuse out-of-order application over 1366. 1366 (above this number) adds the
  -- pharmacy predicate to this same view and accepts this file's definition as
  -- its pre-image; the chain order 1365 -> 1366 is the contract. If the live
  -- view already carries the pharmacy predicate, 1366 has applied first and
  -- the replace below would drop it silently - every postcheck in this file
  -- would still pass, which is exactly why the refusal lives here and not there.
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('pharmacy' in v_def) > 0 THEN
    RAISE EXCEPTION '1365: merchant_storefront already carries the 1366 pharmacy predicate; 1366 has applied before 1365. Apply in numeric order (1365 then 1366) instead of overwriting R1';
  END IF;
END $pre1365$;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude,
       rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'::text
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

COMMENT ON VIEW public.app_public_config IS
  'No WHERE clause, deliberately: platform_settings holds exactly one row today. If a second row is ever written (per merchant, per region), anon reads it the same day, because this view runs as its owner and RLS on platform_settings does not apply to it. Add the filter at that moment - platform_public_config shows the form, WHERE id = ''default''.';

COMMENT ON VIEW public.service_reviews_public IS
  'No WHERE clause: service_reviews has no hidden, status or deleted column, so every row is public content and a filter would hide nothing. If a moderation or soft-delete column is ever added, this view must filter on it or anon reads the hidden rows, because this view runs as its owner and RLS on service_reviews does not apply to it.';

DO $check1365$
DECLARE
  v_def text;
  v_cols int;
BEGIN
  -- 1. both anon-readable storefront views now honour the flag
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchant_storefront still shows a merchant flagged is_demo_hidden';
  END IF;
  v_def := pg_get_viewdef('public.merchants_public'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost the demo predicate this file does not touch';
  END IF;

  -- 2. merchants_public is untouched: 23 columns including total_orders, and its barrier is still there.
  --    Both are properties the tree requires (449 asserts the count and the barrier; 726 sets both).
  SELECT count(*) INTO v_cols FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'merchants_public';
  IF v_cols <> 23 THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public has % columns, the tree requires 23 (total_orders stays until the clients stop asking)', v_cols;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants_public'
                    AND column_name = 'total_orders') THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost total_orders, which this file must not remove';
  END IF;
  IF coalesce((SELECT reloptions::text FROM pg_class WHERE oid = 'public.merchants_public'::regclass), '') NOT LIKE '%security_barrier=true%' THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost security_barrier - the anon-reachable view no longer guarantees its filter runs before caller quals';
  END IF;

  -- 3. merchant_storefront had no reloptions before this file and must have none after it: a
  --    CREATE OR REPLACE that omits WITH drops them, and that is how the barrier was lost once already.
  IF (SELECT reloptions FROM pg_class WHERE oid = 'public.merchant_storefront'::regclass) IS NOT NULL THEN
    RAISE EXCEPTION '1365 postcheck: merchant_storefront gained reloptions; the pre-image had none';
  END IF;

  -- 4. anon can still read both, and still cannot write either
  IF NOT has_table_privilege('anon', 'public.merchant_storefront', 'SELECT')
     OR NOT has_table_privilege('anon', 'public.merchants_public', 'SELECT') THEN
    RAISE EXCEPTION '1365 postcheck: anon lost SELECT on a storefront view';
  END IF;
  IF has_table_privilege('anon', 'public.merchant_storefront', 'INSERT')
     OR has_table_privilege('anon', 'public.merchants_public', 'INSERT') THEN
    RAISE EXCEPTION '1365 postcheck: anon can write a storefront view';
  END IF;

  RAISE NOTICE '1365: both storefront views honour is_demo_hidden; merchants_public untouched at 23 columns with its barrier';
END $check1365$;
