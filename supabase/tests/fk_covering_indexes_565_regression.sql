-- Run after 565. Read-only: every in-scope foreign key has a covering valid
-- index (existing or ix565_*), and the named hot columns are among them.
DO $$
DECLARE
  v_bad text; p text[]; v_checked int := 0;
BEGIN
  FOREACH p SLICE 1 IN ARRAY ARRAY[
    ARRAY['order_items','order_id'], ARRAY['delivery_incidents','order_id'],
    ARRAY['delivery_incidents','ride_id'], ARRAY['orders','branch_id'],
    ARRAY['coupon_redemptions','order_id']] LOOP
    IF to_regclass('public.'||p[1]) IS NULL THEN RAISE EXCEPTION '565: table % missing', p[1]; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=('public.'||p[1])::regclass AND attname=p[2] AND NOT attisdropped) THEN
      RAISE EXCEPTION '565: column %.% missing', p[1], p[2];
    END IF;
    -- the column leads some valid non-partial index
    IF NOT EXISTS (
      SELECT 1 FROM pg_index i
       WHERE i.indrelid = ('public.'||p[1])::regclass AND i.indisvalid AND i.indpred IS NULL
         AND (i.indkey::int2[])[0] = (SELECT attnum FROM pg_attribute WHERE attrelid=i.indrelid AND attname=p[2])) THEN
      RAISE EXCEPTION '565: %.% has no leading index', p[1], p[2];
    END IF;
    v_checked := v_checked + 1;
  END LOOP;
  SELECT string_agg(cl.relname || '.' || c.conname, ', ') INTO v_bad
    FROM pg_constraint c JOIN pg_class cl ON cl.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = cl.relnamespace
   WHERE c.contype='f' AND n.nspname='public' AND cl.relname LIKE 'pos\_%'
     AND NOT EXISTS (SELECT 1 FROM pg_index i
        WHERE i.indrelid=c.conrelid AND i.indisvalid AND i.indpred IS NULL
          AND (i.indkey::int2[])[0:cardinality(c.conkey)-1] = c.conkey);
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION '565: pos_* FKs without index: %', v_bad; END IF;
END $$;
