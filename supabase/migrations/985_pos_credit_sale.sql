-- 985: a sale can be paid on credit, and the till can finally prove a sale.
--
-- NUMBERED 985, NOT 985, and the reason is a chain-order defect worth stating plainly: 958
-- (on master) also replaces platform_commission_summary and refuses to run unless the body
-- it finds is 488's or its own. A lower-numbered migration that replaces the function first
-- makes 958 fail on every fresh build, because 958 has not run yet at that point. 985 is
-- above 958, so 958 pins its body first and section 5 below builds on it.
--
-- Three things that belong together, because each is useless without the others:
--
--   1. pos_create_sale accepts 'deferred'. 693's method check refused anything
--      outside cash/instapay/vodafone_cash, so the phone could not sell on credit
--      at all, and 945's body (master's) is the base here rather than 693's or the
--      PR's: 945's lock before the replay lookup and its unique_violation handler
--      after the insert are both kept verbatim.
--   2. The sale writes its pos_sale_payments row. 340 created that table and
--      nothing has ever written to it, which is why 670's proof RPC answers
--      payment_not_found for every phone sale: it needs the row plus a registered
--      till device.
--      Section 0 backfills the sales that are already in that gap, because fixing
--      the writer alone leaves every sale made before this file unprovable.
--   3. A credit sale writes the debt (pos_debt_ledger charge) and posts its
--      commission as 'deferred' rather than 'computed'. The commission is written
--      at the sale, on the gross, exactly as a cash sale's is - but it is not
--      payable until the debt it belongs to is collected, and that is a state the
--      check constraint did not have. pos_record_debt_payment (985, section 6) is the
--      one place that flips deferred to computed, and it is in THIS migration: without
--      it a credit sale books commission that can never become collectable, and every
--      payable reader filters status = 'computed' exactly.
--
-- Why the fourth state rather than reusing 'computed': every payable reader in
-- the tree filters status = 'computed' exactly (the settlement path, the pending
-- bucket of the commission summary, the refund path, the void reversal), so a
-- deferred row is out of all of them by construction. The two negative-match
-- readers that could have counted it are dealt with here: _pos_return_commission
-- would have flipped a partly-returned credit sale's commission to 'computed',
-- and _pos_void_core reversed only 'computed', leaving a voided credit sale's
-- commission standing.
--
-- p_customer_id is a tenth argument, which means the nine-argument function is
-- dropped below. That is not tidiness: a PostgREST call that does not send the
-- new argument resolves to whichever overload matches its argument list, so
-- leaving the old one in place would keep every existing caller - including the
-- phone - on a body that still refuses 'deferred'.
--
-- The payment path records its instrument. Security review on a11fcce found that
-- pos_record_debt_payment validated p_method and then threw it away, so a debt could be
-- cleared by a payment labelled instapay with no reference while pos_create_sale refused
-- exactly that sale. Two fixes: the ledger row now carries method and transfer_ref, and
-- the transfer-reference rule is one function (_pos_transfer_ref) that both paths call,
-- so they cannot drift; and a payment with no idempotency key is refused, because a
-- keyless payment cannot be recognised on replay and a retrying till would pay twice.
-- The columns are nullable on purpose - cashier_sync_push's 'debt_payment' op cannot send
-- an instrument, and a NOT NULL would fail those queued ops at the next push.
--
-- What this does NOT do: no shift_id or staff_id on the sale (670's proof needs
-- the payments row and a registered device, not a shift), no credit limit (there
-- is no such column and inventing one here would be a product decision), and no
-- change to cashier_sync_pull - the debt and the ledger reach the Windows till
-- through the pull's existing 'debt' array.
--
-- Idempotent: CREATE OR REPLACE throughout, and the constraint is dropped before
-- it is added. No top-level BEGIN/COMMIT.

-- ─── preconditions ───────────────────────────────────────────────────────────
DO $guard$
DECLARE
  v_src text;
BEGIN
  -- Every check here is a RAISE, not an ASSERT. plpgsql.check_asserts is a
  -- session setting, so an ASSERT-based guard is a guard the applier can switch
  -- off - and a precondition that can be disabled is not a precondition. Same
  -- reason the rollback uses RAISE.
  IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: the nine-argument pos_create_sale is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'));
  IF md5(v_src) <> 'ffef6bf2063d073e09680c9252699930' THEN
    RAISE EXCEPTION '985 precondition failed: pos_create_sale is not 945''s body (md5 %), so this is not the base 985 was written against', md5(v_src);
  END IF;
  IF to_regclass('public.pos_customers') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: pos_customers is missing';
  END IF;
  IF to_regclass('public.pos_debt_ledger') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: pos_debt_ledger is missing';
  END IF;
  IF to_regclass('public.pos_sale_payments') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: pos_sale_payments is missing (340)';
  END IF;
  IF to_regprocedure('public._pos_void_core(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: _pos_void_core is missing (442)';
  END IF;
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: _pos_return_commission is missing (856)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_status_check'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    RAISE EXCEPTION '985 precondition failed: platform_commissions_status_check is missing';
  END IF;
  -- 958's body, because section 5 is 958's body plus one key. Pinned for the same reason
  -- 945's sale body is: a rewrite this file did not see would be silently reverted by the
  -- CREATE OR REPLACE below, and a silently reverted status filter is a wrong number on a
  -- revenue screen.
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'));
  IF v_src IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: platform_commission_summary is missing';
  END IF;
  IF md5(v_src) <> '7efdb32f2de687ac98ed37da8501f3ee' THEN
    RAISE EXCEPTION '985 precondition failed: platform_commission_summary is not 958''s body (md5 %), so this is not the base 985 was written against', md5(v_src);
  END IF;
  -- 984 installs the return path this file re-emits, and the CREATE OR REPLACE below
  -- rewrites cashier_return_sale whole - so everything 984 corrected there (the restore is a
  -- truncated cumulative target minus what the line recorded, the difference is made integral where
  -- it is built, and the undo derives the new target instead of mirroring the old increment) is
  -- silently reverted here unless it is checked. This pin is the reason the 958 comment above
  -- exists: without it 985 does not care what 984 installed, and the migration after this one would
  -- undo the fix while its own rollback put it back.
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'));
  IF v_src IS NULL THEN
    RAISE EXCEPTION '985 precondition failed: cashier_return_sale is missing (856)';
  END IF;
  IF md5(v_src) <> '69514320c9eb40db3c47fb4db2f9cc1a' THEN
    RAISE EXCEPTION '985 precondition failed: cashier_return_sale is not the body 984 installs (trunc cumulative restore, integral at the producer, derived-shelf undo, 69514320 / 13525; md5 %), so 984 is missing or has moved', md5(v_src);
  END IF;
  -- Deliberately NOT a precondition: pos_customer_balances (929). 985's functions
  -- never read that view - the sale writes pos_debt_ledger and 929 derives the view
  -- from the same ledger - so requiring it would only order this migration behind
  -- another pull request's merge for no gain.
END
$guard$;

-- ─── 0. the sales already in the gap ─────────────────────────────────────────
--
-- Everything below makes a sale write its pos_sale_payments row. That repairs
-- every sale made after this file lands, and none of the ones made before it:
-- 340 created the table and the online sale path never wrote to it, so a sale
-- made through pos_create_sale has no payment row at all, and 670's proof RPC
-- answers payment_not_found for it. That is what a person meets first - they try
-- to prove a sale that already exists - so this statement repairs the ones
-- already in the gap instead of leaving them behind.
--
-- The row is derived from the sale's own payment_method and total_amount and from
-- nothing else, and WHERE NOT EXISTS makes a second run write nothing. This is
-- about the proof, not about refunds: the refund path already falls back to
-- pos_sales.payment_method when no payment row exists, so an old sale could
-- already be refunded correctly. Do not read this as belt-and-braces for refunds.
--
-- row-assumption: asserts - the DO block after the insert is what this section
-- exists for, and it stops the file rather than reporting success over a sale
-- that still has no payment row.
--
-- A sale carrying a method pos_sale_payments does not accept stops this before it
-- writes anything, and names the methods, rather than writing a method the till
-- never used.

DO $backfill_guard985$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT s.payment_method, ', ' ORDER BY s.payment_method)
    INTO v_bad
    FROM public.pos_sales s
   WHERE s.payment_method NOT IN ('cash','instapay','vodafone_cash','card','deferred');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '985 backfill: pos_sales carries payment method(s) pos_sale_payments does not accept (%); nothing written', v_bad;
  END IF;
