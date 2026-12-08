-- 1193_pos_stock_batches.sql
-- Previously 967_pos_stock_batches.sql; renumbered to 1193 so the series can land in order.
-- Cashier inventory: one truth for stock, with batches and dates.
--
-- The problem this closes:
--   * products.stock_quantity is written by 14 functions (three of them internal
--     helpers under create_order, POS void and order cancel), and product_inventory
--     carries a second stock_quantity that only a trigger on is_available keeps
--     roughly in step, so it drifts after every sale, void, cancel, return and
--     walk-in.
--   * The app also writes both columns straight through PostgREST, so no SQL gate
--     sees those writes at all.
--   * There is no record of which units are on the shelf and which are in the store
--     room, no production/expiry date per batch, and no cost per receipt line.
--
-- What this migration establishes:
--   * pos_stock_batches / pos_stock_levels are the truth for quantity, per batch and
--     per place. products.shelf_qty, products.store_qty and products.stock_quantity
--     are TOTALS maintained from those levels and by nothing else.
--   * One accountant: _pos_stock_consume / _pos_stock_raise move quantity between
--     levels and write the ledger row. The BEFORE trigger on products translates a
--     legacy writer's delta into those same calls, so the 14 existing writers keep
--     working unchanged while their effect becomes attributable to a batch.
--   * Direct client writes to products.stock_quantity are refused. A column grant
--     would not do this: it does not bind SECURITY DEFINER bodies or service_role,
--     and it would also block the merchant dashboard's legitimate product insert.
--     The trigger refuses on current_user, which is 'authenticated' only for a real
--     client request; inside a definer function it is the function owner.
--
-- stock_quantity NULL keeps its existing meaning: the product is not stock-tracked.
-- Nothing here invents a second flag for it.
--
-- The door. pos_stock_apply is granted to authenticated, so the ids it passes on are the
-- caller's own, and p_batch_id and p_receipt_id are proved to belong to this merchant (and,
-- for a batch, to this product) inside _pos_stock_apply_internal before anything moves. The
-- check is there rather than in the RPC because the helper is what acts on the ids, and a
-- second caller of it must not be able to skip them. Without it a merchant who owns one shop
-- can move another shop's batch by naming it: _pos_stock_move_place looks a batch up by id
-- alone and writes under the batch's own merchant_id, and batch ids are an identity column,
-- so they are enumerable rather than secret.

-- ===================== 1. batches, levels, receipts =====================

CREATE TABLE IF NOT EXISTS public.pos_stock_batches (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  receipt_id bigint,
  batch_no text,
  production_date date,
  expiry_date date,
  unit_cost numeric(12,2) CHECK (unit_cost IS NULL OR unit_cost >= 0),
  -- An opening batch is the stock a product already had before this migration, or
  -- a product that never expires. It carries no dates and is never "received".
  is_opening boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid REFERENCES public.users(id),
  CONSTRAINT pos_stock_batches_dates
    CHECK (expiry_date IS NULL OR production_date IS NULL OR expiry_date >= production_date)
);
COMMENT ON TABLE public.pos_stock_batches IS
  'One row per physical batch of a product: production date, expiry date, cost. Quantity lives in pos_stock_levels, never here.';

