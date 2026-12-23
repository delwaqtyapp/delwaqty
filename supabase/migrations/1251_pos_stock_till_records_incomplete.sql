-- 1251: the same refusal, on the door the merchant actually stands at.
--
-- 1250 gave the checkout gate a third refusal: when the batch records hold less than both
-- the request and the stock column, the merchant is told his records are incomplete and to
-- count the product, instead of being told he has no stock. That fixed the gate. The till
-- never asks the gate. staff_create_walk_in_sale checks is_available and then moves the
-- column directly (448:614), so its only decision point is the accountant, and the
-- accountant has no such arm: it says INSUFFICIENT_STOCK for a product the cashier is
-- holding in his hand, and the merchant reads "there is none" about stock he can see on the
-- shelf.
--
-- So the same three-line decision goes where that write is decided, in _pos_stock_consume,
-- guarded by p_kind = 'sale'. The guard is the point: a write-off, a supplier return and a
-- downward count exist to move what the records do not agree with, and a count is exactly
-- how a half-written product is repaired. Blocking those would leave the records impossible
-- to fix. Everything else keeps its message: records that are complete and genuinely short
-- still say INSUFFICIENT_STOCK, because that is the truth about an empty shelf.
--
-- Numbering: this series first took 1178 and 1179, read off master at 1175 and the branch's
-- 1248/1249 - and 1178 was already held by #1330's pharmacy migration, which is what a number
-- read off master while other branches are in flight gets you. The two files are 1250 and
-- 1251 now. The numbers moved; the position in the chain did not, which is what the pre-image
-- pins below require.

DO $consume$
DECLARE
  v_oid oid := 'public._pos_stock_consume(uuid,numeric,text,text,text,boolean,boolean,bigint)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_before text;
  v_new text;
  v_hits integer;
  v_old constant text := $o$    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';
$o$;
  v_replacement constant text := $n$    -- The records and the stock column are two answers to one question, and they disagree:
    -- the levels hold less than the product says it has. INSUFFICIENT_STOCK is the wrong
    -- sentence for that, and at the till it is the one that does the most damage - the
    -- cashier is holding the product while it tells him there is none. Only a sale that
    -- has not happened yet is refused this way. A write-off, a supplier return and a count
    -- all exist to move what the records do not agree with, and blocking those would leave
    -- the records impossible to fix; a replayed sale has already happened at the till, its
    -- money moved, and refusing it because the records are short would lose a real sale,
    -- which is the failure this series exists to remove.
    IF p_kind = 'sale' AND NOT p_allow_expired THEN
      SELECT COALESCE(SUM(l.qty), 0) INTO v_levels
        FROM public.pos_stock_levels l
       WHERE l.product_id = p_product_id AND l.qty > 0;
      -- The taking above already happened, so this read is what the records hold now. The
      -- number the caller was refused against is that plus what was just taken out of it.
      v_levels := v_levels + (p_qty - v_need);
      SELECT p.stock_quantity INTO v_column
        FROM public.products p WHERE p.id = p_product_id;
      IF v_levels < p_qty AND v_levels < v_column THEN
        RAISE EXCEPTION 'STOCK_RECORDS_INCOMPLETE %: the batch records hold % and the stock column says %, so part of this product is on no batch. Count the product and bring the two back in line before selling it.',
          (SELECT coalesce(p.name_ar, p.name) FROM public.products p WHERE p.id = p_product_id),
          trim_scale(v_levels), v_column
          USING ERRCODE = '22023';
      END IF;
    END IF;
    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';$n$;
BEGIN
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) = 0,
    '1223: the accountant already carries this refusal; re-running would be a second edit to a body this file does not own';

  v_hits := (length(v_src) - length(replace(v_src, v_old, ''))) / length(v_old);
  ASSERT v_hits = 1,
    format('1223: the insufficient-stock refusal appears %s times, expected exactly 1 - this is not the body 1221 installed', v_hits);
  ASSERT md5(v_src) = '73589c7ca69c73e111f7d6a50e660a80' AND length(v_src) = 5111,
    format('1223: _pos_stock_consume is not the body 1221 installed (md5=%s len=%s, expected 73589c7ca69c73e111f7d6a50e660a80 / 5111)', md5(v_src), length(v_src));

  v_before := v_src;
  v_new := replace(v_src, v_old, v_replacement);
  ASSERT v_new <> v_src, '1223: the insufficient-stock refusal was not replaced';
  v_new := regexp_replace(v_new, 'DECLARE' || chr(10), 'DECLARE' || chr(10) || '  v_levels numeric;' || chr(10) || '  v_column integer;' || chr(10));
  ASSERT position('  v_column integer;' IN v_new) > 0,
    '1223: v_levels and v_column were not declared, so the new arm would not compile';
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) > 0,
    '1223: the new refusal is not in the installed body';
  ASSERT position('INSUFFICIENT_STOCK: asked' IN v_src) > 0,
    '1223: the insufficient-stock refusal was lost while the new one was added';
  ASSERT position('p_kind = ''sale'' AND NOT p_allow_expired' IN v_src) > 0,
    '1223: the new arm is not guarded by the kind and the replay, so it would block a count or lose an offline sale';
  ASSERT md5(v_src) = 'b0b3cc1a37f0ae7f3845d2cc86b2fc1a' AND length(v_src) = 6933,
    format('1223: the installed body is not the body this file installs (md5=%s len=%s)', md5(v_src), length(v_src));
  RAISE NOTICE '1223: _pos_stock_consume md5=% len=% (was md5=% len=%)',
    md5(v_src), length(v_src), md5(v_before), length(v_before);
END
$consume$;
