-- 1135_pos_stock_availability_expiry_and_scope_rollback.sql
--
-- Undoes 1135 and nothing else. 1135 carries six concerns; this file reverses all six,
-- because a rollback that reverses four of them is a file that lies about what it did.
--
--   6. availability is derived, and a withdrawal is a recorded fact (products.withdrawn_at)
--   5. the board forecasts on sellable stock
--   4. expired stock is not sellable (the seven-argument _pos_stock_consume)
--   3. a receipt id has to prove its scope
--   2. a batch id has to prove its scope
--   1. the derived columns are guarded on all three of them
--
-- The bodies are re-emitted verbatim rather than rebuilt at run time, and the three that a
-- later migration composes are re-emitted in their composed form, which is the form the
-- database actually holds before 1135 runs:
--
--   products_stock_accounting  1131's body with 1134's ledger-ownership replacement applied
--                              md5 24f15c0a428953deb39a1d7e7df97977 / 5193
--   cashier_inventory_board    as 1134 emits it
--   _pos_stock_write_totals    as 1131 emits it
--   _pos_stock_consume         as 1131 emits it, six arguments, the shape 1135 replaced
--   _pos_stock_apply_internal  as 1131 emits it
--
-- The bodies were extracted from 1131 and 1134 by a script, not retyped, and the extractor
-- was calibrated on products_stock_accounting first: it reproduces md5
-- 699762dab77e060b00356bd44c9b46ac / 4875, which is the pin 1134 itself asserts against
-- 1131's body. The composed form above is that body with 1134's two literal replacements
-- applied in the same order 1134 applies them.
--
-- Exercised, not just parsed. The rollback has been exercised against a WASM Postgres 19 with
-- stubbed roles and no pgcrypto, which proves the SQL is reversible in the shapes it touches
-- and does not prove it will run clean against production's version. Two limits on that run
-- worth naming: the state it was applied to was a reconstruction of what 1135 leaves behind
-- (the objects listed above, the pins row, and the four bodies at the digests above), not a
-- replay of the chain from 000_baseline, so a dependency this file inherits from a migration
-- outside that list is not covered by the run; and the roles it ran under were bare roles with
-- no grants, so the run proves the statements parse and reverse the shapes, not that a real
-- role has the privileges to execute them. Fifteen checks passed: every object 1135 creates is
-- gone, the six-argument _pos_stock_consume is back and the seven-argument one is gone, the
-- four pinned bodies are at their pre-1135 digests, and no surviving body mentions withdrawn_at.
-- Environment: PGlite 0.6.2, PostgreSQL 19.0 on wasm32, auth.uid() stubbed to read
-- request.jwt.claim.sub, no pgcrypto.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch. DDL is top-level.

-- Precondition 1: the expired-sale record. pos_stock_flags is the only place a sale that
-- came out of a dead batch is visible to a person. Dropping it with rows in it destroys the
-- record silently, so it refuses instead and names the count.
DO $r1135a$
DECLARE
  v_rows bigint;
BEGIN
  IF to_regclass('public.pos_stock_flags') IS NULL THEN
    RETURN;
  END IF;
  SELECT count(*) INTO v_rows FROM public.pos_stock_flags;
  IF v_rows > 0 THEN
    RAISE EXCEPTION '1135 rollback: pos_stock_flags holds % row(s) recording sales that came out of expired batches. Archive them before rolling this back: they are the only record of it', v_rows;
  END IF;
END
$r1135a$;

-- Precondition 2: nothing above this migration may have started reading the column. If a
-- later body mentions withdrawn_at, dropping it here breaks that body without saying so.
DO $r1135b$
DECLARE
  v_other text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_other
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.prosrc LIKE '%withdrawn_at%'
     AND p.oid NOT IN (
       coalesce(to_regprocedure('public.products_stock_accounting()'), 0),
       coalesce(to_regprocedure('public._pos_stock_write_totals(uuid)'), 0),
       coalesce(to_regprocedure('public.products_withdrawn_switch()'), 0));
  IF v_other IS NOT NULL THEN
    RAISE EXCEPTION '1135 rollback: % read(s) withdrawn_at, so this column is load-bearing above 1135 - roll those back first', v_other;
  END IF;
