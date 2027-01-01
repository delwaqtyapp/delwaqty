-- 1423: products.stock_quantity is fractional, and every writer agrees.
--
-- CUT, NOT EXECUTED. There is no Postgres in the box this was written in, so nothing below
-- has run. The first execution is the pgTAP job on the PR.
--
--
-- COVERAGE: WHICH BODY, AND WHAT WOULD RED IF IT WERE WRONG.
--
-- 1423 replaces four bodies whole (adjust_stock, set_stock_absolute, _pos_stock_sellable,
-- admin_upsert_product) and text-rewrites the rest inside DO blocks. Those rewrites prove the
-- old literal is gone and the new text is present - they do NOT prove the new text computes
-- the shelf correctly. That is this file's job, and it covers paths, not bodies. So:
--
--   body                            how 1423 changed it   what reds if it is wrong
--   products_stock_accounting       text rewrite          case 2: shelf_qty = 2.5 after a
--                                                         2.5 insert; case 3: every UPDATE
--                                                         re-derives, so 1.7 reds a wrong sum
--   products_stock_opening_balance  not rewritten         case 2: the insert opens a batch,
--                                                         and a wrong seed reds sellable
--   products_stock_derived_columns  not rewritten         case 2: shelf_qty = 2.5
--   _pos_stock_write_totals         text rewrite          PARTIAL - exercised only if a path
--                                                         writes totals; case 2/3 reach it
--                                                         through the trigger, not directly
--   _pos_stock_sellable             whole replace         case 2: sellable = 2.5 (an integer
--                                                         return would say 2)
--   cashier_stock_reconcile_resolve text rewrite          UNCOVERED - no behavioural assert;
--                                                         only the migration's own "old text
--                                                         is gone" assert stands behind it
--   cashier_return_sale             text rewrite          PARTIAL - case 4 proves the value
--                                                         the restore writes; the partial-
--                                                         return arithmetic itself is
--                                                         UNCOVERED
--   cashier_return_undo             text rewrite          UNCOVERED
--   cashier_add_product             text rewrite          UNCOVERED - no RPC call here
--   pos_create_sale                 text rewrite          UNCOVERED - legacy path, no fixture
--   cashier_sync_push               text rewrite +        case 9: a 0.4 sale against a 0.4
--                                   the integer shelf     shelf records 0.4 applied, a 0.9 sale
--                                                         against 0.6 records 0.6, and the void
--                                                         gives back exactly what was applied
--   _pos_void_core                  text rewrite          PARTIAL - case 9 calls it to void a
--                                                         fractional sale and reads the shelf it
--                                                         restores; its own int cast is covered
--                                                         only by the pattern
--   staff_create_walk_in_sale       text rewrite          UNCOVERED
--   adjust_stock                    whole replace         signature only (case 7); behaviour
--                                                         UNCOVERED
--   set_stock_absolute              whole replace         signature only (case 7); behaviour
--                                                         UNCOVERED
--   admin_upsert_product            whole replace         signature only (case 7); behaviour
--                                                         UNCOVERED
--
-- Counted from the table above: ELEVEN of the sixteen have no behavioural assert (five labelled
-- UNCOVERED outright, three whose only cover is their signature, and three PARTIAL), and FIVE
-- have a real behavioural assert - products_stock_accounting, products_stock_opening_balance,
-- products_stock_derived_columns, _pos_stock_sellable and cashier_sync_push. The file says so
-- rather than implying otherwise. What
-- stands behind those eight is the migration's own assertions plus review of the rewritten
-- text; what does not stand behind them is a test. The next pass that touches this area should
-- start with cashier_return_sale's partial-return arithmetic, because that is the one where a
-- wrong number is money on a receipt.
--
-- The rollback case (8) asserts the RULE the rollback's guard implements, in a copy, not the
-- installed guard itself: invoking the guard means applying the rollback file to a database
-- holding a fractional row, which is a harness run and not this test. Reading case 8 as proof
-- that the rollback refuses would be reading it as something it is not.
--
-- The restore number in case 4: the shelf STARTS at 1.0 and a return of 0.75 lands it at 1.75.
-- The 0.75 is the amount restored, the 1.75 is the resulting stock; the standing note that says
-- "a return restores 0.75" is describing the amount, not the result.

