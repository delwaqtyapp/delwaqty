-- 622: review rows carry the reviewer's avatar, written server-side.
-- Owner-approved S2 design (review screen): each review row shows the
-- reviewer's real profile photo when they have one, and the letter avatar when
-- they do not. The review list must not join public.users (users RLS is
-- self+admin, so the embed returns NULL for other viewers), so the avatar is
-- denormalized onto the review row:
--   * reviews.reviewer_avatar_url (text, nullable);
--   * reviews_insert_guard (459) also copies users.avatar_url of the author on
--     every INSERT, so the value is never client-supplied - a client that sends
--     one is overwritten with the users-row value;
--   * freeze_review_identity (459) freezes the column on UPDATE for anyone but
--     the DB owner/service, like user_name.
-- No join, no RLS change, no bucket change: the stored value is the profile
-- URL the app already renders elsewhere (profiles bucket), and showing it on a
-- public review is the product decision the owner approved.
-- Preconditions pin both live bodies (md5 of prosrc). Re-runnable.
-- No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.reviews_insert_guard()'::regprocedure))
       <> '62b4f09413e6f24ddaacc1b52bf35ef4'
     AND position('622:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.reviews_insert_guard()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '622 A0: reviews_insert_guard changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.freeze_review_identity()'::regprocedure))
       <> '8af8789e3a07835192c66e64037b1795'
     AND position('622:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.freeze_review_identity()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '622 A0: freeze_review_identity changed since review';
  END IF;
END
$a0$;

ALTER TABLE public.reviews
  ADD COLUMN IF NOT EXISTS reviewer_avatar_url text;

CREATE OR REPLACE FUNCTION public.reviews_insert_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 622: the reviewer avatar is always the users-row value, never the client's.
  NEW.reviewer_avatar_url := (
    SELECT u.avatar_url FROM public.users u WHERE u.id = NEW.user_id
  );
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
    -- 622: the reviewer avatar is server-written and frozen like the name.
    IF NEW.reviewer_avatar_url IS DISTINCT FROM OLD.reviewer_avatar_url THEN
      RAISE EXCEPTION 'review author avatar cannot be changed';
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

DO $post622$
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'reviews'
       AND column_name = 'reviewer_avatar_url' AND data_type = 'text'
  ), '622: reviews.reviewer_avatar_url was not added';
  ASSERT position('622:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.reviews_insert_guard()'::regprocedure
  )) > 0, '622: reviews_insert_guard is not the 622 body';
  ASSERT position('622:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.freeze_review_identity()'::regprocedure
  )) > 0, '622: freeze_review_identity is not the 622 body';
END
$post622$;
