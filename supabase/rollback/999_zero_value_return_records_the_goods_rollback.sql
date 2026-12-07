-- Rollback for 999: the return function goes back to 985's body and the sign check back to
-- strict.
--
-- A rollback pins the body the migration installs and the body it restores, and BOTH FUNCTIONS
-- this migration rewrites are pinned on both sides. cashier_return_sale: the guard holds the 999
-- body (md5 d5f5a9abe587dbba8a10fc1816d8b4dd, length 16855) and restores 985's
-- (md5 c6db9ecff86527ec71b51080ede0399d, length 14113), which is what 999 replaced - 984's truncated
-- cumulative restore, 985's credit fix and the derived-shelf undo. It is NOT 856's text: earlier cuts
-- of this file restored 1730a88e / 10936, a body nobody installs any more, which would have left the
-- returns path back at the per-step rounding and silently reverted the fixes.
-- _pos_block_void_returned: the guard holds the body 999 installs
-- (md5 55c3d19468dbc191658bcb7f8aa98745, length 582) and restores 984's (c0790825c19b7008bf3abc6bb9783c20).
-- The earlier cut of this file pinned only the restored side of the second function, so a 999 whose
-- block-void body had moved would still have rolled back cleanly and reported success.
--
-- It REFUSES while a money-zero return exists. The strict check cannot represent one, and those
-- rows are goods history - the quantity they consumed and the stock they put back. Undo or export
-- them by hand first, then roll back. Normal returns are untouched: 984's own rollback is the one
-- that removes returns entirely, and this one leaves the feature working exactly as 984 left it.
--
-- No top-level BEGIN/COMMIT.
--

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = 'd5f5a9abe587dbba8a10fc1816d8b4dd' AND length(v_src) = 16855,
    '999 rollback: cashier_return_sale is not the 999 body';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pos_block_void_returned()');
  ASSERT v_src IS NOT NULL AND md5(v_src) = '55c3d19468dbc191658bcb7f8aa98745' AND length(v_src) = 582,
    '999 rollback: _pos_block_void_returned is not the 999 body';
  ASSERT to_regclass('public.pos_returns') IS NOT NULL, '999 rollback: pos_returns is missing';
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_returns
                      WHERE total_refund = 0 AND kind IN ('return', 'return_undo')),
    '999 rollback: a money-zero return exists; it is goods history and must be handled by hand first';
END
$guard$;

-- strict again, matched on the definition for the same reason the migration matches on it
DO $refund_sign$
DECLARE
  v_def text;
BEGIN
  -- 999 names this check, so the rollback can hold it by name - but it still has to prove it is
  -- the relaxed one before tightening it, and prove the tightening happened afterwards. The old
  -- matcher looked for 'total_refund >= 0', which PostgreSQL renders '>= (0)::numeric'.
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
     AND conname = 'pos_returns_refund_sign';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '999 rollback: pos_returns_refund_sign is missing, so this database is not the one 999 left behind; refusing to guess which check is the refund sign';
  END IF;
  IF v_def NOT LIKE '%total_refund >= (0)::numeric%' THEN
    RAISE EXCEPTION '999 rollback: pos_returns_refund_sign is not the relaxed check 999 installs (%); refusing to re-tighten a check this file did not loosen', v_def;
  END IF;

  ALTER TABLE public.pos_returns DROP CONSTRAINT pos_returns_refund_sign;
  ALTER TABLE public.pos_returns ADD CONSTRAINT pos_returns_refund_sign
    CHECK ((kind = 'return' AND total_refund > 0 AND undoes_return_id IS NULL)
        OR (kind = 'return_undo' AND total_refund < 0 AND undoes_return_id IS NOT NULL));

  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
                    AND conname = 'pos_returns_refund_sign'
                    AND pg_get_constraintdef(oid) LIKE '%total_refund > (0)::numeric%') THEN
    RAISE EXCEPTION '999 rollback: the strict refund sign check was not restored';
  END IF;
END
$refund_sign$;

