-- Rollback for 528. Drops the direct-payment overlay. Orders whose delivery fee and total were
-- changed by an accepted quote keep the new values (they are the agreed amounts). Dropping the
-- tables discards payment states and the audit trail; export first if any order is in flight.
DROP TRIGGER IF EXISTS order_payments_one_flow ON public.order_payments;
DROP FUNCTION IF EXISTS public._trg_order_payments_one_flow();
DROP TRIGGER IF EXISTS direct_after_order_cancelled ON public.orders;
DROP TRIGGER IF EXISTS direct_settings_guard ON public.platform_settings;
DROP TRIGGER IF EXISTS direct_events_append_only ON public.direct_payment_events;
DROP FUNCTION IF EXISTS public._trg_direct_order_cancelled();
DROP FUNCTION IF EXISTS public._trg_direct_settings_guard();
DROP FUNCTION IF EXISTS public._trg_direct_events_append_only();
DROP FUNCTION IF EXISTS public._direct_resolve_merchant(uuid);
DROP FUNCTION IF EXISTS public.owner_set_direct_payment_live(boolean);
DROP FUNCTION IF EXISTS public.get_direct_payment(uuid);
DROP FUNCTION IF EXISTS public.owner_set_direct_payment_limits(numeric, numeric, integer, integer);
DROP FUNCTION IF EXISTS public.owner_resolve_direct_dispute(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_report_payment_not_received(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_confirm_payment_received(uuid);
DROP FUNCTION IF EXISTS public.customer_mark_paid(uuid);
DROP FUNCTION IF EXISTS public.direct_payment_payee(uuid);
DROP FUNCTION IF EXISTS public.customer_respond_delivery_total(uuid, boolean);
DROP FUNCTION IF EXISTS public.driver_respond_delivery_fee(uuid, boolean);
DROP FUNCTION IF EXISTS public.merchant_propose_delivery_fee(uuid, numeric);
DROP FUNCTION IF EXISTS public.start_direct_payment(uuid, uuid);
DROP FUNCTION IF EXISTS public.merchant_list_payment_methods(uuid);
DROP FUNCTION IF EXISTS public.merchant_set_direct_enabled(boolean, uuid);
DROP FUNCTION IF EXISTS public.merchant_remove_payment_method(uuid);
DROP FUNCTION IF EXISTS public.merchant_set_payment_method(text, text, text, uuid);
DROP FUNCTION IF EXISTS public._direct_log(uuid, uuid, text, jsonb);
DROP TABLE IF EXISTS public.direct_payment_events;
DROP TABLE IF EXISTS public.order_delivery_quotes;
DROP TABLE IF EXISTS public.order_direct_payments;
DROP TABLE IF EXISTS public.merchant_payment_settings;
DROP TABLE IF EXISTS public.merchant_payment_methods;
ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS direct_fee_min, DROP COLUMN IF EXISTS direct_fee_max,
  DROP COLUMN IF EXISTS direct_payment_live, DROP COLUMN IF EXISTS direct_confirm_minutes, DROP COLUMN IF EXISTS direct_quote_ttl_minutes;
