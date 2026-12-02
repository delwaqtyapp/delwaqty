-- 458 pgTAP: admin payout list is country-admin only.
-- STAGING ONLY. Rolls everything back.
BEGIN;
CREATE TEMP TABLE t458 AS SELECT gen_random_uuid() AS customer_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT customer_id, 'zz458-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t458;
UPDATE public.users u SET role = 'customer', user_type = 'customer',
  verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email LIKE 'zz458-%@example.invalid';
GRANT SELECT ON t458 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; BEGIN
  SELECT * INTO t FROM t458;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.admin_list_payout_requests('pending', 10);
  ASSERT v->>'code' = 'FORBIDDEN',
    '458: non-admin must get FORBIDDEN from the payout queue';
END $$;
RESET ROLE;
SELECT 'PASS458: payout queue is country-admin only' result;
ROLLBACK;
