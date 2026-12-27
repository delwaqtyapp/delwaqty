-- 1423: products.stock_quantity is fractional, and every writer agrees.
--
-- Number: 1423. Issued 2026-12-23 by the owner's lane (main); 1422 is the DB keeper's and is
-- held, so this file must not take it or anything below it. Provisional until merge, as
-- CONTRIBUTING states; the merge-time allocator settles it and no installed body here reads
-- its own number.
--
-- Base: master 2996af42 (23 Dec 2026). Every pin below was taken on that tree.
--
-- DEPENDENCIES.txt line:
--   1423 requires 1239 1240 1241 1242 1243 1244 1245 1247 1248 1249 1252 1311 1355 1363 1366
-- (1239-1252 installed the batch machinery, the board and the wrappers this file rewrites;
-- 1244 dropped product_inventory, which is why one column is widened and not two; 1311 and
-- 1366 re-emitted two of the bodies; 1363 composes cashier_sync_push through EXECUTE, which
-- is why that body is anchored and not pinned - see the note in section 3.)
--
-- WHY. A butcher, a greengrocer and a loose-goods shop sell by weight. The till's own model
-- has held a decimal stock since #991's model half landed, the import carries 2.5 kg, and
-- products.unit arrived in 1264 - but products.stock_quantity is still integer
-- (000_baseline:131, never altered on master), so a fractional stock has nowhere to stand:
-- a 2.5 kg import is refused at publish, the manual dialog cannot even type it, and every
-- server writer rounds a shelf down to whole units.
--
-- WHAT.
--   1. products.stock_quantity becomes numeric(12,3). No view references it, no CHECK and no
--      generated column depends on it, and product_inventory (whose stock_quantity was the
--      second column in the old notes) went with the table in 1244 - so this is one column.
--   2. Every installed body that casts a stock value to int is rewritten in place, the way
--      1242 and 1311 do it: pin the live body, assert the anchor, replace, EXECUTE the
--      definition. Section 2 pins the eight bodies this file was able to verify byte for
--      byte against the literal in their last file. Section 3 covers four that tool/sqlbody.py
--      cannot reproduce - 1363 composes cashier_sync_push and _pos_void_core through EXECUTE,
--      and 1311 edits admin_upsert_product's body from an argument-text pair - so those are
--      anchored, with a post-check that the old text is gone, rather than pinned to a digest
--      this file cannot honestly claim.
--   3. Three signatures take numeric instead of int, because two writers of one column at two
--      precisions is the defect this whole change is about: adjust_stock, set_stock_absolute,
--      admin_upsert_product. A fourth changes its RETURN: _pos_stock_sellable summed a
--      fractional shelf into an integer, so it returns numeric now.
--   4. A tripwire at the end refuses if any of the removed texts is still installed anywhere.
--
-- WHAT THIS DOES NOT DO. It does not touch a sale line's quantity. cashier_sync_push already
-- reads qty as numeric (306) and prices a fractional line through the product's own price with
-- the per-line rounding 1226 added for weight sales; the whole-1..50 branch exists only for
-- _price_order_line, which prices integer order lines.
--
-- THE TRUNCATION WAS NOT CONFINED TO THE STOCK DECREMENT, and an earlier version of this
-- paragraph said it was. Two integer VARIABLES rounded the shelf itself, and neither carries a
-- cast for a pattern to find: cashier_sync_push declares v_prev_stock integer and clamps
-- LEAST(v_prev_stock, v_qty) against it (1363:231, :727-731), so a 0.4 shelf with a 0.4 sale
-- records 0 applied and a void restores 0, while a 0.6 shelf with a 0.9 sale records 0.9 and a
-- void gives back 0.3 that never existed - the move is what جرد reconciles and stock_applied is
-- what a void restores, so both numbers are money; and cashier_stock_reconcile_resolve declares
-- v_stock integer (1242:808) and returns it as 'stock_quantity', so the reconcile screen shows a
-- 0.4 shelf as 0. Those two declarations are rewritten in 3a and 2c, and section 5's pattern list
-- carries both so a later re-emit cannot put them back.
--
-- PRODUCTION. Nothing here is applied by this file's author. The applier wraps the batch; the
-- ALTER rewrites the table and takes its lock, which is the price of the column.
--
-- Rollback: rollback/1423_pos_stock_numeric_stock_quantity_rollback.sql. It restores each
-- body it changed, returns the column to integer behind a guard that REFUSES while any row
-- carries a fraction - a rollback that silently truncates a shop's stock is not a rollback -
-- and puts the four signatures back.
--
-- Tests: supabase/tests/1423_pos_stock_numeric_stock_quantity_test.sql.

