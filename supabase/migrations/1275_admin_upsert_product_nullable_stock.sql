-- 1275: admin_upsert_product must not zero stock it was not told about
--
-- WHAT IS WRONG
-- admin_upsert_product carries `p_stock_quantity integer DEFAULT 0` and writes
-- `stock_quantity = COALESCE(p_stock_quantity, 0)` on the UPDATE path. A caller
-- that does not mention stock - an admin renaming a product, or changing its
-- price - therefore passes the parameter default 0 through that COALESCE and
-- writes 0 over real stock. A NULL is the same: it becomes 0, so a product that
-- was never tracked starts being tracked at zero.
--
-- WHAT CHANGES, AND WHAT DOES NOT
-- The parameter defaults to NULL, which is how a caller says "this edit says
-- nothing about stock", and the UPDATE keeps the value it already has. The
-- INSERT keeps COALESCE(p_stock_quantity, 0): a brand new product with no stock
-- is 0, and there is no previous value to keep.
--
-- WHY THIS IS AN ANCHOR PATCH AND NOT A REWRITE
-- The body master carries is 1241's definition with 1242's POS stock-kind lines
-- and 1243's availability line applied to it. A whole-body CREATE OR REPLACE
-- written before those two (which is what the first attempt at this fix was)
-- installs a body without them, so it fixes the zeroing and silently reverts
-- both. This file therefore refuses to run against any body it was not written
-- against, and asserts afterwards that the two newer fixes are still there.
--
-- HOW THIS FILE WAS CHECKED WITHOUT A DATABASE
-- The body it pins was rebuilt from 1241's definition plus 1242's and 1243's
-- replacements, and that rebuild is 2175 bytes, md5 6665b8d8f330c2ce7fd88b68f50512eb.
-- Both anchors below were then checked to occur exactly once in it, and every
-- postcheck condition was checked on the result of applying them. That is a proof
-- about the text, not an execution: this file has not been run against a database,
-- and it needs that before it is trusted.
--
-- Number: 1275 was issued by the migration keeper above the tip. Do not
-- renumber it by hand; the file names, the tags in this file, the rollback and
-- the test all move with it.

DO $admin_upsert_product_nullable_stock$
DECLARE
  v_oid oid := to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_src text;
  v_def text;
  v_old_default text := $o$p_stock_quantity integer DEFAULT 0$o$;
  v_new_default text := $o$p_stock_quantity integer DEFAULT NULL$o$;
  v_old_line text := $o$           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, 0),$o$;
  v_new_line text := $o$           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),$o$;
BEGIN
  ASSERT v_oid IS NOT NULL, '1275: admin_upsert_product is missing';

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%COALESCE(p_stock_quantity, stock_quantity)%' THEN
    RAISE NOTICE '1275: admin_upsert_product already keeps the stock it is not told about, skipped';
    RETURN;
  END IF;

  -- The body this file was written against: 1241's definition with 1242's and
  -- 1243's patches applied. Anything else is a body nobody has read, and the
  -- two anchors below would be guessing.
  IF md5(v_src) <> '6665b8d8f330c2ce7fd88b68f50512eb' OR length(v_src) <> 2175 THEN
    RAISE EXCEPTION '1275: admin_upsert_product is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;

  v_def := pg_get_functiondef(v_oid);

  ASSERT position(v_old_default IN v_def) > 0,
    '1275: p_stock_quantity does not default to 0 in admin_upsert_product - the default this file closes is not the one that is there';
  IF (length(v_def) - length(replace(v_def, v_old_default, ''))) <> length(v_old_default) THEN
    RAISE EXCEPTION '1275: p_stock_quantity integer DEFAULT 0 appears more than once in admin_upsert_product';
  END IF;

  ASSERT position(v_old_line IN v_src) > 0,
    '1275: the stock line in admin_upsert_product is not the body 1242 and 1243 installed - re-pin before rewriting';
  IF (length(v_src) - length(replace(v_src, v_old_line, ''))) <> length(v_old_line) THEN
    RAISE EXCEPTION '1275: the UPDATE stock line in admin_upsert_product appears more than once';
  END IF;

  v_def := replace(v_def, v_old_default, v_new_default);
  v_def := replace(v_def, v_old_line, v_new_line);
  EXECUTE v_def;
END
$admin_upsert_product_nullable_stock$;

-- POSTCHECK: the change landed, and the two newer fixes are still in the body.
-- This is the part that would have caught the first attempt at this fix: it
-- asserts the future of the function, not only the past.
DO $admin_upsert_product_nullable_stock_check$
DECLARE
  v_src text;
  v_def text;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_def := pg_get_functiondef(to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'));

  IF (length(v_src) - length(replace(v_src, 'COALESCE(p_stock_quantity, stock_quantity)', ''))) <> length('COALESCE(p_stock_quantity, stock_quantity)') THEN
    RAISE EXCEPTION '1275: the UPDATE does not keep the stock exactly once after the rewrite';
  END IF;

  IF position($o$COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275: the INSERT no longer starts a new product at stock 0';
  END IF;

  IF position($o$pos.stock_kind$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275: the rewrite lost 1242''s POS stock-kind marking';
  END IF;

  IF position($o$COALESCE(p_is_available, is_available)$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275: the rewrite lost 1243''s availability line, so an edit would turn a withdrawn product back on';
  END IF;

  IF position($o$p_stock_quantity integer DEFAULT NULL$o$ IN v_def) = 0 THEN
    RAISE EXCEPTION '1275: the parameter default was not installed';
  END IF;

  IF position($o$p_stock_quantity integer DEFAULT 0$o$ IN v_def) > 0 THEN
    RAISE EXCEPTION '1275: the parameter still defaults to 0, so an omitted quantity still zeroes stock';
  END IF;
END
$admin_upsert_product_nullable_stock_check$;

NOTIFY pgrst, 'reload schema';
