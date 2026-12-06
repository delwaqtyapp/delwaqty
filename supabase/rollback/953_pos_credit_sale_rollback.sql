-- Rollback for 953: the till goes back to refusing credit, the commission goes back
-- to three states, and the two functions 953 widened go back to their 945 / 442 / 856
-- bodies verbatim.
--
-- WHAT IT DOES WITH DEFERRED COMMISSIONS, and why it is not a refusal any more:
--
--   * Deferred and UNCOLLECTED - the rollback voids it (status 'reversed'), logging
--     every id and amount in a NOTICE. Those rows are 953's own effect, undoing them
--     is what a rollback is for, and a guard that refused here would make the
--     migration permanent: with no in-app collection path, a single credit sale
--     would lock 953 on the database until somebody hand-edited money rows at the
--     worst possible moment.
--   * Deferred and COLLECTED - it REFUSES, naming the sales and the amounts. Money has
--     moved; a machine must not decide what that means. "Collected" is deliberately
--     conservative: any payment row on that customer's account counts, because
--     allocating a payment to a sale is a human judgement this rollback will not make.
--
-- The debt rows themselves are left alone. Rolling back a feature does not erase a
-- debt a customer actually owes; it stops the app from being able to collect it, and
-- the NOTICE says so.
--
-- ORDER: the nine-argument sale is restored BEFORE the ten-argument one is dropped,
-- so the sale path is never without a function. Every step leaves a working state, so
-- a rollback that stops halfway - psql commits per statement - stops somewhere safe.
-- No top-level BEGIN/COMMIT (tool/check_rollback_file.py refuses it, and the applier
-- commits per statement anyway).
--
DO $guard$
DECLARE
  v_src text;
  v_collected int;
  v_list text;
  v_voided int;
  r record;
BEGIN
  -- RAISE, never ASSERT: plpgsql.check_asserts is a session setting, so an
  -- ASSERT-based guard can be switched off by the applier. A rollback whose safety
  -- depends on a setting is not safe.
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF v_src IS NULL OR md5(v_src) <> '262be16548b98f99253a21382a02c76d' THEN
    RAISE EXCEPTION '953 rollback: pos_create_sale is not the 953 body, so this is not the state 953 leaves behind';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)'))) <> '319578e31f06001d2b74e3f938afc427' THEN
    RAISE EXCEPTION '953 rollback: _pos_void_core is not the 953 body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)'))) <> 'de700b9f07e8b513bbd92b14153acc9c' THEN
    RAISE EXCEPTION '953 rollback: _pos_return_commission is not the 953 body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'))) <> 'eebdc8983917c1d7e048d8fa0e2b81bf' THEN
    RAISE EXCEPTION '953 rollback: platform_commission_summary is not the 953 body';
  END IF;

  -- Collected deferred commission: refuse. Any payment on that customer's account
  -- counts, because allocating a payment to a sale is a human decision.
  SELECT count(*), string_agg(format('%s (sale %s, %s EGP)', pc.id, pc.reference_id, pc.commission_amount), ', ')
    INTO v_collected, v_list
    FROM public.platform_commissions pc
    JOIN public.pos_sales s ON s.id = pc.reference_id
   WHERE pc.status = 'deferred' AND pc.reference_type = 'pos_sale'
     AND EXISTS (SELECT 1 FROM public.pos_debt_ledger pay
                  WHERE pay.merchant_id = s.merchant_id
                    AND pay.customer_id = s.customer_id
                    AND pay.kind = 'payment');
  IF v_collected > 0 THEN
    RAISE EXCEPTION '953 rollback refused: % deferred commission(s) belong to customers who have paid something, so money has moved: %. Settle or reverse these by hand, then roll back.', v_collected, v_list;
  END IF;

  -- Uncollected: void them, and say exactly what was voided.
  v_voided := 0;
  FOR r IN SELECT pc.id, pc.reference_id, pc.commission_amount
             FROM public.platform_commissions pc
            WHERE pc.status = 'deferred' AND pc.reference_type = 'pos_sale'
            ORDER BY pc.created_at LOOP
    RAISE NOTICE '953 rollback: voiding uncollected deferred commission % on sale % (% EGP)', r.id, r.reference_id, r.commission_amount;
    v_voided := v_voided + 1;
  END LOOP;
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE status = 'deferred' AND reference_type = 'pos_sale';
  IF v_voided > 0 THEN
    RAISE NOTICE '953 rollback: % uncollected deferred commission(s) voided. The debt rows themselves are left in place: a customer still owes what they owe, and after this rollback the app can no longer collect it.', v_voided;
  END IF;
