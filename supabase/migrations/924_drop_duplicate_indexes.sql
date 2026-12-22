-- 924: drop thirteen indexes that duplicate another index on the same table.
--
-- WHAT THIS IS
--   Thirteen indexes on prod (and the same thirteen on staging) are exact
--   duplicates of another index on their table: same columns in the same order,
--   same operator classes, same method, same predicate, differing only in name.
--   Every one is written on every insert and update of its table and answers no
--   query the other index does not answer. Twelve were born in 000_baseline and
--   one pair in 641_product_images.sql; none was introduced by a later
--   migration, so this is a defect the baseline dump carried in.
--
--   Seven of the thirteen are a hand-written index shadowing the index a UNIQUE
--   constraint already created (coupons_code_key and its six siblings). The
--   constraint's index is the one kept. A constraint's index is never dropped
--   here, and the guard refuses if it is asked to.
--
-- WHY IT IS WRITTEN THIS WAY
--   The duplicate is established by definition at run time, not by name. A name
--   is what produced this: someone wrote idx_products_category_id next to
--   idx_products_category and nothing noticed. So for each pair the file reads
--   both indexes out of the catalogue, strips the name from each definition, and
--   compares what is left. If the shapes differ, or if the covering index is
--   missing, or if the covering index is not valid, it raises and drops nothing:
--   an index dropped because it was assumed to be a duplicate, when it was the
--   only copy, is how a query loses its index in production.
--
--   It also refuses to drop a UNIQUE index in favour of a non-unique one. That
--   case cannot arise in this list - five of the thirteen are unique only in the
--   sense that they duplicate a unique constraint index, and the rest are plain
--   next to a plain - but the rule is here so a later edit to the pair list
--   cannot turn this file into something that quietly removes a constraint.
--
--   Re-running it is safe: a pair whose redundant index is already gone is
--   noticed and skipped, as long as the covering index is still there.
--
-- COST
--   Dropping an index takes ACCESS EXCLUSIVE on its table for the duration of
--   the transaction. Every table here is small (the largest, rides, holds 34
--   rows on prod today) and the migration is one transaction, so the window is
--   the apply time of thirteen DROP INDEX statements.
--
-- ORDER
--   This runs before the prefix-shadowed index list is acted on, because two of
--   those pairs are pairs in this file too, and dropping these changes that
--   measurement.

DO $idx924$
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
  i int;
  v_drop text;
  v_keep text;
  v_do oid;
  v_ko oid;
  v_dshape text;
  v_kshape text;
  v_dcon text;
  v_dropped int := 0;
  v_gone int := 0;
BEGIN
  FOR i IN 1..array_length(v_pairs, 1) LOOP
    v_drop := v_pairs[i][1];
    v_keep := v_pairs[i][2];
    v_do := to_regclass('public.' || v_drop);
    v_ko := to_regclass('public.' || v_keep);

    IF v_do IS NULL THEN
      IF v_ko IS NULL THEN
        RAISE EXCEPTION '924: neither % nor % exists here; refusing', v_drop, v_keep;
      END IF;
      v_gone := v_gone + 1;
      RAISE NOTICE '924: % is already gone, % still present', v_drop, v_keep;
      CONTINUE;
    END IF;

    IF v_ko IS NULL THEN
      RAISE EXCEPTION '924: % is not there to cover %; refusing to drop what may be the only copy', v_keep, v_drop;
    END IF;

    SELECT conname INTO v_dcon FROM pg_constraint WHERE conindid = v_do LIMIT 1;
    IF v_dcon IS NOT NULL THEN
      RAISE EXCEPTION '924: % is the index of constraint % and is never dropped here', v_drop, v_dcon;
    END IF;

    IF NOT (SELECT indisvalid AND indislive FROM pg_index WHERE indexrelid = v_ko) THEN
      RAISE EXCEPTION '924: the covering index % is not valid; refusing to drop %', v_keep, v_drop;
    END IF;

    v_dshape := lower(btrim(regexp_replace(pg_get_indexdef(v_do), '^CREATE (UNIQUE )?INDEX \S+ ON ', '')));
    v_kshape := lower(btrim(regexp_replace(pg_get_indexdef(v_ko), '^CREATE (UNIQUE )?INDEX \S+ ON ', '')));
    IF v_dshape <> v_kshape THEN
      RAISE EXCEPTION '924: % is not a duplicate of %: % vs %', v_drop, v_keep, v_dshape, v_kshape;
    END IF;

    IF pg_get_indexdef(v_do) LIKE 'CREATE UNIQUE INDEX%'
       AND pg_get_indexdef(v_ko) NOT LIKE 'CREATE UNIQUE INDEX%' THEN
      RAISE EXCEPTION '924: % is UNIQUE and % is not; refusing to drop a uniqueness guarantee', v_drop, v_keep;
    END IF;

    EXECUTE format('DROP INDEX public.%I', v_drop);
    v_dropped := v_dropped + 1;
  END LOOP;
  RAISE NOTICE '924: % duplicate index(es) dropped, % already gone', v_dropped, v_gone;
END $idx924$;

DO $idx924_check$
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
  v_tables text[] := ARRAY[
    'public.coupons','public.drivers','public.financial_receiving_accounts','public.live_share_sessions',
    'public.member_events','public.product_images','public.product_inventory','public.products',
    'public.rides','public.service_bookings','public.wallets'
  ];
  v_bad text[] := ARRAY[]::text[];
  i int;
BEGIN
  FOR i IN 1..array_length(v_pairs, 1) LOOP
    IF to_regclass('public.' || v_pairs[i][1]) IS NOT NULL THEN
      v_bad := array_append(v_bad, v_pairs[i][1] || ' survived');
    END IF;
    IF to_regclass('public.' || v_pairs[i][2]) IS NULL THEN
      v_bad := array_append(v_bad, v_pairs[i][2] || ' is missing');
    ELSIF NOT (SELECT indisvalid AND indislive FROM pg_index WHERE indexrelid = to_regclass('public.' || v_pairs[i][2])) THEN
      v_bad := array_append(v_bad, v_pairs[i][2] || ' is not valid');
    END IF;
  END LOOP;

  -- No two indexes on these tables may share a definition once this has run.
  IF EXISTS (
    WITH s AS (
      SELECT i.indrelid::regclass::text AS t,
             regexp_replace(pg_get_indexdef(i.indexrelid), '^CREATE (UNIQUE )?INDEX \S+ ON ', '') AS shape
        FROM pg_index i
       WHERE i.indrelid IN (SELECT unnest(v_tables)::regclass)
    )
    SELECT 1 FROM s GROUP BY t, shape HAVING count(*) > 1
  ) THEN
    v_bad := array_append(v_bad, 'a duplicate pair survives on one of these tables');
  END IF;

  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '924 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
  RAISE NOTICE '924 postcheck: every duplicate is gone and every covering index is still there and valid';
END $idx924_check$;