END
$backfill_guard985$;

INSERT INTO public.pos_sale_payments (sale_id, method, amount)
SELECT s.id, s.payment_method, s.total_amount
  FROM public.pos_sales s
 WHERE NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id);

DO $backfill_check985$
DECLARE
  v_left int;
BEGIN
  SELECT count(*) INTO v_left
    FROM public.pos_sales s
   WHERE NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id);
  IF v_left <> 0 THEN
    RAISE EXCEPTION '985 backfill: % sale(s) still have no pos_sale_payments row after the backfill; a sale that cannot prove its payment is the defect this file exists to close', v_left;
  END IF;
END
$backfill_check985$;

-- ─── 1. the fourth commission state ──────────────────────────────────────────
--
-- Additive: computed, settled and reversed keep their meaning, and the new value
-- cannot make anything payable that was not. The money chain owns this table, so
-- the change is stated in the PR body as well as here.
ALTER TABLE public.platform_commissions
  DROP CONSTRAINT IF EXISTS platform_commissions_status_check;
-- NOT VALID first, then VALIDATE: adding the constraint directly takes an ACCESS
-- EXCLUSIVE lock and scans the whole table while the till is writing. NOT VALID
-- takes the same lock for an instant and enforces the new value on every row from
-- that moment; VALIDATE then checks the existing rows under SHARE UPDATE EXCLUSIVE,
-- which does not block inserts or updates.
ALTER TABLE public.platform_commissions
  ADD CONSTRAINT platform_commissions_status_check
  CHECK (status = ANY (ARRAY['computed'::text, 'settled'::text, 'reversed'::text, 'deferred'::text])) NOT VALID;
ALTER TABLE public.platform_commissions
  VALIDATE CONSTRAINT platform_commissions_status_check;
-- The constraint carries 958's comment, and dropping it dropped the comment with it:
-- pgTAP caught this on a fresh chain (958's test, "platform_commissions_status_check
-- carries no comment"). The vocabulary is documented where a reader looks for it, so
-- the comment goes back on with the fourth value named.
COMMENT ON CONSTRAINT platform_commissions_status_check ON public.platform_commissions IS
  'Admits computed, settled and reversed since 000_baseline:346, and deferred since 985 (a credit sale: the commission is real money that has not arrived yet). App readers call settled "fulfilled" and computed "pending" (488:29-31, 958): a reader filtering on either of those two strings matches nothing and reports zero.';

-- 985: the sale records its customer in pos_sales.pos_customer_id, the column 340
-- created (340_cashier_core.sql:13) and the one the return path already reads:
-- 856_cashier_returns.sql:396 gates the open-debt lookup on it, so a credit sale that
-- does not set it gets a cash refund and leaves the debt standing - the shop pays the
-- customer back and the customer keeps the goods. No new column: adding one would
-- mean a second place to look, a new foreign key, and a 471 pin drift for nothing.

-- ─── 1b. one rule for a transfer reference ──────────────────────────────────
--
-- Security review on a11fcce: pos_record_debt_payment validated p_method and then threw
-- it away, so a debt could be cleared with a payment labelled instapay and no reference,
-- while pos_create_sale refuses exactly that sale. Two paths, two rules, one of them a
-- hole. The fix is not a second copy of the rule - a second copy is how the two drift
-- apart again - it is one function that both paths call, so there is nothing to drift.
--
-- The rule is 693's, unchanged: a transfer method needs a reference, NULL, empty or
-- whitespace-only is refused, and the reference is trimmed of spaces, tabs, newlines and
-- carriage returns before BOTH the length check and the stored value (btrim with one
-- argument strips spaces only). Cash needs no reference and stores none.
CREATE OR REPLACE FUNCTION public._pos_transfer_ref(p_method text, p_reference text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $body$
DECLARE
  v_ref text;
BEGIN
  IF p_method IS NULL OR p_method NOT IN ('instapay', 'vodafone_cash') THEN
    RETURN NULL;
  END IF;
  v_ref := btrim(p_reference, E' \t\n\r');
  IF v_ref IS NULL OR length(v_ref) < 6 OR length(v_ref) > 64 THEN
    RAISE EXCEPTION 'BAD_TRANSFER_REFERENCE';
  END IF;
  RETURN v_ref;
END;
$body$;
REVOKE ALL ON FUNCTION public._pos_transfer_ref(text, text) FROM PUBLIC;
DO $rev985ref$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._pos_transfer_ref(text, text) FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._pos_transfer_ref(text, text) FROM authenticated';
  END IF;
END
$rev985ref$;

-- ─── 2. the sale accepts credit ──────────────────────────────────────────────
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
      'modifiers', v_line->'modifiers'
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
-- The nine-argument signature goes: see the header. Grants are re-issued on the
-- new signature because a new argument list is a new function as far as
-- PostgreSQL is concerned, and a fresh function has no EXECUTE for anyone.
DROP FUNCTION IF EXISTS public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text);

REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid) FROM PUBLIC;
DO $rev985$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid) FROM anon';
  END IF;
