-- 1243_pos_stock_availability_expiry_and_scope.sql
-- Previously 986_pos_stock_expiry_and_scope.sql; renumbered to 1243 so the series can land in order.
-- Nine things the review found, all of them about a number that is confident and wrong.
--
-- 1. The derived columns could be written around the accountant. 1239 refuses a direct
--    write to products.shelf_qty and products.store_qty inside products_stock_accounting,
--    but attached that trigger to UPDATE OF stock_quantity only, so a statement that
--    changed nothing but shelf_qty never fired it. The columns are the numbers the board
--    prints and the baseline a count correction commits against, so they are re-attached
--    to all three columns here. The body needs no change: the refusal is the first thing
--    it does.
--
-- 2. A batch id has to prove it belongs to this product and this merchant. 1239 now carries
--    this check itself, at its own door, because public.pos_stock_apply is granted to
--    authenticated and hands the helper the caller's own ids; this file keeps it in the body it
--    re-emits and adds the expiry and availability work below. Without it, _pos_stock_move_place
--    looks a batch up by id alone, so a caller who owned one shop could move another shop's
--    batch by naming it.
--
-- 3. A receipt id has to prove the same thing, for the same reason: the receive branch attaches
--    a new batch to p_receipt_id.
--
-- 4. Expired stock is not sellable. _pos_stock_consume took the earliest expiry first,
--    which for a dead batch means it sold the dead one before the live one, and nothing
--    in the chain refused it. A sale now draws only from unexpired batches and says
--    EXPIRED_ONLY when that is all that is left. The paths that legitimately touch expired
--    stock (a write-off, a return to the supplier, a physical count, and the offline sale
--    that already happened at the till) say so explicitly.
--
-- 5. The board forecasts on sellable stock. days_left divided the whole stock, expired
--    batches included, so a product with nothing sellable behind it read "enough for two
--    days". It now divides what can actually be sold, and a product whose only stock is
--    expired carries stock_state = 'expired_only' with no days_left at all.
--
-- 6. is_available carried two meanings, sold out and withdrawn by the merchant, and one
--    boolean cannot hold both: at zero stock they coincide and the history is gone, so a
--    product hidden at five, sold to zero by another path and restocked came back on sale.
--    A withdrawal is now a recorded fact (products.withdrawn_at) and the availability is
--    derived from it and the stock. The accountant writes both; a merchant's own switch
--    still works and is recorded as a withdrawal the first time it is seen.
--
-- 7. A live sale took dead stock before fresh stock. The accountant's legacy branch passed
--    p_allow_expired = true to every writer, and _pos_stock_consume orders shelf before
--    store, undated before dated, then earliest expiry first, so the checkout drew the
--    expired batch ahead of the live one and the order completed. The allowance is now
--    derived from the writer rather than passed blind: a movement that is not a sale may
--    reach dead stock, because a write-off, a supplier return and a downward count all
--    exist to move it out, and a sale may reach it only when the replay marker
--    pos.stock_replay is set - which 1242's cashier_sync_push patch sets and nothing else
--    does. Neither kind nor ledger ownership can be the discriminator: 1242 gives the live
--    walk-in sale and the offline push the identical pair, kind 'sale' with ledger
--    'caller', so no formula over those two facts separates them. A writer that states
--    nothing is a live sale and is refused, which is the direction a default has to fall.
--    The offline replay keeps the allowance and the consume raises the readable flag
--    instead of refusing a sale the shop has already taken.
--
-- 8. Authorisation and consumption now agree on what is sellable. _price_order_line
--    authorised against products.stock_quantity, which counts expired units, so the gate
--    passed stock the consumption then refused. It now requires the same sum the
--    consumption draws from, and says EXPIRED_ONLY when the only stock left is dead.
--
-- 9. A withdrawal recorded was not a withdrawal respected. admin_upsert_product defaulted
--    p_is_available to true and wrote COALESCE(p_is_available, true), so an edit that never
--    mentioned availability turned a withdrawn product back on. The parameter defaults to
--    NULL and the write keeps the current value. The automatic hide at zero is untouched,
--    so a product nobody withdrew still follows the stock in both directions.
--
-- Numbering: 985 belongs to the cashier team, so this takes 1243.


-- ===================== 1. the derived columns, all three of them =====================

DROP TRIGGER IF EXISTS trg_products_stock_accounting ON public.products;
CREATE TRIGGER trg_products_stock_accounting
  BEFORE UPDATE OF stock_quantity, shelf_qty, store_qty ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_accounting();

COMMENT ON COLUMN public.products.shelf_qty IS
  'Sum of pos_stock_levels.qty where place=shelf. Maintained by the accounting trigger; a direct write is refused by it.';
COMMENT ON COLUMN public.products.store_qty IS
  'Sum of pos_stock_levels.qty where place=store. Maintained by the accounting trigger; a direct write is refused by it.';


-- ===================== 1b. withdrawn is a fact, sold out is a derivation =====================

