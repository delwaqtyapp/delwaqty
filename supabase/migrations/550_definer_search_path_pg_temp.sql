-- 550: search_path hardening, pg_temp last, for the 51 SECURITY DEFINER functions in public
-- that still had search_path=public (50) or pg_catalog (rls_auto_enable) without pg_temp.
-- ALTER FUNCTION only: bodies, owners, grants and signatures are unchanged.
-- (platform_operational_alerts was fixed by 549; the 548 radar functions already end in pg_temp.)
-- Invoker trigger/helpers and extension-owned PostGIS functions are out of scope.
-- Pre-image md5 of pg_get_functiondef per function (before this migration):
--   6ca09bc056379ddf6b6d47eef581860f _driver_delay_redispatch(uuid,text,text)
--   531924418b20c3b27e3e41dbca184bfe _finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)
--   8b9a6ca9358b433de1257057c14b8e69 _lift_expired_member_sanctions()
--   1d830b7221696f6000eace595e4d7a96 _lookup_rate_allow(text,integer)
--   7859e17d414ad23151477ebb2214433a _notification_audience_for(text,text,jsonb,uuid)
--   77db03753e09183f463ac8eab042c88b _notifications_set_audience()
--   fcc3809b7a95853ff655ce7f3e454d9f _settlement_escalation_sweep()
--   87a2b2d7c62e05fcedf50079dd609264 _wallet_credit(uuid,numeric,text,text,uuid)
--   de3790280991d16b46d530666f87f090 add_order_items(uuid,jsonb)
--   6ddbbecc1f1163020a69aefc0f1b1cb2 admin_client_priced_ratio(timestamp with time zone)
--   f25c9e3506277d3b88ac6af5763dd8c4 admin_delete_chat(uuid)
--   9ce17bc41d1fdad5b30e181b16658591 admin_insurance_mismatches(timestamp with time zone)
--   2ce0ef1c23495af67ae97fb5d4778561 admin_purge_expired_chats()
--   efb6a81bfa4bf2fb9e11de6b0e3235a5 cancel_order(uuid,text)
--   76058005b38635cac5933f0abed3f637 chat_room_origin()
--   5aa022bd6350a2d41007ff28f5855c41 chat_set_call_status(uuid,text,uuid,text)
--   c61cd6c956a125bdcfe8dfd86a434648 count_table_rows(text)
--   2c9f956b605903a89b934d295af6cba1 create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)
--   601dd06863a8c65eda94138d03d56f5a deactivate_device_tokens(text,text)
--   d06796cca5afbd87d7b29ceca1309942 decide_appeal(uuid,boolean,text)
--   86bcb45ac2475cc932319fa0ec758d70 deliveries_view_update()
--   f8fa619550361825d42ba97497ffe6bc get_live_share_by_token(text)
--   739ab9dba49fc69d457d428543b80c9b get_my_provider_profile()
--   c9bb642f0ebfdd47a862842da8692266 log_admin_action(text,text,text,jsonb,jsonb,text,text)
--   30d69388e272852df8d90163ab2683ea lookup_email_by_phone(text)
--   76ca9066f15cd46bac2009ae6de218b7 lookup_email_by_username(text)
--   1b02608ade892bc6f77794fb35f71036 merchant_dispatch_order_driver(uuid)
--   34eee6b45ebbda181f1031828aa873b8 merchant_reject_order(uuid,text)
--   aee921d4c02e628e8c5eab7f086f4467 notify_driver_delivery_assigned()
--   4584ebf83f77bd34b709b9ac0bb22592 platform_commission_summary(timestamp with time zone,timestamp with time zone)
--   f1c9a1b4b7a3fdf2c016d1e8a623dda9 platform_complaint_summary(timestamp with time zone,timestamp with time zone)
--   000ed1cce0d9112545a69cf9db047cc4 platform_delivery_intelligence(timestamp with time zone,timestamp with time zone)
--   829001068070cadbd9bcf847266698ed platform_merchant_intelligence(timestamp with time zone,timestamp with time zone)
--   0542ac0e5eb722b47b7c37cf002b7c7f platform_orders_timeseries(timestamp with time zone,timestamp with time zone)
--   52cfcb21e132bec5e765ed31a45e4307 platform_provider_intelligence(timestamp with time zone,timestamp with time zone)
--   7439415ced6ada8181f6e925bcd9a1b3 platform_rides_timeseries(timestamp with time zone,timestamp with time zone)
--   49f9e7f733c2a3a31525f74fa8f98727 platform_service_performance(timestamp with time zone,timestamp with time zone)
--   1b0c575cde34718c546cc0c4a52c6c89 platform_transaction_ledger(timestamp with time zone,timestamp with time zone,text,uuid,text,integer,integer)
--   0ce1d4efa829853d616799c8f90c819e platform_wallet_intelligence(timestamp with time zone,timestamp with time zone)
--   9873208de0a4553563abcf7dc8e4f5cb redispatch_delayed_order(uuid,text)
--   e14423240d3b85c56266c361876798a0 register_device_token(text,text,text,text,text)
--   28177e3dc5647264f31bcfc244b9628e report_delivery_refusal(uuid,text)
--   b5d07081e56c2245dd3a766ce019b8a8 report_driver_delay(uuid,text)
--   63b606070191d3a3db17cc8e55b6bf47 request_whatsapp_otp(text,text)
--   6998ea6b4c2480f5d2e34b5dcf3f8d36 rls_auto_enable()
--   d8cd8ce61e978a3c3872ad4e422d479a set_admin_availability(boolean,text)
--   8bac042b9aa34e24881cbbbf173dbf19 submit_appeal(uuid,text)
--   6c0d930bcdabd574d09106cab3d13ff1 submit_merchant_reply(uuid,text)
--   8ad7f4ca5a395133300bf421630dca09 verify_whatsapp_otp(text,text)
--   aacfc739c06602d360b5819c3715dad9 wallet_refund(uuid,numeric,text,text,uuid)
--   fc3661eced05fbbf6ddd9dccfb37cf22 whatsapp_otp_status(text,text,uuid)

