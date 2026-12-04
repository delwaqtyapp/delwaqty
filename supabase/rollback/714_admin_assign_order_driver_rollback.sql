-- Rollback for 714: drops admin_assign_order_driver, restoring the
-- pre-714 state (no admin assign path: dispatch is merchant-side via
-- 335 or captain-side via accept_order, 230).
--
-- WARNING: after this rollback the admin dispatch page can list
-- undispatched orders but every assign fails (the RPC is gone). That
-- is the pre-714 behaviour, restored deliberately.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.admin_assign_order_driver(uuid, uuid);

DO $post$
BEGIN
  IF to_regprocedure('public.admin_assign_order_driver(uuid,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '714 rollback: admin_assign_order_driver is still present';
  END IF;
END
$post$;
