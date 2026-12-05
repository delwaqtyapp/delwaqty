-- 842: assign_order_manual is gone, and the supported dispatch path is not.
-- A dropped function proves itself by name and by signature, so both are
-- asserted, and the neighbouring assign_support_chat is checked to still exist
-- so the test cannot pass on an empty catalog.
BEGIN;

DO $$
BEGIN
  ASSERT to_regprocedure('public.assign_order_manual(uuid,uuid,uuid,text)') IS NULL,
         '842: assign_order_manual(uuid,uuid,uuid,text) still exists';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                      WHERE n.nspname = 'public' AND p.proname = 'assign_order_manual'),
         '842: some overload of assign_order_manual still exists';
  ASSERT to_regprocedure('public.assign_support_chat(uuid,uuid)') IS NOT NULL,
         '842 control: the catalog lookup is not reading public functions';
  RAISE NOTICE '842 assign_order_manual dropped: all assertions passed';
END $$;

ROLLBACK;