END
$guard$;

-- 1. the commission state goes back to three values
ALTER TABLE public.platform_commissions
  DROP CONSTRAINT IF EXISTS platform_commissions_status_check;
ALTER TABLE public.platform_commissions
  ADD CONSTRAINT platform_commissions_status_check
  CHECK (status = ANY (ARRAY['computed'::text, 'settled'::text, 'reversed'::text]));

-- 2. the sale goes back to nine arguments
-- 953: the nine-argument body goes back FIRST and the ten-argument signature is
-- dropped after it. The other order leaves a window with no sale function at all.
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
  -- before any pricing or stock write. This is 400's #96 lock, restored: 424b
  -- carried 400's body to prod with the lock and its sub-block deliberately
  -- left out, and every rewrite since (692, 693) was built from that prod body,
  -- so the lock has not been in this function anywhere.
  --
  -- The expression is 400's own, character for character:
  -- hashtext(merchant::text || ':' || key). It matters that it is not a
  -- namespaced variant: 395, 403, 415 and 440 all use single-argument hashtext
  -- here, and matching 400 means a caller still running an older body
  -- serialises on the same key during a rollout. A different key space would
  -- let the old and the new body race each other on the same key, which is the
  -- one thing this lock exists to prevent.
  --
  -- A hashtext collision cannot hand back another merchant's sale: the replay
  -- lookup is scoped by merchant and key. The cost of a collision is
  -- serialisation, not correctness. The wider risk is the shared 32-bit space
  -- with 395, 403, 415, 428, 430 and 440 - two features taking their locks in
  -- opposite order is where a deadlock would come from, which is another reason
  -- to take the same lock everyone else takes rather than a private one.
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
    -- serialise them: a second till on a second device can race the first by a
    -- few milliseconds before either has committed anything.
    --
    -- The exception unwinds this function's block, so PostgreSQL has already
    -- rolled back this call's stock decrements and its own insert: a losing
    -- call leaves nothing behind. If the winner's row is visible, answer with
    -- it - a retry that lost a race should get the sale it asked for, not
    -- 23505. If it is not visible, this was some other unique conflict and it
    -- is re-raised unchanged rather than swallowed.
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
$body$;

REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM PUBLIC;
DO $rev$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM anon';
  END IF;
END
$rev$;
GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO authenticated;

-- and only now the ten-argument signature goes. Restored first, dropped second:
-- the sale path is never without a function, which matters because psql commits
-- each statement and a rollback can stop between any two of them.
DROP FUNCTION IF EXISTS public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid);

