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
  v_board_oid  oid := 'public.cashier_inventory_board(uuid, integer, integer)'::regprocedure;
  v_abs_oid    oid := 'public.set_stock_absolute(uuid, integer, integer)'::regprocedure;
  v_def text;
  v_new text;
  v_n int;
  -- The exact block the migration inserted into set_stock_absolute, written once, here. This
  -- rollback removes that constant and its postcheck looks for the same one, so the removal and
  -- the assertion cannot disagree. The pair's first cut got that wrong in the other direction:
  -- the migration's postcheck looked for STOCK_NOT_TRACKED, which the block only ever named in
  -- a comment, so it refused the body the file had just installed.
  v_first_block text := $first1362$  -- 1362: a first count on a product nobody has counted. stock_quantity NULL means untracked,
  -- and _pos_stock_apply_internal refuses that with a not-tracked refusal (1243:628) - a
  -- refusal the till then ignored, so the merchant's first count did nothing and looked saved.
  -- The transition already exists in the accounting trigger (1243:401-414: levels cleared, one
  -- 'opening' movement, totals rebuilt); what was missing was a writer allowed to make it. This
  -- is that writer, under the same authorisation as the count below and in the same statement.
  IF EXISTS (SELECT 1 FROM public.products WHERE id = p_product_id AND stock_quantity IS NULL) THEN
    UPDATE public.products
       SET stock_quantity = GREATEST(p_quantity, 0)
     WHERE id = p_product_id AND stock_quantity IS NULL
    RETURNING stock_quantity INTO v_first;
    IF v_first IS NULL THEN
      -- Another writer tracked it between the check and the update. Reporting that is the point:
      -- the alternative is returning their number as though this call had set it.
      RETURN jsonb_build_object('ok', false, 'code', 'TRACKING_RACED');
    END IF;
    RETURN jsonb_build_object('ok', true, 'stock_quantity', v_first,
      'is_in_stock', v_first > 0, 'first_count', true);
  END IF;

$first1362$;
BEGIN
  v_def := pg_get_functiondef(v_upsert_oid);
  IF position('COALESCE(p_is_available, true), p_stock_quantity' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: admin_upsert_product does not carry 1362''s insert write; nothing has been changed by this attempt';
  END IF;
  v_new := replace(v_def,
                   'COALESCE(p_is_available, true), p_stock_quantity',
                   'COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)');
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
  -- The needs_order reversal is a separate replacement from the four above, so it needs its
  -- own precondition: without this, a body that had already lost 1362''s form would let the
  -- replace() below do nothing and the rollback would still report success.
  IF position('''needs_order'', (r.stock_state <> ''untracked''' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: cashier_inventory_board does not carry 1362''s needs_order form; nothing has been changed by this attempt';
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

  -- 4. set_stock_absolute: take the first-count branch back out
  v_def := pg_get_functiondef(v_abs_oid);
  IF position('  v_first int;' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback: set_stock_absolute has no first-count branch; nothing has been changed by this attempt';
  END IF;
  v_new := replace(v_def, v_first_block, '');
  v_new := replace(v_new, $decl1362$  v_first int;
$decl1362$, '');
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
  IF position('''needs_order'', (r.stock_state <> ''untracked''' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: cashier_inventory_board still carries 1362''s needs_order form';
  END IF;
  IF position('''needs_order'', (r.stock_state = ''expired_only''' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: cashier_inventory_board did not get its original needs_order form back';
  END IF;
  v_def := pg_get_functiondef(v_abs_oid);
  IF position('  v_first int;' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: set_stock_absolute still carries the first-count branch';
  END IF;
  IF position(v_first_block in v_def) > 0 THEN
    RAISE EXCEPTION '1362 rollback postcheck: set_stock_absolute still carries the first-count block';
  END IF;
  RAISE NOTICE '1362 rollback: all four bodies restored';
END $rollback1362$;