-- Until now is_available was both. A merchant withdrawing a product and the accountant
-- deriving "the shelf is empty" wrote the same false, so nothing could tell them apart, and
-- the two paths disagreed about what to do next: the derivation relisted a withdrawn
-- product as soon as stock came back. The column records the merchant's decision; the
-- derivation reads it. Every caller that tests is_available IS NOT TRUE is unchanged.
--
-- A note on the rename, because the next person will be tempted: this file was
-- 1243_pos_stock_expiry_and_scope.sql until it grew a products column. Renaming it is safe
-- only because it has never been applied to any target, so no registry row records its
-- stem. The registry keys identity and high-water on the number, but its `name` column is
-- compared against the file's stem on reconcile - so renaming a migration that has run
-- anywhere is a mismatch, and this licence expires the moment this file applies once.
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS withdrawn_at timestamptz;
COMMENT ON COLUMN public.products.withdrawn_at IS
  'When the merchant took this product off sale by hand. NULL means no withdrawal on record, and is_available is then derived from the stock. Cleared by putting the product back on sale.';

-- The pin is re-taken here, and the reason is the column and nothing else. 471's md5 is
-- three inputs - the policy set, the RLS flags, and the anon/authenticated privileges
-- enumerated per column - so adding a column changes the hash while no policy body and no
-- table grant moved. 1239 wrote the same note for the same reason when it widened this
-- table, and its postcheck failed with '471 policy pin drift after the re-pin: products'
-- the first time it ran without one. Nothing in 1239-1243 issues a GRANT, REVOKE, CREATE
-- POLICY or ALTER POLICY naming public.products, and the only ALTER TABLE on it since
-- 1239's pin is this one, so the drift CI reported is the new column appearing in the
-- column list. Re-taking a pin is the one act here that can make a real privilege change
-- look like maintenance, so: if the drift ever names products again and no column was
-- added, that is a finding and not a re-pin.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- The backfill is an inference and says so. A row that is unavailable while it still holds
-- stock is one the derivation could not have produced, so a person made it unavailable: the
-- best reading of history available. It will also catch a row that is unavailable because
-- of an old bug or a bad import rather than a decision, which is why it is a starting point
-- and not a record of fact - a merchant reverses it by withdrawing or re-listing.
--
-- The asymmetry is deliberate. Unavailable at zero stays sold out (withdrawn_at NULL)
-- because there the two meanings are already indistinguishable, and defaulting to withdrawn
-- would hide real stock from customers who could actually buy it. That is the
-- safer-sounding wrong answer and it is the one this backfill refuses.
UPDATE public.products
   SET withdrawn_at = now()
 WHERE is_available IS FALSE
   AND COALESCE(stock_quantity, 0) > 0
   AND withdrawn_at IS NULL;

-- The app's own hide path writes is_available, so it is translated rather than deprecated:
-- a person's false becomes a recorded withdrawal, a person's true clears it, and the
-- accountant's derived false at zero stock does not become a withdrawal it never was. It
-- fires after trg_products_stock_accounting (a before w), so it sees the derived value.
CREATE OR REPLACE FUNCTION public.products_withdrawn_switch()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF NEW.is_available IS NOT DISTINCT FROM OLD.is_available THEN
    RETURN NEW;
  END IF;
  IF NEW.is_available IS FALSE THEN
    -- Off sale while it still holds stock is a decision; off sale at zero is the
    -- derivation, and a false that already has a withdrawal on record needs nothing.
    IF COALESCE(NEW.stock_quantity, 0) > 0 AND NEW.withdrawn_at IS NULL THEN
      NEW.withdrawn_at := now();
    END IF;
  ELSE
    NEW.withdrawn_at := NULL;
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_products_withdrawn_switch ON public.products;
CREATE TRIGGER trg_products_withdrawn_switch
  BEFORE UPDATE OF is_available ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_withdrawn_switch();


-- ===================== 2. the flag a person reads =====================

-- An offline sale that comes out of an expired batch is allowed to land, because the
-- money already moved at the till. That exception has to be visible somewhere a person
-- looks, or it is a silent exception in a table nobody opens. This is that place: the
-- accountant writes one row per batch it took expired units from, the merchant reads it
-- on the product card, and the ledger row says it in words as well.
CREATE TABLE IF NOT EXISTS public.pos_stock_flags (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  batch_id bigint REFERENCES public.pos_stock_batches(id) ON DELETE SET NULL,
  kind text NOT NULL CHECK (kind IN ('expired_sale')),
  qty numeric(12,3) NOT NULL,
  place text,
  noted_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid REFERENCES public.users(id)
);
COMMENT ON TABLE public.pos_stock_flags IS
  'Movements a person has to see. Today: a sale that came out of a batch already past its date. Written by the accountant, never by a client.';

