-- 1250: a refusal that names the wrong cause sends the merchant to the wrong place.
--
-- 1243's gate refuses a sale when the sellable quantity is short, and names expiry when the
-- whole of the stock is there but dead. Both of those assume the batch records are complete.
-- They are not complete for a product whose levels exist and hold less than both the
-- requested quantity and products.stock_quantity. That is what a partial backfill leaves
-- behind, and what a legacy writer leaves behind when it moves the column and not the
-- levels. Today that product is refused with INSUFFICIENT_STOCK, and the merchant reads
-- "you have no stock" when the truth is "the records behind this product do not add up".
-- One of those tells him to reorder; the other tells him to count the product. That is the
-- difference between a refusal he can act on and one that costs him a call.
--
-- So the refusal gets a third arm, in the same place the expiry arm lives, because the gate
-- already holds both numbers there:
--
--   levels < qty AND levels < stock_quantity  ->  STOCK_RECORDS_INCOMPLETE
--
-- It sits after the expiry arm and before INSUFFICIENT_STOCK, so a product whose records are
-- complete keeps the message it has today. 1140's four boundaries (sellable = qty, total =
-- qty with the rest dead, total < qty, qty = 0) all still resolve to the same code, and the
-- case that changes is only the one where the two sources of truth disagree.
--
-- Nothing is written and nothing moves: the arm raises before any UPDATE lands, as the other
-- two do. The way back is a stock count, which the app already has a door for.
--
-- Numbering: 1248 and 1249 are this branch's follow-ups and master is at 1175, so this
-- takes 1250.

DO $gate$
DECLARE
  v_oid oid := 'public._price_order_line(uuid,jsonb,boolean)'::regprocedure;
  v_src text := pg_get_functiondef(v_oid);
  v_before text;
  v_new text;
  v_hits integer;
  v_old constant text := $o$    IF v_rows = 0 THEN
      IF public._pos_stock_sellable(v_product.id) < v_qty
         AND (SELECT COALESCE(SUM(l.qty), 0) FROM public.pos_stock_levels l
               WHERE l.product_id = v_product.id AND l.qty > 0) >= v_qty THEN
        RAISE EXCEPTION 'EXPIRED_ONLY %', coalesce(v_product.name_ar, v_product.name);
      END IF;
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
$o$;
  v_replacement constant text := $n$    IF v_rows = 0 THEN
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
BEGIN
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) = 0,
    '1222: the gate already carries this refusal; re-running would be a second edit to a body this file does not own';

  v_hits := (length(v_src) - length(replace(v_src, v_old, ''))) / length(v_old);
  ASSERT v_hits = 1,
    format('1222: the refusal block appears %s times, expected exactly 1 - this is not the body 1221 installed', v_hits);
  -- The pre-image, so this file patches the body it was written against and not a later one.
  ASSERT md5(v_src) = '89ab2d8c8c884f63c81a267858c69884' AND length(v_src) = 4928,
    format('1222: _price_order_line is not the body 1221 installed (md5=%s len=%s, expected 89ab2d8c8c884f63c81a267858c69884 / 4928)', md5(v_src), length(v_src));

  v_before := v_src;
  v_new := replace(v_src, v_old, v_replacement);
  ASSERT v_new <> v_src, '1222: the refusal block was not replaced';
  v_new := regexp_replace(v_new, 'DECLARE' || chr(10), 'DECLARE' || chr(10) || '  v_levels numeric;' || chr(10));
  ASSERT position('  v_levels numeric;' IN v_new) > 0,
    '1222: v_levels was not declared, so the new arm would not compile';
  EXECUTE v_new;

  v_src := pg_get_functiondef(v_oid);
  ASSERT position('STOCK_RECORDS_INCOMPLETE' IN v_src) > 0,
    '1222: the new refusal is not in the installed body';
  ASSERT position('EXPIRED_ONLY' IN v_src) > 0,
    '1222: the expiry arm was lost while the new one was added';
  ASSERT position('_pos_stock_sellable' IN v_src) > 0,
    '1222: the sellable arm was lost while the new one was added';
  ASSERT md5(v_src) = 'eb39bc89397d4411c1af7b29e3b19500' AND length(v_src) = 5746,
    format('1222: the installed body is not the body this file installs (md5=%s len=%s)', md5(v_src), length(v_src));
  RAISE NOTICE '1222: _price_order_line md5=% len=% (was md5=% len=%)',
    md5(v_src), length(v_src), md5(v_before), length(v_before);
END
$gate$;
