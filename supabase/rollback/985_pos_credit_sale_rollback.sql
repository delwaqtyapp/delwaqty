DO $rollback$
BEGIN
-- Rollback for 985: the till goes back to refusing credit, the commission goes back
-- to three states, and the two functions 985 widened go back to their 945 / 442 / 856
-- bodies verbatim.
--
-- WHY THE RETURN PATH COMES BACK AS 984's BODY: 984 is the migration that puts
-- cashier_return_sale back on a database that never got 856. Its body is 856's text except the
-- stock restore, which 984 truncates against the cumulative target and reconciles with
-- pos_return_lines.stock_restored, with the difference made integral where it is computed, and the
-- undo deriving the new target instead of mirroring the old increment - 69514320 / 13525. 985 widens
-- that body and this rollback restores it, so this file carries that body verbatim, not 856's, and
-- the pin below is 69514320. A pin that names a body nobody installs refuses on every database,
-- which is what earlier cuts of this file did when they pinned 1730a88e, then e77f0ce7, then
-- d98ce4e9, then 149a84a6.
--
-- WHAT IT DOES WITH DEFERRED COMMISSIONS, and why it is not a refusal any more:
--
--   * Deferred and UNCOLLECTED - the rollback voids it (status 'reversed'), logging
--     every id and amount in a NOTICE. Those rows are 985's own effect, undoing them
--     is what a rollback is for, and a guard that refused here would make the
--     migration permanent: with no in-app collection path, a single credit sale
--     would lock 985 on the database until somebody hand-edited money rows at the
--     worst possible moment.
--   * Deferred and COLLECTED - it REFUSES, naming the sales, the outstanding amount and
--     the payment rows that block it. Money has moved; a machine must not decide what that
--     means. "Collected" means a payment ALLOCATED TO THAT SALE (985's payment RPC
--     allocates per sale), not merely a payment somewhere on the customer's account: a
--     payment against another debt does not make this sale look collected.
--
-- The debt rows themselves are left alone. Rolling back a feature does not erase a
-- debt a customer actually owes; it stops the app from being able to collect it, and
-- the NOTICE says so.
--
-- WHAT IT STOPS AND WHAT IT DOES NOT: after this rollback the till can no longer SELL
-- on credit - pos_create_sale refuses 'deferred' and the status check has no fourth
-- value. It does NOT stop the Windows POS payment path: cashier_sync_push still carries
-- debt payments for a customer, so an existing debt can still be paid down while this
-- rollback is in place. That is deliberate (a debt that cannot be paid is worse than a
-- debt that cannot be created), but it is why "collected" is judged from the debt
-- ledger rather than from the commission row.
--
-- QUIESCENCE: the classification, the void and the narrowing happen inside ONE
-- transaction that takes ACCESS EXCLUSIVE on the three tables it reasons about, so no
-- sale or payment can slip in between the check and the constraint change. psql commits
-- per statement, which is why the destructive part is a single DO block rather than a
-- sequence of statements: a rollback that classified, then let a sale through, then
-- narrowed the constraint would fail at the narrow - or worse, succeed after voiding a
-- commission whose sale was still being written.
--
-- ORDER: the nine-argument sale is restored BEFORE the ten-argument one is dropped,
-- so the sale path is never without a function. Every step leaves a working state, so
-- a rollback that stops halfway - psql commits per statement - stops somewhere safe.
-- No top-level BEGIN/COMMIT (tool/check_rollback_file.py refuses it, and the applier
-- commits per statement anyway).
--
DECLARE
  v_src text;
  v_paid int;
  v_paid_list text;
  r record;
  v_voided int := 0;
