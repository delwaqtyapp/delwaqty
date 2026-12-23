-- 1242_pos_stock_exact_kinds.sql
-- Previously 983_pos_stock_exact_kinds.sql; renumbered to 1242 so the series can land in order.
-- The ledger says what happened, and the first-run disagreement is a screen, not a log row.
--
-- TWO THINGS ABOUT THE NUMBERS IN THIS FILE, because a reader will notice both.
--
-- 1. THE _finalize_order_cancel PIN NAMES A NEW BODY, AND THAT IS DELIBERATE. This file's
--    surgery was written against the body 919 installed (7fdfe294... / 3151). master's
--    1234, the order refund invariant, re-emitted _finalize_order_cancel, so on the master
--    this file now sits on, that is no longer the installed body and the pin below refuses
--    - correctly, because a pin that passes on a body nobody wrote it for is not a pin. The
--    pin now names what 1234 installs: ef4a087d81414bc10f869316942ce7be / 6499, measured
--    from 1234_order_refund_invariant.sql's own dollar-quoted body. The surgery itself is
--    unchanged and still applies: 1234 keeps the restock block this file wraps in
--    pos.stock_kind = 'void_restore', byte for byte and exactly once, and 1234's refund half
--    is not touched by anything here.
-- 2. THE NUMBERS INSIDE DOLLAR-QUOTED TEXT KEEP THE OLD SERIES. A comment inside a function
--    body is part of the installed text, so renumbering one moves that body's md5 and breaks
--    every pin downstream that names it - 1245, 1246 and 1247 pin bodies this file composes.
--    So the renumber stopped at the dollar quotes: the file's own identity, its header and
--    its references outside the bodies are 1242, and the "1214:" markers inside the bodies
--    are what those bodies said when they were verified. 1234 sets the same precedent in its
--    own header for its "1229:" markers.
--
-- 1239 gave every legacy writer a translated movement, but it had to guess the kind from
-- the sign of the delta, and it decided who owns the ledger row by asking whether a
-- movement already existed at now(). Both were guesses:
--   * the guess of kind turned a count correction, a return, an undo and a void restore
--     into "sale" or "restock";
--   * the guess of ownership only works when the writer inserts its movement BEFORE it
--     updates the product. cashier_return_sale, cashier_return_undo and _pos_void_core
--     insert theirs after, so each of them wrote two movements: theirs, and the trigger's.
--
-- This migration removes both guesses. Every writer states its kind, and states whether
-- it records the movement itself. The trigger stops inferring either.
--
-- It also carries the first-run reconciliation: the numbers product_inventory and
-- products disagreed on are snapshotted into a table of their own, so the merchant sees
-- them on the board and decides, instead of them ending up in a log nobody reads.
--
-- No top-level BEGIN/COMMIT. DDL is top-level.
--
-- Numbering note: 1241's header and 1240's header call the table drop 969 and this file 1242
-- in a different order. The current numbers are 1242 = this file, 1244 = the table drop and
-- the Dart read repoint.

-- ===================== 0. the kinds the live writers actually emit =====================

-- 856 already widened this constraint to include 'return_undo'; 1239 replaced the
-- constraint with a list that does not contain it, so cashier_return_undo would fail on
-- its own movement row. The list below is the union of every kind a live writer emits,
-- and it is the complete set, not a superset: a kind nobody writes is a kind nobody reads.
ALTER TABLE public.pos_stock_moves DROP CONSTRAINT IF EXISTS pos_stock_moves_kind_check;
ALTER TABLE public.pos_stock_moves
  ADD CONSTRAINT pos_stock_moves_kind_check
  CHECK (kind IN ('sale','restock','count_adjustment','return','return_undo','dispense',
                  'void_restore','receive','move','write_off','return_supplier','opening'));

COMMENT ON COLUMN public.pos_stock_moves.kind IS
  'What happened, stated by the writer that did it: sale, restock, count_adjustment, return, return_undo, dispense, void_restore, receive, move, write_off, return_supplier, opening.';


-- ===================== 1. the trigger stops guessing =====================


