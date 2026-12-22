-- 1001: a stock update that matched nothing says so, when it should have matched.
--
-- The defect this closes is a check that cannot tell having done the thing from not doing it. The
-- return path moves stock with
--     UPDATE public.products SET stock_quantity = stock_quantity + restore
--      WHERE id = ... AND merchant_id = ... AND stock_quantity IS NOT NULL;
-- and then branches on FOUND. When the WHERE matches nothing the function returns success, writes no
-- movement row, and records stock_restored 0 - and for one of the two reasons that can happen that is
-- exactly right, and for the other it is a lie:
--
--   * untracked or missing product (stock_quantity IS NULL, or the row is gone). Zero is CORRECT. The
--     shop still has to take the goods back; the ledger says nothing moved because nothing could, and
--     stock_restored 0 is the truthful entry. A raise here would refuse a return the counter is
--     entitled to make.
--   * the row exists, belongs to this merchant, and is tracked, and the update still matched nothing.
--     That cannot happen through this WHERE clause, which is the point: if it ever does, the cause is
--     something that stops an UPDATE matching a row it should match - a row-level policy on products
--     denying the write, which matches nothing and raises nothing, or a BEFORE UPDATE trigger
--     returning NULL and swallowing the row - and the old code reported success. Zero is WRONG, and
--     this file raises RETURN_STOCK_NOT_MOVED naming the product instead.
--
-- A product id from another merchant is NOT one of the causes, and the lookup is deliberately not
-- built for it. A sale line cannot carry one: pos_create_sale prices every line through
-- _price_order_line, which selects the product WHERE id = ... AND merchant_id = p_merchant_id and
-- raises PRODUCT_NOT_FOUND otherwise, and the line stores the id of the product it found. So the
-- lookup at zero can require p.merchant_id = p_merchant_id without losing a case, and a line that
-- somehow did carry a foreign id would still not move that merchant's stock - correctly, since the
-- stock is not this merchant's to move.
--
-- The guarantee is sale-op-scoped, not table-wide, and the difference is worth naming. A sale cannot
-- carry a foreign product id on either writer: pos_create_sale refuses one through _price_order_line,
-- and cashier_sync_push's sale op refuses one with FOREIGN_PRODUCT (837, the #36 fix). The other two
-- ops that write to products are not guarded the same way: stock_count inserts a pos_stock_moves row
-- for whatever product_id the op names, and price_change inserts a pos_price_history row, both with
-- only the UPDATE itself scoped by merchant_id - so a foreign id is recorded against this merchant,
-- with no stock and no price actually moved, until the pos-sync patch lands. Neither op can put a
-- line into a sale, so neither reaches the restore below and neither changes the reasoning above;
-- they are named here so nobody reads "a sale line cannot carry a foreign id" as "the table is
-- guarded".
--
-- The check is two steps, not one: capture ROW_COUNT, and only at zero look the product up to find
-- out which case this is. A bare ROW_COUNT raise would have been the wrong fix, and a bare IF FOUND
-- is what was there.
--
-- WHAT THIS FILE REPLACES, and why the bodies are 999's and 984's rather than either alone:
-- cashier_return_sale is 999's body (985's with the zero-value outcome on top), and
-- cashier_return_undo is 984's body, which nothing after 984 re-emits. Both are pinned below.
--
-- NO MIGRATION NUMBER APPEARS INSIDE EITHER BODY, so the number can move without the hashes moving.

-- Precondition: this file replaces the bodies master installs today, and refuses if either has moved.
-- RAISE, never ASSERT - plpgsql.check_asserts is a session setting an applier can switch off.
DO $precondition$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1001 precondition failed: cashier_return_sale is missing, so 999 has not run';
  END IF;
  IF md5(v_src) <> 'd5f5a9abe587dbba8a10fc1816d8b4dd' OR length(v_src) <> 16855 THEN
    RAISE EXCEPTION '1001 precondition failed: cashier_return_sale is not 999''s body (md5 %, length %; expected d5f5a9abe587dbba8a10fc1816d8b4dd / 16855), so 999 has not run or its body has moved', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1001 precondition failed: cashier_return_undo is missing, so 984 has not run';
  END IF;
  IF md5(v_src) <> '6a571b0f3530730fa27fabfd83e5ba1d' OR length(v_src) <> 7533 THEN
    RAISE EXCEPTION '1001 precondition failed: cashier_return_undo is not 984''s body (md5 %, length %; expected 6a571b0f3530730fa27fabfd83e5ba1d / 7533), so 984 has not run or its body has moved', md5(v_src), length(v_src);
  END IF;
