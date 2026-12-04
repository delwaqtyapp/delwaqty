-- 712: the merchant can see and change the auto-accept setting (R4-M11).
--
-- The gap (verified live 2026-12-04): restaurant_settings exists and
-- create_order (526) already honours auto_accept_orders for cash orders,
-- but no row is ever created and there is no merchant RPC or UI — the
-- merchant does not know whether his order auto-accepts or waits for
-- his tap.
--
-- Fix:
--   * One row per merchant: a dedupe (keep the most recently updated
--     row) plus a unique index on restaurant_settings(merchant_id), so
--     the upsert below can never create a second row.
--   * get_my_restaurant_settings() / set_my_restaurant_settings(p_...)
--     RPCs, owner-only, resolving the caller's merchant server-side
--     (resolve_my_merchant, as the storefront RPCs do). get answers
--     auto_accept_orders=false when no row exists yet — the same default
--     create_order sees. set upserts the single row.
-- Scope is deliberately the auto-accept flag only: the table's other
-- columns (reservations, dine-in, prep time...) are separate features
-- with no finding behind them; the RPCs and the page can grow to them
-- later. merchant_profiles.auto_accept_orders is a different column
-- that create_order does NOT read; it is left alone.
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/712_restaurant_settings_rollback.sql.

-- One row per merchant (keep the most recently updated one).
DELETE FROM public.restaurant_settings a USING public.restaurant_settings b
 WHERE a.merchant_id = b.merchant_id
   AND (COALESCE(b.updated_at, '-infinity'::timestamptz), b.id)
     > (COALESCE(a.updated_at, '-infinity'::timestamptz), a.id);

CREATE UNIQUE INDEX IF NOT EXISTS restaurant_settings_merchant_id_uidx
  ON public.restaurant_settings (merchant_id);

CREATE OR REPLACE FUNCTION public.get_my_restaurant_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_row public.restaurant_settings%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  v_merchant := public.resolve_my_merchant();
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  SELECT * INTO v_row FROM public.restaurant_settings WHERE merchant_id = v_merchant;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'auto_accept_orders', false);
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'auto_accept_orders', COALESCE(v_row.auto_accept_orders, false));
END;
$function$;
REVOKE ALL ON FUNCTION public.get_my_restaurant_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_restaurant_settings() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_my_restaurant_settings(p_auto_accept_orders boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  v_merchant := public.resolve_my_merchant();
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  IF p_auto_accept_orders IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_VALUE');
  END IF;
  INSERT INTO public.restaurant_settings (merchant_id, auto_accept_orders, updated_at)
    VALUES (v_merchant, p_auto_accept_orders, now())
    ON CONFLICT (merchant_id) DO UPDATE
      SET auto_accept_orders = EXCLUDED.auto_accept_orders, updated_at = now();
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'auto_accept_orders', p_auto_accept_orders);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_my_restaurant_settings(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_restaurant_settings(boolean) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