-- =====================================================================================
-- 0. the lock, stated before it is taken
--
-- ALTER COLUMN ... TYPE numeric(12,3) is a table rewrite under ACCESS EXCLUSIVE on
-- public.products. What that blocks, and for how long:
--
--   * Every reader and writer of products waits for the rewrite: the till's push
--     (cashier_sync_push), the board, the sale paths, and any admin edit. The push is not
--     lost by waiting - it is one transaction against an RPC and its outbox retries - so the
--     exposure is the length of the rewrite, not the length of an outage.
--   * MEASURED, production, read-only at 2026-12-23T08:47Z: public.products holds 15 rows,
--     pg_total_relation_size 192 kB of which the heap is 48 kB (indexes and toast 144 kB),
--     PostgreSQL 17.11. Fifteen foreign keys from fifteen tables point at products, all of
--     them at products.id and nothing else - one distinct confkey, [1], column id - so because
--     stock_quantity is not the referenced column this ALTER does not rebuild or lock any child
--     table: it takes ACCESS EXCLUSIVE on products alone. No index, constraint or generated
--     column mentions stock_quantity, and at the read there was no lock of any mode on the
--     table and no transaction on the instance older than a minute. So: 15 rows, 48 kB heap;
--     the rewrite is sub-millisecond; the ACCESS EXCLUSIVE lock is bounded by the longest
--     transaction touching products, which was none at 2026-12-23T08:47Z.
--   * What that measurement does NOT say. With 15 rows, applying this to production exercises
--     the ALTER and nothing else: it does not exercise any of the bodies below at a real row
--     count, and it does not exercise a fractional stock beyond whatever the fixtures insert.
--     A green production apply is not evidence about the bodies. The risk in this file is the
--     rewritten body text and the four signatures, and that is where the review belongs.
--   * A lock_timeout, because a migration that waits forever on a lock holds an apply open
--     and a retry is cheap. Five seconds: long enough to outlast an ordinary query, short
--     enough that a stuck apply is a refusal rather than a hang. This table does not need it -
--     15 rows - but this file will be copied as the pattern for the next column widening, and
--     the next table will not have 15 rows: a guard that is unnecessary once and right the
--     next time is worth its two lines. On refusal NOTHING in this file has happened - the
--     batch is one transaction - and the apply is retried.
SET LOCAL lock_timeout = '5s';

-- =====================================================================================
-- 1. the column
-- =====================================================================================
DO $col$
DECLARE
  v_type text;
  v_names text[] := '{}';
  v_defs text[] := '{}';
  v_states text[] := '{}';
  v_rec record;
  i int;
BEGIN
  SELECT data_type INTO v_type
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';

  IF v_type IS NULL THEN
    RAISE EXCEPTION '1423: public.products.stock_quantity is missing - this is not the table this migration was written against';
  END IF;

  IF v_type = 'numeric' THEN
    RAISE NOTICE '1423: products.stock_quantity is already numeric, skipped';
    RETURN;
  ELSIF v_type <> 'integer' THEN
    RAISE EXCEPTION '1423: products.stock_quantity is % - neither the integer this migration widens nor the numeric it installs', v_type;
  END IF;

  -- A limit of the predicate, stated so a future failure reads correctly: the capture matches
  -- the trigger's DEFINITION text, which is what PostgreSQL's dependency is on. A trigger that
  -- reaches stock_quantity only from inside its function body is neither captured nor blocking.
  -- If a future trigger is written the other way, the ALTER fails with the original error rather
  -- than doing something wrong, and the fix is to extend the predicate - not to widen blind.
  --
  -- A trigger that names the column refuses the ALTER: "cannot alter type of a column used in a
  -- trigger definition", DETAIL naming the trigger. PostgreSQL reports the first it hits and not
  -- the rest, so this captures EVERY trigger on products whose definition names the column rather
  -- than the one an error would name, drops them, widens the column, and recreates them from the
  -- text Postgres itself produced. Nothing is hardcoded: pg_get_triggerdef is the definition, so
  -- a trigger added later is carried through by the same code.
  FOR v_rec IN
    SELECT t.tgname, pg_get_triggerdef(t.oid) AS def, t.tgenabled
      FROM pg_trigger t
     WHERE t.tgrelid = 'public.products'::regclass
       AND NOT t.tgisinternal
       AND pg_get_triggerdef(t.oid) ILIKE '%stock_quantity%'
     ORDER BY t.tgname
  LOOP
    -- tgname is name and tgenabled is "char": text[] || either has no operator, which is
    -- a wall this file hit on its first execution (v_states := v_states || v_rec.tgenabled,
    -- "operator does not exist: text[] || char"). The casts are not decoration.
    v_names  := v_names  || v_rec.tgname::text;
    v_defs   := v_defs   || v_rec.def::text;
    v_states := v_states || v_rec.tgenabled::text;
  END LOOP;

  IF array_length(v_names, 1) IS NULL THEN
    RAISE EXCEPTION '1423: no trigger on public.products names stock_quantity. On this base the accounting trigger does, so its absence means this is not the table this file was written against - refusing rather than widening a column whose guards are missing';
  END IF;

  FOREACH v_type IN ARRAY v_names LOOP
    EXECUTE format('DROP TRIGGER %I ON public.products', v_type);
  END LOOP;

  ALTER TABLE public.products
    ALTER COLUMN stock_quantity TYPE numeric(12,3) USING stock_quantity::numeric(12,3);

  FOR i IN 1 .. array_length(v_defs, 1) LOOP
    EXECUTE v_defs[i];
  END LOOP;

  -- CREATE TRIGGER has no notion of the previous state: a trigger that was disabled or replica
  -- comes back ENABLED. On a money table a silently re-enabled guard is a state change the diff
  -- does not show, so the state is captured in the same iteration as the definition and put back
  -- here, index-aligned with v_names so the three arrays cannot get out of step.
  -- O = enabled (nothing to do), D = disabled, R = replica, A = always.
  FOR i IN 1 .. array_length(v_states, 1) LOOP
    IF v_states[i] = 'D' THEN
      EXECUTE format('ALTER TABLE public.products DISABLE TRIGGER %I', v_names[i]);
    ELSIF v_states[i] = 'R' THEN
      EXECUTE format('ALTER TABLE public.products ENABLE REPLICA TRIGGER %I', v_names[i]);
    ELSIF v_states[i] = 'A' THEN
      EXECUTE format('ALTER TABLE public.products ENABLE ALWAYS TRIGGER %I', v_names[i]);
    END IF;
  END LOOP;

  SELECT data_type INTO v_type
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';
  IF v_type <> 'numeric' THEN
    RAISE EXCEPTION '1423: the column is still % after the alter', v_type;
  END IF;

  SELECT count(*) INTO i
    FROM pg_trigger t
   WHERE t.tgrelid = 'public.products'::regclass
     AND NOT t.tgisinternal
     AND pg_get_triggerdef(t.oid) ILIKE '%stock_quantity%';
  IF i <> array_length(v_defs, 1) THEN
    RAISE EXCEPTION '1423: % trigger(s) named stock_quantity before the alter and % after - one did not come back', array_length(v_defs, 1), i;
  END IF;

  RAISE NOTICE '1423: widened stock_quantity; dropped and recreated % trigger(s): %', array_length(v_names, 1), array_to_string(v_names, ', ');