CREATE OR REPLACE FUNCTION public._pos_block_void_returned() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF COALESCE((SELECT sum(r.total_refund) FROM public.pos_returns r WHERE r.sale_id = NEW.id), 0) > 0 THEN
    RAISE EXCEPTION 'SALE_HAS_RETURNS';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public._pos_block_void_returned() FROM PUBLIC, anon, authenticated;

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
  v_applied numeric; v_restore numeric; v_prod uuid; v_target numeric; v_restored numeric;
  v_plan jsonb := '[]'::jsonb; v_row jsonb;
  v_total numeric := 0;
  v_t numeric; v_rprev numeric; v_rnew numeric;
  v_cash_pay numeric := 0; v_def_pay numeric := 0; v_has_pay boolean;
  v_cash numeric := 0; v_def numeric := 0; v_other numeric;
  v_open_debt numeric := 0;
  v_cstat text; v_flag boolean := false; v_comm numeric; v_msg text; v_pc_rate numeric;
  v_remaining jsonb;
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
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'sale_id', v_ex.sale_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash,
      'refund_debt', v_ex.refund_debt, 'refund_other', v_ex.refund_other);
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
       OR COALESCE(v_el->>'qty', '') !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$' THEN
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
    v_prod := NULLIF(v_item->>'product_id', '')::uuid;
    v_applied := COALESCE(NULLIF(v_item->>'stock_applied', '')::numeric, v_q);
    -- THE CUMULATIVE TARGET, TRUNCATED ONCE, MINUS WHAT WAS ACTUALLY RESTORED (#1733).
    -- trunc, not round: a half unit must put NOTHING back rather than a whole one, because a
    -- shelf that overstates stock refuses a customer goods the app said were there.
    -- The old line rounded two terms independently:
    --   round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0)
    -- which measures the second step against a rounded ASSUMPTION about the first, not against
    -- what the database recorded. If an earlier step was clamped to 0 (the product row was not
    -- updated, so no movement was written) the assumption is wrong and the next step restores the
    -- difference a second time. Reading the recorded restore back makes the running total the
    -- subject of the arithmetic instead of a re-derivation of it, so it cannot drift from the
    -- ledger however many partial returns a line takes.
    -- 0 DECIMALS, NOT 3, is a separate and independent fix, and it is the ::int cast below that
    -- decides it: `->>` hands back text and text::int PARSES rather than rounds, so a scale-3
    -- numeric reads "3.000" and raises 22P02. At 0 decimals the text is "3" and parses.
    -- AND 0 DECIMALS ON THE TARGET IS NOT ENOUGH BY ITSELF. The restore is a DIFFERENCE, and
    -- v_restored is sum() over numeric(12,3), so it carries scale 3 even when it is zero. numeric
    -- subtraction takes the larger scale, 3 - 0.000 is 3.000, and GREATEST against 0 does not
    -- reset a scale. The difference is truncated where it is made, so the plan row carries an
    -- integer and the ::int below parses one. A numeric carries its scale through arithmetic:
    -- "integral" has to be true where the value is BUILT, not where it is cast.
    SELECT COALESCE(sum(rl.stock_restored), 0) INTO v_restored
      FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);
    v_restore := trunc(GREATEST(v_target - v_restored, 0));
    v_total := v_total + v_amt;
    v_plan := v_plan || jsonb_build_object('line_index', v_idx, 'name', v_item->>'name', 'qty', v_qty,
                                            'amount', v_amt, 'product_id', v_prod, 'restore', GREATEST(v_restore, 0));
  END LOOP;
  IF v_total <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE'); END IF;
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
        VALUES (p_merchant_id, (v_row->>'product_id')::uuid, 'return', v_restore, 'مرتجع رقم ' || v_num, v_uid, v_sale.id);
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

  v_cstat := public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew);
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
                'qty', x->'qty', 'amount', x->'amount')) FROM jsonb_array_elements(v_plan) x),
    'remaining', v_remaining, 'commission_flag', v_flag,
    'returned_total', v_rnew, 'sale_total', v_t);
END;
$function$;

-- Post-check: the bodies and the strict check are the ones 984 left, so 985's rollback still finds
-- the text it pins.
DO $post$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  ASSERT md5(v_src) = 'c6db9ecff86527ec71b51080ede0399d' AND length(v_src) = 14113,
    '999 rollback post: cashier_return_sale is not 984''s body';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pos_block_void_returned()');
  ASSERT md5(v_src) = 'c0790825c19b7008bf3abc6bb9783c20', '999 rollback post: _pos_block_void_returned is not 984''s';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.pos_returns'::regclass AND contype = 'c'
                    AND conname = 'pos_returns_refund_sign'
                    AND pg_get_constraintdef(oid) LIKE '%total_refund > (0)::numeric%'),
    '999 rollback post: the strict refund sign check is not back';
END
$post$;
