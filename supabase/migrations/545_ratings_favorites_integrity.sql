-- 545: ratings and favorites integrity (owner direction 2026-12-01).
-- Verified live on prod before writing (read-only): reviews 0 rows, service_reviews 0 rows,
-- favorites 0 rows. Identity freeze triggers (459) already exist and are NOT touched.
-- Gaps closed here:
--  1. service_reviews: category-level rows (provider_id NULL) were not unique per
--     (user, category) because uq_service_reviews_user treats NULLs as distinct.
--     Added a partial unique index. The category-level INSERT branch of
--     service_reviews_insert_own is kept as is.
--  2. reviews: a row with product_id could be inserted for any product by anyone who has
--     a delivered order at the merchant, product rows counted into the merchant rating,
--     and a product review used up the one-review-per-order slot of the merchant review.
--     Now: a product review needs an order and that order must contain the product;
--     uniqueness is per (order) for merchant reviews and per (order, product) for product
--     reviews; the merchant rating and count use merchant reviews only (product_id IS NULL).
--  3. favorites: one target per row (CHECK), per-target uniqueness, additive provider_id and
--     driver_id foreign keys (ON DELETE CASCADE, like the existing ones). A captain can be
--     favorited only by a customer who has a delivered order with that captain. Customers read
--     captain identity only through my_favorite_captains() (first name, photo, rating); there
--     is no direct drivers read. Account deletion is unchanged: favorites.user_id already
--     cascades from users.
-- Product ratings UI is not part of this migration; this only makes the data model safe.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction (registry insert in the same batch).
DO $a0$
BEGIN
  IF to_regclass('public.reviews') IS NULL OR to_regclass('public.service_reviews') IS NULL
     OR to_regclass('public.favorites') IS NULL OR to_regclass('public.drivers') IS NULL
     OR to_regclass('public.service_providers') IS NULL OR to_regclass('public.order_items') IS NULL THEN
    RAISE EXCEPTION '545 requires the reviews, favorites, drivers and order_items tables';
  END IF;
  IF to_regprocedure('public._sync_merchant_rating()') IS NULL THEN
    RAISE EXCEPTION '545 requires _sync_merchant_rating()';
  END IF;
  -- Fail loudly instead of deleting anything: existing rows must already satisfy the new rules.
  IF EXISTS (SELECT 1 FROM public.favorites
              WHERE num_nonnulls(product_id, merchant_id) <> 1) THEN
    RAISE EXCEPTION '545: favorites rows without exactly one target exist; resolve first';
  END IF;
  IF EXISTS (SELECT 1 FROM public.favorites WHERE merchant_id IS NOT NULL
              GROUP BY user_id, merchant_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION '545: duplicate merchant favorites exist; resolve first';
  END IF;
  IF EXISTS (SELECT 1 FROM public.service_reviews WHERE provider_id IS NULL
              GROUP BY user_id, category_type HAVING count(*) > 1) THEN
    RAISE EXCEPTION '545: duplicate category-level service reviews exist; resolve first';
  END IF;
  IF EXISTS (SELECT 1 FROM public.reviews WHERE product_id IS NOT NULL) THEN
    RAISE EXCEPTION '545: product-level review rows exist; review before converting';
  END IF;
END $a0$;

-- 1. service_reviews: one category-level review per user and category.
CREATE UNIQUE INDEX IF NOT EXISTS uq_service_reviews_user_category_no_provider
  ON public.service_reviews (user_id, category_type) WHERE provider_id IS NULL;

-- 2. reviews: uniqueness split by kind.
DROP INDEX IF EXISTS public.reviews_one_per_order;
CREATE UNIQUE INDEX reviews_one_per_order
  ON public.reviews (order_id) WHERE order_id IS NOT NULL AND product_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS reviews_one_per_order_product
  ON public.reviews (order_id, product_id) WHERE order_id IS NOT NULL AND product_id IS NOT NULL;
DROP INDEX IF EXISTS public.reviews_one_orderless_per_user_merchant;
CREATE UNIQUE INDEX reviews_one_orderless_per_user_merchant
  ON public.reviews (user_id, merchant_id)
  WHERE order_id IS NULL AND merchant_id IS NOT NULL AND product_id IS NULL;

-- Eligibility for product rows. The merchant-level branches are the live ones, plus
-- (product_id IS NULL) so they cannot be used to insert a product row.
DROP POLICY IF EXISTS "Users can create reviews" ON public.reviews;
CREATE POLICY "Users can create reviews" ON public.reviews
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND (
      (product_id IS NULL AND (
        (order_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.orders o
            WHERE o.id = reviews.order_id AND o.user_id = auth.uid()
              AND o.merchant_id = reviews.merchant_id AND o.status = 'delivered'))
        OR (order_id IS NULL AND EXISTS (
           SELECT 1 FROM public.orders o
            WHERE o.user_id = auth.uid() AND o.merchant_id = reviews.merchant_id
              AND o.status = 'delivered'))
      ))
      OR (product_id IS NOT NULL AND order_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.orders o
             JOIN public.order_items oi ON oi.order_id = o.id
            WHERE o.id = reviews.order_id AND o.user_id = auth.uid()
              AND o.merchant_id = reviews.merchant_id AND o.status = 'delivered'
              AND oi.product_id = reviews.product_id))
    )
  );

