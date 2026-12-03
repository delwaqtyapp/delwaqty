-- Rollback for 633_cashier_cancel_delivery.sql
-- Run in the applier's transaction. Drops the RPC and its ungated core.
--
-- OPERATOR STEP, not done by this file: delete the 633 line from
-- .github/workflows/ci.yml (-f supabase/tests/633_cashier_cancel_delivery_test.sql).
--
-- No table or column is created by 633, so nothing else reverts. Orders already
-- cancelled through the RPC stay cancelled (and any refund stays in the
-- customer's wallet); only the shop-facing path goes away.
BEGIN;

DROP FUNCTION IF EXISTS public.cashier_cancel_delivery(uuid, text, uuid, text);
DROP FUNCTION IF EXISTS public._cashier_cancel_delivery_core(uuid, text);

COMMIT;
