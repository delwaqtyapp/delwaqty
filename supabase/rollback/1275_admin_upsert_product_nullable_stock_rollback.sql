-- Rollback of 1275: put back the body that zeroes stock it was not told about.
--
-- This rollback restores a known defect on purpose. 1275 stops an admin edit that
-- omits the quantity from writing 0 over real stock; undoing it means that edit
-- zeroes the product again and 1243's derivation takes it off sale. It exists
-- because every migration in this repo needs a way back, not because going back is
-- a good idea on a live shop.
--
-- The body it reverses was produced by 1275 from the pinned body 6665b8d8 / 2175, so
-- it is 2188 bytes, md5 f6cad2c2f36ed1e4c83155a2e7dcbbbc. Anything else is a body
-- this rollback has not read, and it refuses rather than half-applying.

DO $rollback_1275$
DECLARE
  v_oid oid := to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_src text;
  v_def text;
  v_old_default text := $o$p_stock_quantity integer DEFAULT NULL$o$;
  v_new_default text := $o$p_stock_quantity integer DEFAULT 0$o$;
  v_old_line text := $o$           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),$o$;
  v_new_line text := $o$           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, 0),$o$;
BEGIN
  ASSERT v_oid IS NOT NULL, '1275 rollback: admin_upsert_product is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  IF md5(v_src) <> 'f6cad2c2f36ed1e4c83155a2e7dcbbbc' OR length(v_src) <> 2188 THEN
    RAISE EXCEPTION '1275 rollback refused: admin_upsert_product is not the body 1275 installed (live md5 %, length %) - this rollback does not apply', md5(v_src), length(v_src);
  END IF;

  v_def := pg_get_functiondef(v_oid);
  ASSERT position(v_old_default IN v_def) > 0,
    '1275 rollback: p_stock_quantity does not default to NULL, so 1275 is not the change in place';
  IF (length(v_def) - length(replace(v_def, v_old_default, ''))) <> length(v_old_default) THEN
    RAISE EXCEPTION '1275 rollback: p_stock_quantity integer DEFAULT NULL appears more than once';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old_line, ''))) <> length(v_old_line) THEN
    RAISE EXCEPTION '1275 rollback: the keep-stock line is not present exactly once';
  END IF;

  v_def := replace(v_def, v_old_default, v_new_default);
  v_def := replace(v_def, v_old_line, v_new_line);
  EXECUTE v_def;
END
$rollback_1275$;

DO $rollback_1275_check$
DECLARE
  v_src text;
  v_def text;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_def := pg_get_functiondef(to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'));

  IF position($o$stock_quantity = COALESCE(p_stock_quantity, 0)$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275 rollback: the UPDATE does not write 0 again';
  END IF;
  IF position($o$p_stock_quantity integer DEFAULT 0$o$ IN v_def) = 0 THEN
    RAISE EXCEPTION '1275 rollback: the parameter default was not restored';
  END IF;
  -- The two newer fixes are not this rollback's business: it reverses 1275 and
  -- nothing else, so it refuses if either is already missing rather than hiding it.
  IF position($o$pos.stock_kind$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275 rollback: the body lost 1242''s POS stock-kind marking before this rollback ran';
  END IF;
  IF position($o$COALESCE(p_is_available, is_available)$o$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1275 rollback: the body lost 1243''s availability line before this rollback ran';
  END IF;
END
$rollback_1275_check$;

NOTIFY pgrst, 'reload schema';