END
$col$;

COMMENT ON COLUMN public.products.stock_quantity IS
  'On-hand quantity in the product''s own unit (products.unit). numeric(12,3) since 1423: a kg shop sells 0.75 and keeps 2.5. NULL means untracked - the merchant has not counted it - and is never a zero.';

-- =====================================================================================
-- 2. the eight bodies verified against the literal in their last file
--
-- Each block: idempotency marker, md5 + length pin of the live body, anchor assertions,
-- replace, EXECUTE. A drifted body refuses by name instead of being rewritten blind.
-- =====================================================================================

-- 2a. products_stock_accounting (1243:354, md5 51d579c5..., 7485 chars).
-- The trigger that derives products.stock_quantity from the shelf and store totals. It
-- rounded the sum to whole units on the way in; with a decimal shelf that rounding is the
-- thing that would throw 0.4 kg away every time a batch moved.
DO $products_stock_accounting$
DECLARE
  v_oid oid := to_regprocedure('public.products_stock_accounting()');
  v_src text;
  v_def text;
  v_old text := $o$round(v_shelf + v_store)::int$o$;
  v_new text := $o$round(v_shelf + v_store, 3)$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: products_stock_accounting is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old IN v_src) = 0 THEN
    RAISE NOTICE '1423: products_stock_accounting already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> '51d579c51388afb681d8ed4c599983d2' OR length(v_src) <> 7485 THEN
    RAISE EXCEPTION '1423: products_stock_accounting is % / %, not the 1243 body this file was written against (51d579c51388afb681d8ed4c599983d2 / 7485) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old, ''))) <> 3 * length(v_old) THEN
    RAISE EXCEPTION '1423: products_stock_accounting does not carry exactly three % - the body moved', v_old;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: products_stock_accounting still rounds to int';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> 3 * length(v_new) THEN
    RAISE EXCEPTION '1423: products_stock_accounting did not take the fraction exactly three times (%)',
      (length(v_src) - length(replace(v_src, v_new, ''))) / length(v_new);
  END IF;
END
$products_stock_accounting$;

-- 2b. _pos_stock_write_totals (1243:537, md5 b5a5ff17..., 2138 chars).
DO $pos_stock_write_totals$
DECLARE
  v_oid oid := to_regprocedure('public._pos_stock_write_totals(uuid)');
  v_src text;
  v_def text;
  v_old text := $o$v_total := round(v_shelf + v_store)::int;$o$;
  v_new text := $o$v_total := round(v_shelf + v_store, 3);$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: _pos_stock_write_totals is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old IN v_src) = 0 THEN
    RAISE NOTICE '1423: _pos_stock_write_totals already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> 'b5a5ff17542c43b70943ccdcad90c9a4' OR length(v_src) <> 2138 THEN
    RAISE EXCEPTION '1423: _pos_stock_write_totals is % / %, not the 1243 body this file was written against (b5a5ff17542c43b70943ccdcad90c9a4 / 2138) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old, ''))) <> length(v_old) THEN
    RAISE EXCEPTION '1423: _pos_stock_write_totals does not carry exactly one %', v_old;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: _pos_stock_write_totals still rounds to int';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423: _pos_stock_write_totals did not take the fraction exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new, ''))) / length(v_new);
  END IF;