CREATE INDEX IF NOT EXISTS idx_pos_stock_flags_product_noted ON public.pos_stock_flags (product_id, noted_at DESC);
CREATE INDEX IF NOT EXISTS idx_pos_stock_flags_merchant_noted ON public.pos_stock_flags (merchant_id, noted_at DESC);
CREATE INDEX IF NOT EXISTS idx_pos_stock_flags_batch_id ON public.pos_stock_flags (batch_id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_flags_created_by ON public.pos_stock_flags (created_by);

ALTER TABLE public.pos_stock_flags ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS pos_stock_flags_read ON public.pos_stock_flags;
CREATE POLICY pos_stock_flags_read ON public.pos_stock_flags FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('pos_stock_flags', public._cashier_policy_set_md5('pos_stock_flags'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();


-- ===================== 3. expired stock is not sellable =====================

-- The old six-argument body is dropped rather than left beside the new one: a function
-- with a defaulted seventh argument would make every six-argument call ambiguous.
DROP FUNCTION IF EXISTS public._pos_stock_consume(uuid, numeric, text, text, text, boolean);

CREATE OR REPLACE FUNCTION public._pos_stock_consume(
  p_product_id uuid,
  p_qty numeric,
  p_kind text,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_write_ledger boolean DEFAULT true,
  p_allow_expired boolean DEFAULT false
) RETURNS numeric
LANGUAGE plpgsql
AS $function$
DECLARE
  v_need numeric := p_qty;
  v_take numeric;
  v_left numeric;
  v_row record;
  v_merchant uuid;
  v_dead numeric;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN 0;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  FOR v_row IN
    SELECT l.batch_id, l.place, l.qty, b.expiry_date
      FROM public.pos_stock_levels l
      JOIN public.pos_stock_batches b ON b.id = l.batch_id
     WHERE l.product_id = p_product_id
       AND l.qty > 0
       -- A dead batch is not stock a sale can take. The callers that must reach it
       -- (write-off, supplier return, count, and a sale that already happened offline)
       -- pass p_allow_expired.
       AND (p_allow_expired
            OR b.expiry_date IS NULL
            OR b.expiry_date >= current_date)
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
    -- Only a sale out of a dead batch is an exception. A write-off or a count that
    -- clears expired stock is the expected action and is not flagged.
    IF p_kind = 'sale'
       AND v_row.expiry_date IS NOT NULL AND v_row.expiry_date < current_date THEN
      INSERT INTO public.pos_stock_flags
        (merchant_id, product_id, batch_id, kind, qty, place, created_by)
      VALUES (v_merchant, p_product_id, v_row.batch_id, 'expired_sale', v_take,
              v_row.place, auth.uid());
    END IF;
    IF p_write_ledger THEN
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by)
      -- An offline sale that already happened is allowed to take expired stock, and
      -- the row says so in words a person reads on the ledger, because a flag nobody
      -- sees is a silent exception.
      VALUES (v_merchant, p_product_id, v_row.batch_id, v_row.place, p_kind,
              -v_take, p_reason,
              CASE WHEN p_kind = 'sale'
                    AND v_row.expiry_date IS NOT NULL AND v_row.expiry_date < current_date
                   THEN COALESCE(p_note || ' | ', '') || 'sold from a batch that expired ' || to_char(v_row.expiry_date, 'YYYY-MM-DD')
                   ELSE p_note END,
              auth.uid());
    END IF;
    v_need := v_need - v_take;
  END LOOP;

  IF v_need > 0 THEN
    IF NOT p_allow_expired THEN
      SELECT COALESCE(SUM(l.qty), 0) INTO v_dead
        FROM public.pos_stock_levels l
        JOIN public.pos_stock_batches b ON b.id = l.batch_id
       WHERE l.product_id = p_product_id
         AND l.qty > 0
         AND b.expiry_date IS NOT NULL
         AND b.expiry_date < current_date;
      IF v_dead > 0 THEN
        RAISE EXCEPTION 'EXPIRED_ONLY: asked %, % of it is past its date. Withdraw the expired batch (write_off) and receive a fresh one before selling it.',
          p_qty, v_dead
          USING ERRCODE = '22023';
      END IF;
    END IF;
    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';
  END IF;

  RETURN p_qty;
END;
$function$;

REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean) FROM PUBLIC;


-- ===================== 4. the accountant passes "already happened" through =====================

-- The body is 1239's with the 1242 ledger-ownership fix in it, plus one change: whether a
-- consumption may reach a dead batch. The old text passed true to everyone, so a live sale
-- took the expired batch before the fresh one. The first replacement derived the answer from
-- the kind and the ledger ownership, and that cannot work: 1242 gives the live walk-in
-- (staff_create_walk_in_sale) and the offline replay (cashier_sync_push) the identical pair,
-- kind 'sale' with ledger 'caller', so no formula over those two facts separates them. The
-- difference is a fact only the replay states, so 1242's cashier_sync_push patch sets
-- pos.stock_replay and nothing else does. Here: a non-sale movement may reach dead stock (a
-- write-off, a supplier return and a downward count all exist to move it out); a sale may
-- reach it only when the replay marker is set. A writer that states nothing is a live sale
-- and is refused, which is the direction a default has to fall.
-- The accountant is re-created whole below, which is the one shape that can replace
-- somebody else's fix without noticing. 1242 rewrote this body to make each writer
-- state the ledger ownership and the kind; that surgery lives nowhere else, so this
-- asserts the body being replaced IS 1242's output before replacing it, and asserts
-- afterwards that what is installed is what this file promised. The first assertion
-- is the entitlement to replace; the second is the proof of the replacement.
DO $acct_pre_image$
DECLARE
  v_oid oid := to_regprocedure('public.products_stock_accounting()');
  v_src text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1215: products_stock_accounting is missing (1211 not applied)';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  -- This pin covers the comments inside the body too. Comments in it name other migrations
  -- by number; when one of those numbers changes (a renumber) the length stays the same and
  -- the digest moves, so recompute the pin whenever a number in those comments changes.
  -- Skip only when the live body IS this file's body. A body that merely carries the
  -- derivation is not this body, and skipping it would replace it below with the
  -- pre-image never checked.
  IF md5(v_src) = '51d579c51388afb681d8ed4c599983d2' AND length(v_src) = 7485 THEN
    RAISE NOTICE '1215: the installed accountant is already this body (prosrc md5 %, % characters), pre-image not re-asserted',
      md5(v_src), length(v_src);
  ELSIF position($p$(v_kind <> 'sale') OR v_replay$p$ IN v_src) > 0 THEN
    RAISE EXCEPTION '1215: the live accountant carries this file''s derivation but is not this file''s body (live prosrc md5 %, prosrc length %; expected prosrc md5 51d579c51388afb681d8ed4c599983d2, prosrc length 7485) - it was changed by something else, and that change needs its own migration',
      md5(v_src), length(v_src);
  ELSE
    ASSERT position($p$v_ledger := COALESCE(current_setting('pos.stock_ledger', true), '') <> 'caller';$p$ IN v_src) > 0,
      '1215: the live accountant is not 1214''s body (no stated ledger ownership) - re-check before replacing it';
    ASSERT position($p$v_ledger := NOT EXISTS ($p$ IN v_src) = 0,
      '1215: the live accountant still infers ledger ownership from timing; 1214 did not run';
  END IF;
END $acct_pre_image$;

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
  v_stated_kind text;
  v_kind text;
  v_replay boolean;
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
  IF current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION
      'STOCK_WRITE_REFUSED: stock is written through pos_stock_apply or the cashier RPCs, not by a direct table write'
      USING ERRCODE = '42501';
  END IF;

  -- 6b. Tracking transitions, defined rather than left to arithmetic.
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

  -- Who owns the ledger row is stated by the writer, not inferred from timing. The old
  -- test ("a movement already exists at now()") only held for writers that inserted
  -- their movement before updating the product; the three that insert afterwards wrote
  -- a second, wrong-kind row through this trigger. 1214 replaced it; it is stated here
  -- because this file re-creates the body.
  v_ledger := COALESCE(current_setting('pos.stock_ledger', true), '') <> 'caller';

  IF v_delta < 0 THEN
    v_stated_kind := NULLIF(current_setting('pos.stock_kind', true), '');
    v_kind := COALESCE(v_stated_kind, 'sale');
    -- A live sale may not take a dead batch; a replay of a sale that already happened may,
    -- because its money moved at the till and the sale has to reach the books either way.
    -- Those two are the same statement with the same stated kind and the same ledger
    -- ownership - 1214 gives the walk-in and cashier_sync_push the identical pair - so the
    -- difference cannot be derived from either of them. It is a fact only the replay states.
    -- The marker is positive and 1214's cashier_sync_push patch is the only thing that sets
    -- it, so a writer that says nothing is treated as a live sale and refused.
    v_replay := COALESCE(current_setting('pos.stock_replay', true), '') = '1';
    PERFORM public._pos_stock_consume(NEW.id, -v_delta,
              v_kind,
              NULL, 'legacy writer', v_ledger,
              -- Only a sale is restricted to sellable stock. A write-off, a supplier return
              -- and a downward count all exist to move dead stock out, and a count has to
              -- reach what is on the shelf whatever its date.
              (v_kind <> 'sale') OR v_replay);
  ELSE
    PERFORM public._pos_stock_raise(NEW.id, v_delta, 'shelf',
              COALESCE(NULLIF(current_setting('pos.stock_kind', true), ''), 'restock'),
              NULL, NULL, 'legacy writer', v_ledger);
  END IF;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);

  SELECT t.shelf, t.store INTO v_shelf, v_store
    FROM public._pos_stock_totals(NEW.id) t;
  NEW.shelf_qty := v_shelf;
  NEW.store_qty := v_store;
  NEW.stock_quantity := round(v_shelf + v_store)::int;
  NEW.updated_at := now();

  -- 6c. is_available follows the stock, in both directions. 617's adjust_stock derived it
  -- from the quantity and this branch replaced that path without carrying the line, so a
  -- product sold down to zero through _price_order_line - which is the path every till
  -- sale and every storefront checkout takes - stayed on sale and the shop kept offering
  -- what it could not fill. _pos_stock_write_totals carries the same line, but only
  -- pos_stock_apply calls it, which is why the first fix left the main path broken.
  --
  -- Both conditions are load-bearing, and neither asks anything of the caller. A statement
  -- that moved is_available itself (NEW differs from OLD) is a person hiding or archiving
  -- the product, so the derivation must not undo it. A value that already disagreed with
  -- the stock it had (OLD.is_available <> OLD.stock_quantity > 0) is also a person's
  -- decision, because the derivation can never produce it, so it is left alone rather than
  -- re-derived to whatever the new number implies. A NULL is not a value the derivation
  -- produces either; it already reads as off sale to every caller that tests IS NOT TRUE,
  -- so it stays as it is instead of being switched on here.
  --
  -- Known limit, stated rather than left to be found: is_available carries two meanings,
  -- sold out and withdrawn by the merchant, and one boolean cannot hold both. A product
  -- hidden while it still had stock, then sold down to zero by another path, then
  -- restocked, comes back on sale, because at zero the two meanings coincide. Separating
  -- them needs a column of its own rather than a cleverer condition here.
  IF NEW.is_available IS NOT DISTINCT FROM OLD.is_available
     AND OLD.is_available IS NOT DISTINCT FROM
         ((OLD.withdrawn_at IS NULL) AND (COALESCE(OLD.stock_quantity, 0) > 0)) THEN
    NEW.is_available := (NEW.withdrawn_at IS NULL AND round(v_shelf + v_store)::int > 0);
  ELSIF NEW.is_available IS NOT DISTINCT FROM OLD.is_available
        AND NEW.is_available IS FALSE AND NEW.withdrawn_at IS NULL THEN
    -- Off sale while it held stock, and no withdrawal recorded: this is the value only a
    -- person can produce, so record it as theirs now. Without this line the decision is
    -- indistinguishable from "sold out" the moment the stock reaches zero, and the next
    -- restock would relist the product.
    NEW.withdrawn_at := now();
  END IF;

  RETURN NEW;
END;
$function$;

-- What is installed, read back from pg_proc: the expired allowance is the replay marker,
-- not ledger ownership, and the timing-based ledger test is gone.
DO $acct_post_image$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = to_regprocedure('public.products_stock_accounting()');
  ASSERT position($p$(v_kind <> 'sale') OR v_replay$p$ IN v_src) > 0,
    '1215: the installed accountant does not allow dead stock to a non-sale, or to a replay';
  ASSERT position($p$current_setting('pos.stock_replay', true)$p$ IN v_src) > 0,
    '1215: the installed accountant does not read the replay marker, so a live sale and an offline replay cannot be told apart';
  ASSERT position($p$(v_kind = 'sale' AND v_ledger)$p$ IN v_src) = 0,
    '1215: the installed accountant still keys the allowance on ledger ownership, which the live walk-in and the offline push both state';
  ASSERT position($p$v_stated_kind IS DISTINCT FROM 'sale'$p$ IN v_src) = 0,
    '1215: the installed accountant still derives the allowance from the kind alone, so an offline sale of expired stock is refused';
  ASSERT position($p$pos.stock_ledger$p$ IN v_src) > 0,
    '1215: the installed accountant does not read the writer''s stated ledger ownership';
END $acct_post_image$;



-- ===================== 4b. the same rule at the other door =====================

-- _pos_stock_write_totals is the apply path's version of 6c, and it derived is_available
-- unconditionally: a merchant who withdrew a product and then booked stock in through
-- pos_stock_apply had it put back on sale. Re-created here rather than edited in 1239
-- because 1239's body is what the chain pins, and a pinned body that changes underneath
-- its pin leaves the pin meaning nothing. The guard is the consistency test alone: there
-- is no incoming statement to compare against here, this function is the writer, so it
-- derives when the value the row already holds is one the derivation could have produced
-- and leaves a value that disagrees with its own stock alone. The rest is 1239's body.
CREATE OR REPLACE FUNCTION public._pos_stock_write_totals(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
  v_shelf numeric;
  v_store numeric;
  v_total int;
  v_prev text := COALESCE(current_setting('pos.stock_ctx', true), '');
  v_was_available boolean;
  v_was_stock int;
  v_was_withdrawn timestamptz;
  v_derivable boolean;
BEGIN
  SELECT t.shelf, t.store INTO v_shelf, v_store FROM public._pos_stock_totals(p_product_id) t;
  SELECT p.is_available, p.stock_quantity, p.withdrawn_at
    INTO v_was_available, v_was_stock, v_was_withdrawn
    FROM public.products p WHERE p.id = p_product_id;
  v_total := round(v_shelf + v_store)::int;
  v_derivable := v_was_available IS NOT DISTINCT FROM
                 ((v_was_withdrawn IS NULL) AND (COALESCE(v_was_stock, 0) > 0));
  PERFORM set_config('pos.stock_ctx', 'totals', true);
  UPDATE public.products
     SET shelf_qty = v_shelf,
         store_qty = v_store,
         stock_quantity = v_total,
         is_available = CASE WHEN v_derivable
                             THEN (v_was_withdrawn IS NULL AND v_total > 0)
                             ELSE is_available END,
         withdrawn_at = CASE WHEN v_derivable THEN withdrawn_at
                             WHEN v_was_available IS FALSE AND v_was_withdrawn IS NULL THEN now()
                             ELSE withdrawn_at END,
         updated_at = now()
   WHERE id = p_product_id
     AND stock_quantity IS NOT NULL
     -- updated_at means "this row changed", and 898's stamp moves it on any UPDATE. A write
     -- that leaves every column where it already was must not date the row to now(): the till
     -- reads max(updated_at) as its pull cursor, so a no-op moved the cursor past rows it had
     -- never been sent. Write only when something actually differs.
     AND (   shelf_qty      IS DISTINCT FROM v_shelf
          OR store_qty      IS DISTINCT FROM v_store
          OR stock_quantity IS DISTINCT FROM v_total
          OR (v_derivable
              AND is_available IS DISTINCT FROM (v_was_withdrawn IS NULL AND v_total > 0))
          OR (NOT v_derivable
              AND v_was_available IS FALSE
              AND v_was_withdrawn IS NULL));
  PERFORM set_config('pos.stock_ctx', v_prev, true);
END;
$function$;


-- ===================== 5. a batch and a receipt have to prove their scope =====================

CREATE OR REPLACE FUNCTION public._pos_stock_apply_internal(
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
  -- anything moves - the check 1211 carries, kept here because this file replaces the body.
  -- _pos_stock_move_place looks a batch up by id alone, so owning one shop was enough to move
  -- another shop's batch without it.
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
  -- stock twice. The key is claimed BEFORE any stock moves, so a replay cannot
  -- slip between the check and the write. The whole call is one transaction: if it
  -- fails, the claim goes with it.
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
    IF p_reason IS NULL THEN
      PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);
      RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
    END IF;
    -- The baseline is the batches, not the derived columns, so a count cannot be
    -- committed against a number something else wrote.
    SELECT t.shelf + t.store INTO v_batch_before
      FROM public._pos_stock_totals(p_product_id) t;
    IF p_qty > v_batch_before THEN
      PERFORM public._pos_stock_raise(p_product_id, p_qty - v_batch_before,
                                      COALESCE(p_place,'shelf'), 'count_adjustment', v_batch, p_reason, p_note);
    ELSIF p_qty < v_batch_before THEN
      -- A physical count covers what is on the shelf, expired or not.
      PERFORM public._pos_stock_consume(p_product_id, v_batch_before - p_qty,
                                        'count_adjustment', p_reason, p_note,
                                        p_allow_expired => true);
    END IF;

  ELSIF p_op = 'write_off' OR p_op = 'return_supplier' THEN
    -- These two exist to take expired stock out of the shop.
    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note,
                                      p_allow_expired => true);

  ELSIF p_op = 'sale' THEN
    -- A sale takes only what can be sold. When all that is left is expired, this
    -- raises EXPIRED_ONLY and the screen has to withdraw the batch instead.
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


-- ===================== 6. the board forecasts on what can be sold =====================

-- days_left divided the whole stock, so a product whose only stock was expired read as
-- "enough for two days" while the board's own expiry counter said the batch was dead.
-- A forecast is only worth showing when there is something behind it: sellable is the
-- quantity in batches that are undated or still in date, and everything the merchant
-- reads as "do I have enough" is computed from it.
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
    ), sellable AS (
      -- The stock a sale can actually take. An expired batch is not in it.
      SELECT bt.product_id, SUM(bt.qty) AS qty
        FROM batch_tot bt
       WHERE bt.expiry_date IS NULL OR bt.expiry_date >= current_date
       GROUP BY bt.product_id
    ), flagged AS (
      -- Units that left the shop out of a batch that was already past its date. The
      -- merchant sees these on the card; they are the exception the offline path allows.
      SELECT f.product_id, SUM(f.qty) AS qty
        FROM public.pos_stock_flags f
       WHERE f.merchant_id = p_merchant_id
         AND f.noted_at >= now() - make_interval(days => v_days)
       GROUP BY f.product_id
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
             COALESCE(sl.qty, 0) AS sellable,
             CASE WHEN COALESCE(p.stock_quantity, 0) <= 0 THEN 'empty'
                  WHEN COALESCE(sl.qty, 0) <= 0 THEN 'expired_only'
                  ELSE 'ok' END AS stock_state,
             COALESCE(p.reorder_level, p_default_level) AS reorder_level,
             p.lead_time_days, p.tracks_expiry,
             n.expiry_date, n.batch_no,
             (n.expiry_date - current_date) AS days_to_expiry,
             COALESCE(fl.qty, 0) AS expired_sold,
             COALESCE(s.units, 0) AS units_sold,
             COALESCE(s.moves, 0) AS sale_moves,
             f.first_at AS first_sale_at,
             -- Two gates, and the second one is new here: enough history to divide by,
             -- and something sellable to divide. Neither alone earns a confident number.
             CASE WHEN COALESCE(sl.qty, 0) > 0
                   AND COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN floor(COALESCE(sl.qty, 0) / (s.units::numeric / v_days))
             END AS days_left,
             CASE WHEN COALESCE(sl.qty, 0) > 0
                   AND COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN 'ok' ELSE 'not_enough'
             END AS history_state
        FROM public.products p
        LEFT JOIN sold s ON s.product_id = p.id
        LEFT JOIN first_sale f ON f.product_id = p.id
        LEFT JOIN sellable sl ON sl.product_id = p.id
        LEFT JOIN flagged fl ON fl.product_id = p.id
        LEFT JOIN nearest n ON n.product_id = p.id
       WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL
    )
    SELECT jsonb_build_object(
      'ok', true,
      'generated_at', now(),
      'counters', jsonb_build_object(
        'products',      (SELECT count(*) FROM rows),
        'out_of_stock',  (SELECT count(*) FROM rows WHERE stock_state IN ('empty','expired_only')),
        'low',           (SELECT count(*) FROM rows WHERE stock_state = 'ok'
                            AND sellable > 0 AND sellable <= reorder_level),
        'expiring_soon', (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL
                            AND days_to_expiry >= 0 AND days_to_expiry <= lead_time_days),
        'expired',       (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL AND days_to_expiry < 0),
        'expired_only',  (SELECT count(*) FROM rows WHERE stock_state = 'expired_only'),
        'expired_sold_units', (SELECT COALESCE(SUM(expired_sold), 0) FROM rows)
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
            'price', r.price, 'is_available', r.is_available,
            'shelf', r.shelf_qty, 'store', r.store_qty,
            'total', r.total, 'sellable', r.sellable, 'stock_state', r.stock_state,
            'reorder_level', r.reorder_level, 'lead_time_days', r.lead_time_days,
            'tracks_expiry', r.tracks_expiry,
            'nearest_expiry', r.expiry_date, 'nearest_batch_no', r.batch_no,
            'days_to_expiry', r.days_to_expiry,
            'units_sold', r.units_sold, 'sale_moves', r.sale_moves,
            'expired_sold_units', r.expired_sold,
            'first_sale_at', r.first_sale_at,
            'days_left', r.days_left, 'history_state', r.history_state,
            -- A product with nothing sellable needs an order whatever its total says.
            'needs_order', (r.stock_state = 'expired_only'
                            OR r.sellable <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
            'expiry_alert', (r.days_to_expiry IS NOT NULL AND r.days_to_expiry <= r.lead_time_days),
            'low_stock_key', to_char(current_date, 'YYYY-MM-DD'),
            'expiry_key', CASE WHEN r.expiry_date IS NOT NULL
                               THEN to_char(r.expiry_date, 'YYYY-MM-DD') END
          ) ORDER BY r.stock_state <> 'ok' DESC, r.total ASC, r.name), '[]'::jsonb)
        FROM rows r
      )
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) TO authenticated;