END
$rev985$;
GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid) TO authenticated;

-- ─── 3. a void reverses a deferred commission too ────────────────────────────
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
  -- 985: money that has arrived must not be undone by a void. A credit sale whose debt
  -- has been paid down is refunded through the return path, which knows what was
  -- collected; voiding it would reverse commission on money the platform received and
  -- leave the customer in credit.
  IF v_sale.pos_customer_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.pos_debt_ledger l
     WHERE l.sale_id = v_sale.id AND l.kind = 'payment'
  ) THEN
    RAISE EXCEPTION 'SALE_DEBT_PAID: this credit sale has payments against it; return it instead of voiding it';
  END IF;
  -- Reverse the still-open platform commission posting, if any.
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE reference_type = 'pos_sale'
     AND reference_id = v_sale.id
     -- 985: a credit sale's commission is written 'deferred' and only becomes
     -- 'computed' when the debt is collected. A void of an uncollected credit
     -- sale must reverse it too, or the platform keeps a commission on a sale
     -- that no longer exists.
     AND status IN ('computed', 'deferred');
  -- Reverse what is still OWED on this sale, not "one reversal per charge row".
  -- Keying on the charge row made the check "is there any reversal for this sale", so a
  -- partial return that had already reversed part of the charge suppressed the void's
  -- own reversal entirely and the remaining debt survived on a voided sale. The amount
  -- is the identity: one reversal for the outstanding balance, and the check asks
  -- whether that balance has already been reversed.
  INSERT INTO public.pos_debt_ledger
    (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
  SELECT v_sale.merchant_id, v_sale.pos_customer_id, p_sale_id,
         md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid,
         'reversal', b.open_amt, 'عكس مديونية لإلغاء العملية', p_actor
    FROM (SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount
                                         WHEN 'reversal' THEN -d.amount
                                         WHEN 'payment' THEN -d.amount ELSE 0 END), 0) AS open_amt
            FROM public.pos_debt_ledger d WHERE d.sale_id = p_sale_id) b
   WHERE v_sale.pos_customer_id IS NOT NULL
     AND b.open_amt > 0
     AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                      WHERE r.sale_id = p_sale_id AND r.kind = 'reversal'
                        AND r.client_op_id = md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid)
  ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  UPDATE public.pos_sales
     SET voided_at = now(), voided_by = p_actor,
         void_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
         status = 'voided', updated_at = now()
   WHERE id = v_sale.id;
  RETURN jsonb_build_object('id', p_sale_id, 'voided', true);
END;
$function$;
-- ─── 4. a partial return keeps the commission deferred ───────────────────────
CREATE OR REPLACE FUNCTION public._pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric)
 RETURNS text
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pc public.platform_commissions%ROWTYPE;
  v_g numeric;
  v_c numeric;
  v_credit boolean;
  v_debt_open boolean;
  v_open_now numeric;
BEGIN
  SELECT * INTO v_pc FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'none'; END IF;
  IF v_pc.status = 'settled' THEN RETURN 'settled'; END IF;
  -- a row reversed for another reason (not by a full return of this sale) is not ours to touch
  IF v_pc.status = 'reversed' AND NOT (p_returned_before >= p_total AND p_total > 0) THEN RETURN 'reversed'; END IF;
  -- 985: was this sale sold on credit? Undoing a full return must put the
  -- commission back where the money is: a credit sale's commission goes back to
  -- 'deferred', not to 'computed', because the debt was never collected. Restoring
  -- 'computed' would make it payable on money the shop has not received.
  v_credit := (SELECT COALESCE(s.payment_method = 'deferred', false)
                 FROM public.pos_sales s WHERE s.id = p_sale_id);
  -- 985: what the money says, not what the row's status says. The debt still open on
  -- this sale is charges minus reversals minus payments, so the answer is right after an
  -- undo reopens a debt that a payment had already settled - the case where asking "has
  -- any payment ever been made" kept the commission payable on money the shop had
  -- refunded. A credit sale with debt open is deferred; with no debt open it is computed.
  v_open_now := (SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount
                                            WHEN 'reversal' THEN -d.amount
                                            WHEN 'payment' THEN -d.amount ELSE 0 END), 0)
                   FROM public.pos_debt_ledger d WHERE d.sale_id = p_sale_id);
  v_debt_open := v_credit AND v_open_now > 0;
  v_g := GREATEST(p_total - p_returned_after, 0);
  v_c := public.calculate_commission(v_g, v_pc.commission_rate);
  UPDATE public.platform_commissions
     SET gross_amount = v_g,
         commission_amount = v_c,
         net_amount = v_g - v_c,
         -- 985: a partly-returned credit sale keeps its commission deferred. Without
         -- this the ELSE branch would make it payable the moment a line came back,
         -- before the shop had collected a pound of the debt.
         -- 985: a PARTIAL return keeps whatever the row already is. A credit sale's
         -- commission stays deferred, a cash sale's stays computed, and a commission
         -- that step 5 already flipped to computed because the debt was collected is
         -- NOT dragged back to deferred - that would make collected money look
         -- uncollected and drop it out of the payable bucket.
         -- Only when the row's state is gone (reversed by a full return) does the
         -- money decide: an unpaid debt restores 'deferred', a paid one 'computed'.
         status = CASE WHEN p_returned_after >= p_total THEN 'reversed'
                       WHEN v_credit THEN CASE WHEN v_debt_open THEN 'deferred' ELSE 'computed' END
                       WHEN v_pc.status IN ('computed', 'deferred') THEN v_pc.status
                       ELSE 'computed' END
   WHERE id = v_pc.id;
  RETURN CASE WHEN p_returned_after >= p_total THEN 'reversed'
              WHEN v_credit THEN CASE WHEN v_debt_open THEN 'deferred' ELSE 'computed' END
              WHEN v_pc.status IN ('computed', 'deferred') THEN v_pc.status
              ELSE 'computed' END;
END;
$function$;
-- ─── 4b. a return refunds what was paid, and relieves only what was owed ─────
-- 856's cashier_return_sale, restated whole because plpgsql cannot replace one line,
-- with one change: the sale's open debt is charges minus reversals minus PAYMENTS.
--
-- 856 summed charge and reversal only, so a payment was invisible to the refund split.
-- Collect a 100 credit sale, then return it in full: the whole 100 was booked as debt
-- relief, the ledger ended at -100 - the customer holding a credit the shop never
-- agreed to - and no cash moved, so the money they had actually paid was never given
-- back. With payments in the sum, the refund is cash for what was collected and debt
-- relief only for what was not, and the ledger closes at zero.
--
-- Nothing after 856 redefines this function (856 is its only definition in the tree),
-- so restating it cannot clobber a later rewrite; the postcheck proves the payments
-- term landed in the installed body.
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

