-- 565: covering indexes for hot foreign keys.
--
-- Without an index on the referencing column, every parent delete/update
-- scans the child table and joins on the FK column are sequential.
-- Scope (owner decision): order_items.order_id, delivery_incidents.order_id,
-- delivery_incidents.ride_id, orders.branch_id, coupon_redemptions.order_id and
-- every foreign key on the pos_* tables. driver_earnings.ride_id is covered by
-- 560 and skipped here.
--
-- Method: the migration looks the foreign keys up in pg_constraint and creates
-- an index only when no valid index on that table already starts with the FK
-- columns, so it is re-runnable and never duplicates an existing index.
-- CREATE INDEX CONCURRENTLY cannot run inside the migration transaction, so
-- each index is a plain CREATE INDEX with a short lock_timeout: a build briefly
-- blocks writes to that one table, and the migration aborts cleanly (and can be
-- re-run) instead of queueing behind a long transaction. Created indexes are
-- named ix565_* so the rollback can drop exactly them.

DO $$
DECLARE
  r record;
  v_name text;
  v_cols text;
  v_created int := 0;
BEGIN
  SET LOCAL lock_timeout = '5s';
  FOR r IN
    SELECT c.oid AS con_oid, c.conrelid, cl.relname AS tbl, c.conkey
      FROM pg_constraint c
      JOIN pg_class cl ON cl.oid = c.conrelid
      JOIN pg_namespace n ON n.oid = cl.relnamespace
     WHERE c.contype = 'f' AND n.nspname = 'public'
       AND (   (cl.relname = 'order_items'         AND c.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')])
            OR (cl.relname = 'delivery_incidents'  AND c.conkey IN (ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')],
                                                                    ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='ride_id')]))
            OR (cl.relname = 'orders'              AND c.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='branch_id')])
            OR (cl.relname = 'coupon_redemptions'  AND c.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')])
            OR  cl.relname LIKE 'pos\_%')
     ORDER BY cl.relname, c.conname
  LOOP
    -- already covered by a valid index whose leading columns are the FK columns
    IF EXISTS (
      SELECT 1 FROM pg_index i
       WHERE i.indrelid = r.conrelid AND i.indisvalid AND i.indpred IS NULL
         AND (i.indkey::int2[])[0:cardinality(r.conkey)-1] = r.conkey) THEN
      CONTINUE;
    END IF;
    SELECT string_agg(a.attname, '_' ORDER BY k.ord) INTO v_cols
      FROM unnest(r.conkey) WITH ORDINALITY k(attnum, ord)
      JOIN pg_attribute a ON a.attrelid = r.conrelid AND a.attnum = k.attnum;
    v_name := 'ix565_' || r.tbl || '_' || v_cols;
    IF length(v_name) > 60 THEN v_name := left(v_name, 51) || '_' || left(md5(v_name), 8); END IF;
    EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON public.%I (%s)', v_name, r.tbl,
                   (SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.ord)
                      FROM unnest(r.conkey) WITH ORDINALITY k(attnum, ord)
                      JOIN pg_attribute a ON a.attrelid = r.conrelid AND a.attnum = k.attnum));
    v_created := v_created + 1;
  END LOOP;
  RAISE NOTICE '565: created % index(es)', v_created;
END $$;

-- postcheck: every in-scope FK now has a covering valid index
DO $$
DECLARE v_bad text;
BEGIN
  SELECT string_agg(cl.relname || '.' || c.conname, ', ') INTO v_bad
    FROM pg_constraint c
    JOIN pg_class cl ON cl.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = cl.relnamespace
   WHERE c.contype = 'f' AND n.nspname = 'public'
     AND (cl.relname LIKE 'pos\_%'
          OR (cl.relname IN ('order_items','delivery_incidents','coupon_redemptions','orders')
              AND c.conkey IN (
                   ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')],
                   ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='ride_id')],
                   ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='branch_id')])
              AND NOT (cl.relname = 'order_items' AND c.conkey <> ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')])
              AND NOT (cl.relname = 'orders' AND c.conkey <> ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='branch_id')])
              AND NOT (cl.relname = 'coupon_redemptions' AND c.conkey <> ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid=c.conrelid AND attname='order_id')])))
     AND NOT EXISTS (
       SELECT 1 FROM pg_index i
        WHERE i.indrelid = c.conrelid AND i.indisvalid AND i.indpred IS NULL
          AND (i.indkey::int2[])[0:cardinality(c.conkey)-1] = c.conkey);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '565: foreign keys still without a covering index: %', v_bad;
  END IF;
END $$;
