-- 693: a mobile-POS transfer sale records its transfer reference.
--
-- REVISED per the 693 SECURITY review (NO-GO on the first draft): the
-- first draft validated a reference ONLY when one was supplied, so a
-- transfer sale with NO reference at all was still accepted server-side
-- and "mandatory" was not enforced. This revision makes the reference
-- MANDATORY server-side for transfer methods (F1), trims tabs/newlines
-- too (F2), returns the recorded reference on idempotent replay (F3),
-- and verifies the ACL on the already-installed fast path as well (F4).
-- The original draft is kept intact in
-- delwaqty-exhaustive/cashier/fixes/693-mobile-pos-transfer-reference/
-- for the record; this file is the revised version.
--
-- Gap, proven by code review on master 8a28aa5a (2026-12-04): the mobile
-- till accepts InstaPay / Vodafone Cash with no reference, no proof, no
-- trace at all. The payment dropdown offers 'instapay' and
-- 'vodafone_cash', the RPC accepts them, and the sale is recorded with a
-- bare method name. If the transfer never arrives, the owner has nothing
-- to match it against - no reference, no screenshot, no way to tell a
-- real transfer from a made-up one. The Windows POS records both (670:
-- cashier_payment_proof_set); the phone till records neither.
--
-- Fix:
--   * pos_sales gains transfer_ref (text, nullable). pos_sales is pinned
--     (471); the migration re-pins it (670 precedent) and proves no other
--     pinned table drifts.
--   * pos_create_sale gains p_transfer_ref (new 9-arg signature; the
--     8-arg overload is DROPPED, grants re-applied as in 692). For
--     transfer methods the server REFUSES the sale when the reference is
--     missing, empty, whitespace-only, or outside 6..64 chars
--     (BAD_TRANSFER_REFERENCE, the same range 670 enforces) and stores
--     the trimmed reference. The reference is MANDATORY server-side:
--     an old client's 8-arg call, a named-args call omitting
--     p_transfer_ref, and a crafted PostgREST RPC call all fail for
--     transfer methods. Non-transfer methods need no reference and
--     keep working (in this function that is cash: anything outside
--     cash/instapay/vodafone_cash is refused earlier as
--     INVALID_PAYMENT_METHOD). CONSEQUENCE, direct and intended:
--     merchants on the old app version (v25, no reference field) have
--     their transfer sales rejected by the new server until they update
--     the app. The owner approved "mandatory"; this is what it means.
--   * The mobile till gains a "transfer reference" field (transfer
--     methods only) and refuses to complete the sale until a 6..64
--     reference is typed. A proof screenshot upload for the phone till is
--     a follow-up (it needs the storage flow 670 built for Windows).
--
-- Pre-image, pinned: the 692 body (md5 88ed0865506108a5b96b6660fbceca54,
-- length 5647). The keeper MUST verify it against live prod prosrc before
-- applying; the A0 gate refuses on any drift. Apply order: 690, 691, 692,
-- 693. No top-level BEGIN/COMMIT.

ALTER TABLE public.pos_sales
  ADD COLUMN IF NOT EXISTS transfer_ref text;

DO $apply$
DECLARE
  v_old_oid oid := 'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)'::regprocedure;
  v_new_oid oid;
  v_src text;
  c_pre_md5 constant text := '88ed0865506108a5b96b6660fbceca54';
  c_new_md5 constant text := 'b5e4ff8cda076856a917012b48397bfd';
  v_new text := $fn$CREATE OR REPLACE FUNCTION public.pos_create_sale(p_merchant_id uuid, p_items jsonb, p_discount numeric DEFAULT 0, p_payment_method text DEFAULT 'cash'::text, p_customer_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_cash_tendered numeric DEFAULT NULL, p_transfer_ref text DEFAULT NULL)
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
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric)') IS NULL THEN
    RAISE EXCEPTION '693: pos_create_sale (8-arg) is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_old_oid);

  -- The 9-arg check must never cast a possibly-missing signature to
  -- regprocedure: the cast raises 42883, and the md5 subquery below is
  -- an InitPlan, so it runs before the to_regprocedure guard can
  -- short-circuit the AND. Resolve the oid once with to_regprocedure
  -- (NULL while the 9-arg overload does not exist yet) and compare
  -- prosrc through that oid only.
  v_new_oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)');
  IF v_new_oid IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = v_new_oid)) = c_new_md5 THEN
    -- F4: the "already installed" fast path used to skip the grant block
    -- and verify only the body. A matching body with wrong grants must
    -- not pass silently, so verify the ACL here too (same checks as the
    -- install path below). v_new_oid was already resolved (non-NULL)
    -- above the IF, so no re-resolution is needed here.
    IF NOT has_function_privilege('authenticated', v_new_oid, 'EXECUTE')
       OR NOT has_function_privilege('service_role', v_new_oid, 'EXECUTE')
       OR has_function_privilege('anon', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '693 postcheck: the already-installed pos_create_sale has the wrong ACL; review by hand';
    END IF;
    RAISE NOTICE '693: pos_create_sale (9-arg) already installed';
  ELSE
    -- A0: the 8-arg body is the 692 body this file was written against.
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 5647 THEN
      RAISE EXCEPTION '693 A0: pos_create_sale drifted from the pinned 692 body (md5 %, length %; expected 88ed0865506108a5b96b6660fbceca54 / 5647); review by hand',
        md5(v_src), length(v_src);
    END IF;

    DROP FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric);
    EXECUTE v_new;

    -- The 9-arg function exists now (EXECUTE v_new just created it);
    -- re-resolve the oid the same NULL-safe way instead of casting.
    v_new_oid := to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)');
    IF v_new_oid IS NULL THEN
      RAISE EXCEPTION '693 postcheck: the 9-arg function did not land';
    END IF;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO authenticated;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO postgres;
    GRANT EXECUTE ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) TO service_role;
    REVOKE ALL ON FUNCTION public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text) FROM PUBLIC;

    v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_new_oid);
    IF md5(v_src) <> c_new_md5 THEN
      RAISE EXCEPTION '693 postcheck: installed pos_create_sale body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
    END IF;
    IF position('BAD_TRANSFER_REFERENCE' in v_src) = 0 THEN
      RAISE EXCEPTION '693 postcheck: the reference check did not land in pos_create_sale';
    END IF;
    IF NOT has_function_privilege('authenticated', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '693 postcheck: authenticated lost EXECUTE on pos_create_sale';
    END IF;
    IF NOT has_function_privilege('service_role', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '693 postcheck: service_role lost EXECUTE on pos_create_sale';
    END IF;
    IF has_function_privilege('anon', v_new_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '693 postcheck: anon can execute pos_create_sale';
    END IF;
  END IF;
END
$apply$;

INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sales']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '693: a pinned table still drifts after the re-pin';
  END IF;
  IF to_regprocedure('public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text)') IS NULL THEN
    RAISE EXCEPTION '693: pos_create_sale (9-arg) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'pos_sales'
                    AND column_name = 'transfer_ref') THEN
    RAISE EXCEPTION '693: transfer_ref column did not land';
  END IF;
END
$post$;