DO $t983$
DECLARE
  v_oid oid := to_regprocedure('public.products_stock_accounting()');
  v_src text;
  v_def text;
  v_new text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: products_stock_accounting is missing (1211 not applied)';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_ledger%' THEN
    RAISE NOTICE '1214: products_stock_accounting already states ledger ownership, skipped';
  ELSE
    IF md5(v_src) <> '699762dab77e060b00356bd44c9b46ac' OR length(v_src) <> 4875 THEN
      RAISE EXCEPTION '1214: products_stock_accounting is not the 1211 body (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$  v_ledger := NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = NEW.id AND m.created_at = now());$o$ IN v_def) > 0, '1214: ledger-ownership anchor not found';
    ASSERT position($o$  PERFORM set_config('pos.stock_kind', '', true);$o$ IN v_def) > 0, '1214: reset anchor not found';
    v_new := replace(v_def, $o$  v_ledger := NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = NEW.id AND m.created_at = now());$o$, $n$  -- Who owns the ledger row is stated by the writer, not inferred from timing. The old
  -- test ("a movement already exists at now()") only held for writers that inserted
  -- their movement before updating the product; the three that insert afterwards wrote
  -- a second, wrong-kind row through this trigger.
  v_ledger := COALESCE(current_setting('pos.stock_ledger', true), '') <> 'caller';$n$);
    v_new := replace(v_new, $o$  PERFORM set_config('pos.stock_kind', '', true);$o$, $n$  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);$n$);
    ASSERT v_new <> v_def, '1214: trigger replace was a no-op';
    EXECUTE v_new;
  END IF;
END
$t983$;


-- ===================== 2. every writer states its kind =====================

-- Each block is guarded by the md5 of the body it was written against, so a body that
-- moved since is a loud failure instead of a silent rewrite. A body that already carries
-- the kind is skipped, so the file is safe to run twice.
--
-- The two settings are transaction-local and the trigger clears both after it has used
-- them, and each writer clears them again right after its own statement, so a writer that
-- updates no row cannot leave a kind behind for the next statement in the same
-- transaction.


DO $_price_order_line$
DECLARE
  v_oid oid := to_regprocedure('public._price_order_line(uuid,jsonb,boolean)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: _price_order_line is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: _price_order_line already states its kind, skipped';
  ELSE
    IF md5(v_src) <> '401b228fdb442d61bead16d7efe7afb6' OR length(v_src) <> 3535 THEN
      RAISE EXCEPTION '1214: _price_order_line is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$    UPDATE public.products SET stock_quantity = stock_quantity - v_qty
     WHERE id = v_product.id AND stock_quantity >= v_qty;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
    END IF;$o$ IN v_def) > 0, '1214: anchor 1 not found in _price_order_line';
    v_def := replace(v_def, $o$    UPDATE public.products SET stock_quantity = stock_quantity - v_qty
     WHERE id = v_product.id AND stock_quantity >= v_qty;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
    END IF;$o$, $n$    PERFORM set_config('pos.stock_kind', 'sale', true);
    UPDATE public.products
       SET stock_quantity = stock_quantity - v_qty, updated_at = now()
     WHERE id = v_product.id AND stock_quantity >= v_qty;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM set_config('pos.stock_kind', '', true);
    IF v_rows = 0 THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
    END IF;$n$);
    ASSERT position($o$v_rows = 0$o$ IN v_def) > 0, '1214: the row-count check was not installed in _price_order_line';
    v_def := regexp_replace(v_def, 'DECLARE\n', E'DECLARE\n  v_rows integer;\n');
    ASSERT position($o$  v_rows integer;$o$ IN v_def) > 0, '1214: v_rows was not declared in _price_order_line';
    EXECUTE v_def;
  END IF;
END
$_price_order_line$;


