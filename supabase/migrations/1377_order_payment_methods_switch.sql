-- 1377: a platform switch for which payment methods an order may be created with.
--
-- Founder decision, 2026-12-13: launch is cash on delivery only. InstaPay,
-- Vodafone Cash, the wallet and cards stay in the code, switched off, and are
-- turned on later once company papers are ready.
--
-- Before this, the cash-only launch was enforced by the customer app alone
-- (checkout offers a single cash tile). create_order still accepts
-- cash, card, wallet, instapay and vodafone_cash from any API client, refuses
-- only card, and never reads platform_settings.direct_payment_live. Production
-- on 2026-12-13 held one instapay and one vodafone_cash order.
--
-- The switch: platform_settings.order_payment_methods text[].
--   NULL           no restriction; behaviour exactly as before this migration.
--   '{cash}'       only cash orders may be created (the launch setting).
--   '{cash,instapay,...}'  turn methods on later, one UPDATE, no deploy.
-- The column defaults to NULL so a fresh database and every existing test
-- behave as before; the launch value is set on the live project as a separate,
-- approved data change, not by this file.
--
-- Enforcement is a BEFORE INSERT / UPDATE OF payment_method trigger on orders,
-- so it holds for create_order and for any other writer, without touching the
-- create_order body (several open PRs edit it). The trigger function is
-- SECURITY DEFINER because it fires as the inserting client role, which holds
-- no EXECUTE on the helper and no read on platform_settings' private columns.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS order_payment_methods text[]
    CHECK (order_payment_methods IS NULL
           OR (cardinality(order_payment_methods) > 0 AND order_payment_methods <@ ARRAY['cash','card','wallet','instapay','vodafone_cash']::text[]));

COMMENT ON COLUMN public.platform_settings.order_payment_methods IS
  'Payment methods a customer order (public.orders) may use. NULL = no restriction. Launch value: {cash}. '
  'Scope is customer orders only: merchant/captain wallet top-ups (topup_requests, wallet_funding_requests), '
  'cashier licence purchases and POS sales live in other tables and are never checked against this list.';

CREATE OR REPLACE FUNCTION public._order_payment_method_enabled(p_method text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(
    (SELECT ps.order_payment_methods IS NULL OR p_method = ANY (ps.order_payment_methods)
       FROM public.platform_settings ps WHERE ps.id = 'default'),
    true);
$$;

REVOKE ALL ON FUNCTION public._order_payment_method_enabled(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._orders_payment_method_switch()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.payment_method IS NOT DISTINCT FROM OLD.payment_method THEN
    RETURN NEW;
  END IF;
  IF NOT public._order_payment_method_enabled(NEW.payment_method) THEN
    RAISE EXCEPTION 'PAYMENT_METHOD_NOT_ENABLED'
      USING DETAIL = format('payment method %s is switched off', NEW.payment_method),
            HINT = 'platform_settings.order_payment_methods';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public._orders_payment_method_switch() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_payment_method_switch ON public.orders;
CREATE TRIGGER orders_payment_method_switch
  BEFORE INSERT OR UPDATE OF payment_method ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_payment_method_switch();