-- 856 grants this function and revokes it from PUBLIC and anon (856_cashier_returns.sql:707-708).
-- The body above is a CREATE OR REPLACE, so on a database where 856 never ran the function is
-- NEW, and this database's default privileges for functions grant EXECUTE to postgres and
-- service_role only - authenticated gets nothing. That fails closed but kills the feature: every
-- app return answers 42501 permission denied, which reads as a client bug. The GRANT is therefore
-- load-bearing, and the REVOKE is kept because a later change to the default privileges would
-- otherwise take the belt away.
DO $acl$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) FROM PUBLIC, anon';
  ELSE
    EXECUTE 'REVOKE ALL ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) FROM PUBLIC';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) TO authenticated';
  END IF;
END $acl$;


-- ─── 5. the commission summary shows the deferred bucket ─────────────────────
--
-- THIS FUNCTION IS 958's BODY PLUS ONE KEY, and that is why this file is 985 and not
-- 985. 958 (on master) also replaces platform_commission_summary and pins what it found:
-- it refuses to run unless the body is 488's (cdad82bc) or its own (7efdb32f). A
-- migration numbered BELOW 958 that replaces this function first leaves 958 staring at a
-- body that is neither, and 958 fails the whole chain - which is exactly what happened to
-- 985 in CI, three build attempts, same line. Renumbered above 958, the chain reads in the
-- order the code needs: 958 replaces the function and pins it, then 985 replaces it again,
-- and the rollback restores 958's body rather than 488's.
--
-- So the body below is 958's, character for character, plus deferred_commission. In
-- particular commission_by_rate keeps 958's `pc.status <> 'reversed'` filter: without it
-- the by-rate array disagrees with the total on the same payload by exactly the reversed
-- rows, which is the regression 958 exists to fix. The postcheck asserts the filter is
-- still there, because a later edit that dropped it would otherwise be invisible.
--
-- total_commission keeps its meaning exactly - everything charged and not reversed,
-- deferred included - because changing what a number has always meant is a bigger change
-- than adding a number. pending_commission stays exactly 'computed', so a deferred row is
-- out of every payable bucket by construction.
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
    -- 985: commission on a credit sale that has not been collected yet. It is real
    -- money at a real rate that has not arrived, so it stays inside total_commission
    -- above (everything charged and not reversed) and it is out of pending_commission
    -- by construction, because that bucket filters = 'computed' exactly. It gets its
    -- own key so the deferred amount is visible rather than buried in a total nobody
    -- can decompose.
    'deferred_commission',  (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'deferred' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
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

-- ─── 6a. the payment row records how it was paid ────────────────────────────
--
-- Security review on a11fcce: p_method was validated and then thrown away. A debt could
-- be cleared with a payment labelled instapay and no reference, and nothing on the row
-- said how the money arrived, so the owner could never match it to a transfer. The row
-- that records a payment has to say how it was paid, and for a transfer, which transfer.
--
-- Additive and NULLABLE, deliberately. cashier_sync_push's 'debt_payment' op (340, last
-- rebuilt by 837) has been writing payment rows with no instrument since 340 and cannot
-- send one, and a NOT NULL here would fail those queued ops at the next push - the one
-- path the owner ruled must never stop a sale. The rows that predate this have no method
-- to backfill and inventing 'cash' for them would be a lie. So: the columns accept NULL,
-- the values are constrained when present, and pos_record_debt_payment always writes
-- them. The offline path is named in the PR body as an open gap rather than closed by a
-- constraint that would break it.
-- The pins are checked BEFORE this file changes anything, and that order is the
-- point. cashier_policy_pin_drift() hashes the column privileges of every pinned
-- table, so adding a column to pos_debt_ledger makes THAT table drift - which is
-- exactly why the re-pin below cannot tell its own change from a drift that was
-- already there. Checked after the ALTER, the guard exempts the one table it
-- exists to protect: on a database where pos_debt_ledger had drifted for some
-- other reason, this migration would re-pin the drift and bless it. Checked
-- before, a pre-existing drift refuses the migration by name, and the block after
-- the ALTER only ever sees the drift this file caused.
DO $pin985pre$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(format('%s (pinned %s, now %s)', t, p.pin, public._cashier_policy_set_md5(t)), ', ')
    INTO v_drift
    FROM public.cashier_policy_pin_drift() t
    LEFT JOIN public.cashier_policy_pins p ON p.table_name = t;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '985: the cashier policy pins had already drifted before this migration ran (%), so re-pinning pos_debt_ledger here would bless a change this file did not make', v_drift;
  END IF;
END
$pin985pre$;

ALTER TABLE public.pos_debt_ledger
  ADD COLUMN IF NOT EXISTS method text,
  ADD COLUMN IF NOT EXISTS transfer_ref text;

-- The same three methods the till accepts (693), so a debt cannot be paid by a method
-- that a sale could not be made with. VALIDATE is safe: every existing row is NULL.
--
-- Added only when it is not already exactly this constraint. An unconditional DROP + ADD
-- takes ACCESS EXCLUSIVE on pos_debt_ledger and revalidates the whole ledger on every
-- apply, even when the constraint is already right, and this table only grows: that is a
-- lock taken for nothing, on production, during an apply. 980 adds the same constraint in
-- the same shape, so whichever of the two applies second finds it and skips - which is what
-- keeps them order independent rather than one depending on the other having run.
DO $method_check$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.pos_debt_ledger'::regclass
       AND conname = 'pos_debt_ledger_method_check'
       AND convalidated
       AND pg_get_constraintdef(oid) LIKE '%vodafone_cash%') THEN
    ALTER TABLE public.pos_debt_ledger DROP CONSTRAINT IF EXISTS pos_debt_ledger_method_check;
    ALTER TABLE public.pos_debt_ledger
      ADD CONSTRAINT pos_debt_ledger_method_check
      CHECK (method IS NULL OR method = ANY (ARRAY['cash'::text, 'instapay'::text, 'vodafone_cash'::text]));
  END IF;
END $method_check$;

-- 471 pinned this table's access surface, and that pin hashes COLUMN privileges: a new
-- column is a new line in the hash, so the pin drifts unless it is taken again. Re-pin
-- ONLY the table this migration changed, and refuse if any other table drifted - a
-- blanket re-pin here would bless a change nobody reviewed.
DO $pin985$
DECLARE
  v_other text;
  v_pin   text;
  v_rows  integer;
