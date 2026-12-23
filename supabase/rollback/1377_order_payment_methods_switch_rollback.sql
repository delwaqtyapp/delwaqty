-- 1377 rollback: remove the payment-method switch. Orders may again be created
-- with any method create_order accepts. The column and its value are dropped.
DROP TRIGGER IF EXISTS orders_payment_method_switch ON public.orders;
DROP FUNCTION IF EXISTS public._orders_payment_method_switch();
DROP FUNCTION IF EXISTS public._order_payment_method_enabled(text);
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS order_payment_methods;
