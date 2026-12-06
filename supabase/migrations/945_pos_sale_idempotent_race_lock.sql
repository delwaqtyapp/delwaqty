-- 945: pos_create_sale is idempotent under concurrency.
--
-- The defect, proven from the tree and not from a theory: the replay lookup in
-- 693 (lines 126-141) is a plain SELECT with no lock, the insert has no
-- ON CONFLICT and the function has no unique_violation handler, and the unique
-- index pos_sales_merchant_idempotency_uq (400, backported in 424b) is real. So
-- under Read Committed a second call with the same key cannot see the first
-- call's uncommitted sale, blocks on the index at the insert, and when the
-- first commits it gets 23505 and raises. That is not a rare interleaving: it
-- is exactly the case idempotency exists for - a till retrying after a dropped
-- connection while the first attempt is still in flight - and today that retry
-- gets an error instead of the sale it already made.
--
-- Where it came from, so it does not come back: 400 (staging) HAD the fix -
-- pg_advisory_xact_lock over merchant and key before the replay lookup, plus a
-- sub-block so the loser's stock decrements roll back. 424b, which carried
-- 400's body to prod, says in its own header that "staging's #96 advisory lock
-- + sub-block restructure" was "deliberately NOT backported". Prod therefore
-- never had the lock, and 692 and 693 rewrote the function from the prod body,
-- which is why master has the lookup, the index, and nothing between them.
-- The lesson 424b records the hard way: the lock and its rollback half are one
-- change and they land together, or a rewrite silently drops both.
--
-- The fix, in two parts that belong to each other:
--   1. pg_advisory_xact_lock(hashtext(merchant || ':' || key)) before the
--      replay lookup, only when the key is not null. Same shape as 395's order
--      lock. The loser waits, and when the winner commits its lookup sees the
--      committed row and replays.
--   2. 400's sub-block: validation, pricing, stock, the insert and the
--      commission in one block whose unique_violation handler re-reads and
--      returns the committed sale, and re-raises anything that is not that
--      sale. The sub-block rollback is what makes a losing call leave no stock
--      decrement behind, which the lock alone does not prove.
--
-- Not touched: the signature, the ACLs, the transfer-reference rule, the cash
-- rounding, the commission posting, the return shape. Everything in the body
-- other than the lock, the BEGIN/END and the handler is byte-identical to what
-- 693 installed, which is why the diff is two changes and not a rewrite.
--
-- Rollback: supabase/rollback/945_pos_sale_idempotent_race_lock_rollback.sql
-- restores the 693 body verbatim and proves it by md5 (prosrc
-- b5e4ff8cda076856a917012b48397bfd). It drops the lock and the handler together, so a rollback
-- cannot leave a handler without a lock or a lock without its rollback half.
--
-- Idempotent. No top-level BEGIN/COMMIT. Depends on 400 (the index), 693 (the
-- body this replaces) and 395 (the lock shape).