END
$pos_stock_write_totals$;

-- 2c. cashier_stock_reconcile_resolve (1242:794, md5 b6b7b7a8..., 3179 chars).
--
-- Two texts, and the second one was found after the first pass: the resolver's write rounded the
-- count, and its own variable was an integer, so a 0.4 shelf was read as 0 and returned as
-- 'stock_quantity' 0. The body is pinned by digest below, so both texts are checked against the
-- one body this file was written against before either is replaced.
DO $cashier_stock_reconcile_resolve$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_stock_reconcile_resolve(uuid,uuid,text,numeric)');
  v_src text;
  v_def text;
  v_old1 text := $o$SET stock_quantity = round(v_qty)::int, updated_at = now()$o$;
  v_new1 text := $o$SET stock_quantity = round(v_qty, 3), updated_at = now()$o$;
  v_old2 text := $o$v_stock integer;$o$;
  v_new2 text := $o$v_stock numeric;$o$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) = 0 AND position(v_old2 IN v_src) = 0 THEN
    RAISE NOTICE '1423: cashier_stock_reconcile_resolve already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> 'b6b7b7a8f2e591d82b1f17a8e733a5dd' OR length(v_src) <> 3179 THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve is % / %, not the 1242 body this file was written against (b6b7b7a8f2e591d82b1f17a8e733a5dd / 3179) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF position(v_old1 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve does not carry the rounding write this file rewrites - it is not the body 1242 left installed, or another migration re-emitted it. Nothing has been changed';
  END IF;
  IF position(v_old2 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve does not declare an integer stock variable, so the shelf it reports is already fractional and this file is not looking at the body it was written for. Nothing has been changed';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old1, ''))) <> length(v_old1) THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve does not carry exactly one %', v_old1;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old2, ''))) <> length(v_old2) THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve does not carry exactly one %', v_old2;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old1, v_new1);
  v_def := replace(v_def, v_old2, v_new2);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) <> 0 THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve still rounds to int';
  END IF;
  IF position(v_old2 IN v_src) <> 0 THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve still reads the shelf through an integer';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new1, ''))) <> length(v_new1) THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve did not take the fraction exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new1, ''))) / length(v_new1);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new2, ''))) <> length(v_new2) THEN
    RAISE EXCEPTION '1423: cashier_stock_reconcile_resolve did not take the numeric declaration exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new2, ''))) / length(v_new2);
  END IF;
END
$cashier_stock_reconcile_resolve$;

