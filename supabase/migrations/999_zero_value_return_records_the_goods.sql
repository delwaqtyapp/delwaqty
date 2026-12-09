-- 999: a line whose refundable amount rounds to zero still has goods to give back.
--
-- The problem 984 cannot fix: cashier_return_sale prices each line from its cumulative share of the
-- sale's money - round(net * (returned + qty) / qty, 2) minus round(net * returned / qty, 2). For a
-- line worth 0.01 over three units the last unit's share is 0.01 - 0.01 = 0.00, and for a weighed
-- line whose line_total is 0.00 every unit's share is 0.00. 984 answers that with 'ZERO_VALUE' and
-- writes nothing, so the goods can never come back: the quantity stays refundable forever and the
-- shelf never sees the item again. Where the check sits makes no difference - early or late, that
-- line has no money to give back and its goods have nowhere to go.
--
-- Ruling (the register, 2026-12-07): a distinct outcome with two halves. Bookkeeping correctness,
-- not policy. This file is that outcome.
--   1. A named refusal, ZERO_VALUE_LINE, carrying the line, its name, its net and its refundable
--      quantity, so the till can offer the whole remaining line - the only selection whose
--      cumulative rounding can still produce the money left on it.
--   2. An explicit zero-value return: the caller marks the line 'zero_value': true, and the return
--      consumes the quantity, puts the goods back and writes no money. The flag is honoured only
--      when the line prices to exactly 0; a line that has money is refused with ZERO_VALUE_NOT_ZERO
--      rather than paid out as nothing.
--
-- WHAT BODY THIS FILE REPLACES, and why it is 985's rather than 984's. Migrations apply in numeric
-- order, so 984 installs the return path, 985 re-emits it with the credit fix (a payment is no longer
-- invisible to the refund split), and this file replaces 985's body. A copy taken from 984's body
-- would silently revert the credit fix - a paid credit sale returned in full would book the whole
-- refund as debt relief again - so the body here is 985's, with the zero-value outcome added on top.
-- That is also why the restore below carries the trunc on the difference: it comes from 985's body.
--
-- What else moves, and why it has to:
--   pos_returns' sign check loosens from strict to non-strict - total_refund >= 0 for a 'return' and
--   <= 0 for a 'return_undo' - because a money-zero return and its undo have to be representable.
--   The invariant it exists for is unchanged: a return may not be negative and an undo may not be
--   positive. total_refund = refund_cash + refund_debt + refund_other still holds with all zeros.
--   _pos_block_void_returned stops reading the money and asks whether a live return exists, because
--   a void restores stock again and a goods-only return followed by a void would put the goods back
--   twice. A return that has been undone no longer blocks, which is what the old sum did for money.
--
-- The restore, and why it is a cumulative target rather than a step. products.stock_quantity is still
-- integer, so a restore is a whole number of units, and the quantity restored is the line's target
-- after this return minus what is already restored: trunc(applied * (returned + qty) / qty) - the
-- net stock_restored for that line. Truncated once and truncated rather than rounded, because round
-- puts back more than came in - half a unit of a one-unit line restores a whole one, and the shelf
-- then claims goods the shop does not have until the other half is returned. Truncating can hold
-- goods back until the line completes; a delayed restock is the smaller failure. Either way the
-- running total cannot exceed what the sale took, and the last return of a line brings the
-- remainder. (trunc and floor agree for a positive quantity; 984 and 985 carry this arithmetic and
-- spell it the same way.)
--
-- Reading stock_restored back instead of recalculating the previous visits' shares is what makes two
-- things true at once. It is NET: cashier_return_undo writes a mirror line with negated qty and
-- negated stock_restored, so an undo subtracts the restore it reverses rather than recording a
-- second one, and a return cannot be counted twice after being undone. And it is ACTUAL: when the
-- products UPDATE finds no row - product missing, or stock_quantity NULL - stock_restored is 0, and
-- the shortfall is made up on the next return instead of being lost. The one-undo guarantee is not
-- touched here: cashier_return_undo refuses ALREADY_UNDONE before it writes, and
-- pos_returns_one_undo still stops a second undo at the index.
--
-- The rule this file is the second instance of, written down so it is not rediscovered a third time:
-- a value that leaves a function as jsonb text and comes back as an int must be integral where it is
-- BUILT, not where it is read. trunc() at the producer is the fix. A subtraction between a whole
-- number and a sum over numeric(12,3) is not whole - the result keeps the larger scale, jsonb carries
-- that scale into the text, and "1.000" reaches the caller's ::int and raises 22P02, which is the
-- same abort as before wearing a different number. And the test has to travel the caller's path:
-- read the value back the way the caller reads it, or assert on the effect the caller sees, which
-- here is the shelf. An assertion on the numeric inside the function cannot catch this, because
-- 1.000 and 1 are the same number to every assertion made there.
--
-- The weighed case is closed by the column, not here: the restore travels as jsonb text and is cast
-- with ::int, which parses rather than rounds, so a restore carrying three decimals raises 22P02 on
-- every return that puts stock back - a refusal, not a wrong number. 1009 makes that column
-- numeric(12,3) and moves the rounding with it. For an integer-quantity line this file is complete.
--
-- Idempotent: a guarded constraint swap, two CREATE OR REPLACE, and a check that the table 984
-- creates exists. No top-level BEGIN/COMMIT.
--
DO $needs_984$
BEGIN
  IF NOT (to_regclass('public.pos_returns') IS NOT NULL) THEN
    RAISE EXCEPTION '999 needs 984: pos_returns does not exist';
  END IF;
