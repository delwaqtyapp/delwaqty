-- Rollback for 1249: a product with no batch rows can be sold
--
-- 1249 replaced two bodies and created one function, so this restores the two bodies it
-- replaced - it does not drop them. A rollback that dropped the predicate and left the
-- patched accountant and gate behind would have half-run, and the next reader would read
-- the migration as reverted when the behaviour was still installed.
--
--   1. _price_order_line: the unbatched arm goes back to 1243's inline NOT EXISTS, in the
--      whitespace 1243 installed it with, so the restored body is the body 1243 emitted.
--   2. _pos_stock_consume: back to 1248's body verbatim, the one 1249's pre-image guard
--      pinned.
--   3. _pos_stock_is_unbatched: dropped, because 1249 created it and nothing else uses it.
--
-- What this cannot do: nothing. 1249 created no table, moved no row and wrote no ledger
-- entry of its own; the moves an unbatched sale wrote stay in pos_stock_moves, because
-- those are sales that happened and a rollback does not un-sell them.

-- ===================== 1. the gate arm goes back =====================

DO $gate_restore$
DECLARE
  v_oid oid := 'public._price_order_line(uuid,jsonb,boolean)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_new text;
  v_hits integer;
  v_old constant text := 'OR public._pos_stock_is_unbatched(v_product.id)';
  v_restored constant text := 'OR NOT EXISTS (SELECT 1 FROM public.pos_stock_levels l' || chr(10) || '                            WHERE l.product_id = v_product.id)';
BEGIN
  v_hits := (length(v_src) - length(replace(v_src, v_old, ''))) / length(v_old);
  ASSERT v_hits = 1,
    format('1221 rollback: _price_order_line holds %s unbatched predicate arms, expected exactly 1 - this is not the body 1221 installed', v_hits);

  v_new := replace(v_src, v_old, v_restored);
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('_pos_stock_is_unbatched' IN v_src) = 0,
    '1221 rollback: the gate still asks the predicate after the restore';
  ASSERT position('_pos_stock_sellable' IN v_src) > 0,
    '1221 rollback: the sellable arm was lost while restoring the unbatched one';
  RAISE NOTICE '1221 rollback: _price_order_line md5=% len=%', md5(v_src), length(v_src);
END
$gate_restore$;

-- ===================== 2. the accountant goes back to 1248's body =====================

CREATE OR REPLACE FUNCTION public._pos_stock_consume(
  p_product_id uuid,
  p_qty numeric,
  p_kind text,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_write_ledger boolean DEFAULT true,
  p_allow_expired boolean DEFAULT false,
  p_batch_id bigint DEFAULT NULL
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
       -- A named batch is the only batch this call may take from. The write-off and the
       -- supplier return name one; a sale and a count do not.
       AND (p_batch_id IS NULL OR l.batch_id = p_batch_id)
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

REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint) FROM PUBLIC;

-- ===================== 3. the predicate goes away =====================

DROP FUNCTION IF EXISTS public._pos_stock_is_unbatched(uuid);

DO $restored$
DECLARE
  v_acct text := pg_get_functiondef('public._pos_stock_consume(uuid,numeric,text,text,text,boolean,boolean,bigint)'::regprocedure);
BEGIN
  ASSERT position('_pos_stock_is_unbatched' IN v_acct) = 0,
    '1221 rollback: the accountant still asks the predicate after the restore';
  ASSERT (length(v_acct) - length(replace(v_acct, 'INSUFFICIENT_STOCK: asked', '')))
           / length('INSUFFICIENT_STOCK: asked') = 1,
    '1221 rollback: the restored accountant lost its insufficient-stock refusal';
  ASSERT to_regprocedure('public._pos_stock_is_unbatched(uuid)') IS NULL,
    '1221 rollback: the predicate is still installed';
  RAISE NOTICE '1221 rollback: complete; accountant md5=% len=%', md5(v_acct), length(v_acct);
END
$restored$;
