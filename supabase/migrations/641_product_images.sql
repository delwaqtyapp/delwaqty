-- 641: multiple images per product.
--
-- products keeps its single image_url as the MAIN image (image #1), so every
-- existing reader (cashier, admin, search, cards, older app builds) is
-- unchanged. product_images adds the ordered gallery behind it.
--
-- Access follows the 449/556 pattern for products:
--   * the base table is never readable by anon; signed-in users only see rows
--     of products they own (RLS, _is_merchant_owner_only via the 449 definer
--     helper _product_merchant_id, so no policy reads products as the caller);
--   * customers and guests read product_images_public, a barrier view limited
--     to products that products_public already shows (active merchants only);
--   * merchants write ONLY through set_product_images(), one atomic replace of
--     the whole ordered list. It also writes products.image_url = first image.
--     The table has no direct INSERT/UPDATE/DELETE grant for any client role.
--
-- Storage: reuses the profile-photos bucket under '<uid>/products/...', which
-- migration 593 already opens to the owner's own uid folder. No new bucket.
--
-- Known follow-ups, none of them a hole:
--   * photos removed from an already-saved product stay in storage as orphans;
--     only photos uploaded and dropped in the same edit session are deleted.
--     A cleanup job is not part of this migration.
--   * the image_url gate is fail-closed: a non-https value, one over 600
--     characters, or one outside this project's storage now fails the whole
--     products update instead of being stored. Accepted on purpose.
--   * trigger edges: clearing image_url to NULL drops slot 0 (the rest of the
--     gallery stays), and a new value equal to slot 1 leaves slot 1 in place,
--     so slot 0 and slot 1 can briefly hold the same url. Both are follow-ups.
--
-- Idempotent. No top-level BEGIN/COMMIT.

CREATE TABLE IF NOT EXISTS public.product_images (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  url        text NOT NULL
             CONSTRAINT product_images_url_check
             CHECK (url ~ '^https://' AND length(url) <= 600),
  sort_order integer NOT NULL DEFAULT 0
             CONSTRAINT product_images_sort_order_check CHECK (sort_order >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT product_images_product_sort_uq
    UNIQUE (product_id, sort_order) DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX IF NOT EXISTS product_images_product_idx
  ON public.product_images (product_id, sort_order);

COMMENT ON TABLE public.product_images IS
  '641: ordered gallery per product, max 8. sort_order 0 is the main image and '
  'mirrors products.image_url. Write through set_product_images().';

-- At most 8 images per product, for every writer. Statement level on the
-- transition table: it sees every row of a multi-row INSERT at once, which a
-- row-level BEFORE trigger does not.
DROP TRIGGER IF EXISTS product_images_cap ON public.product_images;
DROP FUNCTION IF EXISTS public._product_images_cap();
CREATE OR REPLACE FUNCTION public._product_images_cap()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM public.product_images i
     WHERE i.product_id IN (SELECT DISTINCT n.product_id FROM new_rows n)
     GROUP BY i.product_id
    HAVING count(*) > 8
  ) THEN
    RAISE EXCEPTION 'product_images_limit_8' USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END;
$function$;

CREATE TRIGGER product_images_cap
  AFTER INSERT ON public.product_images
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION public._product_images_cap();

ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS product_images_owner_select ON public.product_images;
DROP POLICY IF EXISTS product_images_owner_insert ON public.product_images;
DROP POLICY IF EXISTS product_images_owner_update ON public.product_images;
DROP POLICY IF EXISTS product_images_owner_delete ON public.product_images;

-- Owners may read their own rows; nobody writes the table directly (writes go
-- through set_product_images, and ON DELETE CASCADE from products).
CREATE POLICY product_images_owner_select ON public.product_images
  FOR SELECT TO authenticated
  USING (public._is_merchant_owner_only(public._product_merchant_id(product_id)));

REVOKE ALL ON public.product_images FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.product_images TO authenticated;

-- Public read shape: same product filter as products_public (active merchants).
CREATE OR REPLACE VIEW public.product_images_public
WITH (security_barrier = true) AS
SELECT i.id, i.product_id, i.url, i.sort_order
  FROM public.product_images i
 WHERE i.product_id IN (SELECT p.id FROM public.products_public p);
REVOKE ALL ON public.product_images_public FROM PUBLIC;
REVOKE ALL ON public.product_images_public FROM anon, authenticated;
GRANT SELECT ON public.product_images_public TO anon, authenticated;

-- The one storage origin a customer-facing product image may come from. Kept in
-- one place so the RPC and the image_url trigger cannot drift apart. The value
-- is this project's URL as lib/config/app_config.dart carries it; a move to
-- another project is a migration of its own, not a client decision.
CREATE OR REPLACE FUNCTION public._product_image_storage_prefix()
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/'::text;
$function$;
REVOKE ALL ON FUNCTION public._product_image_storage_prefix() FROM PUBLIC, anon, authenticated;

-- Atomic replace of a product's ordered gallery. First url becomes the main
-- image (products.image_url). Blank and duplicate urls are dropped.
CREATE OR REPLACE FUNCTION public.set_product_images(
  p_product_id uuid,
  p_urls text[]
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_clean    text[];
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authenticated' USING ERRCODE = '42501';
  END IF;

  SELECT p.merchant_id INTO v_merchant
    FROM public.products p
   WHERE p.id = p_product_id
     FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'product_not_found' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public._is_merchant_owner_only(v_merchant) THEN
    RAISE EXCEPTION 'not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(array_agg(u ORDER BY first_pos), ARRAY[]::text[])
    INTO v_clean
    FROM (
      SELECT btrim(t.u) AS u, min(t.ord) AS first_pos
        FROM unnest(COALESCE(p_urls, ARRAY[]::text[])) WITH ORDINALITY AS t(u, ord)
       WHERE btrim(t.u) <> ''
       GROUP BY btrim(t.u)
    ) d;

  IF cardinality(v_clean) > 8 THEN
    RAISE EXCEPTION 'product_images_limit_8' USING ERRCODE = '23514';
  END IF;

  -- A customer-facing image has to come from this project's own storage, so a
  -- gallery cannot point a buyer at a third-party host. The origin is anchored,
  -- not matched as a substring: 'https://evil.example/storage/...' is not ours.
  -- A url the product already carries - in its gallery, or as its current
  -- image_url - is grandfathered, so a legacy external image does not lock the
  -- merchant out of their own form.
  IF EXISTS (
    SELECT 1
      FROM unnest(v_clean) AS u(url)
     WHERE NOT starts_with(u.url, public._product_image_storage_prefix())
       AND NOT EXISTS (
         SELECT 1 FROM public.product_images i
          WHERE i.product_id = p_product_id AND i.url = u.url
       )
       AND NOT EXISTS (
         SELECT 1 FROM public.products p
          WHERE p.id = p_product_id AND btrim(p.image_url) = u.url
       )
  ) THEN
    RAISE EXCEPTION 'product_images_url_not_storage' USING ERRCODE = '22023';
  END IF;

  DELETE FROM public.product_images WHERE product_id = p_product_id;

  INSERT INTO public.product_images (product_id, url, sort_order)
  SELECT p_product_id, c.u, (c.ord - 1)::integer
    FROM unnest(v_clean) WITH ORDINALITY AS c(u, ord);

  UPDATE public.products
     SET image_url = v_clean[1],  -- NULL when the gallery is empty
         updated_at = now()
   WHERE id = p_product_id;

  RETURN cardinality(v_clean);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_product_images(uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_product_images(uuid, text[]) TO authenticated;

-- image_url is still written by other paths (the admin RPC's p_image_url,
-- cashier 632, an older app build). The customer page prefers the gallery, so
-- without this a new main image would never show once a gallery exists. Keep
-- slot 0 equal to image_url whoever wrote it.
CREATE OR REPLACE FUNCTION public._sync_product_image_url()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_first text;
BEGIN
  IF NEW.image_url IS NOT DISTINCT FROM OLD.image_url THEN
    RETURN NEW;
  END IF;

  -- The same origin gate set_product_images applies: admin's p_image_url,
  -- cashier 632 and older builds write here directly, and without this they
  -- would bypass it. Fail-closed on purpose - a non-https or oversized value
  -- fails the whole update rather than being stored (see known-limits).
  IF NEW.image_url IS NOT NULL
     AND btrim(NEW.image_url) <> ''
     AND NOT starts_with(btrim(NEW.image_url),
                         public._product_image_storage_prefix()) THEN
    RAISE EXCEPTION 'product_images_url_not_storage' USING ERRCODE = '22023';
  END IF;

  SELECT i.url INTO v_first
    FROM public.product_images i
   WHERE i.product_id = NEW.id AND i.sort_order = 0;

  IF v_first IS NOT DISTINCT FROM NEW.image_url THEN
    RETURN NEW;
  END IF;

  DELETE FROM public.product_images
   WHERE product_id = NEW.id AND sort_order = 0;

  IF NEW.image_url IS NOT NULL AND btrim(NEW.image_url) <> '' THEN
    INSERT INTO public.product_images (product_id, url, sort_order)
    VALUES (NEW.id, btrim(NEW.image_url), 0);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS products_image_url_sync ON public.products;
CREATE TRIGGER products_image_url_sync
  AFTER UPDATE OF image_url ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._sync_product_image_url();

-- Owner read of their own product's gallery (the merchant edit form).
CREATE OR REPLACE FUNCTION public.get_my_product_images(p_product_id uuid)
RETURNS TABLE(url text, sort_order integer)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authenticated' USING ERRCODE = '42501';
  END IF;
  IF NOT public._is_merchant_owner_only(public._product_merchant_id(p_product_id)) THEN
    RAISE EXCEPTION 'not authorized' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
    SELECT i.url, i.sort_order
      FROM public.product_images i
     WHERE i.product_id = p_product_id
     ORDER BY i.sort_order;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_my_product_images(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_product_images(uuid) TO authenticated;

-- Backfill: every existing product image becomes image #1 of its gallery.
INSERT INTO public.product_images (product_id, url, sort_order)
SELECT p.id, p.image_url, 0
  FROM public.products p
 WHERE p.image_url ~ '^https://'
   AND length(p.image_url) <= 600
   AND NOT EXISTS (SELECT 1 FROM public.product_images i WHERE i.product_id = p.id);

DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE relname = 'product_images'
                  AND relrowsecurity) THEN
    RAISE EXCEPTION '641 post-check failed: product_images RLS is off';
  END IF;
  IF has_table_privilege('anon', 'public.product_images', 'SELECT') THEN
    RAISE EXCEPTION '641 post-check failed: anon can read product_images';
  END IF;
  IF has_table_privilege('authenticated', 'public.product_images', 'INSERT')
     OR has_table_privilege('authenticated', 'public.product_images', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.product_images', 'DELETE') THEN
    RAISE EXCEPTION '641 post-check failed: authenticated can write product_images directly';
  END IF;
END
$post$;
