-- 457 pgTAP: refund requests — one live per order, eligibility enforced.
-- STAGING ONLY. Rolls everything back.
BEGIN;
CREATE TEMP TABLE t457 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS customer_id, gen_random_uuid() AS merchant_id,
  gen_random_uuid() AS order_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz457-owner@example.invalid', '{"user_type":"merchant"}'::jsonb FROM t457
  UNION ALL SELECT customer_id, 'zz457-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t457;
UPDATE public.users u SET role = a.raw_user_meta_data->>'user_type',
  user_type = a.raw_user_meta_data->>'user_type', verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email LIKE 'zz457-%@example.invalid';
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating,latitude,longitude)
  SELECT merchant_id, owner_id, 'zz457 store', 'zz457-owner@example.invalid',
    'restaurant', 'active', true, 15, 0, 30, 5.0 30.0444,31.2357 FROM t457;
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
  subtotal, total_amount)
  SELECT order_id, customer_id, merchant_id, 'pending', 'pending', 100, 100 FROM t457;
GRANT SELECT ON t457 TO authenticated;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'refund_requests'
      AND indexname = 'refund_requests_one_live_per_order'),
    '457: one-live-request-per-order index must exist';
END $$;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; BEGIN
  SELECT * INTO t FROM t457;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.request_refund(t.order_id, 'late', 'zz457 test');
  ASSERT (v->>'ok')::boolean IS FALSE,
    '457: refund on a non-delivered order must be refused';
END $$;
RESET ROLE;
SELECT 'PASS457: refund eligibility + one-live-per-order hold' result;
ROLLBACK;