DO $pre$
DECLARE
  v_oid oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)');
  v_src text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '945 precondition: pos_create_sale (9-arg) is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) = '7bb19ca786a3e6298eee892a51dfeeec' THEN
    RAISE NOTICE '945: pos_create_sale already carries the 945 body';
  ELSIF md5(v_src) <> 'b5e4ff8cda076856a917012b48397bfd' THEN
    RAISE EXCEPTION '945 precondition: pos_create_sale body md5 % is neither the 693 body (b5e4ff8cda076856a917012b48397bfd) nor the 945 body; review by hand', md5(v_src);
  END IF;
  -- The fix is worthless without the index it is protecting: the lock
  -- serializes callers, the index is what makes the key unique in the first
  -- place.
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'pos_sales_merchant_idempotency_uq') THEN
    RAISE EXCEPTION '945 precondition: pos_sales_merchant_idempotency_uq is missing';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_cash_tendered numeric DEFAULT NULL, p_transfer_ref text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_qty int;
  v_subtotal numeric := 0;
  v_total numeric;
  v_discount numeric := 0;
  v_lines jsonb := '[]'::jsonb;
  v_line jsonb;
  v_sale_id uuid;
  v_existing uuid;
  v_rate numeric;
  v_commission numeric;
  v_touched int;
  v_tendered numeric := NULL;
  v_change numeric := NULL;
  v_ref text := NULL;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_payment_method NOT IN ('cash', 'instapay', 'vodafone_cash') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_METHOD';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_YOUR_STORE';
  END IF;

  -- 690: a suspended merchant must not sell. Both switches are consulted
  -- because the sanction path only flips users.account_status.
  IF v_merchant.status IN ('suspended', 'rejected') THEN
    RAISE EXCEPTION 'MERCHANT_SUSPENDED';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.users u
     WHERE u.id = v_merchant.owner_user_id
       AND u.account_status IN ('suspended', 'banned', 'deactivated')
  ) THEN
    RAISE EXCEPTION 'MERCHANT_ACCOUNT_SUSPENDED';
  END IF;

  -- 691: the mobile till is a paid cashier (same rule as the Windows POS
  -- StartupGate). A shop with no eligible license must not sell from the
  -- phone. _cashier_entitlement_ok (471/612) is the single eligibility
  -- predicate: issued/active inside expiry+grace, expired-but-inside-
  -- grace, or lifetime (NULL expiry).
  IF NOT public._cashier_entitlement_ok(p_merchant_id) THEN
    RAISE EXCEPTION 'CASHIER_LICENSE_REQUIRED';
  END IF;

  -- 945: serialize same-key sales per store BEFORE the replay lookup and
  -- before any pricing or stock write. This is 400's #96 lock; 424b carried
  -- 400's body to prod with the lock and its sub-block deliberately left out,
  -- and every rewrite since (692, 693) was built from that prod body, so the
  -- lock has not been in this function anywhere. Same shape as the lock 395
  -- takes for orders: hashtext over the tenant and the key, held to the end of
  -- the transaction, and only when there is a key, so the keyless path pays
  -- nothing and takes no lock.
  IF p_idempotency_key IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(
      hashtext(p_merchant_id::text || ':' || p_idempotency_key));
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_existing FROM public.pos_sales
      WHERE idempotency_key = p_idempotency_key
        AND merchant_id = p_merchant_id;
    IF FOUND THEN
      -- F3: a replay returns what was recorded, including the reference,
      -- so the caller sees the same sale it recorded. Idempotency stays
      -- pure: a replay must not re-validate an already-recorded sale.
      RETURN (
        SELECT jsonb_build_object(
          'ok', true, 'sale_id', s.id, 'idempotent', true,
          'subtotal', s.subtotal, 'discount', s.discount,
          'total', s.total_amount, 'items', s.items,
          'transfer_ref', s.transfer_ref)
        FROM public.pos_sales s WHERE s.id = v_existing);
    END IF;
  END IF;

  -- 945: cart validation, pricing, stock decrements, the sale insert and the
  -- commission live in ONE sub-block, so that the residual branch below rolls
  -- all of them back together. The lines inside keep their original
  -- indentation on purpose: re-indenting 200 lines of a money function would
  -- hide the two changes this migration makes.
  BEGIN

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;

  -- Price every line from the live products table; stock-check and decrement
  -- atomically so two tills cannot sell the same last unit.
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    v_qty := COALESCE((v_item->>'qty')::int, 0);
    IF v_qty <= 0 THEN
      RAISE EXCEPTION 'INVALID_QTY';
    END IF;
    -- #21: same shared pricing as the order flow (modifiers priced and
    -- group-validated when the till sends modifier_option_ids).
    v_line := public._price_order_line(
      p_merchant_id,
      jsonb_build_object(
        'product_id', v_item->>'product_id',
        'quantity', v_qty,
        'modifier_option_ids', COALESCE(v_item->'modifier_option_ids', '[]'::jsonb)),
      true);
    v_subtotal := v_subtotal + (v_line->>'total_price')::numeric;
    v_lines := v_lines || jsonb_build_object(
      'product_id', v_line->>'product_id',
      'name', v_line->>'name',
      'name_ar', v_line->>'name_ar',
      'qty', v_qty,
      'unit_price', (v_line->>'unit_price')::numeric,
      'line_total', (v_line->>'total_price')::numeric,
      'modifiers', v_line->'modifiers'
    );
  END LOOP;

  v_discount := LEAST(GREATEST(COALESCE(p_discount, 0), 0), v_subtotal);
  v_total := v_subtotal - v_discount;

  -- 693: a transfer sale needs its reference. InstaPay / Vodafone Cash
  -- payments with no reference cannot be matched to any real transfer,
  -- so a cashier could close a sale the owner can never verify.
  -- F1 (REVISED, security review): the reference is MANDATORY for
  -- transfer methods. NULL, empty, or whitespace-only is refused
  -- (BAD_TRANSFER_REFERENCE) - the old draft only checked when a
  -- reference was supplied, so a transfer with no reference at all
  -- sailed through. Non-transfer methods need no reference.
  -- F2: btrim with one argument strips spaces only, so a reference of
  -- tabs/newlines would have passed. Trim spaces, tabs, newlines and
  -- carriage returns, and use the trimmed value for BOTH the length
  -- check and the stored value.
  IF p_payment_method IN ('instapay', 'vodafone_cash') THEN
    v_ref := btrim(p_transfer_ref, E' \t\n\r');
    IF v_ref IS NULL OR length(v_ref) < 6 OR length(v_ref) > 64 THEN
      RAISE EXCEPTION 'BAD_TRANSFER_REFERENCE';
    END IF;
  END IF;

  -- 692: cash handed over. When the till sends what the customer paid, the
  -- server is the one that says whether it covers the bill and how much
  -- change is due, so the paper and the drawer agree.
  IF p_payment_method = 'cash' AND p_cash_tendered IS NOT NULL THEN
    IF p_cash_tendered < v_total THEN
      RAISE EXCEPTION 'CASH_TENDERED_SHORT';
    END IF;
    v_tendered := p_cash_tendered;
    v_change := p_cash_tendered - v_total;
  END IF;

  INSERT INTO public.pos_sales
    (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, customer_name, notes, idempotency_key,
     cash_tendered, cash_change, transfer_ref)
  VALUES
    (p_merchant_id, v_uid, v_lines, v_subtotal, v_discount, v_total,
     p_payment_method, NULLIF(btrim(COALESCE(p_customer_name, '')), ''),
     p_notes, p_idempotency_key, v_tendered, v_change, v_ref)
  RETURNING id INTO v_sale_id;

  -- Same commission posting as orders/bookings: merchant owes the platform
  -- its rate on the walk-in gross, once.
  v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
  END IF;
  IF v_rate > 0 THEN
    v_commission := public.calculate_commission(v_total, v_rate);
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES (v_merchant.owner_user_id, 'pos_sale', v_sale_id, v_total, v_rate,
            v_commission, v_total - v_commission, 'EGP', 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'sale_id', v_sale_id,
    'subtotal', v_subtotal,
    'discount', v_discount,
    'total', v_total,
    'cash_tendered', v_tendered,
    'cash_change', v_change,
    'transfer_ref', v_ref,
    'items', v_lines
  );
  EXCEPTION WHEN unique_violation THEN
    -- 945: the residual. With the lock above, two same-key callers cannot both
    -- reach the insert, so this branch is reachable only when the lock did not
    -- serialise them: hashtext collisions are harmless (they over-serialize,
    -- never under-serialize), but a caller whose key differs by case or
    -- whitespace is a DIFFERENT key and therefore a different sale, and a
    -- second till on a second device can race the first by a few milliseconds
    -- before either has committed anything.
    --
    -- The sub-block has already rolled back this call's stock decrements and
    -- its own insert, so a losing call leaves nothing behind. If the winner's
    -- row is visible, answer with it: a retry that lost a race should get the
    -- sale it asked for, not 23505. If it is not visible, this was some other
    -- unique conflict and it is re-raised unchanged rather than swallowed.
    IF p_idempotency_key IS NOT NULL THEN
      SELECT id INTO v_existing FROM public.pos_sales
        WHERE idempotency_key = p_idempotency_key
          AND merchant_id = p_merchant_id;
      IF v_existing IS NOT NULL THEN
        RETURN (
          SELECT jsonb_build_object(
            'ok', true, 'sale_id', s.id, 'idempotent', true,
            'subtotal', s.subtotal, 'discount', s.discount,
            'total', s.total_amount, 'items', s.items,
            'transfer_ref', s.transfer_ref)
          FROM public.pos_sales s WHERE s.id = v_existing);
      END IF;
    END IF;
    RAISE;
  END;
END;
$body$;

DO $post$
DECLARE
  v_oid oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)');
  v_src text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '945 postcheck: pos_create_sale (9-arg) is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) <> '7bb19ca786a3e6298eee892a51dfeeec' THEN
    RAISE EXCEPTION '945 postcheck: installed body md5 % is not the reviewed body 7bb19ca786a3e6298eee892a51dfeeec', md5(v_src);
  END IF;
  -- The lock must be BEFORE the replay lookup, not merely present: a lock
  -- taken after the lookup is the defect this migration exists to fix.
  IF position('pg_advisory_xact_lock' in v_src) = 0 THEN
    RAISE EXCEPTION '945 postcheck: the advisory lock did not land';
  END IF;
  IF position('pg_advisory_xact_lock' in v_src) > position('SELECT id INTO v_existing' in v_src) THEN
    RAISE EXCEPTION '945 postcheck: the advisory lock sits after the replay lookup';
  END IF;
  IF position('EXCEPTION WHEN unique_violation' in v_src) = 0 THEN
    RAISE EXCEPTION '945 postcheck: the unique_violation handler did not land';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR NOT has_function_privilege('service_role', v_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '945 postcheck: pos_create_sale ACL changed';
  END IF;
END
$post$;
