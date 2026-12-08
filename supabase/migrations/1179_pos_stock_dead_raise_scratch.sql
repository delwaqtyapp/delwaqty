-- 1179_pos_stock_dead_raise_scratch.sql
-- SCRATCH ONLY. NEVER MERGE. This file exists so a test can be seen to go red, and for
-- nothing else.
--
-- The reason it works at all is the finding: nothing pins the last body. The chain protects
-- _price_order_line at 690, 691, 692, 693, 945, 985, 1000, 1134 (by hash), 1135 (by anchor)
-- and 1177 (by anchor) - and then stops. A migration numbered above the last pin can put
-- any body there and no guard objects. The same holds for staff_create_walk_in_sale (last
-- pinned by 1134), cashier_sync_push (1134), admin_upsert_product (1135) and
-- products_stock_accounting (1135). A protection with an end is a protection with a date
-- on it.
--
-- So this file does not re-pin anything backwards. Reverting 1134 and re-pinning 1135 only
-- revealed 1177 behind it, and every one of those refusals was a guard doing its job.
-- Instead this file edits the body at the end of the chain, where nothing is watching.
--
-- What it removes is the capture that makes the refusal work: with
-- `GET DIAGNOSTICS v_rows = ROW_COUNT;` gone, the two `PERFORM set_config` resets that
-- follow the guarded decrement are the last statements to set FOUND, so
-- `IF NOT FOUND THEN RAISE EXCEPTION 'INSUFFICIENT_STOCK'` is dead code - 2 in stock, sell
-- 3, the sale records and no error is raised. That is the shape 983 had before anyone
-- caught it, restored at the only point in the chain where nothing refuses it.
--
-- The number is 1179 rather than 1178 because 1178 is claimed by the pharmacy migration on
-- the high-water reading: this branch's highest file is 1177, and 1176, 1177 and 1178 are
-- claimed by open PRs. A scratch file must not collide with a number a real migration needs.

DO $_price_order_line_dead_raise$
DECLARE
  v_oid oid := to_regprocedure('public._price_order_line(uuid, jsonb, boolean)');
  v_src text;
  v_new text;
  v_hits integer;
BEGIN
  ASSERT v_oid IS NOT NULL, '1179 SCRATCH: _price_order_line is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  v_hits := (length(v_src) - length(replace(v_src, 'GET DIAGNOSTICS v_rows = ROW_COUNT;', '')))
            / length('GET DIAGNOSTICS v_rows = ROW_COUNT;');
  ASSERT v_hits = 1,
    format('1179 SCRATCH: the body holds %s row-count captures, expected exactly 1 - the shape this file was written against has moved', v_hits);

  v_new := replace(v_src, 'GET DIAGNOSTICS v_rows = ROW_COUNT;', '');
  v_new := replace(v_new, 'IF v_rows = 0 THEN', 'IF NOT FOUND THEN');
  ASSERT v_new <> v_src, '1179 SCRATCH: the surgery changed nothing';
  ASSERT position('GET DIAGNOSTICS' IN v_new) = 0, '1179 SCRATCH: the capture is still there';

  EXECUTE 'CREATE OR REPLACE FUNCTION public._price_order_line(uuid, jsonb, boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''public'', ''pg_temp'' AS $f$' || v_new || '$f$';

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position('GET DIAGNOSTICS' IN v_src) = 0,
    '1179 SCRATCH: the installed body still captures the row count';
  RAISE NOTICE '1179 SCRATCH: _price_order_line re-emitted without the row-count capture (md5=% len=%); the refusal is now dead code on purpose', md5(v_src), length(v_src);
END
$_price_order_line_dead_raise$;