BEGIN
  -- A drift message that says only "something drifted" is a message someone has to
  -- re-derive by hand. Name the table and both hashes: the pin that is stored and the
  -- one the current grants produce.
  SELECT string_agg(format('%s (pinned %s, now %s)', t, p.pin, public._cashier_policy_set_md5(t)), ', ')
    INTO v_other
    FROM public.cashier_policy_pin_drift() t
    LEFT JOIN public.cashier_policy_pins p ON p.table_name = t
   WHERE t <> 'pos_debt_ledger';
  IF v_other IS NOT NULL THEN
    RAISE EXCEPTION '985: the policy pins drifted for %, which this migration does not touch', v_other;
  END IF;

  -- The re-pin proves itself: an UPDATE that matches no row changes nothing and says
  -- nothing, and the drift check would then report the table it was supposed to fix.
  v_pin := public._cashier_policy_set_md5('pos_debt_ledger');
  UPDATE public.cashier_policy_pins
     SET pin = v_pin, pinned_at = now()
   WHERE table_name = 'pos_debt_ledger';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION '985: the re-pin of pos_debt_ledger touched % row(s) of cashier_policy_pins, expected exactly 1 (stored pin %, computed %)',
      v_rows,
      (SELECT pin FROM public.cashier_policy_pins WHERE table_name = 'pos_debt_ledger'),
      v_pin;
  END IF;
END
$pin985$;

-- ─── 5b. an offline payment is attributed when it is written ─────────────────
-- 837's debt_payment op writes a payment row with sale_id NULL: the money is recorded
-- and nothing ties it to a sale, so that sale's commission stays 'deferred' for ever
-- and the customer-level balance reads zero - which is why every later payment is
-- refused NOTHING_OWED with the commission still uncollected. Offline is the normal
-- case for the shops this is built for, so a payment that cannot make the commission
-- payable is a payment the platform will never pay out on.
--
-- A trigger, not a step in the RPC, because the RPC is not what writes those rows:
-- cashier_sync_push is. Adopting at INSERT means the attribution happens in the
-- transaction that recorded the money, whether that is a push, the RPC, or a repair.
--
-- One sale per call and the remainder recurses: the row covers the oldest open sale,
-- the rest is written as its own row and the trigger fires again for the next sale. It
-- terminates because every call settles at least one sale's open balance, and a row
-- that finds nothing open is left alone.
CREATE OR REPLACE FUNCTION public._pos_debt_adopt_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_sale record;
  v_take numeric;
BEGIN
  IF NEW.kind <> 'payment' OR NEW.sale_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT s.id, s.created_at,
         COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                  WHEN 'payment' THEN -l.amount ELSE 0 END), 0) AS open_amt
    INTO v_sale
    FROM public.pos_sales s
    JOIN public.pos_debt_ledger l ON l.sale_id = s.id
   WHERE s.merchant_id = NEW.merchant_id AND s.pos_customer_id = NEW.customer_id
   GROUP BY s.id, s.created_at
  HAVING COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                  WHEN 'payment' THEN -l.amount ELSE 0 END), 0) > 0
   ORDER BY s.created_at, s.id
   LIMIT 1;
  IF v_sale.id IS NULL THEN
    RETURN NEW;   -- nothing open for this customer: leave the money where it is
  END IF;

  v_take := LEAST(NEW.amount, v_sale.open_amt);
  IF v_take >= NEW.amount THEN
    UPDATE public.pos_debt_ledger SET sale_id = v_sale.id WHERE id = NEW.id;
  ELSE
    UPDATE public.pos_debt_ledger SET amount = v_take, sale_id = v_sale.id WHERE id = NEW.id;
    -- The remainder is a COPY of the row with three fields changed, not a new row built
    -- from the ones this function happens to know about. 442's shift close counts debt
    -- receipts by l.shift_id, so a remainder that dropped it made the drawer read short
    -- by exactly the split amount - which is how pgTAP caught this.
    INSERT INTO public.pos_debt_ledger
      (merchant_id, customer_id, sale_id, client_op_id, kind, amount,
       method, transfer_ref, note, created_by, shift_id, created_offline_at)
    SELECT l.merchant_id, l.customer_id, NULL, md5('legacy-split:' || l.id::text)::uuid,
           l.kind, NEW.amount - v_take,
           l.method, l.transfer_ref, l.note, l.created_by, l.shift_id, l.created_offline_at
      FROM public.pos_debt_ledger l WHERE l.id = NEW.id
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  END IF;

  IF v_take >= v_sale.open_amt THEN
    UPDATE public.platform_commissions
       SET status = 'computed'
     WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id AND status = 'deferred';
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS trg_pos_debt_adopt_payment ON public.pos_debt_ledger;
CREATE TRIGGER trg_pos_debt_adopt_payment
  AFTER INSERT ON public.pos_debt_ledger
  FOR EACH ROW
  WHEN (NEW.kind = 'payment' AND NEW.sale_id IS NULL)
  EXECUTE FUNCTION public._pos_debt_adopt_payment();

-- ─── 6. a debt payment, and the commission it makes payable ──────────────────
--
-- 985's own header called this "step 5" and did not build it. The security review was
-- right that leaving it out is a money hole: a credit sale books its commission as
-- 'deferred', every payable reader filters status = 'computed' exactly, so without a
-- way to collect the debt the commission on every credit sale is booked, counted in
-- total_commission, and never becomes collectable. The platform under-collects on
-- every credit sale - the opposite of what this migration is for.
--
-- ALLOCATION IS PER SALE, oldest first. A payment is not a lump against a customer:
-- it is money against particular sales, and without that link a void cannot tell
-- whether the sale it is undoing has already been paid for. Each allocation writes its
-- own pos_debt_ledger row with sale_id set, so "what is still owed on this sale" is a
-- question the ledger answers exactly, with no allocation guesswork later.
--
-- The commission flips to 'computed' when THAT SALE's debt reaches zero, and stays
-- 'deferred' while any part of it is unpaid: commission is payable when the shop has
-- the money, not when it has some of the money.
-- The signature grew a reference and the six-argument form is dropped rather than left
-- beside it: a PostgREST call that does not send the new argument would keep resolving
-- to a body that accepts an instapay payment with no reference, which is the hole this
-- section closes. It never shipped, so nothing in production calls it; the DROP is for a
-- database that already ran an earlier draft of this file.
DROP FUNCTION IF EXISTS public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text);