BEGIN
  -- RAISE, never ASSERT: plpgsql.check_asserts is a session setting, so an
  -- ASSERT-based guard can be switched off by the applier.
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF v_src IS NULL OR md5(v_src) <> 'ec0a714ee15b87ae31db088bb2a5f100' THEN
    RAISE EXCEPTION '985 rollback: pos_create_sale is not the 985 body, so this is not the state 985 leaves behind';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)'))) <> '5d9080e5148a635e2c859d9ef54b385e' THEN
    RAISE EXCEPTION '985 rollback: _pos_void_core is not the 985 body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)'))) <> 'b3ca700fdc722fc1ed8b6bf336b0c5ad' THEN
    RAISE EXCEPTION '985 rollback: _pos_return_commission is not the 985 body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'))) <> '19e2a98634d5280064efd7266b7523df' THEN
    RAISE EXCEPTION '985 rollback: platform_commission_summary is not the 985 body';
  END IF;

  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'))) <> 'c6db9ecff86527ec71b51080ede0399d' THEN
    RAISE EXCEPTION '985 rollback: cashier_return_sale is not the 985 body';
  END IF;

  -- Nothing new can be sold on credit or paid while this runs.
  LOCK TABLE public.pos_sales, public.pos_debt_ledger,
             public.platform_commissions, public.pos_sale_payments
    IN ACCESS EXCLUSIVE MODE;

  -- Credit sales are found from the DEBT, not from the commission row: a shop whose
  -- commission rate is zero writes a debt charge and no commission at all, and those
  -- sales are exactly as real. The customer is read from pos_sales.pos_customer_id,
  -- which is where both the till and the Windows staff path put it.
  SELECT count(*),
         string_agg(format('sale %s, customer %s, %s EGP outstanding, blocked by payment(s) %s',
                           s.id, s.pos_customer_id, d.open_amt, p.pay_list), '; ')
    INTO v_paid, v_paid_list
    FROM public.pos_sales s
    JOIN LATERAL (
      SELECT COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END), 0) AS open_amt
        FROM public.pos_debt_ledger l WHERE l.sale_id = s.id
    ) d ON true
    -- name the payment that blocked the rollback: an operator told "you cannot roll
    -- back" with no way to find out why is being told to guess at money
    JOIN LATERAL (
      SELECT string_agg(format('%s on %s for %s EGP', pay.id, pay.created_at::date, pay.amount), ', ') AS pay_list
        FROM public.pos_debt_ledger pay
       WHERE pay.sale_id = s.id
         AND pay.kind = 'payment'
    ) p ON p.pay_list IS NOT NULL
   WHERE s.pos_customer_id IS NOT NULL
     -- a debt charge on the sale, so a cash sale that happens to carry a customer is
     -- not mistaken for credit, and a zero-rate credit sale (which writes a charge and
     -- no commission) is not missed;
     AND EXISTS (SELECT 1 FROM public.pos_debt_ledger ch
                  WHERE ch.sale_id = s.id AND ch.kind = 'charge')
     -- and a payment ALLOCATED TO THIS SALE, not merely one on the customer: 985's
     -- payment RPC allocates per sale, so this is exact, and a later payment on some
     -- other debt no longer makes this sale look collected.
     AND EXISTS (SELECT 1 FROM public.pos_debt_ledger pay
                  WHERE pay.sale_id = s.id AND pay.kind = 'payment');
  IF v_paid > 0 THEN
    RAISE EXCEPTION '985 rollback refused: % credit sale(s) have already been paid against, so money has moved: %. Settle or reverse these by hand, then roll back.', v_paid, v_paid_list;
  END IF;

  -- Uncollected: void the deferred commissions and say exactly what was voided. The
  -- count and the notices come from the same UPDATE, so the log cannot disagree with
  -- what happened.
  FOR r IN
    UPDATE public.platform_commissions pc
       SET status = 'reversed'
     WHERE pc.status = 'deferred' AND pc.reference_type = 'pos_sale'
    RETURNING pc.id, pc.reference_id, pc.commission_amount
  LOOP
    RAISE NOTICE '985 rollback: voiding uncollected deferred commission % on sale % (% EGP)', r.id, r.reference_id, r.commission_amount;
    v_voided := v_voided + 1;
  END LOOP;
  IF v_voided > 0 THEN
    RAISE NOTICE '985 rollback: % uncollected deferred commission(s) voided. Debt rows stay: a customer still owes what they owe, and cashier_sync_push can still take the payment.', v_voided;
  END IF;

  -- The constraint narrows in the same transaction as the classification, under the
  -- same lock, so a 'deferred' row cannot appear between the check and the change.
  EXECUTE 'ALTER TABLE public.platform_commissions DROP CONSTRAINT IF EXISTS platform_commissions_status_check';
  EXECUTE 'ALTER TABLE public.platform_commissions ADD CONSTRAINT platform_commissions_status_check CHECK (status = ANY (ARRAY[''computed''::text, ''settled''::text, ''reversed''::text]))';
  -- 958's comment goes back on with the constraint: recreating it drops the comment,
  -- and 958's test asserts the status vocabulary is documented.
  EXECUTE 'COMMENT ON CONSTRAINT platform_commissions_status_check ON public.platform_commissions IS '
       || quote_literal('Admits computed, settled and reversed since 000_baseline:346. App readers call settled "fulfilled" and computed "pending" (488:29-31, 958): a reader filtering on either of those two strings matches nothing and reports zero.');