-- ===================== 7. authorisation and consumption agree on sellable stock =====================

-- The second end of the change section 4 starts. The accountant above stops a live sale
-- from drawing on a dead batch; this stops the sale from being authorised in the first
-- place. Until both were in, _price_order_line's gate was `stock_quantity >= v_qty`, and
-- stock_quantity counts expired units, so a product whose only stock was expired passed the
-- gate and the customer was shown stock he could not be sold. The gate is now the same sum
-- the consumption draws from: the batch levels whose date has not passed. A tracked product
-- with no batch rows at all is left to stock_quantity, so a backfill gap cannot make every
-- order fail. That fallback is a deliberate hole in the expiry check, and it is temporary by
-- intent: it closes when every tracked product has batch rows, at which point it becomes a
-- refusal. A backfill that never runs must not become a permanent permission to sell expired
-- stock, so the condition is written here rather than left to be rediscovered.
CREATE OR REPLACE FUNCTION public._pos_stock_sellable(p_product_id uuid)
RETURNS integer
LANGUAGE sql
STABLE
AS $function$
  SELECT COALESCE(SUM(l.qty), 0)::int
    FROM public.pos_stock_levels l
    JOIN public.pos_stock_batches b ON b.id = l.batch_id
   WHERE l.product_id = p_product_id
     AND l.qty > 0
     AND (b.expiry_date IS NULL OR b.expiry_date >= current_date);
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_sellable(uuid) FROM PUBLIC;