-- 3. the void reverses only 'computed' again
CREATE OR REPLACE FUNCTION public._pos_void_core(p_sale_id uuid, p_reason text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.pos_sales%ROWTYPE;
  v_move record;
  v_line jsonb;
BEGIN
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'sale not found';
  END IF;
  IF v_sale.voided_at IS NOT NULL OR v_sale.status = 'voided' THEN
    RAISE EXCEPTION 'sale already voided';
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(v_sale.staff_id::text, 442002));
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    -- Staff sale: the sale's OWN moves are authoritative (#251/S3).
    -- Untracked lines decremented nothing and recorded no move, so
    -- nothing is restored for them -- their stamped stock_applied is 0.
    FOR v_move IN
      SELECT m.product_id, -sum(m.qty) AS restore_qty
        FROM public.pos_stock_moves m
       WHERE m.sale_id = p_sale_id AND m.kind = 'sale' AND m.product_id IS NOT NULL
       GROUP BY m.product_id
    LOOP
      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, kind, qty, note, created_by, sale_id)
      VALUES
        (v_sale.merchant_id, v_move.product_id, 'void_restore',
         v_move.restore_qty, 'void ' || p_sale_id, p_actor, p_sale_id);
    END LOOP;
  ELSE
    -- Genuinely legacy sale (staff_id NULL, 365 semantics): restore the
    -- line's stamped stock_applied (clamped) decrement, merchant-scoped,
    -- tracked stock only.
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_sale.items) LOOP
      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;
    END LOOP;
  END IF;
  -- Reverse the still-open platform commission posting, if any.
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE reference_type = 'pos_sale'
     AND reference_id = v_sale.id
     AND status = 'computed';
  -- Reverse deferred charges with explicit reversal rows (idempotent).
  INSERT INTO public.pos_debt_ledger
    (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
  SELECT d.merchant_id, d.customer_id, d.sale_id,
         md5('void-reversal:' || d.id::text)::uuid,
         'reversal', d.amount, 'عكس مديونية لإلغاء العملية', p_actor
    FROM public.pos_debt_ledger d
   WHERE d.sale_id = p_sale_id AND d.kind = 'charge'
     AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                      WHERE r.sale_id = d.sale_id AND r.kind = 'reversal')
  ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  UPDATE public.pos_sales
     SET voided_at = now(), voided_by = p_actor,
         void_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
         status = 'voided', updated_at = now()
   WHERE id = v_sale.id;
  RETURN jsonb_build_object('id', p_sale_id, 'voided', true);
END;
$function$;

-- 4. the commission summary loses the deferred bucket
CREATE OR REPLACE FUNCTION public.platform_commission_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_member_id uuid;
  v_has_revenue boolean;
  v_now timestamptz := now();
  v_from timestamptz := COALESCE(p_from, '1970-01-01'::timestamptz);
  v_to   timestamptz := COALESCE(p_to, v_now);
  v_regions uuid[];
BEGIN
  v_member_id := auth.uid();
  IF v_member_id IS NULL OR NOT has_permission('MEMBER_VIEW') THEN
    RETURN NULL;
  END IF;
  v_has_revenue := has_permission('PLATFORM_REVENUE');
  IF NOT v_has_revenue THEN
    RETURN jsonb_build_object('error', 'insufficient_permissions');
  END IF;
  v_regions := public._kpi_effective_regions(NULL);

  RETURN jsonb_build_object(
    'total_commission',     (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'fulfilled_commission', (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'settled' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'pending_commission',   (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'computed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'commission_by_rate', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('rate', pc.commission_rate, 'amount', pc.commission_amount)), '[]'::jsonb)
      FROM platform_commissions pc WHERE pc.created_at >= v_from AND pc.created_at <= v_to
        AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))
    ),
    -- Platform commission rules are global config, not counters.
    'active_rules', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'entity_type', entity_type, 'entity_key', entity_key, 'rate', rate, 'currency', currency
      )), '[]'::jsonb)
      FROM commission_rules WHERE is_active = true
    ),
    'date_from', v_from,
    'date_to',   v_to
  );
END;
$function$;

-- 5. the partial return computes 'computed' again
CREATE OR REPLACE FUNCTION public._pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric)
 RETURNS text
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pc public.platform_commissions%ROWTYPE;
  v_g numeric;
  v_c numeric;
