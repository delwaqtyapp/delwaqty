-- 1177: a product with no batch rows can be sold
--
-- 1140's case (e) is the defect: a product with stock_quantity = 5 and no
-- pos_stock_levels rows at all. The sellable gate in _price_order_line lets the line
-- through - it carries an OR for exactly this case, so a backfill gap does not take
-- the shop offline - and then _pos_stock_consume refuses it one statement later with
-- INSUFFICIENT_STOCK: asked 2, found 0, because its loop matches no rows to take from.
--
-- Each half is locally correct. The pair is the defect, and what the shop sees is a
-- sale that dies at submit with the stock sitting on the shelf.
--
-- The gate's own comment settles the direction: the accountant has to honour the same
-- fallback the gate does. Writing the condition twice would fix today and leave the
-- two free to drift the next time either side is edited, so the question lives in one
-- function and both sides ask it:
--
--   public._pos_stock_is_unbatched(product_id)  ->  no pos_stock_levels rows at all.
--
-- What the shop sees: a product that has stock but no batch records sells, and the
-- stock column is the record until the backfill arrives. Once levels exist, every sale
-- is batch-traced again. A product whose levels exist and sum to zero is still refused,
-- because levels that are empty are a real answer and not a gap.

-- ===================== 1. the question, in one place =====================

CREATE OR REPLACE FUNCTION public._pos_stock_is_unbatched(p_product_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
AS $function$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_levels l WHERE l.product_id = p_product_id
  );
$function$;

COMMENT ON FUNCTION public._pos_stock_is_unbatched(uuid) IS
  'True when a product has no batch rows at all. The sellable gate and the accountant both ask this, so a backfill gap is admitted and consumed the same way; levels that exist and are empty are not a gap.';

REVOKE ALL ON FUNCTION public._pos_stock_is_unbatched(uuid) FROM PUBLIC;

-- ===================== 2. the gate asks it =====================

DO $gate$
DECLARE
  v_oid oid := 'public._price_order_line(uuid,jsonb,boolean)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_new text;
  v_pre text;
  v_hits integer;
  v_arm constant text := 'NOT EXISTS \(SELECT 1 FROM public\.pos_stock_levels l\s+WHERE l\.product_id = v_product\.id\)';
BEGIN
  ASSERT position('_pos_stock_is_unbatched' IN v_src) = 0,
    '1177: _price_order_line already asks the shared predicate; this file patches a gate that has moved, and re-running it would be a second edit to a body it does not own';

  SELECT count(*) INTO v_hits FROM regexp_matches(v_src, v_arm, 'g');
  ASSERT v_hits = 1,
    format('1177: the sellable gate holds %s unbatched arms, expected exactly 1 - this file would patch nothing', v_hits);

  -- The exact bodies, from a real run's NOTICEs rather than from arithmetic: the one this
  -- file restores (what 1135 installed) and the one it installs. A pin that is only printed
  -- tells the next reader what changed; a pin that is asserted is what stops this file
  -- patching a body it does not own.
  ASSERT md5(v_src) = 'cf65d159dfd1fc419e83d854d0faad69' AND length(v_src) = 4998,
    format('1177: _price_order_line is not the body this file was written against (md5=%s len=%s, expected cf65d159dfd1fc419e83d854d0faad69 / 4998)', md5(v_src), length(v_src));

  v_pre := v_src;
  v_new := regexp_replace(v_src, v_arm, 'public._pos_stock_is_unbatched(v_product.id)');
  ASSERT v_new <> v_src, '1177: the gate patch changed nothing';
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('public._pos_stock_is_unbatched(v_product.id)' IN v_src) > 0,
    '1177: the gate does not ask the shared predicate after the patch';
  ASSERT position('_pos_stock_sellable' IN v_src) > 0,
    '1177: the sellable arm was lost while patching the unbatched one';
  ASSERT md5(v_src) = '89ab2d8c8c884f63c81a267858c69884' AND length(v_src) = 4928,
    format('1177: the patched _price_order_line is not the body this file installs (md5=%s len=%s, expected 89ab2d8c8c884f63c81a267858c69884 / 4928)', md5(v_src), length(v_src));
  RAISE NOTICE '1177: _price_order_line restored by this file''s rollback md5=% len=% ; installed md5=% len=%',
    md5(v_pre), length(v_pre), md5(v_src), length(v_src);