DO $_price_order_line_sellable$
DECLARE
  v_oid oid := to_regprocedure('public._price_order_line(uuid, jsonb, boolean)');
  v_src text;
  v_def text;
  v_gate text;
  v_gate_new text;
  v_raise text;
  v_raise_new text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1215: _price_order_line is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%_pos_stock_sellable%' THEN
    RAISE NOTICE '1215: _price_order_line already authorises against sellable stock, skipped';
    RETURN;
  END IF;

  v_gate := $o$    UPDATE public.products
       SET stock_quantity = stock_quantity - v_qty, updated_at = now()
     WHERE id = v_product.id AND stock_quantity >= v_qty;
    GET DIAGNOSTICS v_rows = ROW_COUNT;$o$;
  ASSERT position(v_gate IN v_src) > 0,
    '1215: the guarded decrement in _price_order_line is not the body 1214 installed - re-pin before rewriting';
  IF (length(v_src) - length(replace(v_src, v_gate, ''))) <> length(v_gate) THEN
    RAISE EXCEPTION '1215: the guarded decrement in _price_order_line appears more than once';
  END IF;
  v_gate_new := $n$    UPDATE public.products
       SET stock_quantity = stock_quantity - v_qty, updated_at = now()
     WHERE id = v_product.id
       AND stock_quantity >= v_qty
       -- The same notion of stock the consumption uses. Without this the gate passes a
       -- product whose only stock is dead, and the accountant then refuses the write -
       -- a wrong order turned into a failed one at submit instead of a closed door.
       -- The OR is a named hole: a tracked product with no batch rows at all is still
       -- measured by stock_quantity, because a backfill gap must not take the shop
       -- offline. It becomes a refusal once every tracked product has batch rows.
       AND (public._pos_stock_sellable(v_product.id) >= v_qty
            OR NOT EXISTS (SELECT 1 FROM public.pos_stock_levels l
                            WHERE l.product_id = v_product.id));
    GET DIAGNOSTICS v_rows = ROW_COUNT;$n$;

  v_raise := $o$      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);$o$;
  ASSERT position(v_raise IN v_src) > 0,
    '1215: the insufficient-stock raise in _price_order_line is missing';
  IF (length(v_src) - length(replace(v_src, v_raise, ''))) <> length(v_raise) THEN
    RAISE EXCEPTION '1215: the insufficient-stock raise in _price_order_line appears more than once';
  END IF;
  -- EXPIRED_ONLY is a claim about WHY there is not enough, so it may only be made when the
  -- shop does hold enough and some of it is dead. The first version of this patch raised it
  -- whenever the sellable quantity fell short, which is every over-stock sale of a batched
  -- product: a shop with two on the shelf and a customer wanting three was told its batch was
  -- past its date and to withdraw it, when the truth was that it had two. The rule the
  -- consumption path already uses (see _pos_stock_consume's v_dead): enough in total but not
  -- enough sellable is expired stock; not enough in total is simply not enough.
  v_raise_new := $n$      IF public._pos_stock_sellable(v_product.id) < v_qty
         AND (SELECT COALESCE(SUM(l.qty), 0) FROM public.pos_stock_levels l
               WHERE l.product_id = v_product.id AND l.qty > 0) >= v_qty THEN
        RAISE EXCEPTION 'EXPIRED_ONLY %', coalesce(v_product.name_ar, v_product.name);
      END IF;
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);$n$;

  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_gate, v_gate_new);
  v_def := replace(v_def, v_raise, v_raise_new);
  ASSERT position($o$_pos_stock_sellable$o$ IN v_def) > 0, '1215: the sellable gate was not installed';
  EXECUTE v_def;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position($o$_pos_stock_sellable$o$ IN v_src) > 0, '1215: _price_order_line still has no sellable gate';