END;

-- 1b. the debt payment RPC goes away
--
-- Dropped before the status check narrows, and its debt rows are left alone: the money
-- a customer paid is still paid. With the RPC gone, nothing in the app can record a new
-- payment; the Windows cashier_sync_push path is untouched (see the header).
-- Both signatures are dropped: the six-argument one never shipped, but a database that
-- ran an earlier draft of 985 has it, and leaving it behind would leave a payment path
-- that throws the method away.
EXECUTE $q$DROP FUNCTION IF EXISTS public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text, text)$q$;
EXECUTE $q$DROP FUNCTION IF EXISTS public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text)$q$;

-- 1c. the payment row stops recording how it was paid
--
-- The debt rows keep their amounts; only the instrument columns go, because they are
-- what 985 added. No data is lost that existed before 985: every row that predates it
-- has NULL in both.
-- Same order as the migration, for the same reason: the pins are checked before
-- this rollback drops anything. Dropping the columns makes pos_debt_ledger drift
-- on its own, so a drift check taken after the DROP cannot distinguish that from a
-- drift somebody else caused, and the re-pin below would bless it.
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(t, ', ') INTO v_drift FROM public.cashier_policy_pin_drift() t;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: the cashier policy pins had already drifted before this rollback ran (%), so re-pinning pos_debt_ledger here would bless a change this file did not make', v_drift;
  END IF;
END;

EXECUTE $q$ALTER TABLE public.pos_debt_ledger
  DROP CONSTRAINT IF EXISTS pos_debt_ledger_method_check,
  DROP COLUMN IF EXISTS method,
  DROP COLUMN IF EXISTS transfer_ref$q$;

-- and the 471 pin goes back to the pre-985 value. Re-taken, not remembered: dropping the
-- columns removes their lines from the hash, so the recomputed pin IS the old pin. The
-- guard refuses if any other table drifted, so this cannot quietly bless one.
DECLARE
  v_other text;
BEGIN
  SELECT string_agg(t, ', ') INTO v_other
    FROM public.cashier_policy_pin_drift() t WHERE t <> 'pos_debt_ledger';
  IF v_other IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: the policy pins drifted for %, which this rollback does not touch', v_other;
  END IF;
END;
EXECUTE $q$UPDATE public.cashier_policy_pins
   SET pin = public._cashier_policy_set_md5('pos_debt_ledger'), pinned_at = now()
 WHERE table_name = 'pos_debt_ledger'$q$;

-- 2. the sale goes back to nine arguments
-- 985: the nine-argument body goes back FIRST and the ten-argument signature is
-- dropped after it. The other order leaves a window with no sale function at all.
EXECUTE $fn1$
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
$fn1$;

EXECUTE $q$REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM PUBLIC$q$;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM anon';
  END IF;
END;
EXECUTE $q$GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO authenticated$q$;

-- and only now the ten-argument signature goes. Restored first, dropped second:
-- the sale path is never without a function, which matters because psql commits
-- each statement and a rollback can stop between any two of them.
EXECUTE $q$DROP FUNCTION IF EXISTS public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid)$q$;

-- 2b. the shared transfer-reference rule goes away with its callers
--
-- Both callers are gone by now (the ten-argument sale above, the payment RPC in 1b) and
-- the restored nine-argument sale carries 945's inline copy of the rule, so dropping it
-- here leaves no function pointing at nothing.
EXECUTE $q$DROP FUNCTION IF EXISTS public._pos_transfer_ref(text, text)$q$;

-- 3. the void reverses only 'computed' again
EXECUTE $fn2$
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
$fn2$;