END
$needs_984$;

-- The sign check, loosened only when it is still the strict one. Matching on the definition rather
-- than the name: 984 creates the table without naming its checks, so the name is whatever Postgres
-- chose. '>= 0' does not contain '> 0', so the swapped definition no longer matches and this is a
-- no-op on a second run.
DO $refund_sign$
DECLARE
  v_name text;
  v_def  text;
BEGIN
  -- Idempotent: a second run finds the relaxed check already installed and does nothing.
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
                AND pg_get_constraintdef(oid) LIKE '%total_refund >= (0)::numeric%') THEN
    RETURN;
  END IF;

  -- The strict check is found by what it constrains, not by its name and not by its spacing.
  -- 984 does not name it, so the name is whatever PostgreSQL chose; and PostgreSQL deparses the
  -- constant as (0)::numeric, so a predicate looking for 'total_refund > 0' matches nothing -
  -- which is how this swap used to be skipped in silence while the migration reported success.
  SELECT conname, pg_get_constraintdef(oid) INTO v_name, v_def
    FROM pg_constraint
   WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%total_refund%'
     AND pg_get_constraintdef(oid) LIKE '%undoes_return_id%'
   LIMIT 1;
  IF v_name IS NULL THEN
    RAISE EXCEPTION '999: no pos_returns check constrains total_refund and undoes_return_id together, so the refund sign is not where this file expects it; refusing to guess';
  END IF;
  IF v_def NOT LIKE '%total_refund > (0)::numeric%' THEN
    RAISE EXCEPTION '999: the pos_returns sign check is not the strict one 984 installs (%), so this is not the base 999 was written against', v_def;
  END IF;

  EXECUTE format('ALTER TABLE public.pos_returns DROP CONSTRAINT %I', v_name);
  ALTER TABLE public.pos_returns ADD CONSTRAINT pos_returns_refund_sign
    CHECK ((kind = 'return' AND total_refund >= 0 AND undoes_return_id IS NULL)
        OR (kind = 'return_undo' AND total_refund <= 0 AND undoes_return_id IS NOT NULL));

  -- The swap has to be proven, not assumed: without it the first zero-value return dies at the
  -- INSERT and the migration would have reported success having disabled its own feature.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
                    AND conname = 'pos_returns_refund_sign'
                    AND pg_get_constraintdef(oid) LIKE '%total_refund >= (0)::numeric%') THEN
    RAISE EXCEPTION '999: the refund sign check was not relaxed; a zero-value return would fail at the INSERT';
  END IF;
END
$refund_sign$;

CREATE OR REPLACE FUNCTION public._pos_block_void_returned() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- A return that moves no money still moves goods, and a void restores stock a second time. So the
  -- test is whether a live return exists, not whether it was worth anything. A return that has been
  -- undone no longer counts, which is what the old sum-over-total_refund did for money.
  IF EXISTS (SELECT 1 FROM public.pos_returns r
              WHERE r.sale_id = NEW.id AND r.kind = 'return'
                AND NOT EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = r.id)) THEN
    RAISE EXCEPTION 'SALE_HAS_RETURNS';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public._pos_block_void_returned() FROM PUBLIC, anon, authenticated;

-- PRECONDITION: the body this file replaces must be the one it was written against.
-- 999 re-emits cashier_return_sale whole, and the body it emits is 985's plus the zero-value
-- outcome. On a database where 985 never ran, replacing 984's body here would install a credit fix
-- whose supporting work is absent, and this file's rollback would then restore a body that carries
-- that fix while nothing else does. Refusing is the correct outcome: a migration that cannot be
-- applied in the order it was written has to say so at apply time rather than overwrite and report
-- success. RAISE, never ASSERT - plpgsql.check_asserts is a session setting and an ASSERT-based
-- guard can be switched off by the applier.
DO $precondition$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '999 precondition failed: cashier_return_sale is missing, so 984 has not run';
  END IF;
  IF md5(v_src) <> 'c6db9ecff86527ec71b51080ede0399d' OR length(v_src) <> 14113 THEN
    RAISE EXCEPTION '999 precondition failed: cashier_return_sale is not 985''s body (md5 %, length %; expected c6db9ecff86527ec71b51080ede0399d / 14113), so 985 has not run or its body has moved', md5(v_src), length(v_src);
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
      IF FOUND THEN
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