-- Merchant rating: merchant reviews only.
CREATE OR REPLACE FUNCTION public._sync_merchant_rating()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid := COALESCE(NEW.merchant_id, OLD.merchant_id);
BEGIN
  UPDATE public.merchants m
     SET rating = COALESCE((
           SELECT round(avg(r.rating)::numeric, 1)
             FROM public.reviews r
            WHERE r.merchant_id = v_merchant AND r.product_id IS NULL), 0),
         total_reviews = (
           SELECT count(*) FROM public.reviews r
            WHERE r.merchant_id = v_merchant AND r.product_id IS NULL)
   WHERE m.id = v_merchant;
  RETURN COALESCE(NEW, OLD);
END;
$function$;

-- 3. favorites.
ALTER TABLE public.favorites
  ADD COLUMN IF NOT EXISTS provider_id uuid REFERENCES public.service_providers(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS driver_id uuid REFERENCES public.drivers(id) ON DELETE CASCADE;
ALTER TABLE public.favorites DROP CONSTRAINT IF EXISTS favorites_exactly_one_target;
ALTER TABLE public.favorites ADD CONSTRAINT favorites_exactly_one_target
  CHECK (num_nonnulls(product_id, merchant_id, provider_id, driver_id) = 1);
CREATE UNIQUE INDEX IF NOT EXISTS uq_favorites_user_merchant
  ON public.favorites (user_id, merchant_id) WHERE merchant_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_favorites_user_provider
  ON public.favorites (user_id, provider_id) WHERE provider_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_favorites_user_driver
  ON public.favorites (user_id, driver_id) WHERE driver_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_favorites_provider_id ON public.favorites (provider_id) WHERE provider_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_favorites_driver_id ON public.favorites (driver_id) WHERE driver_id IS NOT NULL;

DROP POLICY IF EXISTS "Users can insert own favorites" ON public.favorites;
CREATE POLICY "Users can insert own favorites" ON public.favorites
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND (driver_id IS NULL OR EXISTS (
          SELECT 1 FROM public.orders o
           WHERE o.user_id = auth.uid() AND o.driver_id = favorites.driver_id
             AND o.status = 'delivered'))
  );

-- Captain identity for the customer's favorites: minimal columns, only captains who
-- completed a delivery for this customer. No phone, plate, location or balances.
CREATE OR REPLACE FUNCTION public.my_favorite_captains()
 RETURNS TABLE(favorite_id uuid, driver_id uuid, display_name text, photo_url text,
               rating numeric, favorited_at timestamptz)
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT f.id, d.id, NULLIF(split_part(btrim(d.full_name), ' ', 1), ''),
         d.profile_photo_url, d.rating, f.created_at
    FROM public.favorites f
    JOIN public.drivers d ON d.id = f.driver_id
   WHERE auth.uid() IS NOT NULL
     AND f.user_id = auth.uid()
     AND f.driver_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.user_id = auth.uid() AND o.driver_id = f.driver_id
                    AND o.status = 'delivered')
   ORDER BY f.created_at DESC
   LIMIT 200;
$function$;
REVOKE ALL ON FUNCTION public.my_favorite_captains() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_favorite_captains() TO authenticated, service_role;