END
$precondition$;

CREATE OR REPLACE FUNCTION public.cashier_return_sale(p_merchant_id uuid, p_sale_ref text, p_lines jsonb,
                                           p_reason text DEFAULT NULL, p_client_op_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_el jsonb; v_idx int; v_qty numeric; v_seen int[] := '{}';
  v_item jsonb; v_q numeric; v_n numeric; v_cprev numeric; v_amt numeric;
  v_applied numeric; v_restore numeric; v_target numeric; v_restored numeric; v_prod uuid;
  v_plan jsonb := '[]'::jsonb; v_row jsonb;
  v_total numeric := 0;
  v_t numeric; v_rprev numeric; v_rnew numeric;
  v_cash_pay numeric := 0; v_def_pay numeric := 0; v_has_pay boolean;
  v_cash numeric := 0; v_def numeric := 0; v_other numeric;
  v_open_debt numeric := 0;
  v_cstat text := 'none'; v_flag boolean := false; v_comm numeric; v_msg text; v_pc_rate numeric;
  v_remaining jsonb;
  v_zero boolean; v_has_zero boolean := false; v_note text;
  v_rows int;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF v_merchant.status IN ('suspended', 'rejected') OR EXISTS (
       SELECT 1 FROM public.users u WHERE u.id = v_merchant.owner_user_id
          AND u.account_status IN ('suspended', 'banned', 'deactivated')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_SUSPENDED');
  END IF;
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;

  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT'); END IF;
    -- The replay must answer with the same shape as the first call, including which lines were
    -- goods-only. It CANNOT infer that from total_refund = 0: a return can total zero because every
    -- line priced to zero (the zero-value outcome) or because the amounts cancelled across lines,
    -- and the two are not the same answer. So it is read back from the stored lines, per line, on
    -- the same rule the forward path applies - amount zero and quantity non-zero.
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'sale_id', v_ex.sale_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash,
      'refund_debt', v_ex.refund_debt, 'refund_other', v_ex.refund_other,
      'lines', (SELECT COALESCE(jsonb_agg(jsonb_build_object('line_index', rl.line_index, 'qty', rl.qty,
                          'amount', rl.amount, 'zero_value', (rl.amount = 0 AND rl.qty > 0))
                          ORDER BY rl.line_index), '[]'::jsonb)
                  FROM public.pos_return_lines rl WHERE rl.return_id = v_ex.id),
      'zero_value', EXISTS (SELECT 1 FROM public.pos_return_lines rl
                             WHERE rl.return_id = v_ex.id AND rl.amount = 0 AND rl.qty > 0));
  END IF;

  SELECT * INTO v_sale FROM public.pos_sales
   WHERE merchant_id = p_merchant_id AND (id::text = p_sale_ref OR idempotency_key = p_sale_ref)
   ORDER BY (id::text = p_sale_ref) DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_NOT_FOUND'); END IF;
  IF v_sale.status = 'voided' THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_VOIDED'); END IF;
  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_TO_RETURN');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE merchant_id = p_merchant_id AND closed_at IS NULL ORDER BY opened_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_SHIFT'); END IF;

  v_t := v_sale.total_amount;
  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rprev FROM public.pos_returns r WHERE r.sale_id = v_sale.id;

  -- Validate and price every line first; nothing is written until all pass.
  FOR v_el IN SELECT * FROM jsonb_array_elements(p_lines) LOOP
    IF jsonb_typeof(v_el) <> 'object'
       OR COALESCE(v_el->>'line_index', '') !~ '^[0-9]{1,6}$'
       OR COALESCE(v_el->>'qty', '') !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$'
       OR COALESCE(v_el->>'zero_value', 'false') !~ '^(true|false)$' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY');
    END IF;
    v_idx := (v_el->>'line_index')::int;
    v_qty := (v_el->>'qty')::numeric;
    IF v_idx = ANY (v_seen) THEN RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_LINE', 'line_index', v_idx); END IF;
    v_seen := v_seen || v_idx;
    IF v_idx >= jsonb_array_length(v_sale.items) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx);
    END IF;
    v_item := v_sale.items -> v_idx;
    v_q := COALESCE(NULLIF(v_item->>'qty', '')::numeric, 0);
    IF v_q <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx); END IF;
    IF v_qty <= 0 OR (NOT COALESCE((v_item->>'is_weight_based')::boolean, false) AND v_qty <> trunc(v_qty)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY', 'line_index', v_idx);
    END IF;
    SELECT COALESCE(sum(rl.qty), 0) INTO v_cprev FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    IF v_qty > v_q - v_cprev THEN
      RETURN jsonb_build_object('ok', false, 'code', 'QTY_EXCEEDS_REFUNDABLE', 'line_index', v_idx,
                                'refundable_qty', v_q - v_cprev);
    END IF;
    v_n := public._pos_line_net(v_sale.items, v_t, v_idx);
    v_amt := round(v_n * (v_cprev + v_qty) / v_q, 2) - round(v_n * v_cprev / v_q, 2);
    -- Half 1: a line whose share of the money is zero is named, with its refundable quantity, so the
    -- till can offer the whole remaining line - the only selection whose cumulative rounding can
    -- still produce the money left on that line. Nothing is written: this is a refusal.
    -- Half 2: a caller that marks the line 'zero_value' is asking for the goods back with no money.
    -- That is honoured only when the line really prices to zero; a line with money on it is refused
    -- rather than paid out as nothing.
    v_zero := COALESCE(v_el->>'zero_value', 'false') = 'true';
    IF v_zero AND v_amt <> 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE_NOT_ZERO', 'line_index', v_idx,
                                'amount', v_amt, 'refundable_qty', v_q - v_cprev);
    END IF;
    IF NOT v_zero AND v_amt = 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE_LINE', 'line_index', v_idx,
                                'name', v_item->>'name', 'net_total', v_n,
                                'refundable_qty', v_q - v_cprev);
    END IF;
    IF v_zero THEN v_has_zero := true; END IF;
    v_prod := NULLIF(v_item->>'product_id', '')::uuid;
    v_applied := COALESCE(NULLIF(v_item->>'stock_applied', '')::numeric, v_q);
    -- THE CUMULATIVE TARGET, TRUNCATED ONCE, MINUS WHAT WAS ACTUALLY RESTORED.
    -- trunc, not round: a half unit must put NOTHING back rather than a whole one. round makes the
    -- shelf OVERSTATE stock - the app offers goods that are not there and a customer at the counter
    -- is told no - while trunc makes it understate, which costs a sale that could have been made
    -- and is recoverable. The target is computed from the running total returned, so no sequence
    -- of partial returns can push the shelf above what the sale took.
    -- The old form subtracted a restore it only ASSUMED had happened:
    --   round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0)
    -- so when a restore was clamped to 0 - the products row did not match, or the line has no
    -- product_id - it kept subtracting that amount on every later return and the shelf stayed
    -- short forever. Reading stock_restored back reconciles the arithmetic with the record.
    -- products.stock_quantity being integer is what forces the choice at all; 1009 makes it
    -- numeric(12,3) and the rounding question disappears with it.
    -- The sum is NET ACROSS RETURNS AND UNDOS, and it is net without a second term:
    -- cashier_return_undo writes a mirror line for the undone return with qty negated and with
    -- whatever stock_restored makes the line's net total equal the target for the quantity that is
    -- still returned, so an undone return stops counting as restored here by arithmetic rather
    -- than by a filter. pos_returns_one_undo still refuses a second undo of the same return; this
    -- read does not touch that guard. THE INVARIANT THIS FILE KEEPS: for any sale line, the net
    -- stock_restored over its return lines equals trunc(applied * net qty returned / qty), whatever
    -- sequence of returns and undos produced the current set. Both writers maintain it; this read
    -- depends on it.
    SELECT COALESCE(sum(rl.stock_restored), 0) INTO v_restored
      FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);
    -- Integral where it is MADE. v_restored is sum() over numeric(12,3), so it carries scale 3
    -- even when it is zero; numeric subtraction takes the larger scale, so the difference is
    -- 3.000 for a whole-unit restore, and that is what `->>` would hand the ::int below. The
    -- trunc is on the difference, not a second rounding: same direction as the target above - a
    -- fractional remainder understates the shelf rather than overstating it.
    v_restore := trunc(GREATEST(v_target - v_restored, 0));
    v_total := v_total + v_amt;
    v_plan := v_plan || jsonb_build_object('line_index', v_idx, 'name', v_item->>'name', 'qty', v_qty,
                                            'amount', v_amt, 'product_id', v_prod, 'restore', GREATEST(v_restore, 0),
                                            'zero', v_zero);
  END LOOP;
  -- Last line of defence: with the per-line check above, v_total = 0 means every line was marked
  -- 'zero_value'. If a later edit relaxes that check, this still refuses to write a return with no
  -- money and no explicit flag.
  IF v_total <= 0 AND NOT v_has_zero THEN RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE'); END IF;
  v_rnew := v_rprev + v_total;

  -- Split the refund by how the sale was paid, cumulatively so visits sum exactly.
  SELECT COALESCE(sum(p.amount) FILTER (WHERE p.method = 'cash'), 0),
         COALESCE(sum(p.amount) FILTER (WHERE p.method = 'deferred'), 0),
         count(*) > 0
    INTO v_cash_pay, v_def_pay, v_has_pay
    FROM public.pos_sale_payments p WHERE p.sale_id = v_sale.id;
  IF NOT v_has_pay THEN
    v_cash_pay := CASE WHEN v_sale.payment_method = 'cash' THEN v_t ELSE 0 END;
    v_def_pay := CASE WHEN v_sale.payment_method = 'deferred' THEN v_t ELSE 0 END;
  END IF;
  IF v_t > 0 THEN
    v_cash := round(v_rnew * v_cash_pay / v_t, 2) - round(v_rprev * v_cash_pay / v_t, 2);
    v_def := round(v_rnew * v_def_pay / v_t, 2) - round(v_rprev * v_def_pay / v_t, 2);
  END IF;
  IF v_def > 0 THEN
    IF v_sale.pos_customer_id IS NOT NULL THEN
      -- 985: the debt still open is charges minus reversals MINUS PAYMENTS. Summing
      -- only charge and reversal made a payment invisible here: collect a 100 credit
      -- sale, return it in full, and the whole refund was booked as debt relief, so the
      -- ledger ended at -100 (the customer in credit) while no cash moved and the money
      -- they had actually paid was never given back. With payments in the sum, the
      -- refund is cash for what was collected and debt relief only for what was not.
      SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'reversal' THEN -d.amount
                                       WHEN 'payment' THEN -d.amount ELSE 0 END), 0)
        INTO v_open_debt FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale.id;
    END IF;
    v_open_debt := GREATEST(v_open_debt, 0);
    IF v_def > v_open_debt THEN
      v_cash := v_cash + (v_def - v_open_debt);   -- debt already paid off: the customer is owed cash
      v_def := v_open_debt;
    END IF;
  END IF;
  v_other := v_total - v_cash - v_def;
  IF v_other < 0 THEN v_cash := v_cash + v_other; v_other := 0; END IF;

  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  v_note := 'مرتجع رقم ' || v_num || CASE WHEN v_total = 0 THEN ' بدون مبلغ' ELSE '' END;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return', v_sale.id, v_shift.id, p_client_op_id,
          NULLIF(btrim(coalesce(p_reason, '')), ''), v_total, v_cash, v_def, v_other, v_uid);

  FOR v_row IN SELECT * FROM jsonb_array_elements(v_plan) LOOP
    v_restore := 0;
    IF NULLIF(v_row->>'product_id', '') IS NOT NULL AND (v_row->>'restore')::numeric > 0 THEN
      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      -- Zero rows is CORRECT when the product row is untracked or gone: the return still records the
      -- goods and the money, no movement row is written, and stock_restored records 0, so the ledger
      -- stays true. Refusing a return of goods the shop still has to take back because the shelf was
      -- never counted would be the worse bug. Zero is WRONG when the row exists, is in this merchant,
      -- and is tracked: then the update should have matched and did not, and saying nothing would
      -- report stock moved when it did not.
      IF v_rows = 0 THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = (v_row->>'product_id')::uuid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but its stock did not move', (v_row->>'product_id');
        END IF;
      END IF;
      IF v_rows > 0 THEN
        v_restore := (v_row->>'restore')::numeric;
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, (v_row->>'product_id')::uuid, 'return', v_restore, v_note, v_uid, v_sale.id);
      END IF;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_sale.id, (v_row->>'line_index')::int, v_row->>'name', (v_row->>'qty')::numeric,
            (v_row->>'amount')::numeric, v_restore);
  END LOOP;

  IF v_def > 0 THEN
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-debt:' || v_id::text)::uuid,
            'reversal', v_def, 'مرتجع رقم ' || v_num, v_uid);
  END IF;

  IF v_total > 0 THEN
    v_cstat := public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew);
  END IF;
  IF v_cstat = 'settled' THEN
    SELECT commission_rate INTO v_pc_rate FROM public.platform_commissions
     WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id;
    v_comm := public.calculate_commission(v_total, v_pc_rate);
    v_msg := 'مرتجع رقم ' || v_num || ' بقيمة ' || trim(trailing '.' from trim(trailing '0' from v_total::text))
      || ' ج.م على عملية سبقت تسوية عمولتها مع المنصة. عمولة المنصة على هذا المبلغ ('
      || trim(trailing '.' from trim(trailing '0' from v_comm::text))
      || ' ج.م) خُصمت من قبل ولن تُرد تلقائياً. لا يترتب عليك أي مبلغ للمنصة بسبب هذا المرتجع. لاسترداد العمولة تواصل مع الدعم.';
    INSERT INTO public.pos_return_flags (merchant_id, return_id, kind, message_ar)
    VALUES (p_merchant_id, v_id, 'commission_settled', v_msg);
    v_flag := true;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('line_index', t.i - 1,
           'refundable_qty', (t.l->>'qty')::numeric - COALESCE((SELECT sum(rl.qty) FROM public.pos_return_lines rl
                                WHERE rl.sale_id = v_sale.id AND rl.line_index = t.i - 1), 0)) ORDER BY t.i), '[]'::jsonb)
    INTO v_remaining FROM jsonb_array_elements(v_sale.items) WITH ORDINALITY AS t(l, i);

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'sale_id', v_sale.id,
    'shop_name', v_merchant.name, 'sale_created_at', v_sale.created_at, 'created_at', now(),
    'reason', NULLIF(btrim(coalesce(p_reason, '')), ''),
    'total_refund', v_total, 'refund_cash', v_cash, 'refund_debt', v_def, 'refund_other', v_other,
    'lines', (SELECT jsonb_agg(jsonb_build_object('line_index', x->'line_index', 'name', x->'name',
                'qty', x->'qty', 'amount', x->'amount', 'zero_value', x->'zero')) FROM jsonb_array_elements(v_plan) x),
    'remaining', v_remaining, 'commission_flag', v_flag, 'zero_value', v_has_zero,
    'returned_total', v_rnew, 'sale_total', v_t);
