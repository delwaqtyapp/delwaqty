-- 618: one review per customer per product.
-- Base: master ee53140f. Migration 545 made product reviews unique per
-- (order_id, product_id), so a customer who orders the same product again
-- could post a second review of it. This migration makes it one review per
-- (user_id, product_id); the customer edits the existing row through the
-- existing "Users can update own reviews" policy (identity columns are
-- frozen by freeze_review_identity).
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 617. No function body or policy is changed.
--
-- Pre-check: if any customer already has two product reviews for one
-- product, this migration stops and names how many rows collide, so nobody
-- deletes review data silently. Clean those rows by hand, then re-run.
DO $pre618$
DECLARE
  v_dupes bigint;
BEGIN
  SELECT count(*) INTO v_dupes FROM (
    SELECT user_id, product_id
      FROM public.reviews
     WHERE product_id IS NOT NULL AND user_id IS NOT NULL
     GROUP BY user_id, product_id
    HAVING count(*) > 1
  ) d;
  IF v_dupes > 0 THEN
    RAISE EXCEPTION '618: % (user, product) pairs already have more than one product review; resolve them before adding the unique index', v_dupes;
  END IF;
END
$pre618$;

CREATE UNIQUE INDEX IF NOT EXISTS reviews_one_per_user_product
  ON public.reviews (user_id, product_id)
  WHERE product_id IS NOT NULL;

DO $post618$
DECLARE
  v_def text;
BEGIN
  SELECT indexdef INTO v_def FROM pg_indexes
   WHERE schemaname = 'public' AND indexname = 'reviews_one_per_user_product';
  ASSERT v_def IS NOT NULL, '618: reviews_one_per_user_product was not created';
  ASSERT v_def LIKE 'CREATE UNIQUE INDEX%'
     AND v_def LIKE '%(user_id, product_id)%'
     AND v_def LIKE '%WHERE (product_id IS NOT NULL)%',
    '618: reviews_one_per_user_product has the wrong definition: ' || v_def;
END
$post618$;