END
$r1135b$;

-- 6. the availability derivation and the withdrawal it reads
DROP TRIGGER IF EXISTS trg_products_withdrawn_switch ON public.products;
DROP FUNCTION IF EXISTS public.products_withdrawn_switch();

CREATE OR REPLACE FUNCTION public.products_stock_accounting()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
  v_ctx text;
  v_delta numeric;
  v_shelf numeric;
  v_store numeric;
  v_ledger boolean;
BEGIN
  -- 6a0. shelf_qty and store_qty are derived. A client that writes them directly
  -- would be writing the number the count RPC then commits against, so they are
  -- refused outside the bookkeeping contexts, and reset otherwise.
  IF NEW.shelf_qty IS DISTINCT FROM OLD.shelf_qty
     OR NEW.store_qty IS DISTINCT FROM OLD.store_qty THEN
    IF COALESCE(current_setting('pos.stock_ctx', true), '') NOT IN ('apply', 'totals') THEN
      RAISE EXCEPTION
        'STOCK_WRITE_REFUSED: shelf_qty and store_qty are derived from the batches and cannot be written'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  -- 6a. The guard, on UPDATE only. A real client request runs as 'authenticated'
  -- (or 'anon'); inside a SECURITY DEFINER function current_user is the function
  -- owner, so this binds the definer writers and the till's RPCs while refusing
  -- PostgREST. Checked BEFORE the context flag: a client cannot talk its way past it.
  -- INSERT is not refused: the merchant dashboard legitimately creates a product
  -- with an opening quantity, and the AFTER trigger below turns that quantity into
  -- an opening batch, so it is accounted rather than merely allowed.
  IF current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION
      'STOCK_WRITE_REFUSED: stock is written through pos_stock_apply or the cashier RPCs, not by a direct table write'
      USING ERRCODE = '42501';
  END IF;

  -- 6b. Tracking transitions, defined rather than left to arithmetic.
  --   NULL -> a number: the number is absolute, so the levels are rebuilt to it
  --   rather than added to whatever was left over from before tracking stopped.
  --   a number -> NULL: tracking stops, and the levels go with it, because an
  --   untracked product has no shelf to hold anything.
  IF NEW.stock_quantity IS NULL THEN
    IF OLD.stock_quantity IS NOT NULL THEN
      UPDATE public.pos_stock_levels SET qty = 0, updated_at = now()
       WHERE product_id = NEW.id AND qty <> 0;
      NEW.shelf_qty := 0;
      NEW.store_qty := 0;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.stock_quantity IS NULL THEN
    -- starting to track: the caller's number is the truth, levels are rebuilt to it
    UPDATE public.pos_stock_levels SET qty = 0, updated_at = now()
     WHERE product_id = NEW.id AND qty <> 0;
    PERFORM public._pos_stock_raise(NEW.id, NEW.stock_quantity, 'shelf', 'opening', NULL,
                                    'tracking started', NULL, true);
    SELECT t.shelf, t.store INTO v_shelf, v_store
      FROM public._pos_stock_totals(NEW.id) t;
    NEW.shelf_qty := v_shelf;
    NEW.store_qty := v_store;
    NEW.stock_quantity := round(v_shelf + v_store)::int;
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  v_ctx := COALESCE(current_setting('pos.stock_ctx', true), '');
  IF v_ctx IN ('apply', 'totals') THEN
    -- pos_stock_apply and _pos_stock_write_totals have already done the accounting.
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  v_delta := COALESCE(NEW.stock_quantity, 0) - COALESCE(OLD.stock_quantity, 0);
  IF v_delta = 0 THEN
    RETURN NEW;
  END IF;

  -- Several legacy writers record their own pos_stock_moves row and then update the
  -- total (the offline sale path is one). Writing a second row here would double the
  -- movement in the ledger the merchant reads, so the levels move but the ledger does
  -- not when the transaction already recorded it.
  -- Who owns the ledger row is stated by the writer, not inferred from timing. The old
  -- test ("a movement already exists at now()") only held for writers that inserted
  -- their movement before updating the product; the three that insert afterwards wrote
  -- a second, wrong-kind row through this trigger.
  v_ledger := COALESCE(current_setting('pos.stock_ledger', true), '') <> 'caller';

  IF v_delta < 0 THEN
    PERFORM public._pos_stock_consume(NEW.id, -v_delta,
              COALESCE(NULLIF(current_setting('pos.stock_kind', true), ''), 'sale'),
              NULL, 'legacy writer', v_ledger);
  ELSE
    PERFORM public._pos_stock_raise(NEW.id, v_delta, 'shelf',
              COALESCE(NULLIF(current_setting('pos.stock_kind', true), ''), 'restock'),
              NULL, NULL, 'legacy writer', v_ledger);
  END IF;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);

  -- The levels are the truth. If the caller's number and the batches cannot agree
  -- (only possible when the levels had drifted), the batches win and the difference
  -- is on the ledger as a shortfall note instead of hiding in the total.
  SELECT t.shelf, t.store INTO v_shelf, v_store
    FROM public._pos_stock_totals(NEW.id) t;
  NEW.shelf_qty := v_shelf;
  NEW.store_qty := v_store;
  NEW.stock_quantity := round(v_shelf + v_store)::int;
  -- The till's pull is incremental on updated_at. A stock write that leaves the
  -- column alone is invisible to every phone until something else touches the row,
  -- so the accounting write moves it here rather than trusting each caller to.
  NEW.updated_at := now();

  RETURN NEW;
