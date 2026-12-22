-- Rollback for 924: put back the thirteen duplicate indexes.
--
-- Read this before running it. This file restores waste on purpose: every index
-- it recreates is an exact duplicate of another index on the same table, differing
-- only in name, and each one is written on every insert and update for no query.
-- It exists so 924 can be undone exactly, not because the duplicates were wanted.
--
-- It refuses in three cases, because a rollback that recreates an index into a
-- database that has moved on is how a second, different duplicate gets made:
--   * the covering index is gone - the duplicate only made sense beside it, and
--     recreating it would leave the table with one index where it now has none;
--   * an index of that name exists with a different definition - the name has
--     been reused, and this file will not overwrite or drop it;
--   * the table itself is gone.
-- If the index already exists with the pinned definition, it is skipped, so the
-- file can be re-run after an interruption.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction.
--
-- Postcheck at the end: all thirteen are present, and each one's definition
-- matches the one 924 dropped, with the name stripped out of the comparison.

DO $rb924$
DECLARE
  v_pairs text[][] := ARRAY[
    ['idx_coupons_code','coupons_code_key'],
    ['idx_drivers_user','drivers_user_id_key'],
    ['financial_receiving_accounts_method_idx','financial_receiving_accounts_method_key'],
    ['idx_live_share_token','live_share_sessions_share_token_key'],
    ['member_events_user_created_idx','idx_member_events_member_created'],
    ['product_images_product_idx','product_images_product_sort_uq'],
    ['idx_product_inventory_product','product_inventory_product_id_key'],
    ['idx_products_category_id','idx_products_category'],
    ['idx_rides_rider_id','idx_rides_rider'],
    ['idx_rides_status_type','idx_rides_status_service'],
    ['idx_service_bookings_provider_id','idx_service_bookings_provider'],
    ['idx_service_bookings_user_id','idx_service_bookings_user'],
    ['idx_wallets_user','wallets_user_id_key']
  ];
  v_defs text[] := ARRAY[
    'CREATE INDEX idx_coupons_code ON public.coupons USING btree (code)',
    'CREATE INDEX idx_drivers_user ON public.drivers USING btree (user_id)',
    'CREATE INDEX financial_receiving_accounts_method_idx ON public.financial_receiving_accounts USING btree (method)',
    'CREATE INDEX idx_live_share_token ON public.live_share_sessions USING btree (share_token)',
    'CREATE INDEX member_events_user_created_idx ON public.member_events USING btree (user_id, created_at DESC)',
    'CREATE INDEX product_images_product_idx ON public.product_images USING btree (product_id, sort_order)',
    'CREATE INDEX idx_product_inventory_product ON public.product_inventory USING btree (product_id)',
    'CREATE INDEX idx_products_category_id ON public.products USING btree (category)',
    'CREATE INDEX idx_rides_rider_id ON public.rides USING btree (rider_id)',
    'CREATE INDEX idx_rides_status_type ON public.rides USING btree (status, service_type)',
    'CREATE INDEX idx_service_bookings_provider_id ON public.service_bookings USING btree (provider_id)',
    'CREATE INDEX idx_service_bookings_user_id ON public.service_bookings USING btree (user_id)',
    'CREATE INDEX idx_wallets_user ON public.wallets USING btree (user_id)'
  ];
  i int;
  v_name text;
  v_keep text;
  v_oid oid;
  v_shape text;
  v_made int := 0;
  v_skipped int := 0;
