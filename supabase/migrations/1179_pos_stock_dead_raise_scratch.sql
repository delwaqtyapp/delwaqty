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
--
-- HOW THE BODY IS PUT BACK, and why it is not hand-assembled. The first cut of this file
-- built the CREATE OR REPLACE by hand, with the argument list, RETURNS, LANGUAGE, SECURITY
-- and SET clauses written out and the body spliced between $f$ tags. It failed at the
-- EXECUTE, and the reason could not be read off the log: the statement was never printed
-- with its error. This version asks the catalog for the live definition instead.
-- pg_get_functiondef returns the whole CREATE OR REPLACE statement, with the signature, the
-- return type, the language, the security and the settings as they actually are, and with
-- the body between the dollar-quote tags that statement itself chose. The file replaces the
-- body inside that text and executes it unchanged. There is no tag for this file to pick and
-- nothing for it to get wrong: whatever the function is, the statement re-creates it as it
-- already is apart from the body.
--
-- The NOTICE before the EXECUTE prints the tag and both digests, so a failure at the
-- EXECUTE names the statement it was building rather than leaving the next reader to guess
-- which quoting was in play.

DO $_price_order_line_dead_raise$
DECLARE
  v_oid     oid := to_regprocedure('public._price_order_line(uuid, jsonb, boolean)');
  v_src     text;
  v_def     text;
  v_tag     text;
  v_new     text;
  v_new_def text;
  v_hits    integer;
BEGIN
  ASSERT v_oid IS NOT NULL, '1179 SCRATCH: public._price_order_line(uuid, jsonb, boolean) is missing';

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  v_hits := (length(v_src) - length(replace(v_src, 'GET DIAGNOSTICS v_rows = ROW_COUNT;', '')))
            / length('GET DIAGNOSTICS v_rows = ROW_COUNT;');
  ASSERT v_hits = 1,
    format('1179 SCRATCH: the body holds %s row-count captures, expected exactly 1 - the shape this file was written against has moved', v_hits);

  v_new := replace(v_src, 'GET DIAGNOSTICS v_rows = ROW_COUNT;', '');
  v_new := replace(v_new, 'IF v_rows = 0 THEN', 'IF NOT FOUND THEN');
  ASSERT v_new <> v_src, '1179 SCRATCH: the surgery changed nothing';
  ASSERT position('GET DIAGNOSTICS' IN v_new) = 0, '1179 SCRATCH: the capture is still there';

  -- The statement to re-run, taken from the catalog rather than written here.
  v_def := pg_get_functiondef(v_oid);
  v_tag := substring(v_def from E'AS (\\$[A-Za-z0-9_]*\\$)');
  ASSERT v_tag IS NOT NULL,
    '1179 SCRATCH: pg_get_functiondef did not delimit the body with a dollar-quoted tag, so this file cannot find it';
  ASSERT position(v_tag || v_src || v_tag IN v_def) > 0,
    format('1179 SCRATCH: the live body is not delimited by %s inside pg_get_functiondef output - the definition and prosrc disagree, which this file will not paper over', v_tag);

  v_new_def := replace(v_def, v_tag || v_src || v_tag, v_tag || v_new || v_tag);
  ASSERT v_new_def <> v_def, '1179 SCRATCH: splicing the new body changed nothing';

  RAISE NOTICE '1179 SCRATCH: re-emitting _price_order_line with tag %, old body md5=% len=%, new body md5=% len=%',
    v_tag, md5(v_src), length(v_src), md5(v_new), length(v_new);

  EXECUTE v_new_def;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position('GET DIAGNOSTICS' IN v_src) = 0,
    '1179 SCRATCH: the installed body still captures the row count';
  RAISE NOTICE '1179 SCRATCH: _price_order_line re-emitted without the row-count capture (md5=% len=%); the refusal is now dead code on purpose', md5(v_src), length(v_src);
END
$_price_order_line_dead_raise$;