END;
$function$;
-- 1. the derived-column trigger goes back to the one column 1131 guarded
DROP TRIGGER IF EXISTS trg_products_stock_accounting ON public.products;
CREATE TRIGGER trg_products_stock_accounting
  BEFORE UPDATE OF stock_quantity ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_accounting();

COMMENT ON COLUMN public.products.shelf_qty IS NULL;
COMMENT ON COLUMN public.products.store_qty IS NULL;

-- The two bodies that read withdrawn_at are restored before the column goes, so the file
-- reads in the order the dependency runs.
CREATE OR REPLACE FUNCTION public._pos_stock_write_totals(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
  v_shelf numeric;
  v_store numeric;
  v_prev text := COALESCE(current_setting('pos.stock_ctx', true), '');
BEGIN
  SELECT t.shelf, t.store INTO v_shelf, v_store FROM public._pos_stock_totals(p_product_id) t;
  PERFORM set_config('pos.stock_ctx', 'totals', true);
  -- is_available follows the stock. 617's adjust_stock set it and this path replaced that
  -- function without carrying the line, so a product sold down to zero stayed on sale and
  -- the storefront kept offering what the shelf could not fill. Untracked products
  -- (stock_quantity IS NULL) are left alone: the merchant owns that switch.
  UPDATE public.products
     SET shelf_qty = v_shelf,
         store_qty = v_store,
         stock_quantity = round(v_shelf + v_store)::int,
         is_available = (round(v_shelf + v_store)::int > 0),
         updated_at = now()
   WHERE id = p_product_id
     AND stock_quantity IS NOT NULL;
  PERFORM set_config('pos.stock_ctx', v_prev, true);
END;
$function$;
ALTER TABLE public.products DROP COLUMN IF EXISTS withdrawn_at;

-- 4. the flag a person reads, and its pin
DROP POLICY IF EXISTS pos_stock_flags_read ON public.pos_stock_flags;
DELETE FROM public.cashier_policy_pins WHERE table_name = 'pos_stock_flags';
DROP TABLE IF EXISTS public.pos_stock_flags;

-- 4. expired stock is sellable again, in the shape 1131 installed
DROP FUNCTION IF EXISTS public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean);
CREATE OR REPLACE FUNCTION public._pos_stock_consume(
  p_product_id uuid,
  p_qty numeric,
  p_kind text,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_write_ledger boolean DEFAULT true
) RETURNS numeric
LANGUAGE plpgsql
AS $function$
DECLARE
  v_need numeric := p_qty;
  v_take numeric;
  v_left numeric;
  v_row record;
  v_merchant uuid;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN 0;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  FOR v_row IN
    SELECT l.batch_id, l.place, l.qty
      FROM public.pos_stock_levels l
      JOIN public.pos_stock_batches b ON b.id = l.batch_id
     WHERE l.product_id = p_product_id
       AND l.qty > 0
     ORDER BY (l.place = 'shelf') DESC,        -- shelf before store
              (b.expiry_date IS NULL),         -- dated before undated
              b.expiry_date,                   -- FEFO
              b.production_date NULLS LAST,
              b.id
  LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(v_row.qty, v_need);
    UPDATE public.pos_stock_levels
       SET qty = qty - v_take, updated_at = now()
     WHERE batch_id = v_row.batch_id AND place = v_row.place;
    IF p_write_ledger THEN
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by)
      VALUES (v_merchant, p_product_id, v_row.batch_id, v_row.place, p_kind,
              -v_take, p_reason, p_note, auth.uid());
    END IF;
    v_need := v_need - v_take;
  END LOOP;

  IF v_need > 0 THEN
    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';
  END IF;

  RETURN p_qty;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, boolean) FROM PUBLIC;

