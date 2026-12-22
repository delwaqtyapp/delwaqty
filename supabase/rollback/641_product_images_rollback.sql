-- Rollback for 641: removes the product gallery. products.image_url already
-- holds image #1 of every product (set_product_images mirrors it), so the
-- apps keep showing each product's main image. Extra images are lost.
-- The image_url trigger reads product_images, so it has to go before the table
-- does: otherwise every UPDATE OF image_url afterwards fails on a missing
-- relation.
DROP TRIGGER IF EXISTS products_image_url_sync ON public.products;
DROP FUNCTION IF EXISTS public._sync_product_image_url();

DROP FUNCTION IF EXISTS public.get_my_product_images(uuid);
DROP FUNCTION IF EXISTS public.set_product_images(uuid, text[]);
DROP VIEW IF EXISTS public.product_images_public;
DROP TABLE IF EXISTS public.product_images;
DROP FUNCTION IF EXISTS public._product_images_cap();

-- The helper 641 added goes with it. It is an IMMUTABLE function returning this project's
-- storage prefix, and its only callers are 641's own checks and policies, which the DROP
-- TABLE above takes with it - so leaving it behind would be a function nothing calls, and a
-- later reinstall of 641 would find it already defined.
DROP FUNCTION IF EXISTS public._product_image_storage_prefix();