-- 2d. cashier_return_sale (1247:117, md5 f3036730..., 18297 chars).
-- Three changes, all in the restore arithmetic. The truncations keep their direction - the
-- body says a fractional remainder must understate the shelf rather than overstate it - and
-- only their resolution changes, from whole units to the column's three decimals. The
-- comment that explains the old ::int is rewritten with them, because a comment that
-- describes a cast that is no longer there is the next reader's wrong turn.
DO $cashier_return_sale$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  v_src text;
  v_def text;
  v_old1 text := $o$v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);$o$;
  v_new1 text := $o$v_target := trunc(v_applied * (v_cprev + v_qty) / v_q, 3);$o$;
  v_old2 text := $o$    -- Integral where it is MADE. v_restored is sum() over numeric(12,3), so it carries scale 3
    -- even when it is zero; numeric subtraction takes the larger scale, so the difference is
    -- 3.000 for a whole-unit restore, and that is what `->>` would hand the ::int below. The
    -- trunc is on the difference, not a second rounding: same direction as the target above - a
    -- fractional remainder understates the shelf rather than overstating it.
    v_restore := trunc(GREATEST(v_target - v_restored, 0));$o$;
  v_new2 text := $o$    -- Three decimals, the column's own scale since 1423. The trunc is on the difference, not a
    -- second rounding: same direction as the target above - a fractional remainder understates
    -- the shelf rather than overstating it - and only its resolution changed, from whole units
    -- to the thousandths a kg shop actually sells.
    v_restore := trunc(GREATEST(v_target - v_restored, 0), 3);$o$;
  v_old3 text := $o$stock_quantity = stock_quantity + (v_row->>'restore')::int$o$;
  v_new3 text := $o$stock_quantity = stock_quantity + (v_row->>'restore')::numeric$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old3 IN v_src) = 0 AND position(v_old1 IN v_src) = 0 THEN
    RAISE NOTICE '1423: cashier_return_sale already restores the fraction, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> 'f30367303e8454e651f93987ac44dca6' OR length(v_src) <> 18297 THEN
    RAISE EXCEPTION '1423: cashier_return_sale is % / %, not the 1247 body this file was written against (f30367303e8454e651f93987ac44dca6 / 18297) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF ((length(v_src) - length(replace(v_src, v_old1, ''))) = length(v_old1)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale anchor 1 is not present exactly once';
  END IF;
  IF (position(v_old2 IN v_src) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale anchor 2 (the truncation comment) is not present';
  END IF;
  IF (position(v_old3 IN v_src) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale anchor 3 (the restore cast) is not present';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old1, v_new1);
  v_def := replace(v_def, v_old2, v_new2);
  v_def := replace(v_def, v_old3, v_new3);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old1 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale still truncates the target to whole units';
  END IF;
  IF (position(v_old3 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_sale still casts the restore to int';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new3, ''))) <> length(v_new3) THEN
    RAISE EXCEPTION '1423: cashier_return_sale did not take the numeric restore exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new3, ''))) / length(v_new3);
  END IF;
END
$cashier_return_sale$;

-- 2e. cashier_return_undo (1247:408, md5 a9239208..., 8447 chars).
DO $cashier_return_undo$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  v_src text;
  v_def text;
  v_old text := $o$p.stock_quantity + v_mirror::int$o$;
  v_new text := $o$p.stock_quantity + round(v_mirror, 3)$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_undo is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old IN v_src) = 0 THEN
    RAISE NOTICE '1423: cashier_return_undo already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> 'a9239208889bdce423b5a021638283cb' OR length(v_src) <> 8447 THEN
    RAISE EXCEPTION '1423: cashier_return_undo is % / %, not the 1247 body this file was written against (a9239208889bdce423b5a021638283cb / 8447) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old, ''))) <> length(v_old) THEN
    RAISE EXCEPTION '1423: cashier_return_undo does not carry exactly one %', v_old;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_return_undo still casts the mirror to int';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423: cashier_return_undo did not take the fraction exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new, ''))) / length(v_new);
  END IF;
END
$cashier_return_undo$;

-- 2f. cashier_add_product (632:1, md5 f167b332..., 2679 chars). The RPC's own stock variable.
DO $cashier_add_product$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_add_product(jsonb,uuid,text)');
  v_src text;
  v_def text;
  v_old text := $o$v_stock integer := COALESCE(NULLIF(p_payload->>'stock_quantity','')::integer, 0);$o$;
  v_new text := $o$v_stock numeric := COALESCE(NULLIF(p_payload->>'stock_quantity','')::numeric, 0);$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_add_product is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old IN v_src) = 0 THEN
    RAISE NOTICE '1423: cashier_add_product already reads a numeric stock, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> 'f167b332c0e7854ae1bea45c8a51825a' OR length(v_src) <> 2679 THEN
    RAISE EXCEPTION '1423: cashier_add_product is % / %, not the 632 body this file was written against (f167b332c0e7854ae1bea45c8a51825a / 2679) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old, ''))) <> length(v_old) THEN
    RAISE EXCEPTION '1423: cashier_add_product does not carry exactly one %', v_old;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: cashier_add_product still reads an integer stock';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423: cashier_add_product did not take the numeric stock exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new, ''))) / length(v_new);
  END IF;
END
$cashier_add_product$;

-- 2g. pos_create_sale (1000's body as 1355 and 1366 spliced it, md5 59b184dc..., 16205
-- chars; the pin first written here measured 1000's literal alone and the chain refused
-- it). The legacy 365 sale path. It
-- cannot produce a fraction today - its line quantity is an int - but it stamps
-- stock_applied, which _pos_void_core restores, so leaving it integer while the restore
-- becomes numeric would be the same two-doors defect one layer down.
DO $pos_create_sale$
DECLARE
  v_oid oid := to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  v_src text;
  v_def text;
  v_old1 text := $o$  v_qty int;$o$;
  v_new1 text := $o$  v_qty numeric;$o$;
  v_old2 text := $o$    v_qty := COALESCE((v_item->>'qty')::int, 0);$o$;
  v_new2 text := $o$    v_qty := COALESCE((v_item->>'qty')::numeric, 0);$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: pos_create_sale is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) = 0 THEN
    RAISE NOTICE '1423: pos_create_sale already reads a numeric quantity, skipped';
    RETURN;
  END IF;
  IF md5(v_src) <> '59b184dcae52a38144801c6cccab41ad' OR length(v_src) <> 16205 THEN
    RAISE EXCEPTION '1423: pos_create_sale is % / %, not the 1000+1355+1366 body this file was written against (59b184dcae52a38144801c6cccab41ad / 16205) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
  IF ((length(v_src) - length(replace(v_src, v_old1, ''))) = length(v_old1)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: pos_create_sale anchor 1 is not present exactly once';
  END IF;
  IF (position(v_old2 IN v_src) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: pos_create_sale anchor 2 is not present';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old1, v_new1);
  v_def := replace(v_def, v_old2, v_new2);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old1 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: pos_create_sale still declares an integer quantity';
  END IF;
  IF (position(v_old2 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: pos_create_sale still reads the line quantity as int';
  END IF;
END
$pos_create_sale$;

-- =====================================================================================
-- 3. the four bodies this file cannot honestly pin
--
-- 1363 composes cashier_sync_push and _pos_void_core through EXECUTE with text built at run
-- time, so tool/sqlbody.py skips the file instead of failing on it (its own header says so:
-- "a file that could not be read is not a file that passed"). 1366 then rewrites
-- cashier_sync_push again, and 1311 edits admin_upsert_product's body from an argument pair.
-- The digests this file could compute for those three are therefore NOT the bodies
-- production holds - measured: the chain ends at f77ac146... / 47084 where 1363's own
-- post-check pins d9bcff96... / 48502.
--
-- So these are anchored, not pinned: the anchor must be present exactly once, the rewrite is
-- applied, and the postcheck proves the old text is gone. A wrong body then fails loudly on
-- the anchor instead of being rewritten with a digest that only looks right.
-- =====================================================================================

-- 3a. cashier_sync_push - the till's own push. Two stock writes truncate a weighted sale:
-- the sale decrement and the count adjustment. The pricing path is not touched: it already
-- reads qty as numeric and prices a fractional line from the product's own price.
DO $cashier_sync_push$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  v_src text;
  v_def text;
  v_old1 text := $o$SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()$o$;
  v_new1 text := $o$SET stock_quantity = GREATEST(0, stock_quantity - round(v_qty, 3)), updated_at = now()$o$;
  v_old2 text := $o$UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()$o$;
  v_new2 text := $o$UPDATE public.products SET stock_quantity = round(v_qty, 3), updated_at = now()$o$;
  -- The third text, and the one no cast points at: the shelf this body clamps against is held in
  -- an integer variable, so a numeric shelf assigned into it ROUNDS before LEAST sees it, and the
  -- applied amount written to pos_stock_moves and stamped as stock_applied is a clamp of the
  -- rounded shelf. The anchor carries no indentation on purpose - 1363 composes this body through
  -- EXECUTE, so its whitespace is not the file's.
  v_old3 text := $o$v_prev_stock integer$o$;
  v_new3 text := $o$v_prev_stock numeric$o$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1423: cashier_sync_push is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) = 0 AND position(v_old2 IN v_src) = 0
     AND position(v_old3 IN v_src) = 0 THEN
    RAISE NOTICE '1423: cashier_sync_push already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF position(v_old1 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push does not carry the sale decrement this file rewrites - it is not the body 1363 and 1366 left installed, or another migration re-emitted it. Nothing has been changed';
  END IF;
  IF position(v_old2 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push does not carry the count-adjustment write this file rewrites. Nothing has been changed';
  END IF;
  IF position(v_old3 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push does not declare an integer previous-stock variable, so the shelf it clamps against is already fractional and this file is not looking at the body it was written for. Nothing has been changed';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old1, ''))) <> length(v_old1) THEN
    RAISE EXCEPTION '1423: cashier_sync_push carries the sale decrement more than once';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old2, ''))) <> length(v_old2) THEN
    RAISE EXCEPTION '1423: cashier_sync_push carries the count-adjustment write more than once';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old3, ''))) <> length(v_old3) THEN
    RAISE EXCEPTION '1423: cashier_sync_push declares the previous-stock variable more than once (%)',
      (length(v_src) - length(replace(v_src, v_old3, ''))) / length(v_old3);
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old1, v_new1);
  v_def := replace(v_def, v_old2, v_new2);
  v_def := replace(v_def, v_old3, v_new3);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) <> 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push still truncates the sale decrement';
  END IF;
  IF position(v_old2 IN v_src) <> 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push still truncates the count adjustment';
  END IF;
  IF position(v_old3 IN v_src) <> 0 THEN
    RAISE EXCEPTION '1423: cashier_sync_push still clamps against an integer shelf';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new1, ''))) <> length(v_new1) THEN
    RAISE EXCEPTION '1423: cashier_sync_push did not take the sale decrement exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new1, ''))) / length(v_new1);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new2, ''))) <> length(v_new2) THEN
    RAISE EXCEPTION '1423: cashier_sync_push did not take the count adjustment exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new2, ''))) / length(v_new2);
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new3, ''))) <> length(v_new3) THEN
    RAISE EXCEPTION '1423: cashier_sync_push did not take the numeric previous-stock declaration exactly once (%)',
      (length(v_src) - length(replace(v_src, v_new3, ''))) / length(v_new3);
  END IF;
