-- Rollback of 545. Restores the pre-545 definitions copied from live prod (2026-12-01).
-- Fails if favorites rows with provider_id/driver_id exist (they would lose their target).
DO $r$
BEGIN
  IF EXISTS (SELECT 1 FROM public.favorites WHERE provider_id IS NOT NULL OR driver_id IS NOT NULL) THEN
    RAISE EXCEPTION '545 rollback: provider/captain favorites exist; remove them first';
  END IF;
END $r$;
DROP FUNCTION IF EXISTS public.my_favorite_captains();
DROP POLICY IF EXISTS "Users can insert own favorites" ON public.favorites;
CREATE POLICY "Users can insert own favorites" ON public.favorites
  FOR INSERT TO public WITH CHECK (auth.uid() = user_id);
DROP INDEX IF EXISTS public.idx_favorites_driver_id;
DROP INDEX IF EXISTS public.idx_favorites_provider_id;
DROP INDEX IF EXISTS public.uq_favorites_user_driver;
DROP INDEX IF EXISTS public.uq_favorites_user_provider;
DROP INDEX IF EXISTS public.uq_favorites_user_merchant;
ALTER TABLE public.favorites DROP CONSTRAINT IF EXISTS favorites_exactly_one_target;
ALTER TABLE public.favorites DROP COLUMN IF EXISTS driver_id, DROP COLUMN IF EXISTS provider_id;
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
            WHERE r.merchant_id = v_merchant), 0),
         total_reviews = (
           SELECT count(*) FROM public.reviews r
            WHERE r.merchant_id = v_merchant)
   WHERE m.id = v_merchant;
  RETURN COALESCE(NEW, OLD);
END;
$function$;
DROP POLICY IF EXISTS "Users can create reviews" ON public.reviews;
CREATE POLICY "Users can create reviews" ON public.reviews
  FOR INSERT TO authenticated
  WITH CHECK ((auth.uid() = user_id) AND (((order_id IS NOT NULL) AND (EXISTS (
    SELECT 1 FROM public.orders o WHERE ((o.id = reviews.order_id) AND (o.user_id = auth.uid())
      AND (o.merchant_id = reviews.merchant_id) AND (o.status = 'delivered'::text)))))
    OR ((order_id IS NULL) AND (EXISTS (
    SELECT 1 FROM public.orders o WHERE ((o.user_id = auth.uid())
      AND (o.merchant_id = reviews.merchant_id) AND (o.status = 'delivered'::text)))))));
DROP INDEX IF EXISTS public.reviews_one_orderless_per_user_merchant;
CREATE UNIQUE INDEX reviews_one_orderless_per_user_merchant
  ON public.reviews (user_id, merchant_id) WHERE ((order_id IS NULL) AND (merchant_id IS NOT NULL));
DROP INDEX IF EXISTS public.reviews_one_per_order_product;
DROP INDEX IF EXISTS public.reviews_one_per_order;
CREATE UNIQUE INDEX reviews_one_per_order ON public.reviews (order_id) WHERE (order_id IS NOT NULL);
DROP INDEX IF EXISTS public.uq_service_reviews_user_category_no_provider;
