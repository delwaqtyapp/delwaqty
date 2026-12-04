-- 712 rollback: drop the RPCs and the unique index. Rows already written
-- stay (dropping them would destroy merchants' chosen settings).
DROP FUNCTION IF EXISTS public.set_my_restaurant_settings(boolean);
DROP FUNCTION IF EXISTS public.get_my_restaurant_settings();
DROP INDEX IF EXISTS public.restaurant_settings_merchant_id_uidx;
NOTIFY pgrst, 'reload schema';
