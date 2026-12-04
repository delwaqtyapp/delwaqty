-- Rollback for 711: drop the merchant-status RPC. The admin app's
-- updateMerchantStatus call goes back to the direct table update (and
-- ADM-004 returns: 403 RLS for region-less shops). The Dart patch must
-- be reverted in the same PR. No BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.admin_set_merchant_status(uuid, text, text);
