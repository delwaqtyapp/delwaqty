-- 730 rollback: drop the read-only entitlements RPC. Nothing else in 730
-- writes state (no tables, no triggers, no backfill), so dropping the
-- function fully reverts it.
DROP FUNCTION IF EXISTS public.my_merchant_entitlements(uuid);
NOTIFY pgrst, 'reload schema';
