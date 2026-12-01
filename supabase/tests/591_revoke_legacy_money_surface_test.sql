-- 591: legacy order-level complete_delivery is not callable by app roles; driver_earnings has no app writes.
BEGIN;
DO $$ BEGIN
  ASSERT NOT has_function_privilege('authenticated','public.complete_delivery(uuid)','EXECUTE'), '591: authenticated can still run complete_delivery(uuid)';
  ASSERT NOT has_function_privilege('anon','public.complete_delivery(uuid)','EXECUTE'), '591: anon can run complete_delivery(uuid)';
  ASSERT has_function_privilege('service_role','public.complete_delivery(uuid)','EXECUTE'), '591: service_role lost complete_delivery(uuid)';
  ASSERT has_function_privilege('authenticated','public.complete_delivery(uuid,uuid,text,numeric,text)','EXECUTE'), '591: the app overload lost EXECUTE';
  ASSERT has_function_privilege('authenticated','public.complete_delivery_no_code(uuid,uuid,text,text,numeric)','EXECUTE'), '591: no-code completion lost EXECUTE';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','INSERT'), '591: authenticated can insert driver_earnings';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','UPDATE'), '591: authenticated can update driver_earnings';
  ASSERT NOT has_table_privilege('authenticated','public.driver_earnings','DELETE'), '591: authenticated can delete driver_earnings';
  ASSERT NOT has_table_privilege('anon','public.driver_earnings','UPDATE'), '591: anon can update driver_earnings';
  ASSERT has_table_privilege('authenticated','public.driver_earnings','SELECT'), '591: drivers lost read of their earnings';
END $$;
ROLLBACK;