END
$_price_order_line_sellable$;

-- ===================== 8. the second door onto is_available =====================

-- A withdrawal recorded is not a withdrawal respected. admin_upsert_product carries
-- p_is_available boolean DEFAULT true and writes is_available = COALESCE(p_is_available, true),
-- so an edit that never mentions availability passes true through the parameter default and
-- turns a withdrawn product back on: the merchant's off lasts only until the next edit of the
-- name or the price. Two changes, and both are needed. The parameter defaults to NULL, which is
-- how a caller says "this edit says nothing about availability", and the write keeps the value
-- it already had instead of supplying true. An edit that does pass the flag still sets it, and
-- the switch in section 1 records or clears the withdrawal for it.
--
-- The automatic hide at zero is untouched: it is derived from the stock for every product that
-- carries no withdrawal, so a product nobody touched still goes off sale at zero and comes back
-- at restock, exactly as 617 left it. 1140 pins that in a test of its own.
DO $admin_upsert_product_withdrawal$
DECLARE
  v_oid oid := to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_src text;
  v_def text;
  v_old_default text := $o$p_is_available boolean DEFAULT true$o$;
  v_new_default text := $o$p_is_available boolean DEFAULT NULL$o$;
  v_old_line text := $o$           is_available = COALESCE(p_is_available, true),$o$;
  v_new_line text := $n$           is_available = COALESCE(p_is_available, is_available),$n$;
