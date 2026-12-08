-- Rollback for 1222: the third refusal arm goes back.
--
-- 1222 replaced one function body and created nothing, so this restores the body it
-- replaced instead of dropping anything. It pins the body it expects to find (1222's) and
-- asserts the restored body is byte for byte the one 1221 installed, md5
-- 89ab2d8c8c884f63c81a267858c69884 / 4928. A rollback that only compiles is not a rollback.
--
-- What this cannot do: nothing. 1222 wrote no table, moved no row and wrote no ledger
-- entry; the refusals it adds are messages, and a refusal that never fired left no trace.

DO $gate_restore$
DECLARE
  v_oid oid := 'public._price_order_line(uuid,jsonb,boolean)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_new text;
  v_hits integer;
  v_installed constant text := $n$    IF v_rows = 0 THEN
      SELECT COALESCE(SUM(l.qty), 0) INTO v_levels
        FROM public.pos_stock_levels l
       WHERE l.product_id = v_product.id AND l.qty > 0;
      IF public._pos_stock_sellable(v_product.id) < v_qty
         AND v_levels >= v_qty THEN
        RAISE EXCEPTION 'EXPIRED_ONLY %', coalesce(v_product.name_ar, v_product.name);
      END IF;
      -- The stock column and the batch records are two answers to one question, and they
      -- disagree: the levels hold less than the column says. That is a half-written backfill
      -- or a legacy writer that moved the column without the levels, not an empty shelf.
      -- Saying INSUFFICIENT_STOCK here sends the merchant to reorder stock he already has.
      IF v_levels < v_qty AND v_levels < v_product.stock_quantity THEN
        RAISE EXCEPTION 'STOCK_RECORDS_INCOMPLETE %: the batch records hold % and the stock column says %, so part of this product is on no batch. Count the product and bring the two back in line before selling it.',
          coalesce(v_product.name_ar, v_product.name), trim_scale(v_levels), v_product.stock_quantity;
      END IF;
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);$n$;
  v_restored constant text := $o$    IF v_rows = 0 THEN
      IF public._pos_stock_sellable(v_product.id) < v_qty
         AND (SELECT COALESCE(SUM(l.qty), 0) FROM public.pos_stock_levels l
               WHERE l.product_id = v_product.id AND l.qty > 0) >= v_qty THEN
        RAISE EXCEPTION 'EXPIRED_ONLY %', coalesce(v_product.name_ar, v_product.name);
      END IF;
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
$o$;
BEGIN
  v_hits := (length(v_src) - length(replace(v_src, v_installed, ''))) / length(v_installed);
  ASSERT v_hits = 1,
    format('1222 rollback: the third refusal appears %s times, expected exactly 1 - this is not the body 1222 installed', v_hits);
  ASSERT md5(v_src) = 'eb39bc89397d4411c1af7b29e3b19500' AND length(v_src) = 5746,
    format('1222 rollback: _price_order_line is not the body 1222 installed (md5=%s len=%s)', md5(v_src), length(v_src));

  v_new := replace(v_src, v_installed, v_restored);
  v_new := replace(v_new, '  v_levels numeric;' || chr(10), '');
  ASSERT v_new <> v_src, '1222 rollback: nothing was replaced';
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) = 0,
    '1222 rollback: the third refusal is still in the installed body';
  ASSERT md5(v_src) = '89ab2d8c8c884f63c81a267858c69884' AND length(v_src) = 4928,
    format('1222 rollback: the restored body is not the body 1221 installed (md5=%s len=%s, expected 89ab2d8c8c884f63c81a267858c69884 / 4928)', md5(v_src), length(v_src));
  RAISE NOTICE '1222 rollback: _price_order_line restored to md5=% len=%', md5(v_src), length(v_src);
END
$gate_restore$;
