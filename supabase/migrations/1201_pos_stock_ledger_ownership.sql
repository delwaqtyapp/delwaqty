-- 1201_pos_stock_ledger_ownership.sql
-- Previously 1056_pos_stock_ledger_ownership.sql; renumbered to 1201 so the series can land in order.
-- The two return writers state who owns the ledger row, again, and a tripwire refuses the
-- double when a future one forgets.
--
-- 1196 told three writers whether they record their own movement: _pos_void_core,
-- cashier_return_sale and cashier_return_undo. The third of those statements does not
-- survive the branch. Four files re-create the two return functions after 1196 and not one
-- of them contains the string pos.stock_ledger:
--
--   985:720   CREATE OR REPLACE cashier_return_sale
--   999:172   CREATE OR REPLACE cashier_return_sale
--   1001:76   CREATE OR REPLACE cashier_return_sale
--   1001:357  CREATE OR REPLACE cashier_return_undo
--
-- so the body the chain ends on declares nothing, products_stock_accounting sees an
-- undeclared writer, and it writes its own row beside the writer's own: the movement is
-- counted twice, the ledger stops adding up to products.stock_quantity, and the merchant's
-- reconcile screen shows a disagreement with nothing behind it. The defect is inside this
-- branch, not on master: 1193 and 1196 are both in #1196, so no live install has it.
--
-- This file re-emits both functions from 1001's bodies with the two set_config calls added
-- around the products UPDATE, and changes nothing else. The kinds are 1196's: 'return' for
-- the restore and 'return_undo' for the undo.
--
-- The reset sits AFTER the GET DIAGNOSTICS, not between it and the UPDATE. GET DIAGNOSTICS
-- reads the row count of the last command that ran, so a PERFORM in between would make the
-- capture report the PERFORM and 1001's zero/non-zero branch would be dead while still
-- looking present. 1196 puts its reset directly after the UPDATE, which is correct for the
-- 984-era bodies it was written against and would be wrong for these two.
--
-- Second piece: a tripwire. 1196's declaration is a statement a writer makes about itself,
-- and a statement can be dropped by a later re-emit, which is exactly what happened. So a
-- deferred constraint trigger on pos_stock_moves now refuses the result: STOCK_LEDGER_DOUBLE,
-- SQLSTATE PS001, at commit, when one transaction has written more than one movement for the
-- same product and the same signed quantity and at least one of those rows is the accounting
-- trigger's own and at least one is a writer's.
--
-- Why it raises rather than warns: a warning goes to a log nobody reads, and the failure
-- this guards against is a number that is wrong in the database while every comment says it
-- is right. A refused operation is recoverable and loud. Before launch the cost of loud is
-- near zero; the cost of a double-counted ledger row is a stock figure a merchant prices
-- from. It deletes nothing and changes no behaviour on a transaction that is not already
-- broken.
--
-- Why the marker is that note string: the accounting trigger is the only writer of the note
-- 'legacy writer' (1193:542 and 1193:546, carried forward by 1197:281 and 1197:285), and this
-- file does not change the trigger, so the literal is what distinguishes its rows from a
-- writer's. If a later file changes that note, the tripwire stops seeing the trigger's rows
-- and goes quiet - it fails open, which is why the count tests, not the tripwire, are the
-- proof that the repair works.
--
-- Known limits, stated rather than papered over:
--   * it compares product and signed quantity, so a writer whose row carries the opposite
--     sign from the trigger's row for the same change is not caught;
--   * it groups on transaction_timestamp(), so a writer that sets created_at explicitly
--     is outside it (every writer in the chain leaves created_at to its default);
--   * a transaction where the trigger wrote a row for one change and a declaring writer
--     wrote a row of the same product and quantity for a different change is refused even
--     though both rows are real. That is a false positive, it is loud, and it is the price
--     of not letting the check decide which row is the duplicate.
--
-- No rollback file ships with this migration, and that is deliberate. The state before this
-- file is the defect: a rollback here would restore bodies that double-count the ledger, so
-- this file fixes forward, and a future re-creator carries the declaration forward rather
-- than reverting to the double. 1001 ships without a rollback for the same reason.
--
-- No top-level BEGIN/COMMIT. DDL is top-level.