BEGIN
  ASSERT v_oid IS NOT NULL, '1215: admin_upsert_product is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%COALESCE(p_is_available, is_available)%' THEN
    RAISE NOTICE '1215: admin_upsert_product already leaves availability alone, skipped';
    RETURN;
  END IF;
  ASSERT position(v_old_line IN v_src) > 0,
    '1215: the availability line in admin_upsert_product is not the body 1214 installed - re-pin before rewriting';
  IF (length(v_src) - length(replace(v_src, v_old_line, ''))) <> length(v_old_line) THEN
    RAISE EXCEPTION '1215: the availability line in admin_upsert_product appears more than once';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  ASSERT position(v_old_default IN v_def) > 0,
    '1215: p_is_available does not default to true in admin_upsert_product - the door this closes is not the one that is there';
  IF (length(v_def) - length(replace(v_def, v_old_default, ''))) <> length(v_old_default) THEN
    RAISE EXCEPTION '1215: p_is_available DEFAULT true appears more than once in admin_upsert_product';
  END IF;
  v_def := replace(v_def, v_old_default, v_new_default);
  v_def := replace(v_def, v_old_line, v_new_line);
  ASSERT position($o$DEFAULT NULL$o$ IN v_def) > 0, '1215: the availability default was not installed';
  ASSERT position($o$COALESCE(p_is_available, is_available)$o$ IN v_def) > 0,
    '1215: the availability default was not installed in the write';
  EXECUTE v_def;
END
$admin_upsert_product_withdrawal$;

NOTIFY pgrst, 'reload schema';

-- The policy pins are the 471 drift check. A new RLS table that is not pinned shows up
-- as drift on every deployment, so it is pinned here and asserted.
DO $$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '1215: 471 policy pin drift after pinning pos_stock_flags: ' || coalesce(v_after, '(none)');
END $$;