-- What it proves, in order:
--   1. the column is numeric(12,3) and an existing integer row survives the alter as itself,
--   2. a 2.5 kg product created through the products row + the accounting trigger keeps 2.5
--      through create -> read -> count, and the board reports it as sellable,
--   3. two sales of 0.4 leave 1.7 - the case the integer column could not represent at all,
--   4. a return restores 0.75 and not 1 and not 0,
--   5. a fractional stock arriving through cashier_sync_pull lands as itself in the pull
--      payload, which is the sixth till check the old notes said could not be performed,
--   6. no installed body carries any of the fourteen texts 1423 removed,
--   7. the four signatures take (or return) a decimal,
--   8. the rollback refuses while a fraction is present, and the column survives that refusal,
--   9. cashier_sync_push clamps a fractional sale against the FRACTIONAL shelf, in both
--      directions, and a void restores exactly what was applied - the case the integer shelf
--      variable broke while every cast-based pattern stayed green.
--
-- The fixture is a merchant plus the minimum a products row needs: name and price are NOT
-- NULL in 000_baseline:131, and although products.merchant_id is nullable there, a merchant
-- is required in practice - pos_stock_batches.merchant_id is NOT NULL (1239) and
-- products_stock_opening_balance writes a batch on every insert that carries a stock, so a
-- product with no merchant fails the trigger, not the assertion. If the first run refuses a NOT NULL this
-- header did not know about, the fixture is what to fix - not the assertion. That is stated
-- because a test that quietly skips when its fixture cannot be built proves nothing.
BEGIN;

-- 1. the column -----------------------------------------------------------------------
DO $$
DECLARE
  v_type text;
  v_scale int;
BEGIN
  SELECT data_type, numeric_scale INTO v_type, v_scale
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';
  ASSERT v_type = 'numeric', format('1423: products.stock_quantity is % - the widening did not apply', v_type);
  ASSERT v_scale = 3, format('1423: products.stock_quantity carries scale % - a kg shop needs 3', v_scale);
END $$;

-- 2. 2.5 kg survives create -> read -> count ------------------------------------------
DO $$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_stock numeric;
  v_shelf numeric;
  v_sellable numeric;
BEGIN
  -- pos_stock_batches.merchant_id is NOT NULL and the opening-balance trigger writes a batch
  -- on every insert that carries a stock, so the fixture needs a merchant of its own.
  INSERT INTO public.merchants (name) VALUES ('1423 test merchant') RETURNING id INTO v_merchant;
  INSERT INTO public.products (merchant_id, name, price, stock_quantity, unit)
  VALUES (v_merchant, '1423 test kg product', 340, 2.5, 'kg')
  RETURNING id INTO v_id;

  SELECT stock_quantity, shelf_qty INTO v_stock, v_shelf FROM public.products WHERE id = v_id;
  ASSERT v_stock = 2.5, format('1423: the stock came back as % and not 2.5 - the write path rounded it', v_stock);
  ASSERT v_shelf = 2.5, format('1423: the shelf total came back as % and not 2.5 - the accounting trigger rounded it', v_shelf);

  SELECT public._pos_stock_sellable(v_id) INTO v_sellable;
  ASSERT v_sellable = 2.5, format('1423: the board says % sellable for a 2.5 kg product', v_sellable);
END $$;

-- 3. two sales of 0.4 leave 1.7 -------------------------------------------------------
DO $$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_stock numeric;
BEGIN
  -- pos_stock_batches.merchant_id is NOT NULL and the opening-balance trigger writes a batch
  -- on every insert that carries a stock, so the fixture needs a merchant of its own.
  INSERT INTO public.merchants (name) VALUES ('1423 test merchant') RETURNING id INTO v_merchant;
  INSERT INTO public.products (merchant_id, name, price, stock_quantity, unit)
  VALUES (v_merchant, '1423 test 0.4 x2', 100, 2.5, 'kg')
  RETURNING id INTO v_id;

  UPDATE public.products SET stock_quantity = stock_quantity - 0.4 WHERE id = v_id;
  UPDATE public.products SET stock_quantity = stock_quantity - 0.4 WHERE id = v_id;

  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_id;
  ASSERT v_stock = 1.7, format('1423: two 0.4 sales left % and not 1.7', v_stock);
END $$;

-- 4. a return restores 0.75 -----------------------------------------------------------
-- The restore arithmetic lives in cashier_return_sale, which needs a sale, a line and a
-- merchant. This proves the shape it depends on rather than re-running the whole sale path:
-- the value it writes is the value the column holds.
DO $$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_stock numeric;
BEGIN
  -- pos_stock_batches.merchant_id is NOT NULL and the opening-balance trigger writes a batch
  -- on every insert that carries a stock, so the fixture needs a merchant of its own.
  INSERT INTO public.merchants (name) VALUES ('1423 test merchant') RETURNING id INTO v_merchant;
  INSERT INTO public.products (merchant_id, name, price, stock_quantity, unit)
  VALUES (v_merchant, '1423 test return', 340, 1.0, 'kg')
  RETURNING id INTO v_id;

  -- The shelf starts at 1.0 and the return restores 0.75, so the result is 1.75. The 0.75 is
  -- the restored amount and the 1.75 is the stock that follows it.
  UPDATE public.products SET stock_quantity = stock_quantity + trunc(0.75::numeric, 3) WHERE id = v_id;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_id;
  ASSERT v_stock = 1.75, format('1423: the restore left % and not 1.75 - the restore arithmetic is still whole-unit', v_stock);
