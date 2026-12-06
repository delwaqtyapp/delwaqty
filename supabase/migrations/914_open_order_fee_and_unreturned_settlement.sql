-- 914: the money side of the open-order and unreturned-order rules.
--
-- Owner rules, given 2026-12-06 07:43 EET:
--   1. An order that arrives open at the customer is the captain's: he was
--      already required to refuse an unsealed order at pickup and photograph
--      it, so carrying an open one is his. The delivery fee is deducted from
--      his commission.
--   5. An order that is not returned, and that the merchant refuses to receive,
--      is the captain's at the order price, paid from his insurance money. What
--      the cover cannot take stays on him as a debt to the merchant, and the
--      merchant is made whole either way.
--
-- What this file does NOT do, deliberately:
--   * It does not decide when a claim is upheld. That is the capture side's
--     record and the admin's decision; this is the posting those decisions
--     call. The evidence gate on the captain's own pay is a separate change and
--     stays off until the delivery-code capture screen ships.
--   * It does not charge the customer. His side is 912's refusal debt and 849's
--     refund, not this file.
--   * It does not model the return trip. Both rules rest on goods coming back
--     to the merchant, and nothing in this tree models that yet: this file only
--     posts money for a decision someone else has already taken.
--   * It does not change the QR shortfall rule. That the merchant bears the
--     excess today (749 §4o, admin_settle_from_insurance) is the behaviour the
--     owner's rule 5 overturns for THIS case only. Changing it for the stop
--     remittance path is a change to 749, not to this file, and is not made
--     here.
--
-- The gate is the one this tree already puts on captain-side settlement money
-- (749 §4o): FINANCIAL_SETTLEMENT_APPROVE, checked against the captain's OWN
-- region, refused when that region cannot be resolved. Not a bare is_admin():
-- an admin who may not approve settlements must not be able to move a captain's
-- commission or his insurance because he happens to hold an admin role. The
-- owner passes, because has_permission returns true for him.
--
-- Two kinds on driver_commission_ledger: 'open_order_fee' and
-- 'open_order_fee_reversal'. Not 'adjust': driver_commission_ledger is unique
-- on (order_id, kind), so 'adjust' is a single slot per order shared with every
-- other adjustment, and a charge plus its reversal could not both be 'adjust'.
-- A row should also name the rule that produced it rather than leaving the next
-- reader to open the order to find out. The constraint is dropped by the name
-- the catalogue reports, not by an assumed name, then the full list is
-- restated - the same edit 912 makes on the merchant ledger.
--
-- Whole bodies with a guard, not anchored text: three collisions in one morning
-- came from anchors that held only against the exact text the previous file
-- left behind. This file replaces whole bodies and says so, and the guard
-- refuses to run unless the 749 functions it posts through are present.
--
-- Ordering: after 749, which creates the two ledgers, driver_obligations and the
-- insurance pair, and the three posters called here. Nothing in the 907/908/913
-- chain changes any of those signatures.

-- ── guard: the bodies this file posts through ──────────────────────────────
DO $guard914$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(f, ', ') INTO v_missing FROM unnest(ARRAY[
    'public._dwallet_post(uuid,text,numeric,uuid,text,uuid)',
    'public._merchant_cash_credit(uuid,numeric,uuid,text,text,uuid)',
    'public._driver_insurance_consume(uuid,uuid,numeric)',
    'public.is_admin()',
    'public._is_owner_uid(uuid)',
    'public._is_active_admin_uid(uuid)',
    'public.has_permission(text,uuid,uuid)',
    'public._driver_region(uuid)'
  ]) AS f
  WHERE to_regprocedure(f) IS NULL;
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '914 requires 749: % not found. Nothing has been changed by this attempt', v_missing;
  END IF;
  IF to_regclass('public.driver_commission_ledger') IS NULL
     OR to_regclass('public.driver_obligations') IS NULL
     OR to_regclass('public.merchant_cash_ledger') IS NULL THEN
    RAISE EXCEPTION '914 requires 749: a ledger table is missing. Nothing has been changed by this attempt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.driver_commission_ledger'::regclass
                    AND contype = 'c'
                    AND pg_get_constraintdef(oid) LIKE '%trip_start_no_scan_penalty%') THEN
    RAISE EXCEPTION '914: the captain ledger kind constraint is not where this file expects it';
  END IF;
END $guard914$;

-- ── the two kinds ──────────────────────────────────────────────────────────
DO $mk914$
DECLARE
  v_con text;