END;
$function$;

CREATE OR REPLACE FUNCTION public.cashier_return_undo(p_merchant_id uuid, p_return_id uuid, p_client_op_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_r public.pos_returns%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_line record;
  v_rbefore numeric; v_rafter numeric;
  v_item jsonb; v_pid uuid;
  v_q numeric; v_applied numeric;
  v_q_all numeric; v_s_all numeric; v_q_live numeric; v_mirror numeric; v_rows int;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;
  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return_undo' OR v_ex.undoes_return_id IS DISTINCT FROM p_return_id THEN
      RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
    END IF;
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'undoes_return_id', v_ex.undoes_return_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash);
  END IF;
  SELECT * INTO v_r FROM public.pos_returns WHERE id = p_return_id AND merchant_id = p_merchant_id FOR UPDATE;
  IF NOT FOUND OR v_r.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'RETURN_NOT_FOUND'); END IF;
  IF EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = v_r.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_UNDONE');
  END IF;
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = v_r.sale_id FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts WHERE id = v_r.shift_id FOR UPDATE;
  IF v_shift.closed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNDO_SHIFT_CLOSED');
  END IF;

  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rbefore FROM public.pos_returns r WHERE r.sale_id = v_sale.id;
  v_rafter := v_rbefore - v_r.total_refund;
  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, undoes_return_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return_undo', v_r.sale_id, v_r.shift_id, v_r.id, p_client_op_id,
          'إلغاء مرتجع رقم ' || v_r.number, -v_r.total_refund, -v_r.refund_cash, -v_r.refund_debt, -v_r.refund_other, v_uid);

  -- THE SHELF ADJUSTMENT IS DERIVED FROM THE LIVE RETURNS, NOT MIRRORED FROM THE ONE BEING UNDONE.
  -- The old form copied the undone line's stock_restored, negated, into the mirror line and moved
  -- the shelf by exactly that. It is wrong whenever the per-return increments did not divide
  -- evenly, because each increment is a truncated cumulative difference and what one return
  -- recorded is not what the remaining set is owed. Sale of three units, a return of one, another
  -- return of one, then undo the FIRST: the second return still records 1, while the derived total
  -- for one unit returned is trunc(3*1/3) = 1 - consistent - but on a line whose stock_applied is 1
  -- the same sequence records 0, 0, 1, and undoing the first leaves the third's 1 standing while
  -- the derived total for the two units still returned is trunc(1*2/3) = 0. The shelf then holds a
  -- unit the shop does not have, and every later return reads v_restored above its target and
  -- restores nothing, so the error is permanent rather than transient.
  -- So the mirror carries whatever makes the line's NET total equal the target for the quantity
  -- still returned, and the shelf moves by that same number. It is normally negative - removing a
  -- return can only lower the derived total - and it is positive exactly when the records were
  -- already BELOW the derived total, which happens when a restore was clamped to 0 because the
  -- products row did not match. In that case the undo repairs the record instead of mirroring it.
  -- The net sums are taken over every line of the pair - the originals and any earlier mirrors -
  -- because that is what cashier_return_sale reads when it computes the next restore.
  FOR v_line IN SELECT * FROM public.pos_return_lines WHERE return_id = v_r.id ORDER BY id LOOP
    v_item := v_sale.items -> v_line.line_index;
    v_q := COALESCE(NULLIF(v_item ->> 'qty', '')::numeric, 0);
    IF v_q > 0 THEN
      SELECT COALESCE(sum(rl.qty), 0), COALESCE(sum(rl.stock_restored), 0)
        INTO v_q_all, v_s_all
        FROM public.pos_return_lines rl
       WHERE rl.sale_id = v_line.sale_id AND rl.line_index = v_line.line_index;
      v_q_live := v_q_all - v_line.qty;
      v_applied := COALESCE(NULLIF(v_item ->> 'stock_applied', '')::numeric, v_q);
      v_mirror := trunc(v_applied * v_q_live / v_q) - v_s_all;
    ELSE
      -- The sale no longer carries this line, so there is nothing to derive from: cancel exactly
      -- what the return recorded. This is the old behaviour, kept only for that case.
      v_mirror := -v_line.stock_restored;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_line.sale_id, v_line.line_index, v_line.name, -v_line.qty, -v_line.amount, v_mirror);
    v_pid := NULLIF(v_item ->> 'product_id', '')::uuid;
    IF v_mirror <> 0 AND v_pid IS NOT NULL THEN
      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid;
      GET DIAGNOSTICS v_rows = ROW_COUNT;
      -- Same rule as the restore: zero is correct for an untracked or missing product, and wrong when
      -- the row is here, is tracked, and did not move.
      IF v_rows = 0 THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = v_pid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but the undo did not move its stock', v_pid;
        END IF;
      END IF;
      IF v_rows > 0 THEN
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, v_pid, 'return_undo', v_mirror, 'إلغاء مرتجع رقم ' || v_r.number, v_uid, v_sale.id);
      END IF;
    END IF;
  END LOOP;

  IF v_r.refund_debt > 0 THEN
    -- the debt the return took off comes back as an ordinary charge; the reversal row stays as history
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-undo-debt:' || v_r.id::text)::uuid,
            'charge', v_r.refund_debt, 'إلغاء مرتجع رقم ' || v_r.number, v_uid);
  END IF;

  PERFORM public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter);
  UPDATE public.pos_return_flags SET undone_at = now() WHERE return_id = v_r.id AND undone_at IS NULL;

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'undoes_return_id', v_r.id,
    'total_refund', -v_r.total_refund, 'refund_cash', -v_r.refund_cash, 'refund_debt', -v_r.refund_debt,
    'refund_other', -v_r.refund_other, 'returned_total', v_rafter, 'sale_total', v_sale.total_amount);