DO $_pos_void_core$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: _pos_void_core is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: _pos_void_core already states its kind, skipped';
  ELSE
    -- 985 installs this body and production holds it. The ff0ca9cb/3229 that stood here
    -- came from a harness run that applied this series BEFORE 985: the pgTAP harness holds
    -- nine migrations out of the startup set, 985 among them, and derives the holdout from
    -- the requires edges in DEPENDENCIES.txt. 1214 declared only "requires 1211 1212", so it
    -- ran before 985 and saw the body 442 left behind. The order is declared, not accidental:
    -- see the 1214 edge added to DEPENDENCIES.txt in this commit.
    IF md5(v_src) <> '5d9080e5148a635e2c859d9ef54b385e' OR length(v_src) <> 4959 THEN
      RAISE EXCEPTION '1214: _pos_void_core is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;$o$ IN v_def) > 0, '1214: anchor 1 not found in _pos_void_core';
    v_def := replace(v_def, $o$      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;$o$, $n$      PERFORM set_config('pos.stock_kind', 'void_restore', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$n$);
    ASSERT position($o$      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$o$ IN v_def) > 0, '1214: anchor 2 not found in _pos_void_core';
    v_def := replace(v_def, $o$      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$o$, $n$      PERFORM set_config('pos.stock_kind', 'void_restore', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$n$);
    EXECUTE v_def;
  END IF;
END
$_pos_void_core$;


DO $_finalize_order_cancel$
DECLARE
  v_oid oid := to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: _finalize_order_cancel is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: _finalize_order_cancel already states its kind, skipped';
  ELSE
    -- 1234's body, not 919's: master re-emitted _finalize_order_cancel for the refund
    -- invariant. See the header. The anchor below is present in it exactly once.
    IF md5(v_src) <> 'ef4a087d81414bc10f869316942ce7be' OR length(v_src) <> 6499 THEN
      RAISE EXCEPTION '1214: _finalize_order_cancel is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;$o$ IN v_def) > 0, '1214: anchor 1 not found in _finalize_order_cancel';
    v_def := replace(v_def, $o$    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;$o$, $n$    PERFORM set_config('pos.stock_kind', 'void_restore', true);
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
    PERFORM set_config('pos.stock_kind', '', true);$n$);
    EXECUTE v_def;
  END IF;
END
$_finalize_order_cancel$;


DO $staff_create_walk_in_sale$
DECLARE
  v_oid oid := to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: staff_create_walk_in_sale is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: staff_create_walk_in_sale already states its kind, skipped';
  ELSE
    IF md5(v_src) <> 'c1b0e08c1ef41fd3cce16762e19eff08' OR length(v_src) <> 20912 THEN
      RAISE EXCEPTION '1214: staff_create_walk_in_sale is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    -- The guarded decrement and the check that reads its result are one unit. An earlier
    -- draft of this surgery inserted the two set_config calls BETWEEN them, and PERFORM
    -- sets FOUND, so `IF NOT FOUND THEN RAISE 'insufficient stock'` became dead code on
    -- every sale this function writes: the sale was recorded, no error was raised, and the
    -- number did not move. A shop with 2 bags sold 3 and the till said it worked.
    --
    -- Two changes, and both are needed. The calls now go ABOVE the decrement, so nothing
    -- sits between the write and its check; and the row count is captured into a variable
    -- at the point of the write and tested instead of FOUND, because the next person to
    -- patch this body by string surgery will insert something here again and a variable
    -- survives that where FOUND does not.
    ASSERT position($o$    UPDATE public.products
       SET stock_quantity = stock_quantity - (v_op ->> 'qty')::int, updated_at = now()
     WHERE id = (v_op ->> 'product_id')::uuid
       AND stock_quantity >= (v_op ->> 'qty')::int;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'insufficient stock for %', v_op ->> 'label';
    END IF;$o$ IN v_def) > 0, '1214: anchor 1 not found in staff_create_walk_in_sale';
    v_def := replace(v_def, $o$    UPDATE public.products
       SET stock_quantity = stock_quantity - (v_op ->> 'qty')::int, updated_at = now()
     WHERE id = (v_op ->> 'product_id')::uuid
       AND stock_quantity >= (v_op ->> 'qty')::int;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'insufficient stock for %', v_op ->> 'label';
    END IF;$o$, $n$    PERFORM set_config('pos.stock_kind', 'sale', true);
    PERFORM set_config('pos.stock_ledger', 'caller', true);
    UPDATE public.products
       SET stock_quantity = stock_quantity - (v_op ->> 'qty')::int, updated_at = now()
     WHERE id = (v_op ->> 'product_id')::uuid
       AND stock_quantity >= (v_op ->> 'qty')::int;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM set_config('pos.stock_kind', '', true);
    PERFORM set_config('pos.stock_ledger', '', true);
    IF v_rows = 0 THEN
      RAISE EXCEPTION 'insufficient stock for %', v_op ->> 'label';
    END IF;$n$);
    ASSERT position($o$v_rows = 0$o$ IN v_def) > 0, '1214: the row-count check was not installed';
    v_def := regexp_replace(v_def, 'DECLARE\n', E'DECLARE\n  v_rows integer;\n');
    ASSERT position($o$  v_rows integer;$o$ IN v_def) > 0, '1214: v_rows was not declared';
    EXECUTE v_def;
  END IF;
END
$staff_create_walk_in_sale$;


DO $cashier_sync_push$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: cashier_sync_push is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: cashier_sync_push already states its kind, skipped';
  ELSE
    -- 1115 redefines cashier_sync_push unconditionally at line 110 of that file and applies
    -- before this one, so the body here is 1115's, not 837's that this pin named.
    IF md5(v_src) <> '96bd192dcf027a7e07e33eb1ffd9032c' OR length(v_src) <> 39744 THEN
      RAISE EXCEPTION '1214: cashier_sync_push is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$              UPDATE public.products
                 SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;$o$ IN v_def) > 0, '1214: anchor 1 not found in cashier_sync_push';
    -- The replay marker. A live sale and an offline replay are the same statement with the
    -- same stated kind and the same ledger ownership, so the accountant cannot tell them
    -- apart from those; the replay states this instead, and it is the only writer that does.
    -- Positive on purpose: a writer that says nothing is a live sale, and a live sale may not
    -- take a dead batch.
    v_def := replace(v_def, $o$              UPDATE public.products
                 SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;$o$, $n$              PERFORM set_config('pos.stock_kind', 'sale', true);
              PERFORM set_config('pos.stock_ledger', 'caller', true);
              PERFORM set_config('pos.stock_replay', '1', true);
              UPDATE public.products
                 SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;
              PERFORM set_config('pos.stock_kind', '', true);
              PERFORM set_config('pos.stock_ledger', '', true);
              PERFORM set_config('pos.stock_replay', '', true);$n$);
    ASSERT position($o$        UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;$o$ IN v_def) > 0, '1214: anchor 2 not found in cashier_sync_push';
    v_def := replace(v_def, $o$        UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;$o$, $n$        PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
        PERFORM set_config('pos.stock_ledger', 'caller', true);
        UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;
        PERFORM set_config('pos.stock_kind', '', true);
        PERFORM set_config('pos.stock_ledger', '', true);$n$);
    EXECUTE v_def;
  END IF;
END
$cashier_sync_push$;


DO $cashier_return_sale$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: cashier_return_sale is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: cashier_return_sale already states its kind, skipped';
  ELSE
    -- The anchor carries the GET DIAGNOSTICS line, not just the UPDATE. An earlier cut wrapped
    -- only the UPDATE, which left the two set_config PERFORMs between the UPDATE and its
    -- ROW_COUNT: each PERFORM is a statement, so v_rows came back 1 every time and the
    -- zero-rows branch below - the one that decides an untracked product is fine and a
    -- tracked one that did not move is a bug - was dead. The undo block always had it right;
    -- this one now matches it, and the composed body is byte-identical to the body 1219 emits.
    -- From the chain, not the tree: at the point 1214 applies this body is
    -- b17ac9a0d521c736189fa8ee90e27a05 / 17878, which the apply chain reported on its own
    -- error line. The 1730a88e/10936 that stood here is 856's body and no longer what the
    -- database holds by the time this runs.
    IF md5(v_src) <> 'b17ac9a0d521c736189fa8ee90e27a05' OR length(v_src) <> 17878 THEN
      RAISE EXCEPTION '1214: cashier_return_sale is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL;
      GET DIAGNOSTICS v_rows = ROW_COUNT;$o$ IN v_def) > 0, '1214: anchor 1 not found in cashier_return_sale';
    v_def := replace(v_def, $o$      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL;
      GET DIAGNOSTICS v_rows = ROW_COUNT;$o$, $n$      PERFORM set_config('pos.stock_kind', 'return', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$n$);
    EXECUTE v_def;
  END IF;
END
$cashier_return_sale$;


DO $cashier_return_undo$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: cashier_return_undo is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: cashier_return_undo already states its kind, skipped';
  ELSE
    -- Re-derived against the body the chain supplies at this point: 1001's, which rewrote the
    -- undo to derive the shelf adjustment from the live returns and to check ROW_COUNT into
    -- v_rows instead of FOUND. The statement this block used to replace (the one that mirrored
    -- v_line.stock_restored) no longer exists, so the anchor moved to the one that does. The
    -- resets go AFTER the GET DIAGNOSTICS and before the IF, which is safe here for the reason
    -- the rule in AGENTS.md gives: the check reads a variable, not FOUND.
    IF md5(v_src) <> '4d062d63966b8371263b147ce264124c' OR length(v_src) <> 8129 THEN
      RAISE EXCEPTION '1214: cashier_return_undo is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid;
      GET DIAGNOSTICS v_rows = ROW_COUNT;$o$ IN v_def) > 0, '1214: anchor 1 not found in cashier_return_undo';
    v_def := replace(v_def, $o$      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid;
      GET DIAGNOSTICS v_rows = ROW_COUNT;$o$, $n$      PERFORM set_config('pos.stock_kind', 'return_undo', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$n$);
    ASSERT position($o$'return_undo', true);$o$ IN v_def) > 0, '1214: the kind was not installed in cashier_return_undo';
    EXECUTE v_def;
  END IF;