-- Precondition: this file emits both return bodies itself, and refuses unless the body in front of
-- it is one it knows. THREE shapes are accepted, and the third is why this list is written out:
--   1196's composed body, 46df094b / 18110 for the sale and a194bbeb / 8366 for the undo. This is
--     the normal chain input: 1196 rewrites both functions first, and 1201 then rewrites them again.
--   the body this file emits, f3036730 / 18297 and a9239208 / 8447. The skip branch, which fires on
--     a second application.
--   1001's own bodies, b17ac9a0 / 17878 and 4d062d63 / 8129, so the file still stands on its own if
--     it is ever applied without 1196.
-- 1196's composition and this file's output USED to be byte-identical, and are not any more: 1201
-- carries the comments that explain the RETURNING INTO reset, and a comment inside the body is
-- part of the body - 187 characters for the sale, 81 for the undo. That is why 46df094b and
-- a194bbeb are still accepted here and are NOT the post-image the end of this file asserts.
-- RAISE, never ASSERT: plpgsql.check_asserts is a session setting an applier can switch off,
-- and a precondition that can be silenced is not a precondition. 1001 does the same.
DO $precondition$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1201 precondition failed: cashier_return_sale is missing, so 856 has not run';
  END IF;
  IF md5(v_src) = 'f30367303e8454e651f93987ac44dca6' AND length(v_src) = 18297 THEN
    RAISE NOTICE '1201: cashier_return_sale already declares ledger ownership, skipped';
  ELSIF NOT ((md5(v_src) = '46df094bfdfe4aa77b816a4ddb408d08' AND length(v_src) = 18110)
          OR (md5(v_src) = 'b17ac9a0d521c736189fa8ee90e27a05' AND length(v_src) = 17878)) THEN
    RAISE EXCEPTION '1201 precondition failed: cashier_return_sale is none of the three bodies this file knows - 1196 composes 46df094b / 18110, this file emits f3036730 / 18297, 1001 installs b17ac9a0 / 17878 - live prosrc md5 %, prosrc length % - so 1001 or 1196 has not run, or the body has moved', md5(v_src), length(v_src);
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1201 precondition failed: cashier_return_undo is missing, so 856 has not run';
  END IF;
  IF md5(v_src) = 'a9239208889bdce423b5a021638283cb' AND length(v_src) = 8447 THEN
    RAISE NOTICE '1201: cashier_return_undo already declares ledger ownership, skipped';
  ELSIF NOT ((md5(v_src) = 'a194bbebc8e7dd08f2041647005d01a7' AND length(v_src) = 8366)
          OR (md5(v_src) = '4d062d63966b8371263b147ce264124c' AND length(v_src) = 8129)) THEN
    RAISE EXCEPTION '1201 precondition failed: cashier_return_undo is none of the three bodies this file knows - 1196 composes a194bbeb / 8366, this file emits a9239208 / 8447, 1001 installs 4d062d63 / 8129 - live prosrc md5 %, prosrc length % - so 1001 or 1196 has not run, or the body has moved', md5(v_src), length(v_src);
  END IF;
END
$precondition$;

-- ===================== 1. cashier_return_sale states its kind and its ownership =====================
-- 1001's body, unchanged except for the four lines around the UPDATE.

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
  v_moved uuid;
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
      PERFORM set_config('pos.stock_kind', 'return', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      -- Reset per line: an unreset RETURNING INTO lets the next iteration read the previous
      -- line's row, which is the same defect as reading a count.
      v_moved := NULL;
      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL
      RETURNING id INTO v_moved;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);
      -- No row is CORRECT when the product row is untracked or gone: the return still records the
      -- goods and the money, no movement row is written, and stock_restored records 0, so the ledger
      -- stays true. Refusing a return of goods the shop still has to take back because the shelf was
      -- never counted would be the worse bug. No row is WRONG when the row exists, is in this merchant,
      -- and is tracked: then the update should have matched and did not, and saying nothing would
      -- report stock moved when it did not.
      IF v_moved IS NULL THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = (v_row->>'product_id')::uuid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but its stock did not move', (v_row->>'product_id');
        END IF;
      END IF;
      IF v_moved IS NOT NULL THEN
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
$function$;;

-- ===================== 2. cashier_return_undo states its kind and its ownership =====================
-- 1001's body, unchanged except for the four lines around the UPDATE.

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
  v_q_all numeric; v_s_all numeric; v_q_live numeric; v_mirror numeric; v_moved uuid;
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
      PERFORM set_config('pos.stock_kind', 'return_undo', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      v_moved := NULL;   -- per line, same reason as the restore above
      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid
      RETURNING p.id INTO v_moved;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);
      -- Same rule as the restore: no row is correct for an untracked or missing product, and wrong when
      -- the row is here, is tracked, and did not move.
      IF v_moved IS NULL THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = v_pid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but the undo did not move its stock', v_pid;
        END IF;
      END IF;
      IF v_moved IS NOT NULL THEN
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
$function$;;

-- ===================== 3. the tripwire =====================
-- A trigger function can be called only as a trigger, never directly, so this needs no grant
-- and no revoke.
--
-- The check runs on the accounting trigger's own rows only: a writer's row returns at the
-- first line, so a bulk import of movements pays nothing for this, and the trigger writes at
-- most a few rows per transaction. Each of those is deferred, so the fire at commit sees the
-- whole transaction, including the writer's row that was inserted after the products UPDATE.