-- 2 and 3. the door without the batch and receipt scope checks
CREATE OR REPLACE FUNCTION public._pos_stock_apply_internal(
  p_merchant_id uuid,
  p_product_id uuid,
  p_op text,                      -- 'sale','receive','move','count','write_off','return','return_supplier','restock'
  p_qty numeric,
  p_place text DEFAULT NULL,      -- shelf|store, where the quantity lands (or comes from for 'move')
  p_batch_id bigint DEFAULT NULL,
  p_from_place text DEFAULT NULL, -- 'move' only
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_production_date date DEFAULT NULL,
  p_expiry_date date DEFAULT NULL,
  p_unit_cost numeric DEFAULT NULL,
  p_batch_no text DEFAULT NULL,
  p_receipt_id bigint DEFAULT NULL,
  p_client_op_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_product public.products%ROWTYPE;
  v_batch bigint := p_batch_id;
  v_batch_before numeric;
  v_prev_ctx text := COALESCE(current_setting('pos.stock_ctx', true), '');
  v_result jsonb;
BEGIN
  SELECT * INTO v_product FROM public.products WHERE id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PRODUCT_NOT_FOUND');
  END IF;
  IF v_product.merchant_id IS DISTINCT FROM p_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WRONG_MERCHANT');
  END IF;
  IF v_product.stock_quantity IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'STOCK_NOT_TRACKED');
  END IF;

  -- Idempotency for the offline queue: the same client op twice must not move
  -- stock twice. pos_stock_moves already carries the unique key.
  -- The key is claimed BEFORE any stock moves, so a replay cannot slip between the
  -- check and the write. The whole call is one transaction: if it fails, the claim
  -- goes with it.
  IF p_client_op_id IS NOT NULL THEN
    INSERT INTO public.pos_stock_ops (merchant_id, client_op_id, product_id, op, applied_by)
    VALUES (p_merchant_id, p_client_op_id, p_product_id, p_op, v_uid)
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_APPLIED');
    END IF;
  END IF;

  PERFORM set_config('pos.stock_ctx', 'apply', true);

  IF p_op = 'receive' THEN
    -- A receipt line: a new batch with its own dates and cost.
    INSERT INTO public.pos_stock_batches
      (merchant_id, product_id, receipt_id, batch_no, production_date, expiry_date, unit_cost, created_by)
    VALUES (p_merchant_id, p_product_id, p_receipt_id, p_batch_no,
            p_production_date, p_expiry_date, p_unit_cost, v_uid)
    RETURNING id INTO v_batch;
    PERFORM public._pos_stock_raise(p_product_id, p_qty, COALESCE(p_place,'store'),
                                    'receive', v_batch, p_reason, p_note);
    IF p_expiry_date IS NOT NULL AND NOT v_product.tracks_expiry THEN
      UPDATE public.products SET tracks_expiry = true WHERE id = p_product_id;
    END IF;

  ELSIF p_op = 'move' THEN
    PERFORM public._pos_stock_move_place(v_batch, p_qty,
              COALESCE(p_from_place,'store'), COALESCE(p_place,'shelf'), p_note);

  ELSIF p_op = 'count' THEN
    -- The counted number is absolute for the whole product; the difference is
    -- written with who and why, which is what a count correction has to say.
    IF p_reason IS NULL THEN
      PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);
      RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
    END IF;
    v_batch_before := COALESCE(v_product.shelf_qty,0) + COALESCE(v_product.store_qty,0);
    IF p_qty > v_batch_before THEN
      PERFORM public._pos_stock_raise(p_product_id, p_qty - v_batch_before,
                                      COALESCE(p_place,'shelf'), 'count_adjustment', v_batch, p_reason, p_note);
    ELSIF p_qty < v_batch_before THEN
      PERFORM public._pos_stock_consume(p_product_id, v_batch_before - p_qty,
                                        'count_adjustment', p_reason, p_note);
    END IF;

  ELSIF p_op = 'write_off' OR p_op = 'return_supplier' THEN
    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note);

  ELSIF p_op = 'sale' THEN
    PERFORM public._pos_stock_consume(p_product_id, p_qty, 'sale', p_reason, p_note);

  ELSIF p_op IN ('restock','return') THEN
    PERFORM public._pos_stock_raise(p_product_id, p_qty, COALESCE(p_place,'shelf'),
                                    p_op, v_batch, p_reason, p_note);

  ELSE
    PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_OP');
  END IF;

  PERFORM public._pos_stock_write_totals(p_product_id);
  PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);

  SELECT jsonb_build_object(
           'ok', true,
           'shelf', p2.shelf_qty,
           'store', p2.store_qty,
           'stock_quantity', p2.stock_quantity,
           'batch_id', v_batch)
    INTO v_result
    FROM public.products p2 WHERE p2.id = p_product_id;
  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_apply_internal(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid) FROM PUBLIC, anon, authenticated;

