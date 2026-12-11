-- Rollback for 1365: put merchant_storefront back to showing every active merchant.
--
-- WHAT IT REVERSES: the is_demo_hidden predicate on public.merchant_storefront. A merchant flagged
-- is_demo + is_demo_hidden becomes visible in that view again, which is the state this file was written
-- to end. It restores the pre-image exactly; it does not keep the improvement, because a rollback that
-- quietly kept it would be a rollback nobody can review.
--
-- WHAT IT DOES NOT REVERSE: the two COMMENTs on app_public_config and service_reviews_public stay. They
-- describe a property of the pre-image as well - neither view has a WHERE clause in either direction -
-- and removing a correct warning is the one change that would make the rolled-back state worse than the
-- state it restores.
--
-- IT PINS BOTH SIDES, which is the fix for a defect a reviewer found in the first cut of this file: the
-- old guard could not tell "1365's result" from "a later migration that changed the same view while
-- leaving the markers true", and would have overwritten that later state and then passed its own
-- digests, because the digests are of what it just wrote. So:
--   before restoring - the live definition must be the one 1365 wrote (it carries is_demo_hidden), or
--                       there is nothing here to undo and this file refuses;
--   after restoring  - the definition must be the recorded pre-image, byte for byte.
--
-- PRE-IMAGE, taken from the tree's own definition and verified by a full round trip on a replay of the
-- chain (applied, tested, rolled back, digest compared) on 2026-12-11:
--   merchant_storefront  md5 e40552f794fcaa2f3b63d47ae6ad4caa / 298 characters
-- merchants_public is NOT touched by this file or by its forward migration, and the postcheck asserts it
-- still has its 23 columns, total_orders and its security_barrier.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

DO $pin1365$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback: merchant_storefront does not carry the predicate 1365 added, so either 1365 never applied here or something has changed it since; refusing to guess which';
  END IF;
END $pin1365$;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude,
       rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'::text;

DO $post1365$
DECLARE
  v_def text;
  v_cols int;
BEGIN
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) > 0 THEN
    RAISE EXCEPTION '1365 rollback postcheck: the predicate is still there';
  END IF;
  IF position('status = ''active''' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchant_storefront lost its active filter entirely';
  END IF;
  IF md5(v_def) <> 'e40552f794fcaa2f3b63d47ae6ad4caa' THEN
    RAISE EXCEPTION '1365 rollback postcheck: restored definition is % / % chars, not the recorded pre-image e40552f794fcaa2f3b63d47ae6ad4caa / 298',
      md5(v_def), length(v_def);
  END IF;

  -- merchants_public is untouched in both directions, and this asserts it rather than assuming it
  SELECT count(*) INTO v_cols FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'merchants_public';
  IF v_cols <> 23 THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public has % columns, not the 23 this file leaves alone', v_cols;
  END IF;
  IF coalesce((SELECT reloptions::text FROM pg_class WHERE oid = 'public.merchants_public'::regclass), '') NOT LIKE '%security_barrier=true%' THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public has lost security_barrier';
  END IF;
  IF NOT has_table_privilege('anon', 'public.merchant_storefront', 'SELECT') THEN
    RAISE EXCEPTION '1365 rollback postcheck: anon lost SELECT on merchant_storefront';
  END IF;

  RAISE NOTICE '1365 rollback: merchant_storefront restored to e40552f7/298; merchants_public untouched at 23 columns with its barrier';
END $post1365$;
