-- Rollback for 905. Restores the PRE-905 ACL on the eight guards, i.e. the shape a
-- fresh build had before this migration: executable by anon and authenticated.
-- That is the state 905 exists to remove; this file is for emergency rollback only
-- and should never be applied to a database that is meant to match prod.
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction (psql
-- --single-transaction), and a COMMIT in the file would close it early.
DO $r$
DECLARE
  v_fn text;
  v_fns text[] := ARRAY[
    'orders_guard_sensitive','rides_guard_client_writes','service_bookings_guard_client_writes',
    'reservations_guard_customer_updates','freeze_review_identity','freeze_service_review_identity',
    'complaints_guard_admin_fields','guard_vehicle_verification'
  ];
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I() TO anon, authenticated', v_fn);
  END LOOP;
  RAISE NOTICE '905 rollback: eight guard functions are client-executable again';
END $r$;
