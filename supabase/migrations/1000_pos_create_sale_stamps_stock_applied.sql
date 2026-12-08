-- A sale created by pos_create_sale records, on each line, the units that line actually took off
-- the shelf, as stock_applied.
--
-- THE DEFECT. pos_create_sale prices each line through _price_order_line, and that helper decrements
-- products.stock_quantity by exactly the line's qty, refusing with INSUFFICIENT_STOCK rather than
-- clamping (234:40-45). The line jsonb pos_create_sale builds carries product_id, name, name_ar,
-- qty, unit_price, line_total and modifiers, and no stock_applied. Every other writer stamps it -
-- cashier_sync_push and the walk-in builders - and every reader of the field is
-- COALESCE(stock_applied, qty): _pos_void_core (442:405-411), 365:556-570, 983:149/156/164, 998:54,
-- cashier_return_sale (984:455, 856:373).
--
-- So today the readers infer qty, and on a tracked line that inference happens to be right. It is
-- not right for an untracked line, where nothing came off the shelf and qty is not zero: the restore
-- sites are guarded on stock_quantity IS NOT NULL, so the write is a no-op, which is why this is
-- latent rather than live. The one case that goes wrong is a product untracked when the sale was
-- made and carrying a stock figure now: voiding that sale adds qty to a shelf those units never came
-- off, and no screen says the number is an inference.
--
-- pos/docs/cashier-server-rules.md:32 already claims the stronger contract, "Sale lines carry
-- stock_applied: the clamped amount actually decremented". This file makes the code match the doc.
--
-- What the other writers do with the field, precisely: the offline sync path stamps it only where
-- it decremented, so an untracked line there carries no key at all (346:227-236), and the walk-in
-- builders stamp the amount they applied. This file writes an explicit 0 rather than leaving the key
-- out. Every reader COALESCEs the value with qty, so the two agree wherever the key would be absent,
-- and 0 is the stricter record: it still says "nothing moved" after a product has been given a stock
-- figure, which is the one case the fallback gets wrong.
--
-- WHY THE STAMP AND NOT THE READERS. The readers are correct and shared by every path; a third
-- fallback rule would multiply the places that have to agree. The stamp is the record of what
-- actually moved, which is the reason the field exists, and the value is already in hand: the
-- pricing helper returns stock_decremented (234:96) and pos_create_sale holds that jsonb.
--
-- WHY A NEW FILE AND NOT AN EDIT. 985 is merged and recorded; editing it would break the registry's
-- own checksum comparison. So this file re-emits pos_create_sale whole, unchanged except the one
-- stamp, and pins the body it was written against.
--
-- THE TEN-ARGUMENT SIGNATURE. 985 replaced the nine-argument pos_create_sale with a ten-argument one
-- (p_customer_id) and dropped the nine-argument overload on purpose, at 985:528. This file re-emits
-- the ten-argument function only. Re-adding the nine-argument one would silently remove 985's credit
-- path from every caller that does not send p_customer_id, the phone included.
--
-- THE TEST, supabase/tests/pos_create_sale_stamps_stock_applied_test.sql: one tracked line and one
-- untracked line through pos_create_sale, then voided. It asserts the tracked line carries
-- stock_applied 2 and the untracked line carries 0, and that the shelf moves 10 -> 8 -> 10 for the
-- first and stays NULL for the second. On the body 985 installs, the first of those assertions
-- fails: the key is absent, so the void is restoring an inference.
--
-- THE NUMBER IS NOT IN THIS FILE. The body hash, the preflight and the postcheck do not depend on the
-- migration number, so the file can be finished and verified before a number is assigned; only the
-- filename changes when one is.