-- The pin, and the shape a pin alone cannot hold. A hash proves the text is the text; it does not
-- prove the text says what this file is for, and a body of the same length with one line swapped
-- would satisfy it. Both run at apply time, so a drift is caught here rather than when someone tries
-- to roll back - the worst moment to find out.
DO $postcheck$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF NOT (v_src IS NOT NULL) THEN
    RAISE EXCEPTION '999 post-check: cashier_return_sale is missing after this migration';
  END IF;
  IF NOT (md5(v_src) = 'd5f5a9abe587dbba8a10fc1816d8b4dd' AND length(v_src) = 16855) THEN
    RAISE EXCEPTION '%', '999 post-check: cashier_return_sale is not the body this file installs (md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>') || ')';
  END IF;
  -- THESE TWO SHAPE CHECKS READ THE BODY SELECTED ABOVE, AND NOTHING MAY RE-SELECT BEFORE THEY RUN.
  -- The first cut of this block put the second function's assertion here, which overwrote v_src, so
  -- these measured the 582-character trigger instead of the 16855-character return path and the
  -- post-check failed on a body it had already proved correct. A check that measures the wrong
  -- object is not a weaker check: its result means nothing, in either direction.
  -- The md5 above is the proof that the installed text is this file's text. It cannot prove the
  -- text is CORRECT: a repin made without reading the body makes the md5 agree with a wrong body,
  -- which is exactly what happened to 984's chain earlier - four hashes walked, none read. Each
  -- check below names one past defect by name so that it cannot be deleted as "already covered by
  -- the md5" without deleting the name of the bug it guards.
  -- GUARDS 984's 3dp defect: the restore must be the truncated cumulative target. Without trunc the
  -- target carries the scale of sum(numeric(12,3)) and the restore's ::int cast raises 22P02 on "3.000".
  IF NOT (position('v_target := trunc(v_applied * (v_cprev + v_qty) / v_q)' IN v_src) > 0) THEN
    RAISE EXCEPTION '%', '999 post-check: the restore is not the truncated cumulative target - measured cashier_return_sale md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>');
  END IF;
  -- GUARDS 856's original arithmetic: two independently rounded terms. It overstates the shelf
  -- (round puts a half unit back as a whole one) and it subtracts a restore it only assumed had
  -- happened, so a clamped restore leaves the shelf short forever. This absence check is the one
  -- that names the regression rather than describing the code.
  IF NOT (position('round(v_applied * (v_cprev + v_qty) / v_q, 0)' IN v_src) = 0) THEN
    RAISE EXCEPTION '%', '999 post-check: the body still carries the per-step rounding this file replaces - measured md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>');
  END IF;
  -- GUARDS the same 856 defect from the other side: the restore must be reconciled against what
  -- pos_return_lines already records, not against a re-derivation of it. A body that computes the
  -- restore without reading the ledger drifts from it by one truncation per partial return.
  IF NOT (position('sum(rl.stock_restored)' IN v_src) > 0) THEN
    RAISE EXCEPTION '%', '999 post-check: the restore does not read what is already back on the shelf - measured md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>');
  END IF;
  -- GUARDS the outcome this file exists for. These are the only checks in this block
  -- that are false of the body 985 installs: 985 already carries the trunc, already
  -- lacks the per-step rounding, and already reads the ledger, so a body without the
  -- zero-value outcome would pass every check above and fail these two. That is the
  -- difference between a pin and a postcheck. Two statements rather than one AND:
  -- each names one defect, and a combined condition cannot say which one went missing.
  IF NOT (position('ZERO_VALUE_LINE' IN v_src) > 0) THEN
    RAISE EXCEPTION '%', '999 post-check: the body does not refuse a zero-value line by name - measured cashier_return_sale md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>');
  END IF;
  IF NOT (position('ZERO_VALUE_NOT_ZERO' IN v_src) > 0) THEN
    RAISE EXCEPTION '%', '999 post-check: the body does not refuse a zero-value flag on a line that carries money - measured md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>');
  END IF;
  -- THIS FILE INSTALLS TWO BODIES, SO IT VERIFIES TWO, and the second is asserted LAST because it
  -- re-selects v_src. The block-void trigger is not decoration: it stops reading the money and asks
  -- whether a live return exists, because a goods-only return followed by a void would otherwise put
  -- the goods back twice. A post-check that asserts only the body it was written for reports success
  -- on the one it did not look at.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pos_block_void_returned()');
  IF NOT (v_src IS NOT NULL) THEN
    RAISE EXCEPTION '999 post-check: _pos_block_void_returned is missing after this migration';
  END IF;
  IF NOT (md5(v_src) = '55c3d19468dbc191658bcb7f8aa98745' AND length(v_src) = 582) THEN
    RAISE EXCEPTION '%', '999 post-check: _pos_block_void_returned is not the body this file installs (md5 '
      || coalesce(md5(v_src), '<null>') || ', length ' || coalesce(length(v_src)::text, '<null>') || ')';
  END IF;
END
$postcheck$;
