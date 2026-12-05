-- Rollback for 813_admin_order_recovery.sql
DROP FUNCTION IF EXISTS public.admin_order_delivery_offers(uuid);
DROP FUNCTION IF EXISTS public.admin_reassign_order_delivery(uuid, uuid, text);
DROP FUNCTION IF EXISTS public.admin_force_cancel_order(uuid, text);
DROP FUNCTION IF EXISTS public.admin_order_detail(uuid);
DROP FUNCTION IF EXISTS public.admin_order_list(text, timestamptz, timestamptz, uuid, uuid, uuid, text, integer, integer);