-- Preflight: the body this file re-emits has to be the one it was written against. If it has moved,
-- this refuses rather than shipping a second pos_create_sale built from text nobody reviewed.
DO $pre$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied: the ten-argument pos_create_sale is missing';
  END IF;
  IF md5(v_src) <> 'ec0a714ee15b87ae31db088bb2a5f100' THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied: the live body is not 985''s (md5 %, expected ec0a714ee15b87ae31db088bb2a5f100), so this file was not written against it', md5(v_src);
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_cash_tendered numeric DEFAULT NULL, p_transfer_ref text DEFAULT NULL, p_customer_id uuid DEFAULT NULL)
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

  IF p_payment_method NOT IN ('cash', 'instapay', 'vodafone_cash', 'deferred') THEN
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

  -- 985: a credit sale (آجل) is a debt against a named customer of THIS shop.
  -- Checked before the lock, the replay lookup and any pricing or stock write,
  -- so a till cannot hand out goods on a name that does not exist here, and a
  -- replay of an already-recorded credit sale is still answered by the lookup
  -- below rather than refused for a customer that has since been deactivated.
  IF p_payment_method = 'deferred' THEN
    IF p_customer_id IS NULL THEN
      RAISE EXCEPTION 'DEFERRED_NEEDS_CUSTOMER';
    END IF;
    -- Ownership only, and deliberately not is_active: whether the customer can
    -- still be charged is mutable state, and it is checked below, after the replay
    -- lookup. A till that lost its acknowledgement and retries after the owner has
    -- deactivated the customer must get its committed sale back, not a refusal.
    IF NOT EXISTS (
      SELECT 1 FROM public.pos_customers c
       WHERE c.id = p_customer_id AND c.merchant_id = p_merchant_id
    ) THEN
      RAISE EXCEPTION 'CUSTOMER_NOT_FOUND';
    END IF;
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
          'transfer_ref', s.transfer_ref,
          -- 985: the replay answers with what was PERSISTED, not with what this call
          -- sent. A till that lost its acknowledgement must see the same payment
          -- method and customer it recorded, or it will re-render the sale wrong.
          'payment_method', s.payment_method,
          'customer_id', s.pos_customer_id)
        FROM public.pos_sales s WHERE s.id = v_existing);
    END IF;
  END IF;

  -- 985: a NEW credit sale must be against a customer this shop can still charge.
  -- This sits after the replay lookup on purpose: a replay is not a new sale, and
  -- re-validating mutable state on a sale that is already recorded would turn a
  -- lost acknowledgement into a refusal for a sale that exists.
  --
  -- The row is re-read and locked here, not trusted from the check above: the
  -- advisory-lock wait can be long, and the owner can deactivate the customer (or move
  -- them to another shop) while this call is parked. FOR SHARE holds the row against
  -- exactly that, for as long as this transaction lives.
  IF p_payment_method = 'deferred' THEN
    PERFORM 1 FROM public.pos_customers c
      WHERE c.id = p_customer_id AND c.merchant_id = p_merchant_id AND c.is_active
      FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CUSTOMER_INACTIVE';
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
      'modifiers', v_line->'modifiers',
      -- stock_applied: the units THIS line actually took off the shelf.
      -- _price_order_line decrements by exactly qty and refuses rather than clamping
      -- (234:40-45), so a tracked line equals qty. An untracked line moved nothing,
      -- so it is 0 - the amount the restore sites already assume when the key is absent.
      'stock_applied', CASE WHEN (v_line->>'stock_decremented')::boolean THEN v_qty ELSE 0 END
    );
  END LOOP;

  v_discount := LEAST(GREATEST(COALESCE(p_discount, 0), 0), v_subtotal);
  -- 985: money is written to three tables (sale, payment row, debt charge) and read by a
  -- fourth (commissions). round to piastres once, here, so all four agree: a subtotal
  -- carrying three decimals would otherwise put 30.005 in the sale and 30.01 in the
  -- payment row, and a till that cannot reconcile its own sale is worse than one that
  -- refuses it.
  v_total := round(v_subtotal - v_discount, 2);

  -- 693: a transfer sale needs its reference. InstaPay / Vodafone Cash payments with
  -- no reference cannot be matched to any real transfer, so a cashier could close a sale
  -- the owner can never verify.
  -- F1 (REVISED, security review): the reference is MANDATORY for transfer methods.
  -- NULL, empty, or whitespace-only is refused (BAD_TRANSFER_REFERENCE) - the old draft
  -- only checked when a reference was supplied, so a transfer with no reference at all
  -- sailed through. Non-transfer methods need no reference.
  -- 985 (security review on a11fcce): the rule now lives in _pos_transfer_ref, and the
  -- debt payment calls the same function. The till and the debt ledger answer the same
  -- way to the same reference, by construction rather than by both being edited.
  v_ref := public._pos_transfer_ref(p_payment_method, p_transfer_ref);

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
     cash_tendered, cash_change, transfer_ref, pos_customer_id)
  VALUES
    (p_merchant_id, v_uid, v_lines, v_subtotal, v_discount, v_total,
     p_payment_method, NULLIF(btrim(COALESCE(p_customer_name, '')), ''),
     p_notes, p_idempotency_key, v_tendered, v_change, v_ref,
     CASE WHEN p_payment_method = 'deferred' THEN p_customer_id END)
  RETURNING id INTO v_sale_id;

  -- 985: the split-payment detail 340 created and nothing wrote. One row for
  -- the whole bill today (the till sends one method per sale); the table is
  -- already keyed to allow more than one row when a sale is paid in parts.
  -- 670's proof RPC needs this row plus a registered till device to issue a
  -- payment proof, which is why it has never been able to prove a phone sale.
  INSERT INTO public.pos_sale_payments (sale_id, method, amount)
    VALUES (v_sale_id, p_payment_method, v_total);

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
            v_commission, v_total - v_commission, 'EGP',
            -- 985: the row is written at the sale on the gross, exactly as a cash
            -- sale's is, but a credit sale's commission is not payable until the
            -- debt it belongs to is collected. 'deferred' is a fourth state the
            -- check constraint gains here; every payable reader filters
            -- status = 'computed' exactly, so a deferred row is out of every one
            -- of them by construction, and pos_record_debt_payment (985 section 6) is
            -- the single place that flips it to 'computed' when the money arrives.
            CASE WHEN p_payment_method = 'deferred' THEN 'deferred' ELSE 'computed' END)
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;

  -- 985: and the debt itself, as a charge on the customer's ledger. One charge
  -- per sale: client_op_id is derived from the sale id, so the unique
  -- (merchant_id, client_op_id) makes a second write for one sale impossible
  -- even if this function is ever re-entered for it.
  IF p_payment_method = 'deferred' THEN
    INSERT INTO public.pos_debt_ledger
      (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES
      (p_merchant_id, p_customer_id, v_sale_id,
       md5('deferred-charge:' || v_sale_id::text)::uuid,
       'charge', v_total, NULLIF(btrim(COALESCE(p_customer_name, '')), ''), v_uid)
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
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
    'payment_method', p_payment_method,
    'customer_id', p_customer_id,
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
            'transfer_ref', s.transfer_ref,
            'payment_method', s.payment_method,
            'customer_id', s.pos_customer_id)
          FROM public.pos_sales s WHERE s.id = v_existing);
      END IF;
    END IF;
    RAISE;
  END;
$body$;

-- Postcheck: the installed body is the reviewed one, it carries the stamp, the nine-argument overload
-- is still gone, and the ACL 985 set is untouched.
DO $post$
DECLARE
  v_oid oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid)');
  v_src text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: the ten-argument pos_create_sale is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) <> 'd4bd3e12a688b55a440a47eca1c7f9ed' THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: installed body md5 % is not the reviewed body d4bd3e12a688b55a440a47eca1c7f9ed', md5(v_src);
  END IF;
  IF position('''stock_applied'', CASE WHEN (v_line->>''stock_decremented'')::boolean THEN v_qty ELSE 0 END' in v_src) = 0 THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: the stamp did not land';
  END IF;
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)') IS NOT NULL THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: the nine-argument overload is back; 985 dropped it on purpose';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: authenticated lost EXECUTE';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
     AND has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'pos_create_sale stamps stock_applied postcheck: anon can execute it';
  END IF;
END
$post$;