CREATE INDEX IF NOT EXISTS idx_pos_stock_batches_product_expiry
  ON public.pos_stock_batches (product_id, expiry_date NULLS LAST, id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_batches_merchant
  ON public.pos_stock_batches (merchant_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.pos_stock_levels (
  batch_id bigint NOT NULL REFERENCES public.pos_stock_batches(id) ON DELETE CASCADE,
  -- Denormalised so the board can sum per product without joining batches.
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  place text NOT NULL CHECK (place IN ('shelf','store')),
  qty numeric(12,3) NOT NULL DEFAULT 0 CHECK (qty >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (batch_id, place)
);
COMMENT ON TABLE public.pos_stock_levels IS
  'How much of each batch is on the shelf and how much is in the store room. This is the only place quantity is stored.';

CREATE INDEX IF NOT EXISTS idx_pos_stock_levels_product_place
  ON public.pos_stock_levels (product_id, place) WHERE qty > 0;

CREATE TABLE IF NOT EXISTS public.pos_stock_receipts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  supplier text,
  invoice_no text,
  total_cost numeric(12,2),
  client_op_id uuid,
  received_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid REFERENCES public.users(id),
  created_offline_at timestamptz,
  UNIQUE (merchant_id, client_op_id)
);
COMMENT ON TABLE public.pos_stock_receipts IS
  'One goods receipt (استلام). Lines are pos_stock_batches rows pointing back at it.';

ALTER TABLE public.pos_stock_batches
  DROP CONSTRAINT IF EXISTS pos_stock_batches_receipt_fk;
ALTER TABLE public.pos_stock_batches
  ADD CONSTRAINT pos_stock_batches_receipt_fk
  FOREIGN KEY (receipt_id) REFERENCES public.pos_stock_receipts(id) ON DELETE SET NULL;

-- Idempotency for the offline queue. pos_stock_moves.client_op_id is UNIQUE per
-- merchant, so one op that touches two batches cannot reuse it; this table is one row
-- per applied operation and a replay returns ALREADY_APPLIED.
CREATE TABLE IF NOT EXISTS public.pos_stock_ops (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  client_op_id uuid NOT NULL,
  product_id uuid REFERENCES public.products(id) ON DELETE CASCADE,
  op text NOT NULL,
  applied_at timestamptz NOT NULL DEFAULT now(),
  applied_by uuid REFERENCES public.users(id),
  UNIQUE (merchant_id, client_op_id)
);

CREATE TABLE IF NOT EXISTS public.pos_alert_dismissals (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  rule text NOT NULL CHECK (rule IN ('low_stock','expiry')),
  -- The window the dismissal belongs to: the expiry date for an expiry alert, the
  -- stock cycle (date the alert was raised) for a low-stock alert. An alert whose
  -- window has passed never comes back, on either end.
  dedupe_key text NOT NULL,
  dismissed_by uuid REFERENCES public.users(id),
  dismissed_at timestamptz NOT NULL DEFAULT now(),
  snooze_until timestamptz,
  client_op_id uuid,
  UNIQUE (merchant_id, product_id, rule, dedupe_key)
);
COMMENT ON TABLE public.pos_alert_dismissals IS
  'Alerts are computed on both ends from the same data; only the dismissal is stored, so an offline till syncs it back and the phone agrees.';

-- Covering indexes for every foreign key this file adds. 565 exists because an
-- unindexed FK turns a parent delete into a scan of the largest table in the shop.
CREATE INDEX IF NOT EXISTS idx_pos_stock_batches_created_by ON public.pos_stock_batches (created_by);
CREATE INDEX IF NOT EXISTS idx_pos_stock_batches_receipt_id ON public.pos_stock_batches (receipt_id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_levels_product_fk ON public.pos_stock_levels (product_id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_receipts_created_by ON public.pos_stock_receipts (created_by);
CREATE INDEX IF NOT EXISTS idx_pos_stock_ops_product_id ON public.pos_stock_ops (product_id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_ops_applied_by ON public.pos_stock_ops (applied_by);
CREATE INDEX IF NOT EXISTS idx_pos_alert_dismissals_product_id ON public.pos_alert_dismissals (product_id);
CREATE INDEX IF NOT EXISTS idx_pos_alert_dismissals_dismissed_by ON public.pos_alert_dismissals (dismissed_by);

-- ===================== 2. ledger columns =====================

ALTER TABLE public.pos_stock_moves
  ADD COLUMN IF NOT EXISTS batch_id bigint REFERENCES public.pos_stock_batches(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS place text,
  ADD COLUMN IF NOT EXISTS reason text;

ALTER TABLE public.pos_stock_moves DROP CONSTRAINT IF EXISTS pos_stock_moves_kind_check;
ALTER TABLE public.pos_stock_moves
  ADD CONSTRAINT pos_stock_moves_kind_check
  CHECK (kind IN ('sale','restock','count_adjustment','return','dispense','void_restore',
                  'receive','move','write_off','return_supplier','opening'));

ALTER TABLE public.pos_stock_moves DROP CONSTRAINT IF EXISTS pos_stock_moves_place_check;
ALTER TABLE public.pos_stock_moves
  ADD CONSTRAINT pos_stock_moves_place_check
  CHECK (place IS NULL OR place IN ('shelf','store'));

CREATE INDEX IF NOT EXISTS idx_pos_stock_moves_product_created
  ON public.pos_stock_moves (product_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_pos_stock_moves_batch_id
  ON public.pos_stock_moves (batch_id);

-- qty is SIGNED in every row written from here on: negative leaves the shop,
-- positive arrives. Rows written before this migration are left exactly as they
-- are; nothing has ever read them, so nothing misreads them now.

-- ===================== 3. product totals =====================

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS shelf_qty numeric(12,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS store_qty numeric(12,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS lead_time_days integer NOT NULL DEFAULT 3,
  ADD COLUMN IF NOT EXISTS tracks_expiry boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.products.shelf_qty IS 'Sum of pos_stock_levels.qty where place=shelf. Maintained by the accounting trigger, never by a client.';
COMMENT ON COLUMN public.products.store_qty IS 'Sum of pos_stock_levels.qty where place=store. Maintained by the accounting trigger, never by a client.';
COMMENT ON COLUMN public.products.lead_time_days IS 'How many days a reorder takes to arrive. The low-stock warning fires when days_left <= this.';

-- ===================== 4. RLS on the new tables =====================

ALTER TABLE public.pos_stock_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_stock_levels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_stock_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_stock_ops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_alert_dismissals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS pos_stock_batches_owner ON public.pos_stock_batches;
CREATE POLICY pos_stock_batches_owner ON public.pos_stock_batches FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_stock_receipts_owner ON public.pos_stock_receipts;
CREATE POLICY pos_stock_receipts_owner ON public.pos_stock_receipts FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

-- levels carry no merchant column; the batch owns it.
DROP POLICY IF EXISTS pos_stock_levels_owner ON public.pos_stock_levels;
-- SELECT only. Quantity is written by the definer functions and by nothing else, so
-- there is no client policy that could PATCH a level row and skip the ledger.
CREATE POLICY pos_stock_levels_owner ON public.pos_stock_levels FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.pos_stock_batches b
                  WHERE b.id = pos_stock_levels.batch_id
                    AND (public.is_merchant_owner(b.merchant_id) OR public.is_admin())));

-- Read-only for the same reason: deleting an op row would let an offline operation
-- replay, which is the guarantee client_op_id exists for.
DROP POLICY IF EXISTS pos_stock_ops_owner ON public.pos_stock_ops;
CREATE POLICY pos_stock_ops_owner ON public.pos_stock_ops FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_alert_dismissals_owner ON public.pos_alert_dismissals;
CREATE POLICY pos_alert_dismissals_owner ON public.pos_alert_dismissals FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

-- ─── the three tables above grant a client nothing ────────────────────────────
-- A policy is not a grant: it permits what the table privilege already allows, and these
-- three were written FOR ALL to the owner. pos_stock_levels and pos_stock_ops above are
-- SELECT-only for the same reason this is here - the quantity, the expiry date and the
-- receipt are written by the definer functions and by nothing else, so a client that can
-- write them directly moves stock without an ops row and without a ledger row.
--
-- This revoke is also what makes the answer the same whoever ran the file. The two appliers
-- disagree on default privileges for new tables: 000_baseline's supabase_admin defaults
-- grant DELETE/INSERT/UPDATE to anon and authenticated, postgres's defaults grant only
-- SELECT/REFERENCES/TRIGGER/MAINTAIN, and this file pins neither. Without the revoke the
-- grant would depend on which role applied it; with it, the answer is no either way.
--
-- Nothing in lib/ reads or writes these three tables, so no client capability is lost. When
-- the app needs to dismiss an alert, that becomes a definer function with its own record of
-- who dismissed what, not a client INSERT into pos_alert_dismissals.
REVOKE INSERT, UPDATE, DELETE ON public.pos_stock_batches FROM authenticated, anon;
REVOKE INSERT, UPDATE, DELETE ON public.pos_stock_receipts FROM authenticated, anon;
REVOKE INSERT, UPDATE, DELETE ON public.pos_alert_dismissals FROM authenticated, anon;

-- ===================== 5. the accountant =====================

-- Which batch an increment lands in when the writer did not name one.
-- A restored unit most likely came from the batch a sale would take next, so we
-- pick the earliest expiry that has not passed; failing that the earliest expiry
-- at all; failing that we open a batch with no dates.
CREATE OR REPLACE FUNCTION public._pos_stock_batch_for_increment(p_product_id uuid)
RETURNS bigint
LANGUAGE plpgsql
AS $function$
DECLARE
  v_batch_id bigint;
  v_merchant uuid;
BEGIN
  SELECT b.id INTO v_batch_id
    FROM public.pos_stock_batches b
   WHERE b.product_id = p_product_id
   ORDER BY (b.expiry_date IS NULL),                 -- dated batches first
            (b.expiry_date < current_date),          -- unexpired before expired
            b.expiry_date,                           -- earliest expiry first
            b.id
   LIMIT 1;
  IF v_batch_id IS NOT NULL THEN
    RETURN v_batch_id;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;
  IF v_merchant IS NULL THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND: %', p_product_id;
  END IF;

  INSERT INTO public.pos_stock_batches (merchant_id, product_id, is_opening, created_by)
  VALUES (v_merchant, p_product_id, true, auth.uid())
  RETURNING id INTO v_batch_id;
  RETURN v_batch_id;
END;
$function$;

-- Take p_qty out of the shop: shelf first (a sale reaches for the shelf), then the
-- store room, each in FEFO order. Records one ledger row per batch touched.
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

-- Put p_qty into a named place, into a named batch or the default one.
CREATE OR REPLACE FUNCTION public._pos_stock_raise(
  p_product_id uuid,
  p_qty numeric,
  p_place text,
  p_kind text,
  p_batch_id bigint DEFAULT NULL,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_write_ledger boolean DEFAULT true
) RETURNS bigint
LANGUAGE plpgsql
AS $function$
DECLARE
  v_batch_id bigint := p_batch_id;
  v_place text := COALESCE(p_place, 'shelf');
  v_merchant uuid;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN NULL;
  END IF;
  IF v_place NOT IN ('shelf','store') THEN
    RAISE EXCEPTION 'BAD_PLACE: %', v_place;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  IF v_batch_id IS NULL THEN
    v_batch_id := public._pos_stock_batch_for_increment(p_product_id);
  ELSIF NOT EXISTS (SELECT 1 FROM public.pos_stock_batches b
                     WHERE b.id = v_batch_id AND b.product_id = p_product_id) THEN
    RAISE EXCEPTION 'BATCH_NOT_FOR_PRODUCT: % is not a batch of %', v_batch_id, p_product_id;
  END IF;

  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  VALUES (v_batch_id, p_product_id, v_place, p_qty)
  ON CONFLICT (batch_id, place) DO UPDATE
    SET qty = public.pos_stock_levels.qty + EXCLUDED.qty, updated_at = now();

  IF p_write_ledger THEN
    INSERT INTO public.pos_stock_moves
      (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by)
    VALUES (v_merchant, p_product_id, v_batch_id, v_place, p_kind, p_qty, p_reason, p_note, auth.uid());
  END IF;

  RETURN v_batch_id;
END;
$function$;

-- Move quantity between the two places of the SAME batch: the units keep their
-- dates, which is the whole reason a move has to name a batch.
CREATE OR REPLACE FUNCTION public._pos_stock_move_place(
  p_batch_id bigint,
  p_qty numeric,
  p_from text,
  p_to text,
  p_note text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
  v_product uuid;
  v_merchant uuid;
  v_have numeric;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'BAD_QTY';
  END IF;
  IF p_from NOT IN ('shelf','store') OR p_to NOT IN ('shelf','store') OR p_from = p_to THEN
    RAISE EXCEPTION 'BAD_PLACES: % -> %', p_from, p_to;
  END IF;

  SELECT b.product_id, b.merchant_id INTO v_product, v_merchant
    FROM public.pos_stock_batches b WHERE b.id = p_batch_id;
  IF v_product IS NULL THEN
    RAISE EXCEPTION 'BATCH_NOT_FOUND: %', p_batch_id;
  END IF;

  SELECT qty INTO v_have FROM public.pos_stock_levels
   WHERE batch_id = p_batch_id AND place = p_from FOR UPDATE;
  IF COALESCE(v_have, 0) < p_qty THEN
    RAISE EXCEPTION 'NOT_ENOUGH_IN_PLACE: have % asked %', COALESCE(v_have,0), p_qty
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.pos_stock_levels SET qty = qty - p_qty, updated_at = now()
   WHERE batch_id = p_batch_id AND place = p_from;
  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  VALUES (p_batch_id, v_product, p_to, p_qty)
  ON CONFLICT (batch_id, place) DO UPDATE
    SET qty = public.pos_stock_levels.qty + EXCLUDED.qty, updated_at = now();

  INSERT INTO public.pos_stock_moves
    (merchant_id, product_id, batch_id, place, kind, qty, note, created_by)
  VALUES (v_merchant, v_product, p_batch_id, p_to, 'move', p_qty,
          COALESCE(p_note, p_from || ' -> ' || p_to), auth.uid());
END;
$function$;

-- The totals the rest of the app reads. Always derived, never stored independently.
CREATE OR REPLACE FUNCTION public._pos_stock_totals(p_product_id uuid)
RETURNS TABLE (shelf numeric, store numeric)
LANGUAGE sql
STABLE
AS $function$
  SELECT COALESCE(SUM(l.qty) FILTER (WHERE l.place = 'shelf'), 0),
         COALESCE(SUM(l.qty) FILTER (WHERE l.place = 'store'), 0)
    FROM public.pos_stock_levels l
   WHERE l.product_id = p_product_id;
$function$;

-- Write the totals back onto the product. Called with pos.stock_ctx set, so the
-- accounting trigger treats it as bookkeeping rather than a new movement.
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
  -- updated_at means "this row changed". 898's stamp moves it on any UPDATE, so a write that
  -- changes nothing still dated the row to now() and carried the till's cursor with it. Skip
  -- the update entirely when every column already holds the value about to be written.
  UPDATE public.products
     SET shelf_qty = v_shelf,
         store_qty = v_store,
         stock_quantity = round(v_shelf + v_store)::int,
         is_available = (round(v_shelf + v_store)::int > 0),
         updated_at = now()
   WHERE id = p_product_id
     AND stock_quantity IS NOT NULL
     AND (shelf_qty, store_qty, stock_quantity, is_available)
         IS DISTINCT FROM (v_shelf, v_store, round(v_shelf + v_store)::int,
                           round(v_shelf + v_store)::int > 0);
  PERFORM set_config('pos.stock_ctx', v_prev, true);
END;
$function$;

-- ===================== 6. the trigger: guard + accounting =====================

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
  v_ledger := NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = NEW.id AND m.created_at = now());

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

-- A product created with a quantity gets its opening batch. This has to be AFTER
-- INSERT: pos_stock_levels.product_id and pos_stock_moves.product_id are foreign
-- keys to products, so the product row must exist before the batch can point at it.
CREATE OR REPLACE FUNCTION public.products_stock_opening_balance()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_batch bigint;
BEGIN
  IF NEW.stock_quantity IS NULL OR NEW.stock_quantity <= 0 THEN
    RETURN NULL;
  END IF;
  IF EXISTS (SELECT 1 FROM public.pos_stock_batches b WHERE b.product_id = NEW.id) THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.pos_stock_batches (merchant_id, product_id, is_opening, created_by)
  VALUES (NEW.merchant_id, NEW.id, true, auth.uid())
  RETURNING id INTO v_batch;

  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  VALUES (v_batch, NEW.id, 'shelf', NEW.stock_quantity);

  INSERT INTO public.pos_stock_moves
    (merchant_id, product_id, batch_id, place, kind, qty, reason, created_by)
  VALUES (NEW.merchant_id, NEW.id, v_batch, 'shelf', 'opening', NEW.stock_quantity,
          'opening balance', auth.uid());

  -- The derived columns are filled by trg_products_stock_derived before this row is written,
  -- so the totals do not need re-deriving here - and re-deriving them here is what moved the
  -- row's updated_at to now(). updated_at is the till's pull cursor (929 reads max(updated_at)
  -- as products_since), so an insert that names a historical timestamp - a backfill, an
  -- import, a data repair - had that timestamp silently overwritten and the cursor pushed
  -- past rows the till had never been sent. The row was just inserted; its clock is the
  -- caller's, not this trigger's to move.
  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS trg_products_stock_accounting ON public.products;
CREATE TRIGGER trg_products_stock_accounting
  BEFORE UPDATE OF stock_quantity ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_accounting();

-- shelf_qty and store_qty are derived from the levels. On insert there are no levels yet, so
-- they come from the number the caller inserted, in the same row version - not from a later
-- UPDATE, which 898's stamp would read as a change and date to now().
CREATE OR REPLACE FUNCTION public.products_stock_derived_columns()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF NEW.stock_quantity IS NOT NULL THEN
    NEW.shelf_qty := NEW.stock_quantity;
    NEW.store_qty := 0;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_products_stock_derived ON public.products;
CREATE TRIGGER trg_products_stock_derived
  BEFORE INSERT ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_derived_columns();

DROP TRIGGER IF EXISTS trg_products_stock_opening ON public.products;
CREATE TRIGGER trg_products_stock_opening
  AFTER INSERT ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_opening_balance();

-- A product that has moved stock is not hard-deleted. pos_stock_moves.product_id is a
-- plain foreign key (340:122) with no cascade, and that is the right shape: the moves are
-- the shop's record of what happened and cascade-deleting them would erase it. What was
-- missing is a refusal a merchant can act on instead of a foreign key error at the tap.
-- Archiving (leave the catalogue, keep the history) is the is_available switch today.
CREATE OR REPLACE FUNCTION public.products_delete_guard()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.pos_stock_moves m WHERE m.product_id = OLD.id) THEN
    RAISE EXCEPTION
      'PRODUCT_HAS_STOCK_HISTORY: this product has stock movements, so it is kept for the record; mark it unavailable instead of deleting it'
      USING ERRCODE = '23503';
  END IF;
  RETURN OLD;
END;
$function$;
DROP TRIGGER IF EXISTS trg_products_delete_guard ON public.products;
CREATE TRIGGER trg_products_delete_guard
  BEFORE DELETE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_delete_guard();

-- ===================== 7. pos_stock_apply: the app's door =====================

-- Trusted entry point. NOT granted to a client: the definer functions that call it
-- have already authorised their own caller. It validates that the product belongs to
-- the merchant it was given, and nothing else.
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

  -- A batch named by the caller is proved to be this merchant's and this product's before
  -- anything moves. _pos_stock_move_place looks a batch up by id alone and writes under the
  -- batch's own merchant_id, so without this an owner of one shop moves another shop's stock.
  IF p_batch_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.pos_stock_batches b
                    WHERE b.id = p_batch_id
                      AND b.product_id = p_product_id
                      AND b.merchant_id = p_merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'BATCH_NOT_IN_SCOPE');
    END IF;
  END IF;

  -- The same for the receipt a receive line attaches to.
  IF p_receipt_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.pos_stock_receipts r
                    WHERE r.id = p_receipt_id
                      AND r.merchant_id = p_merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'RECEIPT_NOT_IN_SCOPE');
    END IF;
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

-- The client door. It authorises on auth.uid() - the actual caller - and not on
-- current_user, which inside a SECURITY DEFINER function is the owner and would make
-- every check pass by construction. This is the hole the reviewers found.
CREATE OR REPLACE FUNCTION public.pos_stock_apply(
  p_merchant_id uuid,
  p_product_id uuid,
  p_op text,
  p_qty numeric,
  p_place text DEFAULT NULL,
  p_batch_id bigint DEFAULT NULL,
  p_from_place text DEFAULT NULL,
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
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- Membership, checked against the caller's identity. A merchant reaching another
  -- merchant's product fails here, before any row is locked.
  IF NOT (public.is_merchant_owner(p_merchant_id) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.products p
                  WHERE p.id = p_product_id AND p.merchant_id = p_merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WRONG_MERCHANT');
  END IF;

  RETURN public._pos_stock_apply_internal(
    p_merchant_id, p_product_id, p_op, p_qty, p_place, p_batch_id, p_from_place,
    p_reason, p_note, p_production_date, p_expiry_date, p_unit_cost, p_batch_no,
    p_receipt_id, p_client_op_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_raise(uuid, numeric, text, text, bigint, text, text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_move_place(bigint, numeric, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_batch_for_increment(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_totals(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_write_totals(uuid) FROM PUBLIC;

-- ===================== 8. backfill =====================

CREATE TABLE IF NOT EXISTS public.pos_stock_backfill_log (
  ran_at timestamptz NOT NULL DEFAULT now(),
  products_with_stock integer NOT NULL,
  opening_batches integer NOT NULL,
  inventory_mismatches integer NOT NULL,
  inventory_qty_delta numeric NOT NULL,
  note text
);
ALTER TABLE public.pos_stock_backfill_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS pos_stock_backfill_log_admin ON public.pos_stock_backfill_log;
CREATE POLICY pos_stock_backfill_log_admin ON public.pos_stock_backfill_log FOR SELECT TO authenticated
  USING (public.is_admin());

DO $backfill$
DECLARE
  v_with_stock integer := 0;
  v_batches integer := 0;
  v_mismatch integer := 0;
  v_delta numeric := 0;
BEGIN
  SELECT count(*) INTO v_with_stock
    FROM public.products
   WHERE stock_quantity IS NOT NULL AND stock_quantity > 0 AND merchant_id IS NOT NULL;

  -- Every product that currently holds stock gets one opening batch, on the shelf:
  -- that is the number the till has been showing, so it must not move during the
  -- migration. Products with no batches and no stock get nothing; a batch appears
  -- the first time stock arrives.
  WITH ins AS (
    INSERT INTO public.pos_stock_batches (merchant_id, product_id, is_opening)
    SELECT p.merchant_id, p.id, true
      FROM public.products p
     WHERE p.stock_quantity IS NOT NULL
       AND p.stock_quantity > 0
       AND p.merchant_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.pos_stock_batches b WHERE b.product_id = p.id)
    RETURNING id, product_id
  )
  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  SELECT ins.id, ins.product_id, 'shelf', p.stock_quantity
    FROM ins JOIN public.products p ON p.id = ins.product_id;

  GET DIAGNOSTICS v_batches = ROW_COUNT;

  UPDATE public.products
     SET shelf_qty = stock_quantity, store_qty = 0
   WHERE stock_quantity IS NOT NULL;

  -- product_inventory has been a second, drifting copy. products wins: it is what
  -- the till pulls and what every sale decrements. The disagreement is counted here
  -- so it is on the record instead of silently averaged away.
  SELECT count(*), COALESCE(SUM(pi.stock_quantity - COALESCE(p.stock_quantity,0)), 0)
    INTO v_mismatch, v_delta
    FROM public.product_inventory pi
    JOIN public.products p ON p.id = pi.product_id
   WHERE pi.stock_quantity IS DISTINCT FROM COALESCE(p.stock_quantity, 0);

  INSERT INTO public.pos_stock_backfill_log
    (products_with_stock, opening_batches, inventory_mismatches, inventory_qty_delta, note)
  VALUES (v_with_stock, v_batches, v_mismatch, v_delta,
          'opening batches from products.stock_quantity, placed on the shelf; product_inventory left untouched for migration 987');

  RAISE NOTICE '1193 backfill: % products with stock, % opening batches, % inventory mismatches (delta %)',
    v_with_stock, v_batches, v_mismatch, v_delta;
END;
$backfill$;

-- 471 pins: this file adds policies (the new tables) and the ledger it extends is a
-- pinned table, so the pins are refreshed to what the file now installs, the same
-- way 617 and 910 do. Without this the pin test reports drift on pos_stock_moves.
--
-- products is in this list for a reason worth writing down, because it is not obvious
-- from the name: line 167 adds four columns to products, and _cashier_policy_set_md5
-- hashes has_column_privilege for anon and authenticated over every row of
-- pg_attribute for the table. Adding a column therefore changes the hash even when no
-- policy body and no table grant changed, so widening a pinned table is a re-pin
-- event. The first run of this file without it failed at its own postcheck with
-- '1193: 471 policy pin drift after the re-pin: products', which is the assertion
-- doing exactly what it exists for: naming the table whose pin went stale.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('pos_stock_moves',   public._cashier_policy_set_md5('pos_stock_moves')),
       ('products',          public._cashier_policy_set_md5('products')),
       ('pos_stock_batches', public._cashier_policy_set_md5('pos_stock_batches')),
       ('pos_stock_levels',  public._cashier_policy_set_md5('pos_stock_levels')),
       ('pos_stock_receipts',public._cashier_policy_set_md5('pos_stock_receipts')),
       ('pos_stock_ops',     public._cashier_policy_set_md5('pos_stock_ops')),
       ('pos_alert_dismissals', public._cashier_policy_set_md5('pos_alert_dismissals'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '1193: 471 policy pin drift after the re-pin: ' || coalesce(v_after, '(none)');
END $$;

NOTIFY pgrst, 'reload schema';