END
$cashier_return_undo$;


DO $admin_upsert_product$
DECLARE
  v_oid oid := to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_src text;
  v_def text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1214: admin_upsert_product is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1214: admin_upsert_product already states its kind, skipped';
  ELSE
    IF md5(v_src) <> '9d84006eb16c250c9b2860f0595bc005' OR length(v_src) <> 1993 THEN
      RAISE EXCEPTION '1214: admin_upsert_product is not the body this migration was written against (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($o$    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, 0),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;$o$ IN v_def) > 0, '1214: anchor 1 not found in admin_upsert_product';
    v_def := replace(v_def, $o$    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, 0),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;$o$, $n$    PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, 0),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      PERFORM set_config('pos.stock_kind', '', true);
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    PERFORM set_config('pos.stock_kind', '', true);$n$);
    EXECUTE v_def;
  END IF;
END
$admin_upsert_product$;


-- ===================== 3. the first-run disagreement, kept where it can be seen =====================

-- product_inventory is a copy, and after 1240 nothing keeps it in step. Where it and
-- products disagree the copy can be ahead for exactly two reasons: a sale, void, cancel or
-- return decremented products and the copy never heard, or the old auto_sync trigger seeded
-- an invented 50. It has no path to be a fresher human count, because a human count goes
-- through adjust_stock / set_stock_absolute onto the levels. So products wins, and the
-- disagreement is not something to average away or to write to a log table nobody opens:
-- it is a row the merchant sees on the board and closes himself.
--
-- The rows live here, not in product_inventory, so they survive 1244 dropping that table.
CREATE TABLE IF NOT EXISTS public.pos_stock_reconcile (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  till_qty numeric(12,3) NOT NULL,
  copy_qty numeric(12,3) NOT NULL,
  delta numeric(12,3) NOT NULL,
  taken_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  resolved_by uuid REFERENCES public.users(id),
  resolution text CHECK (resolution IN ('kept_till','accepted_copy')),
  resolved_qty numeric(12,3),
  UNIQUE (merchant_id, product_id)
);
COMMENT ON TABLE public.pos_stock_reconcile IS
  'First-run disagreements between the old product_inventory copy and the till, one row per product, closed by the merchant: kept the till number, or accepted the copy number as a counted adjustment.';
