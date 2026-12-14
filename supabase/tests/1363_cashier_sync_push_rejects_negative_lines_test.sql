-- 1363: the offline push refuses a sale line of zero or less, and nothing is written.
--
-- Six cases, in the order a reader would ask them:
--   A  a negative line          -> ok:false, reason INVALID_QTY, stock untouched, NO movement
--                                  of any kind, no sale row
--   B  a line of exactly zero   -> refused the same way, because 1363 aligned the boundary with
--                                  pos_create_sale's <= 0 (1000:228-231) and an alignment nobody
--                                  tests is a claim
--   C  a positive line          -> accepted, stock down by the qty, exactly one movement of
--                                  -qty. The control: without it A, B and D could pass on a
--                                  function that refuses every sale.
--   D  a mixed cart, qty 2 and qty -1 in one op -> refused whole, stock untouched, and the +2
--                                  line of the same op did not survive the refusal. This is the
--                                  shape the defect was found in: before 1363 the -1 line added
--                                  one back, so 10 -> 8 -> 9 with a movement of +1.
--   E  a retry of an op the server already recorded, carrying a mixed cart whose -1 line the
--                                  guard would refuse -> ok:true with duplicate:true, not
--                                  INVALID_QTY. This is the ordering the first cut got wrong:
--                                  idempotency has to be decided before the quantity, or a till
--                                  retrying an op accepted before 1363 is told its op is invalid
--                                  and the op never leaves the queue.
--   F  a line that carries no qty at all -> refused with the same INVALID_QTY and nothing
--                                  written. `NULL <= 0` is NULL, not true, so a guard written
--                                  as a bare comparison refuses this line and every check below
--                                  it passes on nothing.
--
-- Every "nothing was written" assertion counts ALL movement rows for the product, not just
-- kind = 'sale'. A count filtered to one kind passes on a function that writes some other
-- kind, which is the failure mode a refusal test exists to catch. The counts are
-- baseline-relative (v_moves0, captured after the fixture): creating the product writes
-- its own opening movement, so an absolute zero would fail on the fixture, not the op.
--
-- Cut, not executed: written on a machine with no Postgres. The fixture is 1115's shape (an
-- owner, a licensed merchant, a product with stock, one open shift, the jwt claim set), and
-- that shape does run in CI, but nothing in this file has executed.
--
-- Rolled back. Fixtures are named z1363 so nothing collides.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m     uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_s1    uuid := gen_random_uuid();
  v_t0    timestamptz := now() - interval '1 hour';
  v_op    uuid := gen_random_uuid();
  v_r     jsonb;
  v_reason text;
  v_n     int;
  v_moves0 int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1363.cashier@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES (v_owner, 'z1363.cashier@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1363-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1363-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'z1363 widget', 100, 10);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s1, v_m, v_owner, v_t0 - interval '30 minutes', 0);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '1363: the fixture product must start at 10';

  -- Movement assertions below are baseline-relative: creating the fixture
  -- product writes its own opening stock movement (the stock-ledger triggers
  -- record the initial 10), so "the refused op wrote nothing" means the count
  -- is still this baseline, not zero. The first cut of this test asserted
  -- zero and CI caught it on its first execution.
  SELECT count(*) INTO v_moves0 FROM public.pos_stock_moves WHERE product_id = v_p;

  -- ── A. a negative line ───────────────────────────────────────────────────
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    format('1363 A: a sale carrying qty -1 was accepted: %s', v_r::text);
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'INVALID_QTY',
    format('1363 A: the refusal must be named INVALID_QTY, got %s', coalesce(v_reason,'null'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    format('1363 A: the refused negative line moved the stock to %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0,
    format('1363 A: the refused negative line wrote %s stock movement(s) of any kind',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m) = 0,
    '1363 A: the refused negative line wrote a sale row';

  -- ── B. a line of exactly zero, the boundary 1363 aligned ─────────────────
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',0,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',0))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    format('1363 B: a sale carrying qty 0 was accepted: %s', v_r::text);
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'INVALID_QTY',
    format('1363 B: a zero line must be refused with the same token pos_create_sale uses, got %s',
           coalesce(v_reason,'null'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '1363 B: the refused zero line moved the stock';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0,
    format('1363 B: the refused zero line wrote %s stock movement(s) of any kind',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m) = 0,
    '1363 B: the refused zero line wrote a sale row';

  -- ── C. the control: a positive line goes through ─────────────────────────
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',200))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    format('1363 C: a sale of two must be accepted, or A, B and D prove nothing: %s', v_r::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    format('1363 C: the sale of two must leave 8, found %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0 + 1,
    format('1363 C: the sale must write exactly one movement of any kind, found %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND qty = -2) = 1,
    format('1363 C: the sale must write exactly one sale movement of -2, found %s sale movement(s)',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale'));

  -- ── D. the shape the defect was found in: a mixed cart ───────────────────
  -- qty 2 and qty -1 in one op. Before 1363 the -1 line added one back and the movement was
  -- written as a sale of +1, so 10 became 8 then 9. Now the whole op is refused and the shelf
  -- is exactly where C left it.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(
        jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100),
        jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    format('1363 D: a mixed cart carrying qty -1 was accepted: %s', v_r::text);
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'INVALID_QTY',
    format('1363 D: the mixed cart must be refused with INVALID_QTY, got %s', coalesce(v_reason,'null'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    format('1363 D: the refused mixed cart moved the stock to %s, expected 8 - the +2 line of the same op must not survive the refusal',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0 + 1,
    format('1363 D: the refused mixed cart wrote a movement, total is %s of any kind',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m) = 1,
    format('1363 D: the refused mixed cart wrote a sale row, total is %s',
           (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m));

  -- ── E. a retry of an op the server already recorded ──────────────────────
  -- The row below stands in for an op accepted before 1363 existed, when a negative line was
  -- legal. Its idempotency_key is the op_id the retry carries, which is the column the ON
  -- CONFLICT reads. The retry must be told it is a duplicate, not refused for the quantity:
  -- otherwise a till that retries its old queue after this migration upgrades is stuck with an
  -- op it can never clear.
  --
  -- The payload is a MIXED cart (2 and -1, total 100), not a bare negative line, and the reason
  -- is the one this case exists to catch. The duplicate decision is the ON CONFLICT on the
  -- pos_sales insert, and the payment check runs ABOVE it: a sale whose payments do not equal
  -- its total is refused PAYMENT_SUM_* before the insert. A bare -1 line totals -100, and the
  -- only payment that balances it is a negative amount, which the same block refuses as
  -- PAYMENT_NEGATIVE_AMOUNT. So a bare negative retry never reaches the duplicate check at all:
  -- it would come back refused for its payments and this case would fail on the ASSERT below -
  -- or, if the payment check ever moved, pass for a reason that has nothing to do with ordering.
  -- A mixed cart totals 100 and pays 100, so it reaches the insert, which is the only shape in
  -- which the ordering can be observed.
  INSERT INTO public.pos_sales
    (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, idempotency_key, shift_id, created_offline_at, created_at)
  VALUES
    (v_m, v_owner,
     jsonb_build_array(
       jsonb_build_object('product_id',v_p,'name','z1363 widget','qty',2,
                          'unit_price',100,'line_total',200,'stock_applied',2),
       jsonb_build_object('product_id',v_p,'name','z1363 widget','qty',-1,
                          'unit_price',100,'line_total',-100,'stock_applied',-1)),
     200, 0, 100, 'cash', v_op::text, v_s1, v_t0, now());
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',v_op,'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(
        jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100),
        jsonb_build_object('product_id',v_p,'qty',-1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    format('1363 E: a retry of an op the server already recorded must be a duplicate, not a refusal: %s', v_r::text);
  ASSERT (v_r->'results'->0->>'duplicate')::boolean,
    format('1363 E: the retry must report duplicate, got %s', v_r::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    format('1363 E: the duplicate retry moved the stock to %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0 + 1,
    '1363 E: the duplicate retry wrote a movement';

  -- ── F. a line that carries no qty at all ─────────────────────────────────
  -- `NULL <= 0` is NULL, not true, so a guard written as a bare comparison lets this line
  -- through: the sale then prices a NULL line, and every check below it compares against NULL
  -- and passes, which is how a sale row ends up carrying a quantity nobody ever stated.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',NULL::numeric,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    format('1363 F: a sale line with no qty was accepted: %s', v_r::text);
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'INVALID_QTY',
    format('1363 F: a NULL qty must be refused with the same token, got %s', coalesce(v_reason,'null'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    '1363 F: the refused NULL-qty line moved the stock';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves0 + 1,
    '1363 F: the refused NULL-qty line wrote a movement';
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m) = 2,
    '1363 F: the refused NULL-qty line wrote a sale row';
END $t$;

ROLLBACK;