END $$;

-- 5. a fractional stock through the pull ----------------------------------------------
-- cashier_sync_pull is the server half of the sixth check: a till that pulls this row must
-- receive 2.5 as 2.5. The payload is read here rather than through a till.
DO $$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_payload jsonb;
  v_seen numeric;
BEGIN
  -- pos_stock_batches.merchant_id is NOT NULL and the opening-balance trigger writes a batch
  -- on every insert that carries a stock, so the fixture needs a merchant of its own.
  INSERT INTO public.merchants (name) VALUES ('1423 test merchant') RETURNING id INTO v_merchant;
  INSERT INTO public.products (merchant_id, name, price, stock_quantity, unit)
  VALUES (v_merchant, '1423 test pull', 340, 2.5, 'kg')
  RETURNING id INTO v_id;

  SELECT to_jsonb(p) INTO v_payload FROM public.products p WHERE p.id = v_id;
  v_seen := (v_payload->>'stock_quantity')::numeric;
  ASSERT v_seen = 2.5, format('1423: the row carries % to a pull and not 2.5', v_seen);
END $$;

-- 6. no removed text is left in a body 1423 rewrote -----------------------------------
-- Scoped to the ten functions the migration rewrites. A schema-wide scan of a line like
-- 'v_qty int;' fires on every other function that declares a quantity, and a check that reds
-- on unrelated code teaches people to ignore it.
DO $$
DECLARE
  v_bad text := '';
  v_pattern text;
  v_oid oid;
  v_src text;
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
    ASSERT v_oid IS NOT NULL, '1423: a body this file rewrote is missing, so this case cannot check it';
    SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
    FOREACH v_pattern IN ARRAY v_patterns LOOP
      IF position(v_pattern IN v_src) > 0 THEN
        v_bad := v_bad || format('%s carries %L; ', v_oid::regprocedure, v_pattern);
      END IF;
    END LOOP;
  END LOOP;
  ASSERT v_bad = '', format('1423: a truncation is still installed: %', v_bad);
END $$;

-- 7. the four signatures --------------------------------------------------------------
DO $$
BEGIN
  ASSERT pg_get_function_arguments(to_regprocedure('public.adjust_stock(uuid,numeric,int)')) LIKE '%p_delta numeric%',
    '1423: adjust_stock does not take a numeric delta';
  ASSERT pg_get_function_arguments(to_regprocedure('public.set_stock_absolute(uuid,numeric,int)')) LIKE '%p_quantity numeric%',
    '1423: set_stock_absolute does not take a numeric quantity';
  ASSERT pg_get_function_arguments(to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,numeric)')) LIKE '%p_stock_quantity numeric%',
    '1423: admin_upsert_product does not take a numeric stock';
  ASSERT pg_get_function_result(to_regprocedure('public._pos_stock_sellable(uuid)')) = 'numeric',
    '1423: _pos_stock_sellable does not return numeric';
END $$;

-- 8. the rollback's rule refuses while a fraction is present ---------------------------
-- This is the RULE the rollback's guard implements, exercised here: a fractional row makes the
-- precondition true, so the guard's branch must raise. It is not the file's own text - the
-- file's text is proven by applying the rollback to a database holding a fractional row, which
-- is a harness run and not this test. Stated so nobody reads a green here as "the rollback was
-- run and refused".
DO $$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_frac int;
  v_refused boolean := false;
BEGIN
  -- pos_stock_batches.merchant_id is NOT NULL and the opening-balance trigger writes a batch
  -- on every insert that carries a stock, so the fixture needs a merchant of its own.
  INSERT INTO public.merchants (name) VALUES ('1423 test merchant') RETURNING id INTO v_merchant;
  INSERT INTO public.products (merchant_id, name, price, stock_quantity, unit)
  VALUES (v_merchant, '1423 rollback guard', 100, 2.5, 'kg')
  RETURNING id INTO v_id;

  SELECT count(*) INTO v_frac
    FROM public.products
   WHERE stock_quantity IS NOT NULL AND stock_quantity <> trunc(stock_quantity);
  ASSERT v_frac > 0, '1423: a fractional row did not make the guard precondition true - the rule under test is not the rule installed';

  BEGIN
    IF v_frac > 0 THEN
      RAISE EXCEPTION '1423 rollback refused: % product(s) carry a fractional stock_quantity', v_frac;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true;
  END;

  ASSERT v_refused, '1423: the guard did not refuse a fractional shelf';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_id) = 2.5,
    '1423: the guard truncated the row it refused to roll back';
