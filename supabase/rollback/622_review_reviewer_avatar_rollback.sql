-- Rollback for 622: restores the 459 bodies of reviews_insert_guard and
-- freeze_review_identity, then drops reviews.reviewer_avatar_url.
-- Guarded: the bodies are replaced only while they are still the 622 bodies.
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $rb$
BEGIN
  IF position('622:' in (SELECT prosrc FROM pg_proc
                          WHERE oid = 'public.reviews_insert_guard()'::regprocedure)) = 0
     OR position('622:' in (SELECT prosrc FROM pg_proc
                             WHERE oid = 'public.freeze_review_identity()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '622 rollback: review guards are not the 622 bodies; review by hand';
  END IF;
END
$rb$;

CREATE OR REPLACE FUNCTION public.reviews_insert_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.merchant_reply := NULL;
    NEW.merchant_replied_at := NULL;
    NEW.user_name := (SELECT u.full_name FROM public.users u WHERE u.id = NEW.user_id);
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.reviews_insert_guard() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.freeze_review_identity()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.merchant_id IS DISTINCT FROM OLD.merchant_id
     OR NEW.product_id IS DISTINCT FROM OLD.product_id
     OR NEW.order_id IS DISTINCT FROM OLD.order_id THEN
    RAISE EXCEPTION 'review identity fields cannot be changed';
  END IF;
  -- auth.uid() is null for the DB owner / service role: unrestricted.
  IF auth.uid() IS NOT NULL THEN
    IF NEW.user_name IS DISTINCT FROM OLD.user_name THEN
      RAISE EXCEPTION 'review author name cannot be changed';
    END IF;
    IF (NEW.merchant_reply IS DISTINCT FROM OLD.merchant_reply
        OR NEW.merchant_replied_at IS DISTINCT FROM OLD.merchant_replied_at)
       AND NOT (public._owns_merchant_row(OLD.merchant_id)
                OR public._is_country_admin_uid(auth.uid())) THEN
      RAISE EXCEPTION 'only the merchant can reply to a review';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

ALTER TABLE public.reviews DROP COLUMN IF EXISTS reviewer_avatar_url;
