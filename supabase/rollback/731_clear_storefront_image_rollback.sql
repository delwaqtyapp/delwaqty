-- 731 rollback: drop the clear-image RPC. Nothing else in 731 writes
-- state (no tables, no triggers), so dropping the function fully reverts it.
DROP FUNCTION IF EXISTS public.clear_my_storefront_image(text);
NOTIFY pgrst, 'reload schema';