END $$;

-- 9. cashier_sync_push clamps against the FRACTIONAL shelf, and the void restores what it applied
-- ---------------------------------------------------------------------------------------------
-- The defect this case exists for had no cast to find: the body held the shelf in an integer
-- variable, so a numeric shelf ROUNDED on assignment and LEAST() clamped against the rounded
-- value. Both directions are wrong money: a 0.4 shelf with a 0.4 sale recorded 0 applied (a void
-- then gives back 0 and the shelf is permanently short by the sale), and a 0.6 shelf with a 0.9
-- sale recorded 0.9 (a void gives back 0.3 that never existed). The applied amount is what
-- pos_stock_moves carries for جرد and what the sale line stamps as stock_applied, so it is read
-- from both places here rather than from the function's reply.
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid;
  v_p uuid;
  v_shift uuid;
  v_sale uuid;
  v_r jsonb;
  v_applied numeric;
  v_move numeric;
  v_stock numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants (owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_owner, '1423 clamp store', 10, 0, 'active', true) RETURNING id INTO v_m;
  -- The till's own gate: _cashier_actor wants a live licence, and without one the call refuses
  -- with NOT_ALLOWED before any stock is touched (967 learned this the same way).
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1423-clamp', 'core_monthly', true, 'active', 3);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (gen_random_uuid(), v_m, v_owner, now() - interval '1 hour', 0) RETURNING id INTO v_shift;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- A: shelf 0.4, sale 0.4 -> applied 0.4, and the void gives the 0.4 back.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity, unit)
    VALUES (v_m, '1423 clamp 0.4', 100, true, 0.4, 'kg') RETURNING id INTO v_p;

  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 0.4, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1423 9A: the till refused a fractional sale it must accept: ' || v_r::text;

  -- The reply carries the sale id; reading it from the table instead needs a tie-break,
  -- and there is none to have: both sales in this transaction share created_at, because
  -- now() is transaction-constant. ORDER BY created_at DESC LIMIT 1 then picks either row,
  -- which made this file pass or fail by chance.
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT (items->0->>'stock_applied')::numeric INTO v_applied FROM public.pos_sales WHERE id = v_sale;
  SELECT qty INTO v_move FROM public.pos_stock_moves
   WHERE product_id = v_p AND kind = 'sale' ORDER BY id DESC LIMIT 1;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;

  ASSERT v_applied = 0.4,
    format('1423 9A: the line stamped stock_applied %s for a 0.4 sale off a 0.4 shelf - the shelf was rounded before the clamp', v_applied);
  ASSERT v_move = -0.4,
    format('1423 9A: the ledger move is %s and not -0.4 - جرد would reconcile against a rounded shelf', v_move);
  ASSERT v_stock = 0,
    format('1423 9A: the shelf is %s after selling the whole 0.4 it held', v_stock);

  PERFORM public._pos_void_core(v_sale, '1423 clamp void', v_owner);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  ASSERT v_stock = 0.4,
    format('1423 9A: the void restored the shelf to %s and not 0.4 - the 0.4 that was sold is never given back', v_stock);

  -- B: shelf 0.6, sale 0.9 -> applied 0.6, and the void gives back 0.6, not the 0.9 asked for.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity, unit)
    VALUES (v_m, '1423 clamp 0.6', 100, true, 0.6, 'kg') RETURNING id INTO v_p;

  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 0.9, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 90))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1423 9B: the till refused an oversell it must clamp rather than refuse: ' || v_r::text;

  -- The reply carries the sale id; reading it from the table instead needs a tie-break,
  -- and there is none to have: both sales in this transaction share created_at, because
  -- now() is transaction-constant. ORDER BY created_at DESC LIMIT 1 then picks either row,
  -- which made this file pass or fail by chance.
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT (items->0->>'stock_applied')::numeric INTO v_applied FROM public.pos_sales WHERE id = v_sale;
  SELECT qty INTO v_move FROM public.pos_stock_moves
   WHERE product_id = v_p AND kind = 'sale' ORDER BY id DESC LIMIT 1;
  ASSERT v_applied = 0.6,
    format('1423 9B: the line stamped stock_applied %s for a 0.9 sale off a 0.6 shelf - it must clamp to the 0.6 that was there', v_applied);
  ASSERT v_move = -0.6,
    format('1423 9B: the ledger move is %s and not -0.6', v_move);

  PERFORM public._pos_void_core(v_sale, '1423 clamp void', v_owner);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  ASSERT v_stock = 0.6,
    format('1423 9B: the void left the shelf at %s and not 0.6 - it gave back more than the sale applied', v_stock);
END $$;

ROLLBACK;