CREATE OR REPLACE FUNCTION public._pos_stock_moves_no_double()
 RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_trigger_rows bigint;
  v_writer_rows  bigint;
  v_product      uuid;
  v_qty          numeric;
BEGIN
  IF NEW.note IS DISTINCT FROM 'legacy writer' THEN
    RETURN NULL;
  END IF;

  SELECT m.product_id, m.qty,
         count(*) FILTER (WHERE m.note = 'legacy writer'),
         count(*) FILTER (WHERE m.note IS DISTINCT FROM 'legacy writer')
    INTO v_product, v_qty, v_trigger_rows, v_writer_rows
    FROM public.pos_stock_moves m
   WHERE m.created_at = transaction_timestamp()
     AND m.product_id = NEW.product_id
   GROUP BY m.product_id, m.qty
  HAVING count(*) FILTER (WHERE m.note = 'legacy writer') > 0
     AND count(*) FILTER (WHERE m.note IS DISTINCT FROM 'legacy writer') > 0
   LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION 'STOCK_LEDGER_DOUBLE: product % has % movement(s) of % written by the stock accounting trigger and % written by the writer in this transaction, so the change was counted twice. A writer updated products.stock_quantity without setting pos.stock_ledger = ''caller'' around the UPDATE and then inserted its own pos_stock_moves row; the trigger wrote a second row because the writer had not said it records the movement itself. Set the setting for the UPDATE, or stop inserting your own row.',
      v_product, v_trigger_rows, v_qty, v_writer_rows
      USING ERRCODE = 'PS001';
  END IF;

  RETURN NULL;
END;
$function$;

COMMENT ON FUNCTION public._pos_stock_moves_no_double() IS
  'Refuses a transaction in which products_stock_accounting wrote a movement and the writer wrote its own for the same product and signed quantity. Deletes nothing; raises STOCK_LEDGER_DOUBLE (PS001) at commit.';

DROP TRIGGER IF EXISTS trg_pos_stock_moves_no_double ON public.pos_stock_moves;
CREATE CONSTRAINT TRIGGER trg_pos_stock_moves_no_double
  AFTER INSERT ON public.pos_stock_moves
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION public._pos_stock_moves_no_double();

-- Post-check: both bodies this file installs, counted from the file, and the tripwire's own
-- shape. RAISE, never ASSERT, for the same reason the precondition raises.
--
-- Every mismatch is collected and raised once at the end. Raising on the first one cost this
-- series four separate runs, each revealing a single stale pin: a check that stops at the first
-- failure is not more careful than one that lists all of them, it is slower, and it makes each
-- fix look like the last one.
DO $postcheck$
DECLARE
  v_src text;
  v_deferrable boolean;
  v_initdeferred boolean;
  v_bad text[] := ARRAY[]::text[];
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF md5(v_src) <> 'f30367303e8454e651f93987ac44dca6' OR length(v_src) <> 18297 THEN
    v_bad := v_bad || format('cashier_return_sale is not the body this file installs (md5 %s, length %s; expected f30367303e8454e651f93987ac44dca6 / 18297)', md5(v_src), length(v_src));
  END IF;
  IF position($o$      PERFORM set_config('pos.stock_ledger', 'caller', true);$o$ IN v_src) = 0 THEN
    v_bad := v_bad || format('cashier_return_sale does not declare ledger ownership (md5 %s, length %s)', md5(v_src), length(v_src));
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF md5(v_src) <> 'a9239208889bdce423b5a021638283cb' OR length(v_src) <> 8447 THEN
    v_bad := v_bad || format('cashier_return_undo is not the body this file installs (md5 %s, length %s; expected a9239208889bdce423b5a021638283cb / 8447)', md5(v_src), length(v_src));
  END IF;
  IF position($o$      PERFORM set_config('pos.stock_ledger', 'caller', true);$o$ IN v_src) = 0 THEN
    v_bad := v_bad || format('cashier_return_undo does not declare ledger ownership (md5 %s, length %s)', md5(v_src), length(v_src));
  END IF;

  SELECT t.tgdeferrable, t.tginitdeferred INTO v_deferrable, v_initdeferred
    FROM pg_trigger t
   WHERE t.tgname = 'trg_pos_stock_moves_no_double'
     AND t.tgrelid = 'public.pos_stock_moves'::regclass;
  IF NOT FOUND THEN
    v_bad := v_bad || 'the tripwire trigger trg_pos_stock_moves_no_double is missing';
  ELSIF NOT (v_deferrable AND v_initdeferred) THEN
    v_bad := v_bad || format('the tripwire is not DEFERRABLE INITIALLY DEFERRED (deferrable %s, initially deferred %s)', v_deferrable, v_initdeferred);
  END IF;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1201 post-check: % problem(s), all of them: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
END
$postcheck$;
