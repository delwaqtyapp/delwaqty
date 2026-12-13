-- 1376 rollback: return the 25 plpgsql functions to a mutable search_path,
-- the state before 1376. ALTER FUNCTION only, nothing else changed.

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
      EXECUTE format('ALTER FUNCTION %s RESET search_path', v_fn);
    END IF;
  END LOOP;
END $$;
