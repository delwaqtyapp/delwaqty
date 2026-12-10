-- 1269: product images may come from the Cloudflare R2 CDN, not only Supabase
-- Storage. Migration number 1269, issued by the migration keeper on 2026-12-09
-- and belonging to this file and nothing else. Do not renumber it by hand: the
-- branch first carried this file under an older number that sorted below
-- migrations already on master. If it has to move, the keeper moves it and the
-- file names, the RAISE tags in this file, the rollback and the comments that
-- name it move together.
--
-- Why: public images (product photos, shop logo/cover, category images) moved
-- off Supabase Storage to Cloudflare R2 - R2 charges nothing for egress and
-- serves through Cloudflare's edge, so a picture view stops costing the project
-- money and stops loading the database server. The app now uploads through the
-- r2-assets edge function and stores the CDN URL.
--
-- THE ORIGIN IS CONFIGURATION, NOT A CONSTANT.
-- The bucket's public origin lives in `public.platform_settings.r2_public_base`,
-- the single settings row this project already has, and this gate reads it
-- every time it runs. Empty means the
-- bucket has no public origin yet: the gate then accepts only the Supabase
-- storage origin, the app's signer answers `not_configured`, and uploads keep
-- going to Supabase exactly as they do today. Setting the row moves new uploads
-- to R2 with no code change, no migration and no deploy. That is why the origin
-- is not written into this file: a Cloudflare-managed r2.dev subdomain is a
-- non-production endpoint that will be replaced by a custom domain when the
-- account has one, and a value that changes is configuration, not schema.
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

-- 0. The origin is a column on the settings row this project already has.
--    platform_settings is one row (id='default') with one column per operator
--    setting - settlement_*, direct_*, discovery_radius_km. A string an operator
--    sets once belongs there, not in a table of its own and not in this file.
--    Empty is the default, and empty means "no public origin yet".
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS r2_public_base text NOT NULL DEFAULT '';

-- 1. The origins the gate accepts. A list rather than one prefix, so the next
--    move (a custom domain on the bucket) is one more entry here. The R2 entry
--    is present only while `r2_public_base` is set; the trailing slash is added
--    here so the stored value never has to carry one.
CREATE OR REPLACE FUNCTION public._product_image_storage_prefixes()
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT array_remove(
    ARRAY[
      'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/',
      NULLIF(
        rtrim((SELECT COALESCE(s.r2_public_base, '')
                 FROM public.platform_settings s
                WHERE s.id = 'default'), '/') || '/',
        '/'
      )
    ]::text[],
    NULL
  );
$function$;

REVOKE ALL ON FUNCTION public._product_image_storage_prefixes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._product_image_storage_prefixes() TO postgres, service_role;

-- 2. Point both gates at the list. Anchor-patched, not rewritten: the two
--    bodies are read from the live database, the exact statement each one
--    carries is replaced, and the file aborts before the first write if either
--    anchor is not there exactly once (CONTRIBUTING, "A patch migration does
--    not rewrite a whole function").
DO $m1269$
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
    RAISE EXCEPTION '1269: set_product_images anchor found % times, expected 1', v_hits;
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
    RAISE EXCEPTION '1269: _sync_product_image_url anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     AND NOT EXISTS (' || chr(10) ||
            '           SELECT 1' || chr(10) ||
            '             FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)' || chr(10) ||
            '            WHERE starts_with(btrim(NEW.image_url), pfx.prefix)' || chr(10) ||
            '         ) THEN';
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$m1269$;

-- 3. Postcheck: both bodies now read the list, and the old single-prefix gate
--    is gone from them. Read from the live definitions, not from this file.
DO $m1269_check$
DECLARE
  v_rpc text := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_trg text := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
BEGIN
  IF position('_product_image_storage_prefixes()' in v_rpc) = 0 THEN
    RAISE EXCEPTION '1269: set_product_images does not read the origin list';
  END IF;
  IF position('_product_image_storage_prefixes()' in v_trg) = 0 THEN
    RAISE EXCEPTION '1269: _sync_product_image_url does not read the origin list';
  END IF;
  IF position('public._product_image_storage_prefix())' in v_rpc) > 0 THEN
    RAISE EXCEPTION '1269: set_product_images still carries the single-prefix gate';
  END IF;
  IF position('public._product_image_storage_prefix())' in v_trg) > 0 THEN
    RAISE EXCEPTION '1269: _sync_product_image_url still carries the single-prefix gate';
  END IF;
  -- The setting must read as empty on a database that has not been given an
  -- origin yet, and the list must then hold exactly the Supabase prefix.
  IF COALESCE((SELECT s.r2_public_base FROM public.platform_settings s WHERE s.id = 'default'), '') = ''
     AND array_length(public._product_image_storage_prefixes(), 1) <> 1 THEN
    RAISE EXCEPTION '1269: the origin list is wider than the configured origin';
  END IF;
END
$m1269_check$;