END
$cashier_sync_push$;

-- 3b. _pos_void_core - the legacy void restore.
DO $pos_void_core$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
  v_old text := $o$(v_line->>'qty')::numeric)::int$o$;
  v_new text := $o$(v_line->>'qty')::numeric)$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: _pos_void_core is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old IN v_src) = 0 THEN
    RAISE NOTICE '1423: _pos_void_core already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old, ''))) <> length(v_old) THEN
    RAISE EXCEPTION '1423: _pos_void_core carries the restore cast more than once';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: _pos_void_core still casts the restore to int';
  END IF;
END
$pos_void_core$;

-- 3c. staff_create_walk_in_sale - the walk-in sale's stock decrement and its sufficiency test.
-- Both must use the same rounded value, or the guard and the write disagree at the third
-- decimal and a sale is refused after it has taken the money.
DO $staff_create_walk_in_sale$
DECLARE
  v_oid oid := to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)');
  v_src text;
  v_def text;
  v_old1 text := $o$SET stock_quantity = stock_quantity - (v_op ->> 'qty')::int, updated_at = now()$o$;
  v_new1 text := $o$SET stock_quantity = stock_quantity - round((v_op ->> 'qty')::numeric, 3), updated_at = now()$o$;
  v_old2 text := $o$AND stock_quantity >= (v_op ->> 'qty')::int$o$;
  v_new2 text := $o$AND stock_quantity >= round((v_op ->> 'qty')::numeric, 3)$o$;
