-- Rollback for 1365. Puts both storefront views back exactly as they were, and says what it does
-- not restore.
--
-- WHAT IT REVERSES. merchant_storefront loses the is_demo_hidden predicate and shows every active
-- merchant again. merchants_public gets total_orders back, because a rollback restores the pre-image
-- and the pre-image published it. Both are deliberate: a rollback that quietly kept the improvement
-- would be a rollback nobody can review.
--
-- WHAT IT DOES NOT REVERSE. The comments this file put on app_public_config and
-- service_reviews_public stay. They describe a property of the pre-image too - those two views have
-- no WHERE clause in either direction - and removing a correct warning is the one change that would
-- make the rolled-back state worse than the state it is restoring.
--
-- PINS. It refuses unless the live views are the ones 1365 wrote (no total_orders, and
-- is_demo_hidden present on both), so it cannot be run twice and cannot silently reverse something
-- else. After restoring it asserts the properties the pre-image had - total_orders present,
-- merchant_storefront free of the demo predicate, the anon/authenticated grants, the owner, and
-- every column nearby_merchants selects - and reports the restored definition digests next to the
-- measured pre-images:
--     merchant_storefront  e40552f794fcaa2f3b63d47ae6ad4caa / 298 characters
--     merchants_public     4166d20591d0ea16fc8a146c83776736 / 592 characters
-- Those two digests were reported as NOTICEs in the first cut, because the rule in the ledger is that
-- a pin earns the right to raise only once it has been seen to pass against a real database. It has
-- now been seen to pass: rehearsed 2026-12-11 10:59 EET on a local replay of the 488-migration chain
-- whose pre-image digests are byte-identical to the applied database's (e40552f794fcaa2f3b63d47ae6ad4caa
-- / 298 and 4166d20591d0ea16fc8a146c83776736 / 592), the restore reproduced both exactly, and a second
-- run refused at the pin. So the digests are enforced here, not printed.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

DO $pin1365$
DECLARE
  v_def text;
  v_cols text;
BEGIN
  v_def := pg_get_viewdef('public.merchants_public'::regclass, true);
  IF position('total_orders' in v_def) > 0 THEN
    RAISE EXCEPTION '1365 rollback: merchants_public still publishes total_orders, so 1365 has not applied here and there is nothing to undo';
  END IF;
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback: merchants_public no longer carries the demo predicate this file never removed; refusing to guess what changed it';
  END IF;
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback: merchant_storefront does not carry the predicate 1365 added, so there is nothing to undo';
  END IF;
  RAISE NOTICE '1365 rollback: the live views are the ones 1365 wrote; restoring the pre-images';
END $pin1365$;

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude,
       rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'::text;

DROP VIEW public.merchants_public;

CREATE VIEW public.merchants_public AS
SELECT id, name, type, status, description, logo_url, cover_url, phone, address, latitude, longitude,
       rating, total_reviews, total_orders, delivery_fee, min_order, delivery_time_min, is_featured,
       is_open, created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'::text
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

-- same trap as the forward file: a re-created view inherits the default ACL, which grants
-- authenticated MAINTAIN on top of SELECT. Revoke first so the restored ACL is the pre-image's set.
REVOKE ALL ON public.merchants_public FROM anon, authenticated;
GRANT SELECT ON public.merchants_public TO anon, authenticated;

DO $post1365$
DECLARE
  v_def text;
  v_cols text;
  v_acl text;
BEGIN
  v_def := pg_get_viewdef('public.merchants_public'::regclass, true);
  IF position('total_orders' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback postcheck: total_orders did not come back';
  END IF;
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) > 0 THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchant_storefront still carries the predicate';
  END IF;
  IF position('status = ''active''' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchant_storefront lost its active filter entirely';
  END IF;

  SELECT string_agg(c, ',' ORDER BY c) INTO v_cols
    FROM unnest(ARRAY['id','name','type','description','logo_url','cover_url','address','latitude',
                      'longitude','rating','total_reviews','delivery_fee','min_order',
                      'delivery_time_min','is_open','is_featured']) c
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns ic
                      WHERE ic.table_schema = 'public' AND ic.table_name = 'merchants_public'
                        AND ic.column_name = c);
  IF v_cols IS NOT NULL THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public lost column(s) that nearby_merchants selects: %', v_cols;
  END IF;

  IF NOT has_table_privilege('anon', 'public.merchants_public', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.merchants_public', 'SELECT') THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public did not get its SELECT grants back';
  END IF;
  IF has_table_privilege('anon', 'public.merchants_public', 'INSERT')
     OR has_table_privilege('anon', 'public.merchants_public', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'INSERT')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'UPDATE') THEN
    RAISE EXCEPTION '1365 rollback postcheck: the restored merchants_public grants a write privilege the pre-image did not';
  END IF;
  SELECT coalesce(array_to_string(relacl, ' | '), '') INTO v_acl
    FROM pg_class WHERE oid = 'public.merchants_public'::regclass;
  RAISE NOTICE '1365 rollback: merchants_public ACL is now %', v_acl;
  IF (SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid = 'public.merchants_public'::regclass) <> 'postgres' THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public is not owned by postgres';
  END IF;

  -- the pre-image digests, enforced. Rehearsed and seen to pass before this line was written.
  IF md5(pg_get_viewdef('public.merchants_public'::regclass, true)) <> '4166d20591d0ea16fc8a146c83776736' THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchants_public restored to % / % chars, not the recorded pre-image 4166d20591d0ea16fc8a146c83776736 / 592',
      md5(pg_get_viewdef('public.merchants_public'::regclass, true)),
      length(pg_get_viewdef('public.merchants_public'::regclass, true));
  END IF;
  IF md5(pg_get_viewdef('public.merchant_storefront'::regclass, true)) <> 'e40552f794fcaa2f3b63d47ae6ad4caa' THEN
    RAISE EXCEPTION '1365 rollback postcheck: merchant_storefront restored to % / % chars, not the recorded pre-image e40552f794fcaa2f3b63d47ae6ad4caa / 298',
      md5(pg_get_viewdef('public.merchant_storefront'::regclass, true)),
      length(pg_get_viewdef('public.merchant_storefront'::regclass, true));
  END IF;
  RAISE NOTICE '1365 rollback: both views restored to their recorded pre-image digests';
END $post1365$;
