-- pgTAP: after 1376, every function it names that exists on this database has
-- search_path pinned to public, pg_temp, and still has no SECURITY DEFINER flag
-- (1376 changes configuration only). Asserts catalog configuration, not source text.
BEGIN;
SELECT plan(3);

CREATE TEMP TABLE t1376(sig text) ON COMMIT DROP;
INSERT INTO t1376(sig) VALUES
  ('public._lookup_caller_ip()'),
  ('public._pos_stock_batch_for_increment(uuid)'),
  ('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint)'),
  ('public._pos_stock_move_place(bigint, numeric, text, text, text)'),
  ('public._pos_stock_raise(uuid, numeric, text, text, bigint, text, text, boolean)'),
  ('public._pos_stock_write_totals(uuid)'),
  ('public._wallet_ledger_guard()'),
  ('public._wallet_transactions_append_only()'),
  ('public.complaints_guard_admin_fields()'),
  ('public.driver_set_online(uuid, boolean, double precision, double precision)'),
  ('public.freeze_review_identity()'),
  ('public.freeze_service_review_identity()'),
  ('public.haversine_km(double precision, double precision, double precision, double precision)'),
  ('public.normalize_arabic(text)'),
  ('public.orders_guard_sensitive()'),
  ('public.products_delete_guard()'),
  ('public.products_stock_accounting()'),
  ('public.products_stock_derived_columns()'),
  ('public.products_withdrawn_switch()'),
  ('public.rides_guard_client_writes()'),
  ('public.service_bookings_guard_client_writes()'),
  ('public.sync_driver_online_from_status()'),
  ('public.update_payment_transactions_updated_at()'),
  ('public.update_updated_at_column()'),
  ('public.validate_promo(text, uuid, double precision)');

SELECT is(
  (SELECT count(*)::int FROM t1376 t WHERE to_regprocedure(t.sig) IS NOT NULL),
  25,
  '1376: all 25 listed functions exist, so the checks below are not empty'
);

SELECT is(
  (SELECT count(*)::int FROM t1376 t
     JOIN pg_proc p ON p.oid = to_regprocedure(t.sig)
    WHERE NOT ('search_path=public, pg_temp' = ANY (coalesce(p.proconfig, '{}')))),
  0,
  '1376: every listed function present has search_path = public, pg_temp'
);

SELECT is(
  (SELECT count(*)::int FROM t1376 t
     JOIN pg_proc p ON p.oid = to_regprocedure(t.sig)
    WHERE p.prosecdef),
  0,
  '1376: no listed function became SECURITY DEFINER'
);

SELECT * FROM finish();
ROLLBACK;
