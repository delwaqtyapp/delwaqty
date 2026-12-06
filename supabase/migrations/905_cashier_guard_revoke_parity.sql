-- 905: a database freshly built from this chain matches prod on the guard functions' ACLs.
--
-- WHY THIS EXISTS (measured, not reasoned):
-- The Supabase CLI applies a migration only when its filename matches
-- <timestamp>_name.sql and SILENTLY SKIPS the rest. Two files in this directory do
-- not match: 424a_hardening_acl_and_helpers.sql and 424b_prod_backports.sql. Prod
-- and staging both carry registry rows for them, so they ran there; a database
-- built by the CLI from the chain never runs them.
--
-- 424a is the file that revokes EXECUTE on the trigger guard functions. On a fresh
-- build, 000_baseline.sql's dump text grants those functions to anon and
-- authenticated explicitly, and nothing takes that back, so eight guards come up
-- client-callable where prod has {postgres, service_role} only.
--
-- Measured on a fresh build (PR #808 probe) vs prod (read-only, project
-- bttnlkmwhorjamzemwda):
--   eight guards  fresh {postgres,service_role,anon,authenticated}  prod {postgres,service_role}   DIFFERS
--   service_providers_guard_sensitive_fields  both {postgres,service_role}                          same
--   pos_sales index pos_sales_merchant_idempotency_uq present, constraint absent  both             same
--   confirm_cash_collection 9bba5a7f / rate_ride 4c167fe1 / provider_set_working_hours 23fb4da4 /
--   pos_create_sale 2b17771e - fresh build md5s equal prod's                                      same
--   pharmacy_import_drug - absent on both                                                        same
--
-- Read the direction of this fix before reading it as tightening prod: prod is
-- already correct and this changes nothing there. Until 905 applies, anyone who
-- builds a database from this repo gets one where anon and authenticated can
-- execute eight sensitive functions, and prod does not - the repo is more
-- dangerous than the deployment. 905 closes that gap on the repo side only.
--
-- So the whole difference a fresh build has is these eight ACLs. Everything 424b
-- would have done is already reached by the chain: 400 gives pos_sales the
-- per-merchant unique index, and 692/693 give pos_create_sale its current body.
--
-- Idempotent: REVOKE and GRANT are. Re-runnable on any database.
-- No top-level transaction control: the migration runner owns the transaction
-- (tool/migration_txn_lint.sh enforces this).
DO $m$
DECLARE
  v_fn text;
  v_fns text[] := ARRAY[
    'orders_guard_sensitive',
    'rides_guard_client_writes',
    'service_bookings_guard_client_writes',
    'reservations_guard_customer_updates',
    'freeze_review_identity',
    'freeze_service_review_identity',
    'complaints_guard_admin_fields',
    'guard_vehicle_verification'
  ];
  v_oid oid;
  v_bad text := '';
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    SELECT p.oid INTO v_oid
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_oid IS NULL THEN
      RAISE EXCEPTION '905: guard function public.% is missing', v_fn;
    END IF;
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I() FROM PUBLIC, anon, authenticated', v_fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I() TO service_role', v_fn);
  END LOOP;

  -- postcheck: the fresh-build shape must now be prod's shape.
  FOR v_fn IN SELECT unnest(v_fns) LOOP
    IF has_function_privilege('anon', format('public.%I()', v_fn), 'EXECUTE')
       OR has_function_privilege('authenticated', format('public.%I()', v_fn), 'EXECUTE') THEN
      v_bad := v_bad || v_fn || ' ';
    END IF;
    IF NOT has_function_privilege('service_role', format('public.%I()', v_fn), 'EXECUTE') THEN
      v_bad := v_bad || v_fn || '(lost service_role) ';
    END IF;
  END LOOP;
  IF v_bad <> '' THEN
    RAISE EXCEPTION '905 postcheck: guard ACLs still differ from prod: %', v_bad;
  END IF;
  RAISE NOTICE '905: eight guard functions now carry prod''s ACL (postgres, service_role)';
END $m$;

NOTIFY pgrst, 'reload schema';