COMMENT ON COLUMN public.pos_stock_reconcile.resolution IS
  'kept_till = the till number stands and a person said so; accepted_copy = the merchant accepted the copy number, applied as a count movement.';

-- Every foreign key this table adds is indexed: 565 exists because an unindexed FK turns
-- a parent delete into a scan of the largest table in the shop. merchant_id is the leading
-- column of the unique key, so product_id and resolved_by are the two that need their own.
CREATE INDEX IF NOT EXISTS idx_pos_stock_reconcile_product_id
  ON public.pos_stock_reconcile (product_id);
CREATE INDEX IF NOT EXISTS idx_pos_stock_reconcile_resolved_by
  ON public.pos_stock_reconcile (resolved_by);
CREATE INDEX IF NOT EXISTS idx_pos_stock_reconcile_open
  ON public.pos_stock_reconcile (merchant_id) WHERE resolved_at IS NULL;

ALTER TABLE public.pos_stock_reconcile ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS pos_stock_reconcile_read ON public.pos_stock_reconcile;
CREATE POLICY pos_stock_reconcile_read ON public.pos_stock_reconcile FOR SELECT TO authenticated
  USING (public.is_admin() OR public.is_merchant_owner(merchant_id));

-- Snapshot and repair. Safe to run twice: the snapshot conflicts on (merchant, product),
-- and the repair only touches products that are tracked at zero, which after the first run
-- is none of them. Safe after 1244: with product_inventory gone the whole block is a no-op,
-- and nothing else here reads that table.
DO $r983$
DECLARE
  v_snapshot integer := 0;
  v_repaired integer := 0;
  v_delta numeric := 0;
  r record;
