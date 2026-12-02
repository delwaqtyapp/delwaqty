-- 591: legacy order-level complete_delivery is not callable by app roles; driver_earnings has no app writes.
BEGIN;
DO $$ BEGIN
  -- 616: legacy complete_delivery(uuid) is dropped entirely (was service_role-only since 591)
  ASSERT to_regprocedure('public.complete_delivery(uuid)') IS NULL, '616: legacy complete_delivery(uuid) still exists';
  ASSERT has_function_privilege('authenticated','public.complete_delivery(uuid,uuid,text,numeric,text)','EXECUTE'), '591: the app overload lost EXECUTE';
  ASSERT has_function_privilege('authenticated','public.complete_delivery_no_code(uuid,uuid,text,text,numeric)','EXECUTE'), '591: no-code completion lost EXECUTE';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','INSERT'), '591: authenticated can insert driver_earnings';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','UPDATE'), '591: authenticated can update driver_earnings';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','DELETE'), '591: authenticated can delete driver_earnings';
  ASSERT NOT has_table_privilege('anon','public.driver_earnings','UPDATE'), '591: anon can update driver_earnings';
  ASSERT has_table_privilege('authenticated','public.driver_earnings','SELECT'), '591: drivers lost read of their earnings';
END $$;
ROLLBACK;