-- 4. the commission summary loses the deferred bucket and goes back to 958's body
EXECUTE $fn3$
CREATE OR REPLACE FUNCTION public.platform_commission_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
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
      FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to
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
$fn3$;

-- 5. the partial return computes 'computed' again
EXECUTE $fn4$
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
$fn4$;

-- 4b. the return path goes back to 856's body, which does not subtract payments when it
-- works out what is owed. Restored verbatim, for the same reason as the others: the
-- rollback's job is to put back the body that was there, not to leave a half-fixed one.
EXECUTE $fn5$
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
    -- cashier_return_undo writes a mirror line for the undone return with stock_restored negated
    -- and qty negated, so an undone return stops counting as restored here by arithmetic rather
    -- than by a filter. pos_returns_one_undo still refuses a second undo of the same return; this
    -- read does not touch that guard.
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
      SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'reversal' THEN -d.amount ELSE 0 END), 0)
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
$fn5$;

-- 5b. the adoption trigger goes away with the function behind it
EXECUTE $q$DROP TRIGGER IF EXISTS trg_pos_debt_adopt_payment ON public.pos_debt_ledger$q$;
EXECUTE $q$DROP FUNCTION IF EXISTS public._pos_debt_adopt_payment()$q$;

DECLARE
  v_src text;
  v_comment text;
BEGIN
  -- RAISE, not ASSERT, for the same reason as the guard: a postcheck that a session
  -- setting can disable proves nothing about what came back.
  IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: the ten-argument pos_create_sale is still installed';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'));
  IF v_src IS NULL OR md5(v_src) <> 'ffef6bf2063d073e09680c9252699930' THEN
    RAISE EXCEPTION '985 rollback: the restored sale body is not 945''s';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)'))) <> 'ff0ca9cb7f3fbde427116313569082b5' THEN
    RAISE EXCEPTION '985 rollback: the restored void body is not 442''s';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)'))) <> '0a7a2fc55230ff4e663e6af23d1f11d3' THEN
    RAISE EXCEPTION '985 rollback: the restored return-commission body is not 856''s';
  END IF;
  IF to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: pos_record_debt_payment is still installed';
  END IF;
  IF to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: the six-argument pos_record_debt_payment is still installed';
  END IF;
  IF to_regprocedure('public._pos_transfer_ref(text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '985 rollback: _pos_transfer_ref is still installed';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'pos_debt_ledger'
                AND column_name IN ('method', 'transfer_ref')) THEN
    RAISE EXCEPTION '985 rollback: pos_debt_ledger still records how a payment was made';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '985 rollback: the cashier policy pins drifted after the rollback: %',
      (SELECT string_agg(t, ', ') FROM public.cashier_policy_pin_drift() t);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'platform_commissions_status_check'
                AND conrelid = 'public.platform_commissions'::regclass
                AND pg_get_constraintdef(oid) LIKE '%deferred%') THEN
    RAISE EXCEPTION '985 rollback: the status check still allows deferred';
  END IF;
  v_comment := (SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint
                 WHERE conrelid = 'public.platform_commissions'::regclass
                   AND conname = 'platform_commissions_status_check');
  IF v_comment IS DISTINCT FROM 'Admits computed, settled and reversed since 000_baseline:346. App readers call settled "fulfilled" and computed "pending" (488:29-31, 958): a reader filtering on either of those two strings matches nothing and reports zero.' THEN
    RAISE EXCEPTION '985 rollback: platform_commissions_status_check comment is %, not 958''s wording - the rollback must restore what 958 documented, not merely something', coalesce(v_comment, '<none>');
  END IF;
  IF EXISTS (SELECT 1 FROM public.platform_commissions WHERE status = 'deferred') THEN
    RAISE EXCEPTION '985 rollback: deferred commission rows survived the rollback, and the three-state check cannot hold them';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'))) <> '7efdb32f2de687ac98ed37da8501f3ee' THEN
    RAISE EXCEPTION '985 rollback: the restored commission summary is not 958''s body';
  END IF;

  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'))) <> '69514320c9eb40db3c47fb4db2f9cc1a' THEN
    RAISE EXCEPTION '985 rollback: the restored return path is not the body 984 installs (984''s text, integral at the producer, derived-shelf undo, 69514320 / 13525)';
  END IF;
END;

END
$rollback$;