BEGIN
  IF to_regclass('public.product_inventory') IS NULL THEN
    RAISE NOTICE '1214: product_inventory is gone (1216 already ran); snapshot skipped';
    RETURN;
  END IF;

  INSERT INTO public.pos_stock_reconcile (merchant_id, product_id, till_qty, copy_qty, delta)
  SELECT p.merchant_id, p.id, COALESCE(p.stock_quantity, 0), pi.stock_quantity,
         pi.stock_quantity - COALESCE(p.stock_quantity, 0)
    FROM public.product_inventory pi
    JOIN public.products p ON p.id = pi.product_id
   WHERE p.merchant_id IS NOT NULL
     AND pi.stock_quantity > 0
     AND pi.stock_quantity <> COALESCE(p.stock_quantity, 0)
  ON CONFLICT (merchant_id, product_id) DO NOTHING;
  GET DIAGNOSTICS v_snapshot = ROW_COUNT;

  SELECT COALESCE(SUM(pi.stock_quantity - COALESCE(p.stock_quantity, 0)), 0)
    INTO v_delta
    FROM public.product_inventory pi
    JOIN public.products p ON p.id = pi.product_id
   WHERE p.merchant_id IS NOT NULL
     AND pi.stock_quantity > 0
     AND pi.stock_quantity <> COALESCE(p.stock_quantity, 0);

  -- The one case where the repair moves stock by itself: the till says zero and the copy
  -- says something. A tracked product at zero is a product with nothing on the shelf, and
  -- the copy's number is the only record that anything ever arrived. It is applied as a
  -- count adjustment, so it lands in the ledger with a kind and a reason.
  --
  -- Deliberately NOT repaired: a product whose stock_quantity is NULL. That means the
  -- merchant does not track it, and starting to track it on the strength of a copy's number
  -- is the kind of silent change this migration exists to stop. It stays on the board for
  -- him to decide, and accepting it there starts tracking explicitly.
  FOR r IN
    SELECT p.id, p.merchant_id, pi.stock_quantity
      FROM public.product_inventory pi
      JOIN public.products p ON p.id = pi.product_id
     WHERE p.merchant_id IS NOT NULL
       AND p.stock_quantity = 0
       AND pi.stock_quantity > 0
       AND NOT EXISTS (SELECT 1 FROM public.pos_stock_batches b WHERE b.product_id = p.id)
  LOOP
    PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
    UPDATE public.products SET stock_quantity = r.stock_quantity, updated_at = now()
     WHERE id = r.id AND stock_quantity = 0;
    PERFORM set_config('pos.stock_kind', '', true);
    v_repaired := v_repaired + 1;
  END LOOP;

  INSERT INTO public.pos_stock_backfill_log
    (products_with_stock, opening_batches, inventory_mismatches, inventory_qty_delta, note)
  VALUES (v_snapshot, v_repaired, v_snapshot, v_delta,
          '1214: reconcile snapshot taken');

  RAISE NOTICE '1214 reconcile: % disagreements snapshotted (delta %), % zero-till products repaired from the copy',
    v_snapshot, v_delta, v_repaired;
END
$r983$;