BEGIN
  SELECT * INTO v_pc FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'none'; END IF;
  IF v_pc.status = 'settled' THEN RETURN 'settled'; END IF;
  -- a row reversed for another reason (not by a full return of this sale) is not ours to touch
  IF v_pc.status = 'reversed' AND NOT (p_returned_before >= p_total AND p_total > 0) THEN RETURN 'reversed'; END IF;
  v_g := GREATEST(p_total - p_returned_after, 0);
  v_c := public.calculate_commission(v_g, v_pc.commission_rate);
  UPDATE public.platform_commissions
     SET gross_amount = v_g,
         commission_amount = v_c,
         net_amount = v_g - v_c,
         status = CASE WHEN p_returned_after >= p_total THEN 'reversed' ELSE 'computed' END
   WHERE id = v_pc.id;
  RETURN CASE WHEN p_returned_after >= p_total THEN 'reversed' ELSE 'computed' END;
END;
$function$;

-- 6. the sale stops recording its customer
--
-- Dropped without refusing, because nothing is lost: pos_debt_ledger already carries
-- both sale_id and customer_id on every charge and reversal, so the link between a
-- credit sale and its debt survives the column. A refusal here would have made the
-- rollback unrunnable on exactly the database it is for - any shop that ever sold on
-- credit has a sale with a customer on it.
DO $col$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='pos_sales' AND column_name='customer_id') THEN
    RAISE NOTICE '953 rollback: dropping pos_sales.customer_id; the sale-to-customer link stays in pos_debt_ledger (sale_id + customer_id)';
    DROP INDEX IF EXISTS public.ix953_pos_sales_customer_id;
    ALTER TABLE public.pos_sales DROP CONSTRAINT IF EXISTS pos_sales_customer_id_fkey;
    ALTER TABLE public.pos_sales DROP COLUMN IF EXISTS customer_id;
    -- and the pin goes back with the column: dropping customer_id changes the same
    -- hash that adding it did, so leaving the 953 pin behind would drift 471's check
    -- in the other direction.
    IF to_regclass('public.cashier_policy_pins') IS NOT NULL
       AND to_regprocedure('public._cashier_policy_set_md5(text)') IS NOT NULL THEN
      INSERT INTO public.cashier_policy_pins(table_name, pin)
      SELECT 'pos_sales', public._cashier_policy_set_md5('pos_sales')
      ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
    END IF;
  END IF;
END
$col$;

DO $post$
DECLARE
  v_src text;
BEGIN
  -- RAISE, not ASSERT, for the same reason as the guard: a postcheck that a session
  -- setting can disable proves nothing about what came back.
  IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '953 rollback: the ten-argument pos_create_sale is still installed';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'));
  IF v_src IS NULL OR md5(v_src) <> 'ffef6bf2063d073e09680c9252699930' THEN
    RAISE EXCEPTION '953 rollback: the restored sale body is not 945''s';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)'))) <> 'ff0ca9cb7f3fbde427116313569082b5' THEN
    RAISE EXCEPTION '953 rollback: the restored void body is not 442''s';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)'))) <> '0a7a2fc55230ff4e663e6af23d1f11d3' THEN
    RAISE EXCEPTION '953 rollback: the restored return-commission body is not 856''s';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'platform_commissions_status_check'
                AND conrelid = 'public.platform_commissions'::regclass
                AND pg_get_constraintdef(oid) LIKE '%deferred%') THEN
    RAISE EXCEPTION '953 rollback: the status check still allows deferred';
  END IF;
  IF EXISTS (SELECT 1 FROM public.platform_commissions WHERE status = 'deferred') THEN
    RAISE EXCEPTION '953 rollback: deferred commission rows survived the rollback, and the three-state check cannot hold them';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'))) <> 'cdad82bc7c985642742b7c6f538315e4' THEN
    RAISE EXCEPTION '953 rollback: the restored commission summary is not 488''s body';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='pos_sales' AND column_name='customer_id') THEN
    RAISE EXCEPTION '953 rollback: pos_sales.customer_id is still there';
  END IF;
END
$post$;
