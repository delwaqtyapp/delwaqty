-- 502 pgTAP: admin order status counts are admin-only.
-- STAGING ONLY. Rolls everything back.
BEGIN;
CREATE TEMP TABLE t502 AS SELECT gen_random_uuid() AS customer_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT customer_id, 'zz502-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t502;
UPDATE public.users u SET role = 'customer', user_type = 'customer',
  verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email LIKE 'zz502-%@example.invalid';
GRANT SELECT ON t502 TO authenticated;
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.admin_order_status_counts()', 'EXECUTE'),
    '502: anon must not execute admin_order_status_counts';
  ASSERT has_function_privilege('authenticated', 'public.admin_order_status_counts()', 'EXECUTE'),
    '502: authenticated keeps EXECUTE (the function itself gates by admin)';
END $$;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v_forbidden boolean := false; BEGIN
  SELECT * INTO t FROM t502;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  BEGIN
    PERFORM public.admin_order_status_counts();
  EXCEPTION WHEN OTHERS THEN
    v_forbidden := (SQLERRM = 'forbidden');
  END;
  ASSERT v_forbidden, '502: non-admin caller must get forbidden';
END $$;
RESET ROLE;
SELECT 'PASS502: order status counts are admin-only' result;
ROLLBACK;