-- The pin for the table this file adds a policy to. Same idiom as 1239: without it the 471
-- drift test reports the new table as unpinned.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('pos_stock_reconcile', public._cashier_policy_set_md5('pos_stock_reconcile'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- ===================== 4. the board answers "not enough history" instead of guessing =====================

-- Two changes to the board, both from the red-team review:
--   * days_left is only a number when there is something to divide by that deserves the
--     name: at least 3 sale movements and at least 7 days since the first one. Otherwise
--     it is NULL, history_state is 'not_enough', and the screen says so instead of showing
--     a confident figure built on one sale.
--   * the first-run disagreements are on the board: reconcile_count and one row per open
--     product, so the merchant sees them where he already looks.
CREATE OR REPLACE FUNCTION public.cashier_inventory_board(
  p_merchant_id uuid,
  p_default_level integer DEFAULT 3,
  p_sales_days integer DEFAULT 30
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_days integer := GREATEST(COALESCE(p_sales_days, 30), 1);
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN (
    WITH sold AS (
      SELECT m.product_id, SUM(-m.qty) AS units, count(*) AS moves
        FROM public.pos_stock_moves m
       WHERE m.merchant_id = p_merchant_id
         AND m.kind = 'sale'
         AND m.qty < 0
         AND m.created_at >= now() - make_interval(days => v_days)
       GROUP BY m.product_id
    ), first_sale AS (
      SELECT m.product_id, min(m.created_at) AS first_at
        FROM public.pos_stock_moves m
       WHERE m.merchant_id = p_merchant_id
         AND m.kind = 'sale'
         AND m.qty < 0
       GROUP BY m.product_id
    ), batch_tot AS (
      SELECT b.product_id, b.id AS batch_id, b.expiry_date, b.batch_no, SUM(l.qty) AS qty
        FROM public.pos_stock_batches b
        JOIN public.pos_stock_levels l ON l.batch_id = b.id
       WHERE b.merchant_id = p_merchant_id AND l.qty > 0
       GROUP BY b.product_id, b.id, b.expiry_date, b.batch_no
    ), nearest AS (
      SELECT DISTINCT ON (bt.product_id) bt.product_id, bt.expiry_date, bt.batch_no, bt.qty
        FROM batch_tot bt
       WHERE bt.expiry_date IS NOT NULL
       ORDER BY bt.product_id, bt.expiry_date, bt.batch_id
    ), rows AS (
      SELECT p.id, p.name, p.name_ar, p.barcode, p.image_url,
             p.price, p.is_available,
             p.shelf_qty, p.store_qty,
             COALESCE(p.stock_quantity, 0) AS total,
             COALESCE(p.reorder_level, p_default_level) AS reorder_level,
             p.lead_time_days, p.tracks_expiry,
             n.expiry_date, n.batch_no,
             (n.expiry_date - current_date) AS days_to_expiry,
             COALESCE(s.units, 0) AS units_sold,
             COALESCE(s.moves, 0) AS sale_moves,
             f.first_at AS first_sale_at,
             CASE WHEN COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN floor(COALESCE(p.stock_quantity, 0) / (s.units::numeric / v_days))
             END AS days_left,
             CASE WHEN COALESCE(s.units, 0) > 0
                   AND COALESCE(s.moves, 0) >= 3
                   AND f.first_at IS NOT NULL
                   AND f.first_at <= now() - interval '7 days'
                  THEN 'ok' ELSE 'not_enough'
             END AS history_state
        FROM public.products p
        LEFT JOIN sold s ON s.product_id = p.id
        LEFT JOIN first_sale f ON f.product_id = p.id
        LEFT JOIN nearest n ON n.product_id = p.id
       WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL
    )
    SELECT jsonb_build_object(
      'ok', true,
      'generated_at', now(),
      'counters', jsonb_build_object(
        'products',      (SELECT count(*) FROM rows),
        'out_of_stock',  (SELECT count(*) FROM rows WHERE total <= 0),
        'low',           (SELECT count(*) FROM rows WHERE total > 0 AND total <= reorder_level),
        'expiring_soon', (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL
                            AND days_to_expiry >= 0 AND days_to_expiry <= lead_time_days),
        'expired',       (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL AND days_to_expiry < 0)
      ),
      'reconcile_count', (
        SELECT count(*) FROM public.pos_stock_reconcile r
         WHERE r.merchant_id = p_merchant_id AND r.resolved_at IS NULL
      ),
      'reconcile', (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
                 'product_id', r.product_id,
                 'name', p2.name, 'name_ar', p2.name_ar, 'image_url', p2.image_url,
                 'till_qty', r.till_qty, 'copy_qty', r.copy_qty, 'delta', r.delta,
                 'taken_at', r.taken_at) ORDER BY abs(r.delta) DESC, p2.name), '[]'::jsonb)
          FROM public.pos_stock_reconcile r
          JOIN public.products p2 ON p2.id = r.product_id
         WHERE r.merchant_id = p_merchant_id AND r.resolved_at IS NULL
      ),
      'items', (
        SELECT COALESCE(jsonb_agg(
          jsonb_build_object(
            'id', r.id, 'name', r.name, 'name_ar', r.name_ar,
            'barcode', r.barcode, 'image_url', r.image_url,
            -- The merchant inventory screen renders the same rows it renders today, so
            -- the board carries the two product fields it needs. Without them the screen
            -- would show a price of zero for every product after the read moves here.
            'price', r.price, 'is_available', r.is_available,
            'shelf', r.shelf_qty, 'store', r.store_qty, 'total', r.total,
            'reorder_level', r.reorder_level, 'lead_time_days', r.lead_time_days,
            'tracks_expiry', r.tracks_expiry,
            'nearest_expiry', r.expiry_date, 'nearest_batch_no', r.batch_no,
            'days_to_expiry', r.days_to_expiry,
            'units_sold', r.units_sold, 'sale_moves', r.sale_moves,
            'first_sale_at', r.first_sale_at,
            'days_left', r.days_left, 'history_state', r.history_state,
            'needs_order', (r.total <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
            'expiry_alert', (r.days_to_expiry IS NOT NULL AND r.days_to_expiry <= r.lead_time_days),
            'low_stock_key', to_char(current_date, 'YYYY-MM-DD'),
            'expiry_key', CASE WHEN r.expiry_date IS NOT NULL
                               THEN to_char(r.expiry_date, 'YYYY-MM-DD') END
          ) ORDER BY r.total ASC, r.name), '[]'::jsonb)
        FROM rows r
      )
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) TO authenticated;

-- Closing one reconciliation row. Both actions are recorded with the person and the time,
-- because a row that simply disappears is indistinguishable from a row nobody looked at.
--   kept_till      the till number stands. Nothing moves; the row closes with who and when.
--   accepted_copy  the copy's number (or the number he typed) becomes the count. It is
--                  applied through pos_stock_apply as a count_adjustment with a reason, so
--                  accepting a number is a recorded movement, not a preference.
CREATE OR REPLACE FUNCTION public.cashier_stock_reconcile_resolve(
  p_merchant_id uuid,
  p_product_id uuid,
  p_action text,
  p_qty numeric DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.pos_stock_reconcile%ROWTYPE;
  v_qty numeric;
  v_res jsonb;
  v_stock integer;
  v_shelf numeric;
  v_store numeric;
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_action NOT IN ('kept_till', 'accepted_copy') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_ACTION');
  END IF;

  SELECT * INTO v_row FROM public.pos_stock_reconcile
   WHERE merchant_id = p_merchant_id AND product_id = p_product_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_row.resolved_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_RESOLVED',
                              'resolution', v_row.resolution);
  END IF;

  IF p_action = 'kept_till' THEN
    UPDATE public.pos_stock_reconcile
       SET resolved_at = now(), resolved_by = v_uid,
           resolution = 'kept_till', resolved_qty = v_row.till_qty
     WHERE id = v_row.id;
  ELSE
    v_qty := COALESCE(p_qty, v_row.copy_qty);
    IF v_qty IS NULL OR v_qty < 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'BAD_QTY');
    END IF;

    SELECT stock_quantity INTO v_stock FROM public.products
     WHERE id = p_product_id AND merchant_id = p_merchant_id FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'PRODUCT_NOT_FOUND');
    END IF;

    IF v_stock IS NULL THEN
      -- The product was not tracked. Accepting the number starts tracking explicitly, which
      -- is the one place this migration will turn tracking on, and it does it because a
      -- person said so.
      UPDATE public.products SET stock_quantity = round(v_qty)::int, updated_at = now()
       WHERE id = p_product_id;
    ELSE
      v_res := public._pos_stock_apply_internal(
                 p_merchant_id => p_merchant_id,
                 p_product_id  => p_product_id,
                 p_op          => 'count',
                 p_qty         => v_qty,
                 p_reason      => 'مطابقة أول مرة',
                 p_note        => 'reconcile from product_inventory copy',
                 p_client_op_id => md5('reconcile:' || p_merchant_id::text || ':' || p_product_id::text)::uuid);
      IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
        RETURN v_res;
      END IF;
    END IF;

    UPDATE public.pos_stock_reconcile
       SET resolved_at = now(), resolved_by = v_uid,
           resolution = 'accepted_copy', resolved_qty = v_qty
     WHERE id = v_row.id;
  END IF;

  SELECT p.shelf_qty, p.store_qty, p.stock_quantity INTO v_shelf, v_store, v_stock
    FROM public.products p WHERE p.id = p_product_id;

  RETURN jsonb_build_object('ok', true, 'resolution', p_action,
                            'shelf', v_shelf, 'store', v_store, 'stock_quantity', v_stock,
                            'reconcile_count', (
                              SELECT count(*) FROM public.pos_stock_reconcile r
                               WHERE r.merchant_id = p_merchant_id AND r.resolved_at IS NULL));
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_stock_reconcile_resolve(uuid, uuid, text, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_stock_reconcile_resolve(uuid, uuid, text, numeric) TO authenticated;

DO $$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '1214: 471 policy pin drift after the re-pin: ' || coalesce(v_after, '(none)');
END $$;

NOTIFY pgrst, 'reload schema';