CREATE OR REPLACE FUNCTION public.pos_record_debt_payment(
  p_merchant_id uuid,
  p_customer_id uuid,
  p_amount numeric,
  p_method text DEFAULT 'cash',
  p_note text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL,
  p_transfer_ref text DEFAULT NULL
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_open numeric;
  v_remaining numeric;
  v_alloc numeric;
  v_sale record;
  v_leg record;
  v_take numeric;
  v_paid uuid[] := '{}';
  v_flipped int := 0;
  v_existing int;
  v_key text;
  v_ref text;
  v_prefix text;
  v_voided timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT';
  END IF;
  IF p_method NOT IN ('cash', 'instapay', 'vodafone_cash') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_METHOD';
  END IF;
  -- the same rule the till applies to a transfer sale, from the same function: an
  -- instapay debt payment with no reference is refused here exactly as it is at the till
  v_ref := public._pos_transfer_ref(p_method, p_transfer_ref);
  -- A payment with no key cannot be recognised on replay, so a till that retries pays
  -- twice. Refusing is the only honest answer: a till that retries is the normal case,
  -- not the edge case, and the caller can always send one.
  -- Two arguments on btrim, for 693's F2 reason: one-argument btrim strips spaces only, so
  -- a key of a tab would pass an emptiness check and then hash as a different key.
  IF p_idempotency_key IS NULL OR btrim(p_idempotency_key, E' \t\n\r') = '' THEN
    RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED';
  END IF;
  v_key := btrim(p_idempotency_key, E' \t\n\r');

  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND';
  END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_YOUR_STORE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pos_customers c
                  WHERE c.id = p_customer_id AND c.merchant_id = p_merchant_id) THEN
    RAISE EXCEPTION 'CUSTOMER_NOT_FOUND';
  END IF;

  p_amount := round(p_amount, 2);

  -- The identity of a payment, built ONCE and used for both the replay lookup and the
  -- insert. Two expressions that are meant to agree are two expressions that can drift;
  -- this one cannot.
  --
  -- The customer is part of it. Without the customer, two customers of the same shop
  -- paying with the same key on the same day produce the same op id, and the second one
  -- is silently treated as a replay of the first: money taken at the counter, nothing
  -- written, the wrong customer credited. The sale id is appended per allocation below.
  v_prefix := 'debt-payment:' || p_merchant_id::text || ':' || p_customer_id::text || ':' || v_key;

  -- replay: the same key answers with the state it produced, and writes nothing
  SELECT count(*) INTO v_existing FROM public.pos_debt_ledger l
   WHERE l.merchant_id = p_merchant_id
     AND l.customer_id = p_customer_id
     AND l.kind = 'payment'
     AND l.sale_id IS NOT NULL
     AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid;
  IF v_existing > 0 THEN
    -- The whole answer, not just the balance: the function's own contract is that a
    -- replay answers with the state the first call produced. paid, method, reference,
    -- the sales it settled and how many commissions it made payable are all readable
    -- from the rows the key wrote.
    RETURN jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'paid', COALESCE((SELECT sum(l.amount) FROM public.pos_debt_ledger l
                         WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id
                           AND l.kind = 'payment' AND l.sale_id IS NOT NULL
                           AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid), 0),
      'method', (SELECT l.method FROM public.pos_debt_ledger l
                  WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id
                    AND l.kind = 'payment' AND l.sale_id IS NOT NULL
                    AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid
                  ORDER BY l.created_at LIMIT 1),
      'transfer_ref', (SELECT l.transfer_ref FROM public.pos_debt_ledger l
                        WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id
                          AND l.kind = 'payment' AND l.sale_id IS NOT NULL
                          AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid
                        ORDER BY l.created_at LIMIT 1),
      'sales', to_jsonb(ARRAY(SELECT l.sale_id FROM public.pos_debt_ledger l
                               WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id
                                 AND l.kind = 'payment' AND l.sale_id IS NOT NULL
                                 AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid
                               ORDER BY l.sale_id)),
      -- the sales this payment finished are the ones with nothing left open now
      'commissions_made_payable', (SELECT count(*) FROM public.pos_sales s
                                    WHERE s.id IN (SELECT l.sale_id FROM public.pos_debt_ledger l
                                                    WHERE l.merchant_id = p_merchant_id
                                                      AND l.customer_id = p_customer_id
                                                      AND l.kind = 'payment' AND l.sale_id IS NOT NULL
                                                      AND l.client_op_id = md5(v_prefix || ':' || l.sale_id::text)::uuid)
                                      AND COALESCE((SELECT sum(CASE d.kind WHEN 'charge' THEN d.amount ELSE -d.amount END)
                                                      FROM public.pos_debt_ledger d WHERE d.sale_id = s.id), 0) <= 0),
      'outstanding_after', COALESCE((
        SELECT sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END)
          FROM public.pos_debt_ledger l
         WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id), 0));
  END IF;

  -- The whole debt is locked while it is being paid, so two tills cannot both see the
  -- same open balance and both pay it off. This is the first lock this function takes,
  -- and every path that allocates takes it in this order: customer, then the sale rows.
  PERFORM 1 FROM public.pos_customers c WHERE c.id = p_customer_id FOR UPDATE;

  SELECT COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END), 0)
    INTO v_open
    FROM public.pos_debt_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id;

  -- 837's offline debt_payment writes a payment row with sale_id NULL: the money is
  -- recorded, nothing attributes it to a sale, so that sale's commission stays deferred
  -- for ever and the customer-level balance reads zero - which is why a later payment is
  -- refused NOTHING_OWED with the commission still uncollected. Adopt those rows into
  -- the sales they paid, oldest first, before this payment allocates.
  FOR v_sale IN
    SELECT s.id,
           COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                    WHEN 'payment' THEN -l.amount ELSE 0 END), 0) AS open_amt
      FROM public.pos_sales s
      JOIN public.pos_debt_ledger l ON l.sale_id = s.id
     WHERE s.merchant_id = p_merchant_id AND s.pos_customer_id = p_customer_id
     GROUP BY s.id, s.created_at
    HAVING COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                    WHEN 'payment' THEN -l.amount ELSE 0 END), 0) > 0
     ORDER BY s.created_at, s.id
  LOOP
    FOR v_leg IN
      SELECT l.id, l.amount FROM public.pos_debt_ledger l
       WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id
         AND l.kind = 'payment' AND l.sale_id IS NULL
       ORDER BY l.created_at, l.id
    LOOP
      EXIT WHEN v_sale.open_amt <= 0;
      v_take := LEAST(v_leg.amount, v_sale.open_amt);
      IF v_take >= v_leg.amount THEN
        UPDATE public.pos_debt_ledger SET sale_id = v_sale.id WHERE id = v_leg.id;
      ELSE
        -- the row covers more than this sale still owes: keep the covered part on the
        -- sale and leave the rest unallocated for the next one, with a derived id so a
        -- second run cannot split it twice
        UPDATE public.pos_debt_ledger SET amount = v_take, sale_id = v_sale.id WHERE id = v_leg.id;
        INSERT INTO public.pos_debt_ledger
          (merchant_id, customer_id, sale_id, client_op_id, kind, amount,
           method, transfer_ref, note, created_by, shift_id, created_offline_at)
        SELECT l.merchant_id, l.customer_id, NULL, md5('legacy-split:' || l.id::text)::uuid,
               l.kind, v_leg.amount - v_take,
               l.method, l.transfer_ref, l.note, l.created_by, l.shift_id, l.created_offline_at
          FROM public.pos_debt_ledger l WHERE l.id = v_leg.id
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
      END IF;
      v_sale.open_amt := v_sale.open_amt - v_take;
    END LOOP;

    IF v_sale.open_amt <= 0 THEN
      UPDATE public.platform_commissions
         SET status = 'computed'
       WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id AND status = 'deferred';
      IF FOUND THEN v_flipped := v_flipped + 1; END IF;
    END IF;
  END LOOP;

  SELECT COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END), 0)
    INTO v_open
    FROM public.pos_debt_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id;

  IF v_open <= 0 THEN
    RAISE EXCEPTION 'NOTHING_OWED';
  END IF;
  IF p_amount > v_open THEN
    RAISE EXCEPTION 'PAYMENT_EXCEEDS_DEBT outstanding %', v_open;
  END IF;

  v_remaining := p_amount;

  FOR v_sale IN
    SELECT s.id, s.created_at,
           COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                    WHEN 'payment' THEN -l.amount ELSE 0 END), 0) AS open_amt
      FROM public.pos_sales s
      JOIN public.pos_debt_ledger l ON l.sale_id = s.id
     WHERE s.merchant_id = p_merchant_id AND s.pos_customer_id = p_customer_id
     GROUP BY s.id, s.created_at
    HAVING COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount WHEN 'reversal' THEN -l.amount
                                    WHEN 'payment' THEN -l.amount ELSE 0 END), 0) > 0
     ORDER BY s.created_at, s.id
  LOOP
    EXIT WHEN v_remaining <= 0;

    -- Same lock order as the void, and for the same reason: the void holds the sale row
    -- while it reverses the commission and the debt, so a payment that read the sale
    -- before the void took it would allocate against a sale that no longer exists.
    -- Taking the sale lock here, in the same order every time, means one of the two
    -- waits for the other instead of both deciding from a stale read. No deadlock: the
    -- void takes only the sale, and this takes the customer first, which the void never
    -- touches.
    PERFORM 1 FROM public.pos_sales s WHERE s.id = v_sale.id FOR UPDATE;
    SELECT s.voided_at INTO v_voided FROM public.pos_sales s WHERE s.id = v_sale.id;
    IF v_voided IS NOT NULL THEN
      -- voided while we waited: its debt was reversed, so there is nothing to pay here
      CONTINUE;
    END IF;

    v_alloc := LEAST(v_remaining, v_sale.open_amt);

    INSERT INTO public.pos_debt_ledger
      (merchant_id, customer_id, sale_id, client_op_id, kind, amount,
       method, transfer_ref, note, created_by)
    VALUES
      (p_merchant_id, p_customer_id, v_sale.id,
       md5(v_prefix || ':' || v_sale.id::text)::uuid,
       'payment', v_alloc, p_method, v_ref,
       NULLIF(btrim(COALESCE(p_note, '')), ''), v_uid)
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING;

    v_remaining := v_remaining - v_alloc;
    v_paid := v_paid || v_sale.id;

    -- this sale is settled: its commission becomes payable
    IF v_alloc >= v_sale.open_amt THEN
      UPDATE public.platform_commissions
         SET status = 'computed'
       WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id AND status = 'deferred';
      IF FOUND THEN v_flipped := v_flipped + 1; END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'ok', true,
    'paid', p_amount,
    'method', p_method,
    'transfer_ref', v_ref,
    'sales', to_jsonb(v_paid),
    'commissions_made_payable', v_flipped,
    'outstanding_after', COALESCE((
      SELECT sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END)
        FROM public.pos_debt_ledger l
       WHERE l.merchant_id = p_merchant_id AND l.customer_id = p_customer_id), 0));
