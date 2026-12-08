-- Rollback of 1220: the seven-argument accountant comes back, body and signature.
--
-- What it restores, exactly:
--   * _pos_stock_consume  the SEVEN-argument signature, with the body 1215 installs verbatim
--                         (md5 4e770a2bf70f268e1b7fff8e4348fec1, 3633 characters). The digest is asserted after the
--                         create, so a rollback that restores a body which is not the one 1215
--                         emits stops here rather than shipping a third body.
--   * the eight-argument  gone, asserted from to_regprocedure after the restore, so a half
--     accountant          rolled back state - both signatures installed - cannot pass quietly.
--   * _pos_stock_apply_internal  its write_off/return_supplier arm back to the call that named no
--                         batch, because that is the signature that is installed again.
--
-- What it does NOT touch: everything else 1215 installs. This file only reverses 1220.

DROP FUNCTION IF EXISTS public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint);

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

-- The proof that what came back is what 1215 emits, read from pg_proc rather than trusted.
DO $rb_digest$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean)');
  ASSERT to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint)') IS NULL,
    '1220 rollback: the eight-argument accountant is still installed beside the restored seven-argument one - two bodies for one rule, which is what 1220 dropped a signature to prevent';
  ASSERT v_src IS NOT NULL, '1220 rollback: the seven-argument accountant was not installed';
  ASSERT md5(v_src) = '4e770a2bf70f268e1b7fff8e4348fec1' AND length(v_src) = 3633,
    format('1220 rollback: the restored body is not 1215''s (md5 %s, length %s; expected 4e770a2bf70f268e1b7fff8e4348fec1, 3633)', md5(v_src), length(v_src));
  ASSERT position($p$p_batch_id$p$ IN v_src) = 0,
    '1220 rollback: the restored body still mentions a named batch';
END $rb_digest$;

DO $rb_arms$
DECLARE
  v_oid oid;
  v_def text;
  v_new text := $n$    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note,
                                      p_allow_expired => true, p_batch_id => p_batch_id);$n$;
  v_old text := $o$    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note,
                                      p_allow_expired => true);$o$;
BEGIN
  SELECT p.oid INTO v_oid
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_pos_stock_apply_internal';
  ASSERT v_oid IS NOT NULL, '1220 rollback: _pos_stock_apply_internal is missing';
  v_def := pg_get_functiondef(v_oid);
  ASSERT position(v_new IN v_def) > 0,
    '1220 rollback: _pos_stock_apply_internal does not carry the named-batch call, so 1220 was not applied';
  EXECUTE replace(v_def, v_new, v_old);
END $rb_arms$;
