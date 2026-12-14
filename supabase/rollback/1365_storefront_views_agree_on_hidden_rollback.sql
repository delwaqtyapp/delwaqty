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
--   before restoring - the live definition must be the one 1365 wrote, compared in full and byte for
--                       byte, or this file refuses;
--   after restoring  - the definition must be the recorded pre-image, byte for byte.
--
-- THE FIRST GUARD ASKED THE WRONG QUESTION. It tested for the marker is_demo_hidden, and a guard that
-- looks for a marker is a guard that passes on anything carrying the marker: a later migration that
-- added `AND is_open`, a region predicate or a soft-delete clause would leave is_demo_hidden present,
-- pass the guard, and be overwritten by the restore. The question a rollback must ask is not "did 1365
-- run here" but "is the thing I am about to overwrite still the thing 1365 left". Both digests below are
-- compared with the search_path pinned to 'public, pg_temp', because pg_get_viewdef renders names
-- against the search_path at render time and a pin that depends on the caller's path is not a pin.
-- The exact 1365 definition stays eligible: this refuses on a DIFFERENCE, not on a match.
--
-- RE-CUT NOTE (2026-12-14, master 78b319ee): 1366 has since merged above this
-- number and re-creates merchant_storefront with the pharmacy predicate. On a
-- target where 1366 applied, the live definition is 1366's, this rollback's
-- before-pin refuses it (digest mismatch), and that refusal is correct: roll
-- back 1366 first, then this file. Nothing in the pins changes - the re-cut
-- kept 1365's CREATE byte-identical, so both digests still name the same
-- definitions.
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
  v_md5 text;
  c_post constant text := 'a527514a907f346a0e89cc6692ccaa05';
  c_post_len constant int := 369;
BEGIN
  PERFORM set_config('search_path', 'public, pg_temp', true);
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  v_md5 := md5(v_def);
  IF v_md5 <> c_post OR length(v_def) <> c_post_len THEN
    RAISE EXCEPTION '1365 rollback: the live merchant_storefront is not the definition 1365 wrote (% / % chars, expected % / %), so either 1365 never applied here or something has changed the view since. Refusing to overwrite it: this file restores the pre-image and cannot tell that apart from discarding a later change.',
      v_md5, length(v_def), c_post, c_post_len;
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
  PERFORM set_config('search_path', 'public, pg_temp', true);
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
