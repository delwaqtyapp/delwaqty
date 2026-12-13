-- 1143: the till's own sale door cannot take stock past its date.
--
-- Three other files cover expiry and none of them covers this door. 986 section 4 drives
-- pos_stock_apply, the till's stock RPC. 1141 drives _price_order_line, the checkout gate.
-- 983 drives staff_create_walk_in_sale end to end - the path a cashier actually takes - but
-- its product's opening batch never expires, so the expiry arm was never reached through it.
--
-- It has to be tested through the RPC and not through the accountant underneath it, because
-- the RPC never asks a gate: 1251's header says it, staff_create_walk_in_sale checks
-- is_available and then moves products.stock_quantity directly (448:614). So the only thing
-- standing between a cashier and a dead batch is the allow-expired argument the stock
-- trigger passes, and the trigger reads it from pos.stock_kind and pos.stock_replay - markers
-- the RPC sets itself (1242). A test that sets those markers by hand proves the accountant;
-- this one proves the door.
--
-- The finding this closes: for a live walk-in the marker pair used to make allow_expired
-- true, so a sale could take stock past its date. 1243 replaced that predicate with
-- (kind <> 'sale') OR replay. Nothing drove the RPC to prove it.
--
-- Asserted, with a control beside the refusal:
--   1. a walk-in sale on a product whose only batch is expired is refused by the accountant,
--      and the sentence says what to do about it rather than only that it failed
--   2. the refusal moved nothing: no sale row, no ledger row, the column and the batch as
--      they were
--   3. the control - the same sale, the same product, the batch dated forward - succeeds and
--      takes the unit off that batch, so the refusal cannot be a door that refuses everything
--
-- Rolled back. Fixtures are named zzw1 so nothing collides. Synthetic only.

BEGIN;