END;
$body$;

REVOKE ALL ON FUNCTION public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text, text) FROM PUBLIC;
DO $rev985pay$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text, text) FROM anon';
  END IF;
END
$rev985pay$;
GRANT EXECUTE ON FUNCTION public.pos_record_debt_payment(uuid, uuid, numeric, text, text, text, text) TO authenticated;

-- ─── postcheck ───────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_src text;
  v_comment text;
BEGIN
  -- RAISE, not ASSERT, for the same reason as the preconditions: a postcheck that a
  -- session setting can switch off is not a postcheck.
  --
  -- No md5 pin on the bodies this file installs. A pin that compares a body to a
  -- constant in the same file only proves the file matches itself; it catches nothing
  -- that a marker does not, and it turns every edit into a chore that invites
  -- "just update the hash". The preconditions keep their md5 because 945's body is
  -- external to this file.
  IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)') IS NOT NULL THEN
    RAISE EXCEPTION '985 postcheck: the nine-argument pos_create_sale is still there, so existing callers keep the body that refuses deferred';
  END IF;
  IF to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '985 postcheck: the ten-argument pos_create_sale is missing';
  END IF;

  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('DEFERRED_NEEDS_CUSTOMER' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the deferred customer check did not land';
  END IF;
  IF position('CUSTOMER_INACTIVE' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the inactive-customer check did not land';
  END IF;
  IF position('pos_sale_payments' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the payments insert did not land';
  END IF;
  IF position('pos_debt_ledger' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the debt charge did not land';
  END IF;
  IF position('pos_customer_id' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the sale does not record its customer in pos_customer_id, which is the column the return path reads';
  END IF;
  IF position('''deferred''' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: nothing writes the deferred commission state';
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)'));
  IF position('status IN (''computed'', ''deferred'')' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the void does not reverse a deferred commission';
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)'));
  IF position('v_credit' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: a return would still make a credit sale''s commission payable';
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'));
  IF v_src IS NULL THEN
    RAISE EXCEPTION '985 postcheck: cashier_return_sale is missing';
  END IF;
  IF position('WHEN ''payment'' THEN -d.amount' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the return path still ignores payments when it works out what is owed, so a paid credit sale refunds as debt relief and the ledger ends in credit';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'platform_commissions_status_check'
       AND conrelid = 'public.platform_commissions'::regclass
       AND convalidated
       AND pg_get_constraintdef(oid) LIKE '%deferred%') THEN
    RAISE EXCEPTION '985 postcheck: the status check does not allow deferred, or is still NOT VALID';
  END IF;

  -- The comment is the only place a reader is told which states this constraint covers,
  -- so its TEXT is asserted, not its presence: a comment that says four states over a
  -- three-state constraint reads authoritative and is worse than no comment at all.
  v_comment := (SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint
                 WHERE conrelid = 'public.platform_commissions'::regclass
                   AND conname = 'platform_commissions_status_check');
  IF v_comment IS DISTINCT FROM 'Admits computed, settled and reversed since 000_baseline:346, and deferred since 985 (a credit sale: the commission is real money that has not arrived yet). App readers call settled "fulfilled" and computed "pending" (488:29-31, 958): a reader filtering on either of those two strings matches nothing and reports zero.' THEN
    RAISE EXCEPTION '985 postcheck: platform_commissions_status_check comment is %, not the wording this migration installs - a comment that names states the constraint does not cover reads authoritative and is worse than none', coalesce(v_comment, '<none>');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger t
                  WHERE t.tgrelid = 'public.pos_debt_ledger'::regclass
                    AND t.tgname = 'trg_pos_debt_adopt_payment' AND NOT t.tgisinternal) THEN
    RAISE EXCEPTION '985 postcheck: an offline payment is not attributed to a sale when it is written, so its commission can never become payable';
  END IF;

  IF to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION '985 postcheck: pos_record_debt_payment is missing, so a deferred commission has no way to become payable';
  END IF;
  IF to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '985 postcheck: the six-argument pos_record_debt_payment is still installed, and it throws the method away';
  END IF;
  IF has_function_privilege('anon', 'public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '985 postcheck: anon can record debt payments';
  END IF;

  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text)'));
  IF position('IDEMPOTENCY_KEY_REQUIRED' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: a debt payment with no idempotency key is still accepted, and a retry pays twice';
  END IF;
  IF position('_pos_transfer_ref' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the debt payment does not use the shared transfer-reference rule';
  END IF;
  IF position('transfer_ref' in v_src) = 0 OR position('method' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the debt payment does not store how it was paid';
  END IF;

  -- one rule, not two copies of it: both money paths call the same function
  IF to_regprocedure('public._pos_transfer_ref(text,text)') IS NULL THEN
    RAISE EXCEPTION '985 postcheck: _pos_transfer_ref is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('_pos_transfer_ref' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the sale still carries its own copy of the transfer-reference rule, so the two paths can drift';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
     AND has_function_privilege('anon', 'public._pos_transfer_ref(text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '985 postcheck: anon can call the transfer-reference helper';
  END IF;

  -- the payment row records its instrument
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'pos_debt_ledger'
         AND column_name IN ('method', 'transfer_ref')) <> 2 THEN
    RAISE EXCEPTION '985 postcheck: pos_debt_ledger does not record how a payment was made';
  END IF;
  -- and the 471 pin was taken again for the table this migration changed, with no other
  -- table left drifted
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '985 postcheck: the cashier policy pins drifted: %',
      (SELECT string_agg(format('%s (pinned %s, now %s)', t, p.pin, public._cashier_policy_set_md5(t)), ', ')
         FROM public.cashier_policy_pin_drift() t
         LEFT JOIN public.cashier_policy_pins p ON p.table_name = t);
  END IF;

  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)'));
  IF position('deferred_commission' in v_src) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the deferred bucket did not land in the commission summary';
  END IF;
  -- 958's by-rate status filter, still there: without it the breakdown disagrees with the
  -- total by exactly the reversed rows, which is the regression 958 exists to fix
  IF position('commission_by_rate' in v_src) = 0
     OR position('pc.status <> ''reversed''' in substring(v_src from position('commission_by_rate' in v_src))) = 0 THEN
    RAISE EXCEPTION '985 postcheck: the by-rate breakdown lost 958''s reversed filter';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) AS c
                  WHERE p.oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)')
                    AND c LIKE 'search_path=%pg_temp%') THEN
    RAISE EXCEPTION '985 postcheck: the summary does not pin pg_temp';
  END IF;

  -- EVERY BODY THIS FILE INSTALLS IS ASSERTED, counted from the file rather than from memory. The
  -- checks above prove behaviour; these prove identity, which is what the next migration's
  -- precondition reads. Eight functions go in here, and the one this file was written for is only
  -- the first of them.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_transfer_ref(text,text)');
  IF md5(v_src) IS DISTINCT FROM '8302540352967c20c8680664c75306f1' OR length(v_src) <> 319 THEN
    RAISE EXCEPTION '985 postcheck: public._pos_transfer_ref(text,text) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  IF md5(v_src) IS DISTINCT FROM 'ec0a714ee15b87ae31db088bb2a5f100' OR length(v_src) <> 14523 THEN
    RAISE EXCEPTION '985 postcheck: public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  IF md5(v_src) IS DISTINCT FROM '5d9080e5148a635e2c859d9ef54b385e' OR length(v_src) <> 4959 THEN
    RAISE EXCEPTION '985 postcheck: public._pos_void_core(uuid,text,uuid) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)');
  IF md5(v_src) IS DISTINCT FROM 'b3ca700fdc722fc1ed8b6bf336b0c5ad' OR length(v_src) <> 3499 THEN
    RAISE EXCEPTION '985 postcheck: public._pos_return_commission(uuid,numeric,numeric,numeric) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF md5(v_src) IS DISTINCT FROM 'c6db9ecff86527ec71b51080ede0399d' OR length(v_src) <> 14113 THEN
    RAISE EXCEPTION '985 postcheck: public.cashier_return_sale(uuid,text,jsonb,text,uuid) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.platform_commission_summary(timestamptz,timestamptz)');
  IF md5(v_src) IS DISTINCT FROM '19e2a98634d5280064efd7266b7523df' OR length(v_src) <> 2842 THEN
    RAISE EXCEPTION '985 postcheck: public.platform_commission_summary(timestamptz,timestamptz) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_debt_adopt_payment()');
  IF md5(v_src) IS DISTINCT FROM 'b349912706528d2074738127af72763b' OR length(v_src) <> 2250 THEN
    RAISE EXCEPTION '985 postcheck: public._pos_debt_adopt_payment() is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text)');
  IF md5(v_src) IS DISTINCT FROM '11f7266340bd45fb0288a8983ffd731b' OR length(v_src) <> 12606 THEN
    RAISE EXCEPTION '985 postcheck: public.pos_record_debt_payment(uuid,uuid,numeric,text,text,text,text) is not the body this file installs (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
END
$post$;
