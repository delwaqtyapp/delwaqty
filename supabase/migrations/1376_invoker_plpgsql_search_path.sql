-- 1376: pin search_path on the plpgsql functions in public that run with a
-- mutable one (Supabase advisor function_search_path_mutable).
--
-- 550 pinned every SECURITY DEFINER function. These are SECURITY INVOKER
-- trigger guards and helpers, so a caller-controlled search_path decides which
-- objects their unqualified names resolve to. Pinning it to public, pg_temp
-- (the 550 convention) makes resolution fixed. ALTER FUNCTION only: bodies,
-- owners, grants and signatures are unchanged.
--
-- Scope, measured on 2026-12-13 with
--   SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
--    JOIN pg_language l ON l.oid = p.prolang
--   WHERE n.nspname = 'public' AND p.proconfig IS NULL AND l.lanname = 'plpgsql'
-- intersected with the advisor list on production (25 plpgsql) and staging.
-- None of the 25 calls an unqualified extension function (pg_trgm, postgis);
-- the schemas they name are auth only, always qualified.
--
-- Out of scope on purpose: the LANGUAGE sql functions the advisor also lists
-- (_order_is_live, _pos_stock_sellable, _pos_stock_totals, driver_distance_km,
-- cashier_normalize_text, search_intent_category, ...). A SET clause stops the
-- planner from inlining a SQL function, and several of them sit inside WHERE
-- clauses of distance and stock queries. Pinning them is a performance
-- decision, not a hardening one, and needs a measurement first.
--
-- Presence check: staging and production do not carry the same set of functions
-- (staging is behind production), so a function absent on a target is skipped
-- (to_regprocedure returns NULL; ALTER FUNCTION has no IF EXISTS form).

DO $$
DECLARE
  v_sig text;
  v_fn  regprocedure;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public._lookup_caller_ip()',
    'public._pos_stock_batch_for_increment(uuid)',
    'public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint)',
    'public._pos_stock_move_place(bigint, numeric, text, text, text)',
    'public._pos_stock_raise(uuid, numeric, text, text, bigint, text, text, boolean)',
    'public._pos_stock_write_totals(uuid)',
    'public._wallet_ledger_guard()',
    'public._wallet_transactions_append_only()',
    'public.complaints_guard_admin_fields()',
    'public.driver_set_online(uuid, boolean, double precision, double precision)',
    'public.freeze_review_identity()',
    'public.freeze_service_review_identity()',
    'public.haversine_km(double precision, double precision, double precision, double precision)',
    'public.normalize_arabic(text)',
    'public.orders_guard_sensitive()',
    'public.products_delete_guard()',
    'public.products_stock_accounting()',
    'public.products_stock_derived_columns()',
    'public.products_withdrawn_switch()',
    'public.rides_guard_client_writes()',
    'public.service_bookings_guard_client_writes()',
    'public.sync_driver_online_from_status()',
    'public.update_payment_transactions_updated_at()',
    'public.update_updated_at_column()',
    'public.validate_promo(text, uuid, double precision)'
  ] LOOP
    v_fn := to_regprocedure(v_sig);
    IF v_fn IS NOT NULL THEN
      EXECUTE format('ALTER FUNCTION %s SET search_path = public, pg_temp', v_fn);
    END IF;
  END LOOP;
END $$;