-- 5. the board divides the whole stock again
CREATE OR REPLACE FUNCTION public.cashier_inventory_board(
  p_merchant_id uuid,
  p_default_level integer DEFAULT 3,
  p_sales_days integer DEFAULT 30
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_days integer := GREATEST(COALESCE(p_sales_days, 30), 1);
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN (
    WITH sold AS (
      SELECT m.product_id, SUM(-m.qty) AS units, count(*) AS moves
        FROM public.pos_stock_moves m
       WHERE m.merchant_id = p_merchant_id
         AND m.kind = 'sale'
         AND m.qty < 0
         AND m.created_at >= now() - make_interval(days => v_days)
       GROUP BY m.product_id
    ), first_sale AS (
      SELECT m.product_id, min(m.created_at) AS first_at
        FROM public.pos_stock_moves m
       WHERE m.merchant_id = p_merchant_id
         AND m.kind = 'sale'
         AND m.qty < 0
       GROUP BY m.product_id
    ), batch_tot AS (
      SELECT b.product_id, b.id AS batch_id, b.expiry_date, b.batch_no, SUM(l.qty) AS qty
        FROM public.pos_stock_batches b
        JOIN public.pos_stock_levels l ON l.batch_id = b.id
       WHERE b.merchant_id = p_merchant_id AND l.qty > 0
       GROUP BY b.product_id, b.id, b.expiry_date, b.batch_no
    ), nearest AS (
      SELECT DISTINCT ON (bt.product_id) bt.product_id, bt.expiry_date, bt.batch_no, bt.qty
        FROM batch_tot bt
       WHERE bt.expiry_date IS NOT NULL
       ORDER BY bt.product_id, bt.expiry_date, bt.batch_id
    ), rows AS (
      SELECT p.id, p.name, p.name_ar, p.barcode, p.image_url,
             p.price, p.is_available,
             p.shelf_qty, p.store_qty,
             COALESCE(p.stock_quantity, 0) AS total,
             COALESCE(p.reorder_level, p_default_level) AS reorder_level,
             p.lead_time_days, p.tracks_expiry,
             n.expiry_date, n.batch_no,
             (n.expiry_date - current_date) AS days_to_expiry,
             COALESCE(s.units, 0) AS units_sold,
             COALESCE(s.moves, 0) AS sale_moves,
             f.first_at AS first_sale_at,
             CASE WHEN COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN floor(COALESCE(p.stock_quantity, 0) / (s.units::numeric / v_days))
             END AS days_left,
             CASE WHEN COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN 'ok' ELSE 'not_enough'
             END AS history_state
        FROM public.products p
        LEFT JOIN sold s ON s.product_id = p.id
        LEFT JOIN first_sale f ON f.product_id = p.id
        LEFT JOIN nearest n ON n.product_id = p.id
       WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL
    )
    SELECT jsonb_build_object(
      'ok', true,
      'generated_at', now(),
      'counters', jsonb_build_object(
        'products',      (SELECT count(*) FROM rows),
        'out_of_stock',  (SELECT count(*) FROM rows WHERE total <= 0),
        'low',           (SELECT count(*) FROM rows WHERE total > 0 AND total <= reorder_level),
        'expiring_soon', (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL
                            AND days_to_expiry >= 0 AND days_to_expiry <= lead_time_days),
        'expired',       (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL AND days_to_expiry < 0)
      ),
      'reconcile_count', (
        SELECT count(*) FROM public.pos_stock_reconcile r
         WHERE r.merchant_id = p_merchant_id AND r.resolved_at IS NULL
      ),
      'reconcile', (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
                 'product_id', r.product_id,
                 'name', p2.name, 'name_ar', p2.name_ar, 'image_url', p2.image_url,
                 'till_qty', r.till_qty, 'copy_qty', r.copy_qty, 'delta', r.delta,
                 'taken_at', r.taken_at) ORDER BY abs(r.delta) DESC, p2.name), '[]'::jsonb)
          FROM public.pos_stock_reconcile r
          JOIN public.products p2 ON p2.id = r.product_id
         WHERE r.merchant_id = p_merchant_id AND r.resolved_at IS NULL
      ),
      'items', (
        SELECT COALESCE(jsonb_agg(
          jsonb_build_object(
            'id', r.id, 'name', r.name, 'name_ar', r.name_ar,
            'barcode', r.barcode, 'image_url', r.image_url,
            -- The merchant inventory screen renders the same rows it renders today, so
            -- the board carries the two product fields it needs. Without them the screen
            -- would show a price of zero for every product after the read moves here.
            'price', r.price, 'is_available', r.is_available,
            'shelf', r.shelf_qty, 'store', r.store_qty, 'total', r.total,
            'reorder_level', r.reorder_level, 'lead_time_days', r.lead_time_days,
            'tracks_expiry', r.tracks_expiry,
            'nearest_expiry', r.expiry_date, 'nearest_batch_no', r.batch_no,
            'days_to_expiry', r.days_to_expiry,
            'units_sold', r.units_sold, 'sale_moves', r.sale_moves,
            'first_sale_at', r.first_sale_at,
            'days_left', r.days_left, 'history_state', r.history_state,
            'needs_order', (r.total <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
            'expiry_alert', (r.days_to_expiry IS NOT NULL AND r.days_to_expiry <= r.lead_time_days),
            'low_stock_key', to_char(current_date, 'YYYY-MM-DD'),
            'expiry_key', CASE WHEN r.expiry_date IS NOT NULL
                               THEN to_char(r.expiry_date, 'YYYY-MM-DD') END
          ) ORDER BY r.total ASC, r.name), '[]'::jsonb)
        FROM rows r
      )
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) TO authenticated;
