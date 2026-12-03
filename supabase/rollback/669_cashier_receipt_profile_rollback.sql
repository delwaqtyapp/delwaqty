-- Rollback for 669 (receipt profile). Drops what 669 created, in reverse order.
-- The private bucket cashier-receipts is deliberately LEFT IN PLACE: prod refuses
-- DELETE on storage.buckets (42501, storage.protect_delete), and re-applying 669 is
-- idempotent (ON CONFLICT DO UPDATE), so an empty bucket costs nothing and this file
-- never aborts half way.
-- DISPOSABLE-DATABASE-ONLY: run against the database the migration was applied to.

DROP FUNCTION IF EXISTS public.cashier_receipt_settings_set(uuid, boolean);
DROP FUNCTION IF EXISTS public.cashier_receipt_set_instapay_qr(uuid, text);
DROP FUNCTION IF EXISTS public.cashier_receipt_profile(uuid, uuid, text);
DROP TABLE IF EXISTS public.cashier_receipt_settings;

DROP POLICY IF EXISTS cashier_receipts_read_shop ON storage.objects;
DROP POLICY IF EXISTS cashier_receipts_delete_owner ON storage.objects;
DROP POLICY IF EXISTS cashier_receipts_update_owner ON storage.objects;
DROP POLICY IF EXISTS cashier_receipts_write_owner ON storage.objects;
DROP FUNCTION IF EXISTS public._is_cashier_staff_of(uuid);
