-- 1362: a new product starts untracked, in both create paths, and the board shows it as untracked.
--
-- THE DECISION, AND WHO MADE IT. A shopkeeper adds a product at the till because he wants to sell
-- it. A product that exists and cannot be sold until he sets a count makes stock counting the
-- price of selling one item, and counting is a discipline he may adopt later. So a new product
-- starts untracked - stock_quantity NULL, which the baseline DDL comment defines as "always
-- sellable, never decremented" - and both create paths are moved to that meaning together.
--
-- WHAT WAS BELIEVED BEFORE THIS FILE, AND WHY IT WAS WRONG. The first draft of 1362 claimed the
-- two create paths disagreed about an empty quantity field. They did not: `admin_upsert_product`
-- wrote COALESCE(p_stock_quantity, 0) (1241:63) and `cashier_add_product` wrote
-- COALESCE(NULLIF(p_payload->>'stock_quantity','')::integer, 0) (632:309). Both created at zero.
-- The disagreement was invented by reading one path and assuming the other, and the draft was
-- withdrawn before anything was applied. The same hour produced a second version of the same
-- mistake in the other direction: the stock board was read from its SELECT list (1243:808-810)
-- and reported as rendering a NULL stock as 'empty', when its rows CTE filters those products out
-- entirely (1243:843). Both were caught by reading the whole function rather than the fragment
-- that answered the question being asked, and this note is here so the next person to touch 1243
-- meets that as a hazard rather than as a corrected conclusion with no history.
--
-- THE THREE BODIES, AND WHY THEY CANNOT BE SPLIT. A product the till sells happily while the
-- board hides it is the failure this file exists to avoid, so the two create paths and the board
-- move in one change:
--   1. admin_upsert_product's insert branch passes p_stock_quantity through instead of COALESCEing
--      it to 0. 1311's update-path write is untouched and is asserted: an edit that names no
--      quantity still keeps the count.
--   2. cashier_add_product's v_stock drops its COALESCE, so an empty payload field arrives as
--      NULL. Its bounds check (v_stock < 0 OR v_stock > c_max_stock) is unaffected: a NULL
--      comparison is not true, so an absent count passes it exactly as an absent count should.
--   3. cashier_inventory_board stops excluding NULL-stock products (1243:843), renders them as
--      'untracked' rather than as 'empty' or a blank, and gains an 'untracked' counter so the
--      board's own totals say what it is showing. An empty cell would read as zero, and a product
--      counted as out_of_stock while the till sells it is the same lie in a different place.
--
-- WHAT IT SUPERSEDES. 1311 deliberately left the insert branch alone and said so:
--   "The insert branch is left exactly as it is. `COALESCE(p_stock_quantity, 0)` there is
--    right: a new product that does not name a quantity opens at zero. Only the update path
--    changes, and only its default and its write."
-- 1311 answered a different question - an edit must not empty a shelf - and its update-path
-- change stays in force here. What it could not decide was whether a product should exist
-- unsellable, and this file decides that it should not. 1311 is applied and is not edited.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO. It does not convert existing zero-stock products. A
-- product at 0 today cannot be told apart from a product created without a count, and converting
-- them would make unsellable products sellable without anyone deciding that - a worse silent
-- change than the one being fixed. Existing rows stay exactly as they are.
--
-- WHAT THIS COSTS, ACCEPTED. A batch stock move refuses an untracked product (1239:745,
-- STOCK_NOT_TRACKED), so a merchant who later wants to count stock for a product created this way
-- must first set a count on it. That is the price of "untracked means always sellable".
--
-- ROLLBACK: supabase/rollback/1362_new_product_starts_untracked_rollback.sql
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.
DO $apply1362$
DECLARE
  v_upsert_oid oid := 'public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'::regprocedure;
  v_add_oid    oid := 'public.cashier_add_product(jsonb,uuid,text)'::regprocedure;
    -- The board's signature is (uuid, integer, integer): defaulted trailing arguments do not make
  -- the one-argument form resolve as a regprocedure, and an unresolved cast raises before any
  -- anchor is looked for. Write the full argument list whenever a function has more than one.
  v_board_oid  oid := 'public.cashier_inventory_board(uuid, integer, integer)'::regprocedure;
  v_abs_oid    oid := 'public.set_stock_absolute(uuid, integer, integer)'::regprocedure;
  v_def text;
  v_new text;
  v_n int;
  -- The block this file inserts into set_stock_absolute and the anchor it goes in front of,
  -- each written once, here. The postcheck below looks for the same constant it inserted: a
  -- check that re-types the text it looks for can disagree with what was written, and the first
  -- cut of this file did exactly that - it looked for STOCK_NOT_TRACKED, which the block only
  -- ever named in a comment, so the postcheck refused the body the file had just installed.
  v_anchor text := $anchor1362$  v_res := public._pos_stock_apply_internal($anchor1362$;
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
  -- 1. admin_upsert_product: a new product starts untracked
  v_def := pg_get_functiondef(v_upsert_oid);
  IF position('stock_quantity = COALESCE(p_stock_quantity, stock_quantity)' in v_def) = 0 THEN
    RAISE EXCEPTION '1362: admin_upsert_product does not carry 1311''s update-path write; nothing has been changed by this attempt';
  END IF;
  v_n := (length(v_def) - length(replace(v_def, 'COALESCE(p_stock_quantity, 0)', ''))) / length('COALESCE(p_stock_quantity, 0)');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1362: the admin insert anchor appears % times, not once; nothing has been changed by this attempt', v_n;
  END IF;
  v_new := replace(v_def, 'COALESCE(p_stock_quantity, 0)', 'p_stock_quantity');
  EXECUTE v_new;

  -- 2. cashier_add_product: an empty quantity field arrives as NULL
  v_def := pg_get_functiondef(v_add_oid);
  v_n := (length(v_def) - length(replace(v_def, 'COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)', '')))
         / length('COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1362: the cashier_add_product v_stock anchor appears % times, not once; nothing has been changed by this attempt', v_n;
  END IF;
  v_new := replace(v_def,
                   'COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)',
                   'NULLIF(p_payload->>''stock_quantity'','''')::integer');
  EXECUTE v_new;

  -- 3. cashier_inventory_board: untracked products are visible, labelled, and counted
  v_def := pg_get_functiondef(v_board_oid);
  v_n := (length(v_def) - length(replace(v_def, 'AND p.stock_quantity IS NOT NULL', ''))) / length('AND p.stock_quantity IS NOT NULL');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1362: the board exclusion anchor appears % times, not once; nothing has been changed by this attempt', v_n;
  END IF;
  IF position('COALESCE(p.stock_quantity, 0) AS total,' in v_def) = 0 THEN
    RAISE EXCEPTION '1362: the board total anchor is not in cashier_inventory_board; nothing has been changed by this attempt';
  END IF;
  IF position('CASE WHEN COALESCE(p.stock_quantity, 0) <= 0 THEN ''empty''' in v_def) = 0 THEN
    RAISE EXCEPTION '1362: the board stock_state anchor is not in cashier_inventory_board; nothing has been changed by this attempt';
  END IF;
  IF position('''products'',      (SELECT count(*) FROM rows),' in v_def) = 0 THEN
    RAISE EXCEPTION '1362: the board counters anchor is not in cashier_inventory_board; nothing has been changed by this attempt';
  END IF;

  v_new := replace(v_def, 'AND p.stock_quantity IS NOT NULL', 'AND true');
  v_new := replace(v_new, 'COALESCE(p.stock_quantity, 0) AS total,', 'p.stock_quantity AS total,');
  v_new := replace(v_new,
                   'CASE WHEN COALESCE(p.stock_quantity, 0) <= 0 THEN ''empty''',
                   'CASE WHEN p.stock_quantity IS NULL THEN ''untracked''
                  WHEN p.stock_quantity <= 0 THEN ''empty''');
  v_new := replace(v_new,
                   '''products'',      (SELECT count(*) FROM rows),',
                   '''products'',      (SELECT count(*) FROM rows),
        ''untracked'',     (SELECT count(*) FROM rows WHERE stock_state = ''untracked''),');
  -- An untracked product must not be flagged as needing an order: sellable is 0 for a product
  -- nobody counted, and 0 <= reorder_level would turn every untracked row into a restock chip.
  v_new := replace(v_new,
                   '''needs_order'', (r.stock_state = ''expired_only''
                            OR r.sellable <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
',
                   '''needs_order'', (r.stock_state <> ''untracked''
                            AND (r.stock_state = ''expired_only''
                                 OR r.sellable <= r.reorder_level
                                 OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days))),
');
  EXECUTE v_new;

  -- 4. set_stock_absolute: a first count establishes tracking instead of being refused
  v_def := pg_get_functiondef(v_abs_oid);
  IF position('  v_first int;' in v_def) > 0 THEN
    RAISE EXCEPTION '1362: set_stock_absolute already carries a first-count branch; nothing has been changed by this attempt';
  END IF;
  IF position(v_first_block in v_def) > 0 THEN
    RAISE EXCEPTION '1362: set_stock_absolute already carries the first-count block; nothing has been changed by this attempt';
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1362: the set_stock_absolute call anchor appears % times, not once; nothing has been changed by this attempt', v_n;
  END IF;
  IF position('  v_res jsonb;' in v_def) = 0 THEN
    RAISE EXCEPTION '1362: the set_stock_absolute declare anchor is missing; nothing has been changed by this attempt';
  END IF;
  -- Two literals rather than '  v_first int;' || chr(10) || ...: a chr() argument is an
  -- expression, so a reader (and tool/sqlbody.py) cannot tell what text this writes without
  -- running it. Written out, the rewrite is readable and replayable.
  v_new := replace(v_def, $decl1362$  v_res jsonb;$decl1362$,
                   $decl1362$  v_first int;
  v_res jsonb;$decl1362$);
  v_new := replace(v_new, v_anchor, v_first_block || v_anchor);
  EXECUTE v_new;

  -- postchecks: the changes landed, nothing else moved
  v_def := pg_get_functiondef(v_upsert_oid);
  IF position('COALESCE(p_stock_quantity, 0)' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 postcheck: admin_upsert_product still coalesces the new product''s stock to 0';
  END IF;
  IF position('stock_quantity = COALESCE(p_stock_quantity, stock_quantity)' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 postcheck: admin_upsert_product lost 1311''s update-path write';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_upsert_oid AND prosecdef) THEN
    RAISE EXCEPTION '1362 postcheck: admin_upsert_product lost SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_upsert_oid AND 'search_path=public, pg_temp' = ANY (proconfig)) THEN
    RAISE EXCEPTION '1362 postcheck: admin_upsert_product lost its pinned search_path';
  END IF;

  v_def := pg_get_functiondef(v_add_oid);
  IF position('COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 postcheck: cashier_add_product still coalesces an absent count to 0';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_add_oid AND prosecdef) THEN
    RAISE EXCEPTION '1362 postcheck: cashier_add_product lost SECURITY DEFINER';
  END IF;

  v_def := pg_get_functiondef(v_board_oid);
  IF position('AND p.stock_quantity IS NOT NULL' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 postcheck: cashier_inventory_board still excludes untracked products';
  END IF;
  IF position('untracked' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 postcheck: cashier_inventory_board does not render an untracked stock';
  END IF;
  IF position('''needs_order'', (r.stock_state <> ''untracked''' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 postcheck: cashier_inventory_board still flags an untracked product as needing an order';
  END IF;
  IF position('COALESCE(p.stock.quantity, 0)' in v_def) > 0 THEN
    RAISE EXCEPTION '1362 postcheck: cashier_inventory_board still conflates a NULL stock with zero';
  END IF;

  v_def := pg_get_functiondef(v_abs_oid);
  IF position('  v_first int;' in v_def) = 0 THEN
    RAISE EXCEPTION '1362 postcheck: set_stock_absolute has no first-count branch';
  END IF;
  -- One check, not three. The block goes in whole from v_first_block, so the body either
  -- carries the race branch and the first_count answer or it does not carry the block at all.
  -- A separate position() for 'TRACKING_RACED' or 'first_count' could only fail after this one
  -- already has, and a check that cannot fire is the defect this file was reviewed for.
  IF position(v_first_block in v_def) = 0 THEN
    RAISE EXCEPTION '1362 postcheck: set_stock_absolute does not carry the first-count block this file inserted';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_abs_oid AND prosecdef) THEN
    RAISE EXCEPTION '1362 postcheck: set_stock_absolute lost SECURITY DEFINER';
  END IF;

  RAISE NOTICE '1362: new products start untracked in both paths, and the board shows and counts them as untracked';
END $apply1362$;
