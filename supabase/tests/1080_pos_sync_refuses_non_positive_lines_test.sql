-- Run after 837 and 1080. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1080: a pushed sale refuses a line that is not a sale. Proves:
--   A. a sale whose lines include qty -1 is refused as NON_POSITIVE_QTY, names the
--      product, and writes nothing at all: no sale, no payment, no stock move, stock
--      untouched. Before 1080 the same sale was accepted, the negative line's
--      line_total was 0 and the stock went UP;
--   D. the client-priced fallback still sells at a POSITIVE price. An offline-only drug
--      with no product row is accepted, records 100, and the sale counts one
--      client-priced line. This case runs before the refusal cases on purpose: a fix
--      that refuses every client-priced line must fail here and nowhere else, and a
--      case that fails for the wrong reason proves nothing;
--   B. a client-priced line (no product row) with unit_price -100 is refused as
--      NEGATIVE_CLIENT_PRICE and writes nothing. Before 1080 that line recorded a sale
--      total of 0 on a sale that never existed as far as the money was concerned;
--   G. a client-priced line with NO unit_price is refused as MISSING_CLIENT_PRICE, naming
--      the line. Before 1080 the sale died at pos_sales.subtotal's NOT NULL constraint: the
--      op still failed and still stayed queued, but its reason was the database's own
--      sentence about a column, which names no line and gives the cashier nothing to act
--      on. The case is about the shape of the refusal, not about catching a NULL total -
--      the schema prevents a NULL total, so that was never the harm;
--   C. qty 0 is refused the same way as qty -1: the boundary is <= 0, not < 0;
--   F. the pair that moved money (qty -1 with unit_price -100 on a client-priced line)
--      is refused on the qty before the price is looked at, so no sale can exist with
--      a negative line in it;
--   E. a normal sale is untouched: qty 2 at the server price records 200 and takes 2
--      off the shelf.
--
-- The commission assertions here are count-only, and deliberately so: the commission helpers
-- are stubbed in the fixture that runs this file, so a seeded commission rule would be inert
-- and would only make a green look wider than the evidence behind it.
--
-- Each refusal is an op that failed: the handler answers ok false with a reason, and
-- the op rolls back, so it stays queued on the till. That is what "writes nothing"
-- below means, and it is why every refusal case counts rows instead of trusting the
-- reason alone.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_r jsonb;
  v_reason text;
  v_n int;
  v_stock int;
  v_total numeric;
  v_cp int;
  v_op uuid;
  v_sale uuid;
  v_sale2 uuid;
  v_n2 int;
  v_stock2 int;
  v_p2 uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_f uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1080.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1080-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1080-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 10);
  -- A catalog price that is not a finite number: the shop's own row, which nobody at
  -- the till can change. Used by case L.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p2, v_m, 'nan-catalog', 'NaN', 10);
  -- Another shop's product, for the replay in case M.
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m2, 'z1080-other', v_owner, 'food', 'active');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_f, v_m2, 'foreign-widget', 50, 10);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_at, opening_float)
    VALUES (v_shift, v_m, now(), 0);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- MUTATION PROOF (never merge, never ships): with NON_POSITIVE_QTY removed, what
  -- does a negative-qty line do to stock? Control sale and mixed sale, same product,
  -- with the stock row and the stock moves dumped in one assertion.
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  v_reason := 'STOCK before any sale=' || v_stock;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',200))))));
  v_reason := v_reason || ' || CONTROL qty 2: ' || v_r::text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  v_reason := v_reason || ' | stock after=' || v_stock;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(
        jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100),
        jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  v_reason := v_reason || ' || MIXED qty 2 and qty -1: ' || v_r::text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  v_reason := v_reason || ' | stock after=' || v_stock;
  SELECT v_reason || ' | moves for this product: ' ||
         COALESCE(string_agg(kind || ':' || qty, ',' ORDER BY created_at), 'none')
    INTO v_reason FROM public.pos_stock_moves WHERE product_id = v_p;
  ASSERT false, '1080 S (measurement, not a case): ' || v_reason;

  -- A: a normal line beside a negative one
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(
        jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100),
        jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 A: a sale with a qty -1 line was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'NON_POSITIVE_QTY',
    '1080 A: the refusal must be named, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason LIKE '%' || v_p::text,
    '1080 A: the refusal must name the product, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 0, '1080 A: a refused sale wrote ' || v_n || ' sale row(s)';
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = v_m;
  ASSERT v_n = 0, '1080 A: a refused sale wrote ' || v_n || ' stock move(s)';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  ASSERT v_stock = 10, '1080 A: a refused sale left stock at ' || v_stock || ', expected 10';

  -- D: the fallback still earns at a positive price
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('name','offline-drug','qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1080 D: a client-priced line at +100 must still sell: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1080 D: the accepted client-priced sale must be the only row, found ' || v_n;
  SELECT total_amount, client_priced_lines INTO v_total, v_cp
    FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_total = 100, '1080 D: the client-priced sale must record 100, got ' || v_total;
  ASSERT v_cp = 1, '1080 D: the sale must count one client-priced line, got ' || v_cp;

  -- B: a client-priced line with a negative price
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('name','ghost','qty',1,'unit_price',-100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 B: a client-priced line at -100 was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'NEGATIVE_CLIENT_PRICE',
    '1080 B: the refusal must be named, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason LIKE '%ghost%', '1080 B: the refusal must name the line, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1080 B: a refused sale wrote a row, found ' || v_n;
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE member_id = v_owner;
  ASSERT v_n = 1, '1080 B: only the one accepted sale may carry commission, found ' || v_n || ' row(s)';

  -- G: a client-priced line with no price at all
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('name','no-price','qty',1)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',0))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 G: a client-priced line with no unit_price was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'MISSING_CLIENT_PRICE',
    '1080 G: the refusal must be named, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason LIKE '%no-price%', '1080 G: the refusal must name the line, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1080 G: a refused sale wrote a row, found ' || v_n;
  -- This replaces a count on total_amount IS NULL, which could never be non-zero because the
  -- column is NOT NULL: it read as coverage and proved nothing. What the guard actually changes
  -- is the shape of the failure - without it the op still rolls back, and the till is handed the
  -- constraint's sentence instead of a reason that names the line.
  ASSERT position('pos_sales' in v_reason) = 0 AND position('not-null' in lower(v_reason)) = 0,
    '1080 G: the refusal must be named, not the database constraint - got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE member_id = v_owner;
  ASSERT v_n = 1, '1080 G: a refused sale added a commission row, found ' || v_n;

  -- C: qty 0, the boundary
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',0,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',0))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 C: a qty 0 line was accepted: ' || v_r::text;
  ASSERT split_part(v_r->'results'->0->>'reason', ':', 1) = 'NON_POSITIVE_QTY',
    '1080 C: qty 0 must be refused by the same check, got ' || COALESCE(v_r->'results'->0->>'reason','null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1080 C: a refused sale wrote a row, found ' || v_n;

  -- F: the pair that moved money, refused on the qty first
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('name','ghost','qty',-1,'unit_price',-100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 F: the qty -1 / price -100 pair was accepted: ' || v_r::text;
  ASSERT split_part(v_r->'results'->0->>'reason', ':', 1) = 'NON_POSITIVE_QTY',
    '1080 F: the qty is refused first, got ' || COALESCE(v_r->'results'->0->>'reason','null');
  SELECT count(*), COALESCE(sum(total_amount), 0) INTO v_n, v_total
    FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1080 F: the money pair wrote a sale row, found ' || v_n;
  ASSERT v_total = 100, '1080 F: the accepted total must still be 100, got ' || v_total;

  -- E: a normal sale is untouched
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',200))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1080 E: a normal sale was refused: ' || v_r::text;
  SELECT count(*), COALESCE(sum(total_amount), 0) INTO v_n, v_total
    FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 2, '1080 E: expected the two accepted sales, found ' || v_n;
  ASSERT v_total = 300, '1080 E: the accepted sales must total 300 (100 + 200), got ' || v_total;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;
  ASSERT v_stock = 8, '1080 E: stock must be 8 after selling 2, got ' || v_stock;

  -- H (M1): a replay of a sale the server already booked is answered as booked,
  -- whatever its payload carries, and books nothing twice. Before the idempotency
  -- check moved ahead of the line guards this replay was refused as
  -- NON_POSITIVE_QTY: a terminal refusal the till reads as "re-enter the invoice"
  -- and drops from every later flush, so the first booking would stay here while
  -- the cashier made a second sale on the till.
  v_op := gen_random_uuid();
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1080 H: the first push must book: ' || v_r::text;
  v_sale := NULLIF(v_r->'results'->0->>'sale_id','')::uuid;
  ASSERT v_sale IS NOT NULL, '1080 H: the first push must name its sale: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE member_id = v_owner;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_p;

  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',-100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1080 H: a replay was refused instead of answered as booked: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'duplicate')::boolean,
    '1080 H: the replay must answer duplicate: ' || v_r::text;
  v_sale2 := NULLIF(v_r->'results'->0->>'sale_id','')::uuid;
  ASSERT v_sale2 = v_sale,
    '1080 H: the replay must name the sale it already booked, got ' || COALESCE(v_sale2::text,'null');
  SELECT count(*) INTO v_n2 FROM public.pos_sales WHERE merchant_id = v_m AND id = v_sale;
  ASSERT v_n2 = 1, '1080 H: the replay booked again, rows for that sale: ' || v_n2;
  SELECT count(*) INTO v_n2 FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_n2 = 1, '1080 H: the replay wrote a second payment row, found ' || v_n2;
  SELECT count(*) INTO v_n2 FROM public.platform_commissions WHERE member_id = v_owner;
  ASSERT v_n2 = v_n, '1080 H: the replay charged commission again: ' || v_n || ' -> ' || v_n2;
  SELECT stock_quantity INTO v_stock2 FROM public.products WHERE id = v_p;
  ASSERT v_stock2 = v_stock, '1080 H: the replay moved stock: ' || v_stock || ' -> ' || v_stock2;

  -- I (M2): a qty that is not a finite number. NaN sorts above every numeric, so
  -- the <= 0 test passes it and it used to die in a ::int conversion with an
  -- unnamed error - not terminal, retried forever, English inside the Arabic panel.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty','NaN','unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 I: a NaN qty was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'NON_FINITE_QTY',
    '1080 I: a NaN qty must be named NON_FINITE_QTY, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason NOT LIKE '%convert%',
    '1080 I: the refusal is a conversion error, not a guard: ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 3, '1080 I: a refused NaN sale wrote a row, found ' || v_n;

  -- K (M2): the same boundary for Infinity, which reaches the same conversion.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty','Infinity','unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT split_part(v_r->'results'->0->>'reason', ':', 1) = 'NON_FINITE_QTY',
    '1080 K: an Infinity qty must be named NON_FINITE_QTY, got ' || COALESCE(v_r->'results'->0->>'reason','null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 3, '1080 K: a refused Infinity sale wrote a row, found ' || v_n;

  -- J (M2): a client-priced line whose price is NaN. This one USED to be accepted:
  -- the sale was written with total_amount NaN, subtotal NaN and client_priced 1,
  -- and NaN then propagates through every SUM that touches the row.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('name','nan-price','qty',1,'unit_price','NaN')),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 J: a NaN client price was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'NON_FINITE_PRICE',
    '1080 J: a NaN price must be named NON_FINITE_PRICE, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason LIKE '%nan-price%', '1080 J: the refusal must name the line, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 3, '1080 J: a refused NaN-price sale wrote a row, found ' || v_n;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m AND total_amount::text IN ('NaN','Infinity','-Infinity');
  ASSERT v_n = 0, '1080 J: a sale with a non-finite total exists, found ' || v_n;
  -- L (review): a price the SERVER resolved from the products row, and it is not a
  -- finite number. The till sent a perfectly good price (100); the NaN is the shop's
  -- catalog. Refusing this for good asks the cashier to fix a number he cannot see, and
  -- the sale never lands even after the catalog is corrected - so it gets its own code,
  -- which the till treats as retryable. Nothing is booked either way.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p2,'name','nan-catalog','qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1080 L: a sale priced from a NaN catalog price was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'CATALOG_PRICE_UNUSABLE',
    '1080 L: a catalog price must be named CATALOG_PRICE_UNUSABLE, not ' || COALESCE(v_reason,'null');
  ASSERT split_part(v_reason, ':', 1) <> 'NON_FINITE_PRICE',
    '1080 L: a catalog price was named as the client price refusal, so the till would ask the cashier to fix it';
  ASSERT v_reason LIKE '%nan-catalog%', '1080 L: the refusal must name the line, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 3, '1080 L: a refused catalog-price sale wrote a row, found ' || v_n;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m AND total_amount::text IN ('NaN','Infinity','-Infinity');
  ASSERT v_n = 0, '1080 L: a sale with a non-finite total exists, found ' || v_n;

  -- M (review): a replay of a booked sale whose payload carries ANOTHER shop's product.
  -- The foreign-product scan used to run before the idempotency lookup, so this replay
  -- was answered FOREIGN_PRODUCT - a refusal - for a sale that is already on the books.
  v_op := gen_random_uuid();
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1080 M: the first push was refused: ' || v_r::text;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_f,'qty',1,'unit_price',50)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',50))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1080 M: a replay of a booked sale was refused instead of acknowledged: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'duplicate')::boolean,
    '1080 M: a replay of a booked sale was not marked duplicate: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 4, '1080 M: the replay booked a second sale, found ' || v_n || ' rows';
END $$;
ROLLBACK;