ALTER FUNCTION _driver_delay_redispatch(uuid,text,text) SET search_path = public, pg_temp;
ALTER FUNCTION _finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text) SET search_path = public, pg_temp;
ALTER FUNCTION _lift_expired_member_sanctions() SET search_path = public, pg_temp;
ALTER FUNCTION _lookup_rate_allow(text,integer) SET search_path = public, pg_temp;
ALTER FUNCTION _notification_audience_for(text,text,jsonb,uuid) SET search_path = public, pg_temp;
ALTER FUNCTION _notifications_set_audience() SET search_path = public, pg_temp;
ALTER FUNCTION _settlement_escalation_sweep() SET search_path = public, pg_temp;
ALTER FUNCTION _wallet_credit(uuid,numeric,text,text,uuid) SET search_path = public, pg_temp;
ALTER FUNCTION add_order_items(uuid,jsonb) SET search_path = public, pg_temp;
ALTER FUNCTION admin_client_priced_ratio(timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION admin_delete_chat(uuid) SET search_path = public, pg_temp;
ALTER FUNCTION admin_insurance_mismatches(timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION admin_purge_expired_chats() SET search_path = public, pg_temp;
ALTER FUNCTION cancel_order(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION chat_room_origin() SET search_path = public, pg_temp;
ALTER FUNCTION chat_set_call_status(uuid,text,uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION count_table_rows(text) SET search_path = public, pg_temp;
ALTER FUNCTION create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text) SET search_path = public, pg_temp;
ALTER FUNCTION deactivate_device_tokens(text,text) SET search_path = public, pg_temp;
ALTER FUNCTION decide_appeal(uuid,boolean,text) SET search_path = public, pg_temp;
ALTER FUNCTION deliveries_view_update() SET search_path = public, pg_temp;
ALTER FUNCTION get_live_share_by_token(text) SET search_path = public, pg_temp;
ALTER FUNCTION get_my_provider_profile() SET search_path = public, pg_temp;
ALTER FUNCTION log_admin_action(text,text,text,jsonb,jsonb,text,text) SET search_path = public, pg_temp;
ALTER FUNCTION lookup_email_by_phone(text) SET search_path = public, pg_temp;
ALTER FUNCTION lookup_email_by_username(text) SET search_path = public, pg_temp;
ALTER FUNCTION merchant_dispatch_order_driver(uuid) SET search_path = public, pg_temp;
ALTER FUNCTION merchant_reject_order(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION notify_driver_delivery_assigned() SET search_path = public, pg_temp;
ALTER FUNCTION platform_commission_summary(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_complaint_summary(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_delivery_intelligence(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_merchant_intelligence(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_orders_timeseries(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_provider_intelligence(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_rides_timeseries(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_service_performance(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION platform_transaction_ledger(timestamp with time zone,timestamp with time zone,text,uuid,text,integer,integer) SET search_path = public, pg_temp;
ALTER FUNCTION platform_wallet_intelligence(timestamp with time zone,timestamp with time zone) SET search_path = public, pg_temp;
ALTER FUNCTION redispatch_delayed_order(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION register_device_token(text,text,text,text,text) SET search_path = public, pg_temp;
ALTER FUNCTION report_delivery_refusal(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION report_driver_delay(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION request_whatsapp_otp(text,text) SET search_path = public, pg_temp;
ALTER FUNCTION rls_auto_enable() SET search_path = pg_catalog, pg_temp;
ALTER FUNCTION set_admin_availability(boolean,text) SET search_path = public, pg_temp;
ALTER FUNCTION submit_appeal(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION submit_merchant_reply(uuid,text) SET search_path = public, pg_temp;
ALTER FUNCTION verify_whatsapp_otp(text,text) SET search_path = public, pg_temp;
ALTER FUNCTION wallet_refund(uuid,numeric,text,text,uuid) SET search_path = public, pg_temp;
ALTER FUNCTION whatsapp_otp_status(text,text,uuid) SET search_path = public, pg_temp;

-- Guard: no SECURITY DEFINER function in public (extension-owned excluded) may lack a
-- search_path that ends in pg_temp. Fails the batch if one does.
DO $guard$
DECLARE bad text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO bad
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.prosecdef
     AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
     AND NOT EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%pg_temp');
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'SECURITY DEFINER without pg_temp-last search_path: %', bad;
  END IF;
END
$guard$;