BEGIN
  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.driver_commission_ledger'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%trip_start_no_scan_penalty%';
  EXECUTE format('ALTER TABLE public.driver_commission_ledger DROP CONSTRAINT %I', v_con);
END
$mk914$;

-- 749's list, restated whole, with the two values this file adds. 'adjust'
-- stays for genuine adjustments and is not used for this.
ALTER TABLE public.driver_commission_ledger
  ADD CONSTRAINT driver_commission_ledger_kind_check
  CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'commission_reversal'::text,
                           'adjust'::text, 'trip_start_no_scan_penalty'::text,
                           'open_order_fee'::text, 'open_order_fee_reversal'::text]));

-- ── rule 1: the captain carries the delivery fee of an open order ──────────
-- Internal: the caller has already decided the claim is upheld. Idempotent by
-- the unique (order_id, kind): _dwallet_post returns NULL when the row exists.
CREATE OR REPLACE FUNCTION public._captain_open_order_fee(
  p_order_id uuid,
  p_actor uuid,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_fee numeric;
  v_balance numeric;
BEGIN
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN');
  END IF;
  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  IF v_fee <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_FEE');
  END IF;
  v_balance := public._dwallet_post(
    v_order.driver_id, 'open_order_fee', -v_fee, p_order_id,
    coalesce(nullif(btrim(p_reason), ''),
             'delivery fee: the order arrived open and the captain carried it'),
    p_actor);
  IF v_balance IS NULL THEN
    -- the row already existed: _dwallet_post's own ON CONFLICT did nothing
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_CHARGED', 'charged', v_fee);
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'CHARGED',
                            'charged', v_fee, 'balance', v_balance);