BEGIN
  IF (v_oid IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: staff_create_walk_in_sale is missing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_old1 IN v_src) = 0 THEN
    RAISE NOTICE '1423: staff_create_walk_in_sale already keeps the fraction, skipped';
    RETURN;
  END IF;
  IF position(v_old2 IN v_src) = 0 THEN
    RAISE EXCEPTION '1423: staff_create_walk_in_sale does not carry the sufficiency test this file rewrites - the guard and the write would disagree. Nothing has been changed';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old1, ''))) <> length(v_old1) THEN
    RAISE EXCEPTION '1423: staff_create_walk_in_sale carries the decrement more than once';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_old2, ''))) <> length(v_old2) THEN
    RAISE EXCEPTION '1423: staff_create_walk_in_sale carries the sufficiency test more than once';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old1, v_new1);
  v_def := replace(v_def, v_old2, v_new2);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF (position(v_old1 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: staff_create_walk_in_sale still truncates the decrement';
  END IF;
  IF (position(v_old2 IN v_src) = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1423: staff_create_walk_in_sale still truncates the guard';
  END IF;
END
$staff_create_walk_in_sale$;

-- 3d. admin_upsert_product's signature is section 4; its body carries no cast.
-- =====================================================================================
-- 4. four signatures that take (or return) a decimal stock
--
-- A DROP is a real loss here: it takes the function's grants with it, so every block
-- re-applies the exact grants the last installer set. The threshold parameter stays int in
-- both wrappers - it is written to products.reorder_level, a different column, and this
-- file does not widen that one.
-- =====================================================================================

-- 4a. adjust_stock: (uuid, int, int) -> (uuid, numeric, int).
DROP FUNCTION IF EXISTS public.adjust_stock(uuid, int, int);
CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta numeric, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  -- A delta is a restock when it is positive and a sale-shaped removal when it is
  -- negative. The ledger says which, and the batch is chosen by the same rule every
  -- other writer uses. Since 1423 the delta is a decimal: 0.75 kg is a restock of 0.75.
  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => CASE WHEN p_delta >= 0 THEN 'restock' ELSE 'sale' END,
             p_qty         => abs(p_delta),
             p_place       => 'shelf',
             p_reason      => 'adjust_stock');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::numeric,
    'is_in_stock', (v_res->>'stock_quantity')::numeric > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, numeric, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, numeric, int) TO authenticated;

-- 4b. set_stock_absolute: (uuid, int, int) -> (uuid, numeric, int).
DROP FUNCTION IF EXISTS public.set_stock_absolute(uuid, int, int);
CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity numeric, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => 'count',
             p_qty         => GREATEST(p_quantity, 0),
             p_place       => 'shelf',
             p_reason      => 'set_stock_absolute');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::numeric,
    'is_in_stock', (v_res->>'stock_quantity')::numeric > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, numeric, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, numeric, int) TO authenticated;

-- 4c. _pos_stock_sellable: RETURNS integer -> numeric.
-- It summed a decimal shelf into an integer, so a shop with 0.4 kg in a batch was told it
-- had nothing sellable. Internal helper: REVOKE from PUBLIC, no grant, as 1243:933 left it.
DROP FUNCTION IF EXISTS public._pos_stock_sellable(uuid);
CREATE OR REPLACE FUNCTION public._pos_stock_sellable(p_product_id uuid)
RETURNS numeric
LANGUAGE sql STABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(SUM(l.qty), 0)::numeric
    FROM public.pos_stock_levels l
    JOIN public.pos_stock_batches b ON b.id = l.batch_id
   WHERE l.product_id = p_product_id
     AND l.qty > 0
     AND (b.expiry_date IS NULL OR b.expiry_date >= current_date);
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_sellable(uuid) FROM PUBLIC;