DO $$
DECLARE
  v_err    text;
  v_owner  uuid := gen_random_uuid();
  v_staff_user uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_branch uuid := gen_random_uuid();
  v_staff  uuid := gen_random_uuid();
  v_p      uuid := gen_random_uuid();
  v_b      bigint;
  v_op1    uuid := gen_random_uuid();
  v_op2    uuid := gen_random_uuid();
  v_res    jsonb;
  v_moves  bigint;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid'),
                                          (v_staff_user, v_staff_user::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant'),
                                                 (v_staff_user, v_staff_user::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zzw1 store', 'grocery', 10, 0, 'active', true);
  INSERT INTO public.branches(id, merchant_id, name) VALUES (v_branch, v_mer, 'zzw1 branch');
  INSERT INTO public.merchant_staff(id, merchant_id, user_id, username, full_name, role,
                                    branch_id, is_active, must_change_password)
    VALUES (v_staff, v_mer, v_staff_user, 'zzw1-cashier', 'zzw1 cashier', 'cashier',
            v_branch, true, false);

  -- The two surface flags the staff gate reads, merged rather than replaced.
  INSERT INTO public.platform_settings(id, feature_flags)
    VALUES ('default', '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb)
    ON CONFLICT (id) DO UPDATE
      SET feature_flags = coalesce(public.platform_settings.feature_flags, '{}'::jsonb)
                          || '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb;

  PERFORM set_config('request.jwt.claim.sub', v_staff_user::text, true);

  -- A cash sale needs an open shift (448), so the fixture has to open one or the refusal
  -- under test would be the shift message instead of the expiry one.
  INSERT INTO public.pos_shifts(merchant_id, opened_by_staff, opened_by, opening_float)
    VALUES (v_mer, v_staff, v_staff_user, 0);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zzw1 cheese', 80, true, 2);

  -- The product insert opens a batch that carries the column's quantity, which is the same
  -- fixture 1141 uses. Naming it explicitly is what makes the dead batch a real batch.
  SELECT id INTO v_b FROM public.pos_stock_batches WHERE product_id = v_p;
  ASSERT v_b IS NOT NULL, '1143: fixture failed, the product has no opening batch';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 2,
    '1143: fixture failed, the opening batch should hold two units';

  -- Counted before the sale rather than assumed to be zero: opening a product writes its
  -- own movement (1141 counts it), and an assertion that hard-codes the total would be
  -- asserting the fixture's history instead of this door's behaviour.
  v_moves := (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p);

  -- ── 1. the only batch is dead, and the till is asked to sell it ───────────
  UPDATE public.pos_stock_batches SET expiry_date = current_date - 3 WHERE id = v_b;

  v_err := NULL;
  BEGIN
    v_res := public.staff_create_walk_in_sale(
               jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)),
               jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 80)),
               v_op1);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
  END;

  -- EXPIRED_ONLY and not something else: 'insufficient stock for %' would mean the column
  -- never matched, and 'open a shift' would mean the fixture, not the product, was wrong.
  ASSERT v_err LIKE 'EXPIRED_ONLY%',
    format('1143: a live walk-in sale took stock past its date, or refused it somewhere other than the accountant (got %s)',
           coalesce(v_err, 'no exception'));

  -- A cashier holding a phone at a counter cannot act on EXPIRED_ONLY alone. The sentence
  -- has to name the action, which is what 986 section 4 asks of the same refusal.
  ASSERT v_err LIKE '%Withdraw the expired batch%',
    format('1143: the refusal has to say what to do, not only that it failed (got %s)', v_err);

  -- ── 2. the refusal moved nothing ─────────────────────────────────────────
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 2,
    '1143: a refused walk-in sale moved the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 2,
    '1143: a refused walk-in sale moved the batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves,
    format('1143: a refused walk-in sale wrote a movement (%s before, %s after)',
           v_moves, (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  -- The sale row is inserted before the stock loop (448), so this asserts the exception takes
  -- it with it. It holds today for a reason worth naming: the raise leaves the function - the
  -- only handler in it is WHEN unique_violation - and a raised exception aborts the call, so
  -- Postgres rolls the row back. The assertion is here for the change that would break it: a
  -- handler around the stock loop that turned the refusal into a returned jsonb, which is a
  -- shape this codebase has used elsewhere, would leave a completed sale with no stock behind
  -- it. Nothing asserted this property before, so nothing would have noticed that change.
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE idempotency_key = v_op1::text) = 0,
    '1143: a refused walk-in sale left a sale row behind';

  -- ── 3. the control: the same sale, the batch in date ─────────────────────
  UPDATE public.pos_stock_batches SET expiry_date = current_date + 10 WHERE id = v_b;

  v_res := public.staff_create_walk_in_sale(
             jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)),
             jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 80)),
             v_op2);
  ASSERT v_res ? 'id', format('1143: the control sale on an in-date batch failed: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 1,
    '1143: the control sale did not move the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 1,
    '1143: the control sale did not take the unit off the batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_moves + 1,
    format('1143: the control sale must write exactly one movement, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  -- The row names the sale it belongs to and the unit that left, which is what makes the
  -- ledger auditable at all. It does NOT name the batch, and that is not this test's
  -- business to fix: the walk-in RPC writes its own movement (448) without batch_id,
  -- because the accountant that picked the batch is told the caller owns the row
  -- (pos.stock_ledger='caller', 1242) and so writes none of its own. The shelf level moved
  -- for v_b - asserted above - while the row cannot say which batch it came off. That gap
  -- is real and older than this test; it is reported separately and deliberately not pinned
  -- here, because an assertion on batch_id IS NULL would fail the day somebody fixes it.
  ASSERT (SELECT sale_id FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' ORDER BY id DESC LIMIT 1) = (v_res->>'id')::uuid,
    '1143: the ledger row for the control sale does not name the sale it belongs to';
  ASSERT (SELECT qty FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' ORDER BY id DESC LIMIT 1) = -1,
    '1143: the ledger row for the control sale does not carry the unit that left';
END $$;

ROLLBACK;
