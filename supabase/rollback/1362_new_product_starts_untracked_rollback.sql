-- Rollback for 1362. Restores all three bodies to the text this file replaced and asserts each
-- restore before it returns.
--
-- It puts back: admin_upsert_product's insert COALESCE to 0, cashier_add_product's v_stock
-- COALESCE to 0, and cashier_inventory_board's exclusion of untracked products, its
-- COALESCE-to-zero total and its two-state CASE, and removes the 'untracked' counter. 1311's
-- update-path write is never touched, in either direction.
--
-- The admin insert is reversed on the VALUES line rather than on the bare parameter name: after
-- 1362 `p_stock_quantity` appears in the signature, in 1311's update write and in the insert, so a
-- replacement on the name alone would rewrite the update path too. The line it reverses is the one
-- 1362 changed.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
DO $rollback1362$
DECLARE
  v_upsert_oid oid := 'public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'::regprocedure;
  v_add_oid    oid := 'public.cashier_add_product(jsonb,uuid,text)'::regprocedure;
  v_board_oid  oid := 'public.cashier_inventory_board(uuid)'::regprocedure;
  v_def text;
  v_new text;
  v_n int;
BEGIN
  v_def := pg_get_functiondef(v_upsert_oid);
  IF position('COALESCE(p_is_available, true), p_stock_quantity' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: admin_upsert_product does not carry 1362''s insert write; nothing has been changed by this attempt';
  END IF;
  v_new := replace(v_def,
                   'COALESCE(p_is_available, true), p_stock_quantity',
                   'COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0))');
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_add_oid);
  v_n := (length(v_def) - length(replace(v_def, 'NULLIF(p_payload->>''stock_quantity'','''')::integer', '')))
         / length('NULLIF(p_payload->>''stock_quantity'','''')::integer');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1362 rollback: the cashier_add_product v_stock anchor appears % times, not once; nothing has been changed by this attempt', v_n;
  END IF;
  v_new := replace(v_def,
                   'NULLIF(p_payload->>''stock_quantity'','''')::integer',
                   'COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)');
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_board_oid);
  IF position('WHERE p.merchant_id = p_merchant_id
         AND true' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: cashier_inventory_board does not carry 1362''s rows filter; nothing has been changed by this attempt';
  END IF;
  IF position('p.stock_quantity AS total,' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: cashier_inventory_board does not carry 1362''s total; nothing has been changed by this attempt';
  END IF;
  IF position('''untracked''' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: cashier_inventory_board does not carry 1362''s untracked branch; nothing has been changed by this attempt';
  END IF;
  v_new := replace(v_def, 'WHERE p.merchant_id = p_merchant_id
         AND true', 'WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL');
  v_new := replace(v_new, 'p.stock_quantity AS total,', 'COALESCE(p.stock_quantity, 0) AS total,');
  v_new := replace(v_new,
                   'CASE WHEN p.stock_quantity IS NULL THEN ''untracked''
                  WHEN p.stock_quantity <= 0 THEN ''empty''',
                   'CASE WHEN COALESCE(p.stock_quantity, 0) <= 0 THEN ''empty''');
  v_new := replace(v_new,
                   '''products'',      (SELECT count(*) FROM rows),
        ''untracked'',     (SELECT count(*) FROM rows WHERE stock_state = ''untracked''),',
                   '''products'',      (SELECT count(*) FROM rows),');
  v_new := replace(v_new,
                   '''needs_order'', (r.stock_state <> ''untracked''
                            AND (r.stock_state = ''expired_only''
                                 OR r.sellable <= r.reorder_level
                                 OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days))),
',
                   '''needs_order'', (r.stock_state = ''expired_only''
                            OR r.sellable <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
');
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_upsert_oid);
  IF position('COALESCE(p_stock_quantity, 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: admin_upsert_product does not coalesce the insert to 0 again';
  END IF;
  v_def := pg_get_functiondef(v_add_oid);
  IF position('COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: cashier_add_product does not coalesce an absent count to 0 again';
  END IF;
  v_def := pg_get_functiondef(v_board_oid);
  IF position('AND p.stock_quantity IS NOT NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: cashier_inventory_board does not exclude untracked products again';
  END IF;
  RAISE NOTICE '1362 rollback: all three bodies restored';
END $rollback1362$;