END;
$function$;


-- Post-check: both bodies this file installs, counted from the file. RAISE, never ASSERT, for the
-- same reason the precondition raises: plpgsql.check_asserts is a session setting an applier can
-- switch off, and a post-check that can be silenced is not a post-check. 1000's does the same.
-- Four checks per body: the hash and length this file installs, the ROW_COUNT capture, and the
-- two branches. The capture is separate from the branches because a later re-emit could keep both
-- branches and lose the diagnostics call, and then the fix would be dead while the shape looked
-- right.
DO $postcheck$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1001 post-check: cashier_return_sale is missing after this migration';
  END IF;
  IF md5(v_src) <> 'b17ac9a0d521c736189fa8ee90e27a05' OR length(v_src) <> 17878 THEN
    RAISE EXCEPTION '1001 post-check: cashier_return_sale is not the body this file installs (md5 %, length %; expected b17ac9a0d521c736189fa8ee90e27a05 / 17878)', md5(v_src), length(v_src);
  END IF;
  IF position('GET DIAGNOSTICS v_rows = ROW_COUNT' IN v_src) = 0 THEN
    RAISE EXCEPTION '1001 post-check: the restore does not capture its own ROW_COUNT - measured cashier_return_sale md5 %, length %', md5(v_src), length(v_src);
  END IF;
  IF position('IF v_rows = 0 THEN' IN v_src) = 0 OR position('IF v_rows > 0 THEN' IN v_src) = 0 THEN
    RAISE EXCEPTION '1001 post-check: the row count is not branched into zero and non-zero - measured cashier_return_sale md5 %, length %', md5(v_src), length(v_src);
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1001 post-check: cashier_return_undo is missing after this migration';
  END IF;
  IF md5(v_src) <> '4d062d63966b8371263b147ce264124c' OR length(v_src) <> 8129 THEN
    RAISE EXCEPTION '1001 post-check: cashier_return_undo is not the body this file installs (md5 %, length %; expected 4d062d63966b8371263b147ce264124c / 8129)', md5(v_src), length(v_src);
  END IF;
  IF position('GET DIAGNOSTICS v_rows = ROW_COUNT' IN v_src) = 0 THEN
    RAISE EXCEPTION '1001 post-check: the undo does not capture its own ROW_COUNT - measured cashier_return_undo md5 %, length %', md5(v_src), length(v_src);
  END IF;
  IF position('IF v_rows = 0 THEN' IN v_src) = 0 OR position('IF v_rows > 0 THEN' IN v_src) = 0 THEN
    RAISE EXCEPTION '1001 post-check: the undo''s row count is not branched into zero and non-zero - measured cashier_return_undo md5 %, length %', md5(v_src), length(v_src);
  END IF;
END
$postcheck$;
