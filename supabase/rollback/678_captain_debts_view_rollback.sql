-- Rollback for 678: drop get_my_driver_obligations again.
--
-- WARNING: after this rollback the captain app has no debts screen again
-- (R4-CAP-05 returns): the debts page reads this RPC and shows its empty
-- state. That is the pre-678 behaviour, restored deliberately.
--
-- No top-level BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.get_my_driver_obligations(text, integer);
