-- 1011: product images may come from the Cloudflare R2 CDN, not only Supabase
-- Storage. Migration number 1011, assigned by the DB keeper (970 was taken).
--
-- DRAFT: the CDN origin below is the placeholder <R2_CDN_ORIGIN> until the
-- bucket's public origin exists (it is created in the Cloudflare dashboard).
-- Filling it is the only edit left; do not merge before it is a real origin.
--
-- Why: public images (product photos, shop logo/cover, category images) moved
-- off Supabase Storage to Cloudflare R2 - R2 charges nothing for egress and
-- serves through Cloudflare's edge, so a picture view stops costing the project
-- money and stops loading the database server. The app now uploads through the
-- r2-assets edge function and stores the CDN URL.
--
-- The gate this changes: set_product_images (641) and the
-- _sync_product_image_url trigger refuse any image URL that is not this
-- project's own storage, so a gallery cannot point a buyer at a third-party
-- host. That gate is right and stays; it just has to know the second origin
-- this project now owns. The origin is anchored, not matched as a substring:
-- 'https://evil.example/<cdn>/...' is not ours.
--
-- Nothing else changes: the URL length cap, the 8-image limit, the merchant
-- ownership check, the grandfathering of a URL the product already carries, and
-- the sync of products.image_url with gallery slot 0 are all untouched. An
-- image already stored under the old Supabase origin keeps working - the old
-- prefix stays in the list, because those objects are still there and old
-- links, cached pages and order snapshots still point at them.
--
-- Rollback: supabase/rollback/1011_r2_image_gate_cdn_origin_rollback.sql

-- 1. The origins the gate accepts. A list rather than one prefix, so the next
--    move (a custom domain on the bucket) is one more entry here.
CREATE OR REPLACE FUNCTION public._product_image_storage_prefixes()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
    'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/',
    '<R2_CDN_ORIGIN>/'
  ]::text[];
$function$;

REVOKE ALL ON FUNCTION public._product_image_storage_prefixes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._product_image_storage_prefixes() TO postgres, service_role;

-- 2. Point both gates at the list. Anchor-patched, not rewritten: the two
--    bodies are read from the live database, the exact statement each one
--    carries is replaced, and the file aborts before the first write if either
--    anchor is not there exactly once (CONTRIBUTING, "A patch migration does
--    not rewrite a whole function").
DO $m1011$
DECLARE
  v_def    text;
  v_hits   integer;
  v_anchor text;
  v_repl   text;
BEGIN
  -- 2a. set_product_images: the RPC the merchant form saves the gallery with.
  v_def := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_anchor := '     WHERE NOT starts_with(u.url, public._product_image_storage_prefix())';
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1011: set_product_images anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     WHERE NOT EXISTS (' || chr(10) ||
            '             SELECT 1' || chr(10) ||
            '               FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)' || chr(10) ||
            '              WHERE starts_with(u.url, pfx.prefix)' || chr(10) ||
            '           )';
  EXECUTE replace(v_def, v_anchor, v_repl);

  -- 2b. _sync_product_image_url: the trigger that catches every other writer
  --     (admin RPC p_image_url, the cashier, an older build).
  v_def := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
  v_anchor := '     AND NOT starts_with(btrim(NEW.image_url),' || chr(10) ||
              '                         public._product_image_storage_prefix()) THEN';
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1011: _sync_product_image_url anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     AND NOT EXISTS (' || chr(10) ||
            '           SELECT 1' || chr(10) ||
            '             FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)' || chr(10) ||
            '            WHERE starts_with(btrim(NEW.image_url), pfx.prefix)' || chr(10) ||
            '         ) THEN';
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$m1011$;

-- 3. Postcheck: both bodies now read the list, and the old single-prefix gate
--    is gone from them. Read from the live definitions, not from this file.
DO $m1011_check$
DECLARE
  v_rpc text := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_trg text := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
BEGIN
  IF position('_product_image_storage_prefixes()' in v_rpc) = 0 THEN
    RAISE EXCEPTION '1011: set_product_images does not read the origin list';
  END IF;
  IF position('_product_image_storage_prefixes()' in v_trg) = 0 THEN
    RAISE EXCEPTION '1011: _sync_product_image_url does not read the origin list';
  END IF;
  IF position('public._product_image_storage_prefix())' in v_rpc) > 0 THEN
    RAISE EXCEPTION '1011: set_product_images still carries the single-prefix gate';
  END IF;
  IF position('public._product_image_storage_prefix())' in v_trg) > 0 THEN
    RAISE EXCEPTION '1011: _sync_product_image_url still carries the single-prefix gate';
  END IF;
END
$m1011_check$;