END
$gate$;

-- ===================== 3. the accountant honours it =====================

DO $consume_pre_image$
DECLARE
  v_hits integer;
  v_oid oid := 'public._pos_stock_consume(uuid,numeric,text,text,text,boolean,boolean,bigint)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
BEGIN
  -- Printed before the assertions, not after: a guard that refuses should still say what
  -- body it was looking at, or the next reader is back to guessing which version is live.
  RAISE NOTICE '1177: _pos_stock_consume before this file md5=% len=%', md5(v_src), length(v_src);

  ASSERT position('_pos_stock_is_unbatched' IN v_src) = 0,
    '1177: the accountant already honours the unbatched fallback; this file would install a second copy';
  ASSERT md5(v_src) = '5c6c0d6a17a7ee263d66ccf308756944' AND length(v_src) = 4185,
    format('1177: the accountant is not the body 1176 installed (md5=%s len=%s, expected 5c6c0d6a17a7ee263d66ccf308756944 / 4185)', md5(v_src), length(v_src));
  -- The body this file replaces has to be the one 1176 installed: the named-batch arm
  -- and the refusal it ends with are how this file knows it is looking at the right
  -- function. A body that has neither is a body another migration owns.
  ASSERT position('p_batch_id' IN v_src) > 0,
    '1177: the accountant has no named-batch arm, so this is not the body 1176 installed';
  -- position() answers WHERE, not HOW MANY: it returns the index of the first hit, so
  -- `position(...) = 1` was true only for a string that started at character one, and it
  -- refused a body that was exactly right. The count is what this assertion means.
  v_hits := (length(v_src) - length(replace(v_src, 'INSUFFICIENT_STOCK: asked', '')))
            / length('INSUFFICIENT_STOCK: asked');
  ASSERT v_hits = 1,
    format('1177: the accountant holds %s insufficient-stock refusals, expected exactly 1 - this is not the body 1176 installed', v_hits);
END
$consume_pre_image$;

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

  -- A product with no batch rows at all has nothing to consume from: its stock is the
  -- stock_quantity column until the backfill arrives. The sellable gate asks the same
  -- question through the same function, so the till admits a line only where the
  -- accountant can honour it. The move is still written, because a sale that happened
  -- and left no record is the failure this whole series exists to remove - and it is
  -- written with no batch and no place, which is exactly what happened.
  IF public._pos_stock_is_unbatched(p_product_id) THEN
    IF p_write_ledger THEN
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by)
      VALUES (v_merchant, p_product_id, NULL, NULL, p_kind, -p_qty, p_reason,
              COALESCE(p_note || ' | ', '') || 'sold before the batch backfill', auth.uid());
    END IF;
    RETURN p_qty;
  END IF;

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

-- ===================== 4. the two halves ask the same question =====================

DO $agree$
DECLARE
  v_gate text := pg_get_functiondef('public._price_order_line(uuid,jsonb,boolean)'::regprocedure);
  v_acct text := pg_get_functiondef('public._pos_stock_consume(uuid,numeric,text,text,text,boolean,boolean,bigint)'::regprocedure);
BEGIN
  ASSERT position('_pos_stock_is_unbatched' IN v_gate) > 0,
    '1177: the gate does not ask the shared predicate';
  ASSERT position('_pos_stock_is_unbatched' IN v_acct) > 0,
    '1177: the accountant does not ask the shared predicate';
  ASSERT (length(v_acct) - length(replace(v_acct, 'INSUFFICIENT_STOCK: asked', '')))
           / length('INSUFFICIENT_STOCK: asked') = 1,
    '1177: the accountant lost its insufficient-stock refusal';
  ASSERT position('pos_stock_moves' IN v_acct) > 0,
    '1177: the accountant no longer writes the ledger';
  ASSERT md5(v_acct) = '73589c7ca69c73e111f7d6a50e660a80' AND length(v_acct) = 5111,
    format('1177: the installed accountant is not the body this file installs (md5=%s len=%s, expected 73589c7ca69c73e111f7d6a50e660a80 / 5111)', md5(v_acct), length(v_acct));
  RAISE NOTICE '1177: both halves ask _pos_stock_is_unbatched; accountant md5=% len=%',
    md5(v_acct), length(v_acct);
END
$agree$;