BEGIN
  FOR i IN 1..array_length(v_pairs, 1) LOOP
    v_name := v_pairs[i][1];
    v_keep := v_pairs[i][2];
    IF to_regclass('public.' || v_keep) IS NULL THEN
      RAISE EXCEPTION '924 rollback refused: % is gone, so % would not be a duplicate of anything', v_keep, v_name;
    END IF;
    v_oid := to_regclass('public.' || v_name);
    IF v_oid IS NOT NULL THEN
      v_shape := lower(btrim(regexp_replace(pg_get_indexdef(v_oid), '^CREATE (UNIQUE )?INDEX \S+ ON ', '')));
      IF v_shape <> lower(btrim(regexp_replace(v_defs[i], '^CREATE (UNIQUE )?INDEX \S+ ON ', ''))) THEN
        RAISE EXCEPTION '924 rollback refused: % exists with a different definition (%); this file will not touch it', v_name, v_shape;
      END IF;
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;
    BEGIN
      EXECUTE v_defs[i];
      v_made := v_made + 1;
    EXCEPTION WHEN undefined_table THEN
      RAISE EXCEPTION '924 rollback refused: the table for % is gone', v_name;
    END;
  END LOOP;
  RAISE NOTICE '924 rollback: % index(es) recreated, % already present', v_made, v_skipped;
END $rb924$;

DO $rb924_check$
DECLARE
  v_pairs text[][] := ARRAY[
    ['idx_coupons_code','coupons_code_key'],
    ['idx_drivers_user','drivers_user_id_key'],
    ['financial_receiving_accounts_method_idx','financial_receiving_accounts_method_key'],
    ['idx_live_share_token','live_share_sessions_share_token_key'],
    ['member_events_user_created_idx','idx_member_events_member_created'],
    ['product_images_product_idx','product_images_product_sort_uq'],
    ['idx_product_inventory_product','product_inventory_product_id_key'],
    ['idx_products_category_id','idx_products_category'],
    ['idx_rides_rider_id','idx_rides_rider'],
    ['idx_rides_status_type','idx_rides_status_service'],
    ['idx_service_bookings_provider_id','idx_service_bookings_provider'],
    ['idx_service_bookings_user_id','idx_service_bookings_user'],
    ['idx_wallets_user','wallets_user_id_key']
  ];
  v_defs text[] := ARRAY[
    'CREATE INDEX idx_coupons_code ON public.coupons USING btree (code)',
    'CREATE INDEX idx_drivers_user ON public.drivers USING btree (user_id)',
    'CREATE INDEX financial_receiving_accounts_method_idx ON public.financial_receiving_accounts USING btree (method)',
    'CREATE INDEX idx_live_share_token ON public.live_share_sessions USING btree (share_token)',
    'CREATE INDEX member_events_user_created_idx ON public.member_events USING btree (user_id, created_at DESC)',
    'CREATE INDEX product_images_product_idx ON public.product_images USING btree (product_id, sort_order)',
    'CREATE INDEX idx_product_inventory_product ON public.product_inventory USING btree (product_id)',
    'CREATE INDEX idx_products_category_id ON public.products USING btree (category)',
    'CREATE INDEX idx_rides_rider_id ON public.rides USING btree (rider_id)',
    'CREATE INDEX idx_rides_status_type ON public.rides USING btree (status, service_type)',
    'CREATE INDEX idx_service_bookings_provider_id ON public.service_bookings USING btree (provider_id)',
    'CREATE INDEX idx_service_bookings_user_id ON public.service_bookings USING btree (user_id)',
    'CREATE INDEX idx_wallets_user ON public.wallets USING btree (user_id)'
  ];
  v_bad text[] := ARRAY[]::text[];
  i int;
  v_oid oid;
BEGIN
  FOR i IN 1..array_length(v_pairs, 1) LOOP
    v_oid := to_regclass('public.' || v_pairs[i][1]);
    IF v_oid IS NULL THEN
      v_bad := array_append(v_bad, v_pairs[i][1] || ' was not recreated');
    ELSIF lower(btrim(regexp_replace(pg_get_indexdef(v_oid), '^CREATE (UNIQUE )?INDEX \S+ ON ', '')))
          <> lower(btrim(regexp_replace(v_defs[i], '^CREATE (UNIQUE )?INDEX \S+ ON ', ''))) THEN
      v_bad := array_append(v_bad, v_pairs[i][1] || ' came back with a different definition');
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '924 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
  RAISE NOTICE '924 rollback postcheck: thirteen duplicate indexes are back, each matching the definition 924 dropped';
END $rb924_check$;