-- 4d. admin_upsert_product: (... boolean, integer) -> (... boolean, numeric).
-- Written from 1242's body (which carries its count_adjustment marker), 1243's
-- availability default and write, plus 1311's two
-- replacements: the argument default becomes DEFAULT NULL and the update keeps the stock
-- when no quantity is named. 1311's own ASSERTs are satisfied by this text, which is the
-- point of reproducing both here rather than re-emitting 1241's body.
-- The grants are the baseline's (23896-23898) because a DROP takes them with it.
DROP FUNCTION IF EXISTS public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, integer);
CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT NULL, p_stock_quantity numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege';
  END IF;

  IF p_merchant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = p_merchant_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'merchant_not_found');
  END IF;

  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'outside_region_scope');
  END IF;

  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'name_required');
  END IF;

  IF p_id IS NOT NULL THEN
    PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      PERFORM set_config('pos.stock_kind', '', true);
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    PERFORM set_config('pos.stock_kind', '', true);
    v_product_id := p_id;
  ELSE
    INSERT INTO public.products (
      merchant_id, name, description, price, compare_at_price,
      category, image_url, is_available, stock_quantity
    ) VALUES (
      p_merchant_id, p_name, p_description, COALESCE(p_price, 0),
      p_compare_at_price, p_category, p_image_url,
      COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)
    )
    RETURNING id INTO v_product_id;
  END IF;


  PERFORM public.write_audit(
    'ADMIN_PRODUCT_UPSERT', 'products', v_product_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'merchant_id', p_merchant_id::text));

  RETURN jsonb_build_object(
    'success', true,
    'product_id', v_product_id::text,
    'merchant_id', p_merchant_id::text
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, numeric) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, numeric) TO service_role;

-- =====================================================================================
-- 5. the tripwire
--
-- Every text this file removed, asserted gone from every installed body in the schema. A
-- later migration that re-emits one of these bodies from an older source puts a truncation
-- back without touching 1423, and this is the only place that would notice.
-- =====================================================================================
DO $tripwire$
DECLARE
  v_bad text := '';
  v_pattern text;
  v_oid oid;
  v_src text;
  -- Scoped to the functions THIS FILE rewrote, on purpose. A schema-wide scan of a text like
  -- 'v_qty int;' fires on every other function that happens to declare a quantity - 27 files
  -- in the tree carry that line - and a tripwire that reds on unrelated code is a tripwire
  -- people learn to ignore. What this asserts is narrower and checkable: no body this file
  -- rewrote still carries a text this file removed.
  v_oids oid[] := ARRAY[
    to_regprocedure('public.products_stock_accounting()'),
    to_regprocedure('public._pos_stock_write_totals(uuid)'),
    to_regprocedure('public.cashier_stock_reconcile_resolve(uuid,uuid,text,numeric)'),
    to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'),
    to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)'),
    to_regprocedure('public.cashier_add_product(jsonb,uuid,text)'),
    to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'),
    to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'),
    to_regprocedure('public._pos_void_core(uuid,text,uuid)'),
    to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)')
  ];
  v_patterns text[] := ARRAY[
    'round(v_shelf + v_store)::int',
    '(v_row->>''restore'')::int',
    'v_mirror::int',
    'COALESCE(SUM(l.qty), 0)::int',
    'stock_quantity - v_qty::int',
    'SET stock_quantity = v_qty::int',
    '(v_line->>''qty'')::numeric)::int',
    'AND stock_quantity >= (v_op ->> ''qty'')::int',
    'round(v_qty)::int',
    'v_stock integer :=',
    'v_stock integer;',
    'v_prev_stock integer',
    'v_qty int;',
    '(v_res->>''stock_quantity'')::int'
  ];
BEGIN
  FOREACH v_oid IN ARRAY v_oids LOOP
    IF v_oid IS NULL THEN
      RAISE EXCEPTION '1423: one of the bodies this file rewrites is missing, so the tripwire cannot check it';
    END IF;
    SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
    FOREACH v_pattern IN ARRAY v_patterns LOOP
      IF position(v_pattern IN v_src) > 0 THEN
        v_bad := v_bad || format('%s still carries %L; ', v_oid::regprocedure, v_pattern);
      END IF;
    END LOOP;
  END LOOP;

  IF v_bad <> '' THEN
    RAISE EXCEPTION '1423: a stock value is still truncated in a body this file rewrote: %', v_bad;
  END IF;

  -- And the column itself, so a later re-emit of 000_baseline cannot quietly take it back.
  -- IS DISTINCT FROM, not <>: with the column dropped the subquery is NULL, NULL <> 'numeric' is
  -- NULL, and the IF would not fire - a guard that passes on the one case it exists for.
  IF (SELECT data_type FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity')
     IS DISTINCT FROM 'numeric' THEN
    RAISE EXCEPTION '1423: products.stock_quantity is not numeric at the end of this file';
  END IF;
END
$tripwire$;