END;
$function$;
REVOKE ALL ON FUNCTION public._captain_open_order_fee(uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- The admin door. Rule 1 is a decision, so the decision carries its reason and
-- the posting above is what it calls.
CREATE OR REPLACE FUNCTION public.admin_charge_open_order_fee(
  p_order_id uuid,
  p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- a customer learns nothing about whether the order exists
  IF NOT (public._is_owner_uid(v_uid) OR public._is_active_admin_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT o.driver_id INTO v_driver FROM public.orders o WHERE o.id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_driver IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN');
  END IF;
  v_region := public._driver_region(v_driver);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN public._captain_open_order_fee(p_order_id, v_uid, p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_charge_open_order_fee(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_charge_open_order_fee(uuid, text) TO authenticated;

-- The correction. A charge that cannot be taken back is not a charge, it is a
-- decision nobody can undo, and an overturned claim is exactly when it is owed.
CREATE OR REPLACE FUNCTION public.admin_reverse_open_order_fee(
  p_order_id uuid,
  p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_charged numeric;
  v_balance numeric;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT (public._is_owner_uid(v_uid) OR public._is_active_admin_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN');
  END IF;
  v_region := public._driver_region(v_order.driver_id);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT l.amount INTO v_charged FROM public.driver_commission_ledger l
   WHERE l.order_id = p_order_id AND l.kind = 'open_order_fee';
  IF v_charged IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CHARGED');
  END IF;
  v_balance := public._dwallet_post(
    v_order.driver_id, 'open_order_fee_reversal', -v_charged, p_order_id,
    coalesce(nullif(btrim(p_reason), ''),
             'open-order fee reversed: the claim did not hold'),
    v_uid);
  IF v_balance IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REVERSED');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'REVERSED',
                            'returned', -v_charged, 'balance', v_balance);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_reverse_open_order_fee(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reverse_open_order_fee(uuid, text) TO authenticated;

-- ── rule 5: the order that was not returned ────────────────────────────────
-- The merchant is made whole in full; the captain's insurance takes what its
-- cover can take; whatever is left is his debt to the merchant, carried on the
-- order's own goods obligation rather than on a second row, because
-- driver_obligations is unique on (order_id, kind) with ride_id null.
--
-- Two deliberate differences from 749 §4o (admin_settle_from_insurance):
--   1. The merchant's credit is the FULL price, not the consumed part. The
--      excess does not move to 'merchant_borne_excess'; it moves to the
--      captain. That is the owner's rule 5.
--   2. The obligation is settled by a plain UPDATE, NOT by
--      _749_settle_obligation. That function posts both remittance commissions
--      on a settled goods row because the sale completed. Here the sale did
--      not: the goods never reached the customer and never came back. Posting
--      commissions on it would pay the captain and the merchant a share of a
--      delivery that did not happen.
--
-- No commission posts from this file at all, for the same reason.
--
-- _driver_insurance_consume returns 0 when the insurance switch is off (749's
-- kill-switch), so with insurance disabled the whole price lands on the
-- captain. That is the switch working as designed, not a bug in this file.
CREATE OR REPLACE FUNCTION public.admin_settle_unreturned_order(
  p_order_id uuid,
  p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_ob public.driver_obligations%ROWTYPE;
  v_price numeric;
  v_consumed numeric := 0;
  v_remainder numeric;
  v_merchant_balance numeric;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT (public._is_owner_uid(v_uid) OR public._is_active_admin_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF char_length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN');
  END IF;
  IF v_order.merchant_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  -- the money leaves the captain's side, so the captain's region is the scope
  v_region := public._driver_region(v_order.driver_id);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- once per order: the merchant cash ledger is unique on (order_id, kind)
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger l
              WHERE l.order_id = p_order_id AND l.kind = 'guarantee_payout') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_SETTLED');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations o
   WHERE o.order_id = p_order_id AND o.kind = 'goods' AND o.ride_id IS NULL
   ORDER BY o.created_at DESC
   LIMIT 1;
  IF v_ob.id IS NOT NULL AND v_ob.status = 'open' THEN
    v_price := greatest(coalesce(v_ob.amount, 0), 0);
  ELSE
    -- the goods value, not the total: the delivery fee is not part of what the
    -- merchant lost on goods he no longer has
    v_price := greatest(coalesce(v_order.subtotal, 0), 0);
  END IF;
  IF v_price <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_PRICE');
  END IF;
  v_consumed := coalesce(public._driver_insurance_consume(
                   v_order.driver_id, p_order_id, v_price), 0);
  v_merchant_balance := public._merchant_cash_credit(
    v_order.merchant_id, v_price, p_order_id, 'guarantee_payout',
    coalesce(nullif(btrim(p_reason), ''),
             'the order was not returned and the merchant refused it'),
    v_uid);
  v_remainder := v_price - v_consumed;
  IF v_ob.id IS NOT NULL AND v_ob.status = 'open' THEN
    IF v_remainder > 0 THEN
      UPDATE public.driver_obligations
         SET amount = v_remainder, updated_at = now()
       WHERE id = v_ob.id;
    ELSE
      UPDATE public.driver_obligations
         SET status = 'settled', settled_at = now(),
             settled_via = 'insurance_unreturned',
             actual_amount = v_price, settled_amount = v_consumed,
             shortfall = 0, updated_at = now()
       WHERE id = v_ob.id;
    END IF;
  ELSIF v_remainder > 0 THEN
    -- The goods leg's window is 749's, not one this file picks: the owner set a
    -- fixed 2h remittance window for goods obligations (749:3755-3758, his 2h of
    -- 2026-12-03 00:48:51 recorded there), and a 'goods' row with a different
    -- window would be treated differently by the reminder and escalation state
    -- machine (854's _open_obligation_state) for no stated reason.
    INSERT INTO public.driver_obligations
      (driver_id, order_id, merchant_id, kind, amount, owed_to, status, due_at)
    VALUES
      (v_order.driver_id, p_order_id, v_order.merchant_id, 'goods', v_remainder,
       'merchant', 'open', now() + interval '2 hours');
  END IF;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'SETTLED',
    'price', v_price,
    'from_insurance', v_consumed,
    'captain_owes', greatest(v_remainder, 0),
    'merchant_credited', v_price,
    'merchant_balance', v_merchant_balance);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_settle_unreturned_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_unreturned_order(uuid, text) TO authenticated;

-- ── postcheck: read the result back from the catalogue ─────────────────────
DO $check914$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid = 'public.driver_commission_ledger'::regclass
     AND conname = 'driver_commission_ledger_kind_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '914 postcheck: the kind constraint is not on driver_commission_ledger';
  END IF;
  IF position('open_order_fee' in v_def) = 0 OR position('open_order_fee_reversal' in v_def) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the kind constraint does not carry both kinds: %', v_def;
  END IF;
  IF position('adjust' in v_def) = 0 THEN
    RAISE EXCEPTION '914 postcheck: restating the list dropped adjust';
  END IF;
  IF to_regprocedure('public._captain_open_order_fee(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.admin_charge_open_order_fee(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_reverse_open_order_fee(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_settle_unreturned_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_charge_open_order_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_reverse_open_order_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_settle_unreturned_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: anon can execute an admin door';
  END IF;
  IF has_function_privilege('authenticated', 'public._captain_open_order_fee(uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: the internal posting is callable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_charge_open_order_fee(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: authenticated cannot reach the admin door';
  END IF;
END $check914$;
