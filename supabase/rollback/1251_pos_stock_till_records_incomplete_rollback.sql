-- Rollback for 1251: the accountant's third refusal goes back.
--
-- 1251 replaced one function body and created nothing, so this restores the body it
-- replaced. It pins what it expects to find (1251's) and asserts the restored body is byte
-- for byte the one 1249 installed, md5 73589c7ca69c73e111f7d6a50e660a80 / 5111.
--
-- What this cannot do: nothing. 1251 wrote no table, moved no row and wrote no ledger
-- entry; a refusal that never fired left no trace behind it.

DO $consume_restore$
DECLARE
  v_oid oid := 'public._pos_stock_consume(uuid,numeric,text,text,text,boolean,boolean,bigint)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_new text;
  v_hits integer;
  v_installed constant text := $n$    -- The records and the stock column are two answers to one question, and they disagree:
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
  v_restored constant text := $o$    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';
$o$;
BEGIN
  v_hits := (length(v_src) - length(replace(v_src, v_installed, ''))) / length(v_installed);
  ASSERT v_hits = 1,
    format('1223 rollback: the third refusal appears %s times, expected exactly 1 - this is not the body 1223 installed', v_hits);
  ASSERT md5(v_src) = 'b0b3cc1a37f0ae7f3845d2cc86b2fc1a' AND length(v_src) = 6933,
    format('1223 rollback: _pos_stock_consume is not the body 1223 installed (md5=%s len=%s)', md5(v_src), length(v_src));

  v_new := replace(v_src, v_installed, v_restored);
  v_new := replace(v_new, '  v_levels numeric;' || chr(10) || '  v_column integer;' || chr(10), '');
  ASSERT v_new <> v_src, '1223 rollback: nothing was replaced';
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) = 0,
    '1223 rollback: the third refusal is still in the installed body';
  ASSERT md5(v_src) = '73589c7ca69c73e111f7d6a50e660a80' AND length(v_src) = 5111,
    format('1223 rollback: the restored body is not the body 1221 installed (md5=%s len=%s)', md5(v_src), length(v_src));
  RAISE NOTICE '1223 rollback: _pos_stock_consume restored to md5=% len=%', md5(v_src), length(v_src);
END
$consume_restore$;
