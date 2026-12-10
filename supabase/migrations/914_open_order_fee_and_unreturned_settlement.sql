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
-- Two rules from the review on #835, both stated once:
--   * No fallback, ever. Settlement resolves the order's goods obligation or it
--     does nothing. An obligation in any state that is not open is a refusal
--     with the state named, never a fall back to the order subtotal: a subtotal
--     price on a non-open obligation is a second payment for an order that is
--     already settled.
--   * The remainder is debt, not a sale. The merchant is made whole in full at
--     settlement, so the uncovered part is the captain's debt to the platform's
--     guarantee pool, not to the merchant: the pool is what paid the merchant,
--     and refilling it is what keeps it able to cover the next order. The debt
--     is a driver_obligations row of its own kind, 'unreturned_debt', so the
--     paths that collect and settle a sale skip it by their own filters rather
--     than by a flag they would each have to learn.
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
--
-- Who writes the pool. In this tree the poster, _platform_guarantee_pool_post,
-- is the only writer of platform_guarantee_pool and its ledger: every advance
-- and repayment goes through it, which is what keeps the balance and the row in
-- step. service_role can write both tables, as it can every ledger in this
-- schema - the same default privilege opens merchant_cash_ledger and
-- driver_commission_ledger - and that key is the platform's own server-side key,
-- not a client's. So the guarantee here is a code-review invariant, not a
-- database one: an adjustment to the pool must go through the poster, or through
-- a SECURITY DEFINER function that writes an audit row of its own, and it must
-- not be a bare UPDATE. anon and authenticated hold nothing on either table.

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
                           'open_order_fee'::text, 'open_order_fee_reversal'::text,
                           'unreturned_debt_paid'::text]));

-- ── the debt's own kind ────────────────────────────────────────────────────
-- The remainder is not a sale. Keeping it as 'goods' would leave it in front of
-- every path that selects goods rows: the QR scan, admin_settle_from_insurance
-- and _749_settle_obligation, which posts commissions on any goods row with an
-- order. Each of those would have to learn a flag, which means three whole-body
-- replacements of applied functions. A kind of its own is one constraint
-- restated here, and those three paths skip the row by the filter they already
-- have.
DO $mk_ob914$
DECLARE
  v_con text;
BEGIN
  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.driver_obligations'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%''goods''%'
     AND pg_get_constraintdef(oid) LIKE '%''reversal''%';
  IF v_con IS NULL THEN
    RAISE EXCEPTION '914: the obligation kind constraint is not where this file expects it. Nothing has been changed by this attempt';
  END IF;
  EXECUTE format('ALTER TABLE public.driver_obligations DROP CONSTRAINT %I', v_con);
END
$mk_ob914$;

-- 749's three values, restated whole, with the debt this file adds.
ALTER TABLE public.driver_obligations
  ADD CONSTRAINT driver_obligations_kind_check
  CHECK (kind = ANY (ARRAY['goods'::text, 'commission'::text, 'reversal'::text,
                           'unreturned_debt'::text]));

-- ── the pool the remainder is owed to ──────────────────────────────────────
-- Nothing in this tree held a balance, so the money the platform puts in to make
-- the merchant whole had no place to come from and the repayment had no place
-- to land. A debt that closes against nothing is not a ledger, it is a hole
-- with a row in front of it. One row, and a ledger with the same once-per-order
-- discipline the captain and merchant ledgers use.
CREATE TABLE IF NOT EXISTS public.platform_guarantee_pool (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  balance numeric(14,2) NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);
INSERT INTO public.platform_guarantee_pool (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.platform_guarantee_pool_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('advance', 'repayment')),
  order_id uuid,
  amount numeric(14,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(14,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS platform_guarantee_pool_ledger_order_kind_uidx
  ON public.platform_guarantee_pool_ledger (order_id, kind) WHERE order_id IS NOT NULL;

-- The pool is the platform's, and no client reads it: the only door is the
-- SECURITY DEFINER poster below, which runs as the owner. RLS on every public
-- table is a gate this repo enforces by test (redteam_pgtap_negative_rls), and a
-- table that arrives without it fails the run rather than opening quietly.
ALTER TABLE public.platform_guarantee_pool ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_guarantee_pool_ledger ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.platform_guarantee_pool FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.platform_guarantee_pool_ledger FROM PUBLIC, anon, authenticated;

-- p_amount is signed: negative for an advance the pool made, positive for a
-- repayment into it. The ledger row is written BEFORE the balance moves, and a
-- conflict returns NULL without touching the balance - the order
-- _dwallet_post uses and _driver_insurance_consume does not, which is how a
-- second consume on one order could take money and leave no row.
CREATE OR REPLACE FUNCTION public._platform_guarantee_pool_post(
  p_kind text,
  p_order uuid,
  p_amount numeric,
  p_reason text,
  p_actor uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_new numeric;
  v_id bigint;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('advance', 'repayment') THEN
    RAISE EXCEPTION '914: unknown pool posting kind %', p_kind;
  END IF;
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  PERFORM 1 FROM public.platform_guarantee_pool WHERE id = 1 FOR UPDATE;
  SELECT balance INTO v_new FROM public.platform_guarantee_pool WHERE id = 1;
  v_new := COALESCE(v_new, 0) + p_amount;
  INSERT INTO public.platform_guarantee_pool_ledger
    (kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_kind, p_order, p_amount, v_new, public._749_clean_text(p_reason), p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.platform_guarantee_pool SET balance = v_new, updated_at = now() WHERE id = 1;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._platform_guarantee_pool_post(text, uuid, numeric, text, uuid) FROM PUBLIC, anon, authenticated;

-- ── rule 1: the captain carries the delivery fee of an open order ──────────
-- Internal: the caller has already decided the claim is upheld. Idempotent by
-- the unique (order_id, kind): _dwallet_post returns NULL when the row exists.
CREATE OR REPLACE FUNCTION public._captain_open_order_fee(
  p_order_id uuid,
  p_driver uuid,
  p_actor uuid,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_fee numeric;
  v_balance numeric;
BEGIN
  IF p_order_id IS NULL OR p_driver IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  SELECT greatest(coalesce(o.delivery_fee, 0), 0) INTO v_fee
    FROM public.orders o WHERE o.id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_fee <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_FEE');
  END IF;
  -- 914 (review): the captain is a parameter, never a second read of the order.
  -- The admin door locks the order row, captures driver_id and authorizes that
  -- captain's region; this posting debits that captain even if dispatch
  -- reassigns the order between the two calls. Reading driver_id here again is
  -- how a charge approved for one captain lands on another.
  v_balance := public._dwallet_post(
    p_driver, 'open_order_fee', -v_fee, p_order_id,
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
REVOKE ALL ON FUNCTION public._captain_open_order_fee(uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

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
  -- 914 (review): the order row is locked and the captain captured once, so the
  -- region this door authorizes is the region of the captain the posting debits.
  SELECT o.driver_id INTO v_driver FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;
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
  RETURN public._captain_open_order_fee(p_order_id, v_driver, v_uid, p_reason);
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
  v_charged_driver uuid;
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
  -- 914 (review): the captain of record is the one on the charge row, not the
  -- order's current driver_id. A reassignment between the charge and its
  -- reversal used to credit the new captain and leave the original charged, and
  -- to authorize the wrong region while doing it. The order row is locked only
  -- to keep charge and reversal in one serialized order; nothing here reads its
  -- driver_id.
  PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT l.driver_id, l.amount INTO v_charged_driver, v_charged
    FROM public.driver_commission_ledger l
   WHERE l.order_id = p_order_id AND l.kind = 'open_order_fee';
  IF v_charged IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CHARGED');
  END IF;
  v_region := public._driver_region(v_charged_driver);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_balance := public._dwallet_post(
    v_charged_driver, 'open_order_fee_reversal', -v_charged, p_order_id,
    coalesce(nullif(btrim(p_reason), ''),
             'open-order fee reversed: the claim did not hold'),
    v_uid);
  IF v_balance IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REVERSED');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'REVERSED',
                            'returned', -v_charged, 'captain', v_charged_driver,
                            'balance', v_balance);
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
  v_pool_balance numeric;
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
  -- 914 (review): orders, then the obligation, both locked, before the payout
  -- check and before any money moves. The order lock alone does not serialize
  -- this against admin_settle_from_insurance, which locks the obligation and not
  -- the order: with only the order held, both settlements passed their checks
  -- and both consumed the same cover.
  SELECT * INTO v_ob FROM public.driver_obligations o
   WHERE o.order_id = p_order_id AND o.kind = 'goods' AND o.ride_id IS NULL
   ORDER BY o.created_at DESC
   LIMIT 1
   FOR UPDATE;
  -- 914 (review): no fallback, ever. Settlement resolves the obligation or it
  -- does nothing. The subtotal fallback this replaces priced a second
  -- settlement for an order whose obligation was already settled, and its insert
  -- collided with the (order_id, kind) unique index when the row existed in a
  -- non-open state.
  IF v_ob.id IS NULL THEN
    -- Nothing left to settle. If the merchant was already credited for this
    -- order, that is the answer the operator needs, not "no obligation": the
    -- row they are looking for became the debt this file converts it to.
    IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger l
                WHERE l.order_id = p_order_id AND l.kind = 'guarantee_payout') THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_SETTLED');
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'NO_OBLIGATION');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_NOT_OPEN',
                              'status', v_ob.status);
  END IF;
  -- once per order: the merchant cash ledger is unique on (order_id, kind)
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger l
              WHERE l.order_id = p_order_id AND l.kind = 'guarantee_payout') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_SETTLED');
  END IF;
  -- the goods value, not the total: the delivery fee is not part of what the
  -- merchant lost on goods he no longer has
  v_price := greatest(coalesce(v_ob.amount, 0), 0);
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
  IF v_remainder > 0 THEN
    -- The pool paid this part of the merchant's credit, so the pool carries the
    -- debt. The row stops being the order's sale obligation and becomes the
    -- captain's debt: its own kind, owed to the pool, no merchant on it, and the
    -- same 2h goods window 749 sets on every other goods obligation - a second
    -- clock is what the reminder and escalation state machine cannot survive.
    v_pool_balance := public._platform_guarantee_pool_post(
      'advance', p_order_id, -v_remainder,
      coalesce(nullif(btrim(p_reason), ''),
               'guarantee advance: the captain''s cover did not reach the price'),
      v_uid);
    UPDATE public.driver_obligations
       SET kind = 'unreturned_debt',
           amount = v_remainder,
           owed_to = 'platform',
           merchant_id = NULL,
           due_at = now() + interval '2 hours',
           updated_at = now()
     WHERE id = v_ob.id;
  ELSE
    UPDATE public.driver_obligations
       SET status = 'settled', settled_at = now(),
           settled_via = 'insurance_unreturned',
           actual_amount = v_price, settled_amount = v_consumed,
           shortfall = 0, updated_at = now()
     WHERE id = v_ob.id;
  END IF;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'SETTLED',
    'price', v_price,
    'from_insurance', v_consumed,
    'captain_owes', greatest(v_remainder, 0),
    'merchant_credited', v_price,
    'merchant_balance', v_merchant_balance,
    'pool_balance', v_pool_balance);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_settle_unreturned_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_unreturned_order(uuid, text) TO authenticated;

-- ── the captain pays the debt back ─────────────────────────────────────────
-- One repayment per order, in full: the captain's commission ledger is unique
-- on (order_id, kind), so a partial payment could not be recorded twice and a
-- half-paid debt would be a row that says settled with money still owed.
-- The debit may take his wallet negative; that is what the grace machinery is
-- for, and it is his debt.
CREATE OR REPLACE FUNCTION public.captain_repay_unreturned_debt(
  p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_d uuid;
  v_ob public.driver_obligations%ROWTYPE;
  v_balance numeric;
  v_pool_balance numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT d.id INTO v_d FROM public.drivers d WHERE d.user_id = v_uid;
  IF v_d IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER');
  END IF;
  PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations o
   WHERE o.order_id = p_order_id
     AND o.kind = 'unreturned_debt'
     AND o.driver_id = v_d
     AND o.ride_id IS NULL
   FOR UPDATE;
  IF v_ob.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_PAID', 'status', v_ob.status);
  END IF;
  IF coalesce(v_ob.amount, 0) <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_AMOUNT');
  END IF;
  v_balance := public._dwallet_post(
    v_d, 'unreturned_debt_paid', -v_ob.amount, p_order_id,
    'unreturned order: the captain repaid the guarantee advance', v_uid);
  IF v_balance IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_PAID');
  END IF;
  v_pool_balance := public._platform_guarantee_pool_post(
    'repayment', p_order_id, v_ob.amount,
    'unreturned order: the captain repaid the guarantee advance', v_uid);
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(),
         settled_via = 'unreturned_debt_paid',
         actual_amount = v_ob.amount, settled_amount = v_ob.amount,
         shortfall = 0, updated_at = now()
   WHERE id = v_ob.id;
  RETURN jsonb_build_object('ok', true, 'code', 'REPAID',
                            'paid', v_ob.amount, 'balance', v_balance,
                            'pool_balance', v_pool_balance);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_repay_unreturned_debt(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_repay_unreturned_debt(uuid) TO authenticated;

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
  IF position('unreturned_debt_paid' in v_def) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the captain ledger does not carry the repayment kind';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid = 'public.driver_obligations'::regclass
     AND conname = 'driver_obligations_kind_check';
  IF v_def IS NULL OR position('unreturned_debt' in v_def) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the obligation kind constraint does not carry unreturned_debt';
  END IF;
  IF position('''goods''' in v_def) = 0 OR position('''reversal''' in v_def) = 0 THEN
    RAISE EXCEPTION '914 postcheck: restating the obligation list dropped one of 749''s kinds: %', v_def;
  END IF;
  IF to_regclass('public.platform_guarantee_pool') IS NULL
     OR to_regclass('public.platform_guarantee_pool_ledger') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: the guarantee pool is missing';
  END IF;
  IF (SELECT count(*) FROM public.platform_guarantee_pool) <> 1 THEN
    RAISE EXCEPTION '914 postcheck: the guarantee pool does not hold exactly one row';
  END IF;
  -- the gate redteam_pgtap_negative_rls enforces, checked here where the tables
  -- are created rather than discovered by the next full run
  -- A table that is not there has no relrowsecurity to read, and a later
  -- migration that dropped and recreated one must not pass this by having
  -- nothing to check: the absence is refused first, by name.
  IF to_regclass('public.platform_guarantee_pool') IS NULL
     OR to_regclass('public.platform_guarantee_pool_ledger') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: a pool table is missing';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.platform_guarantee_pool'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.platform_guarantee_pool_ledger'::regclass) THEN
    RAISE EXCEPTION '914 postcheck: a pool table has RLS off';
  END IF;
  IF has_table_privilege('authenticated', 'public.platform_guarantee_pool', 'SELECT')
     OR has_table_privilege('anon', 'public.platform_guarantee_pool_ledger', 'SELECT') THEN
    RAISE EXCEPTION '914 postcheck: a pool table is readable by a client role';
  END IF;
  IF to_regprocedure('public._platform_guarantee_pool_post(text,uuid,numeric,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: the pool posting is missing';
  END IF;
  IF has_function_privilege('authenticated', 'public._platform_guarantee_pool_post(text,uuid,numeric,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: the pool posting is callable by authenticated';
  END IF;
  IF to_regprocedure('public._captain_open_order_fee(uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.admin_charge_open_order_fee(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_reverse_open_order_fee(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_settle_unreturned_order(uuid,text)') IS NULL
     OR to_regprocedure('public.captain_repay_unreturned_debt(uuid)') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_charge_open_order_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_reverse_open_order_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_settle_unreturned_order(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.captain_repay_unreturned_debt(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: anon can execute an admin door';
  END IF;
  IF has_function_privilege('authenticated', 'public._captain_open_order_fee(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: the internal posting is callable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_charge_open_order_fee(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '914 postcheck: authenticated cannot reach the admin door';
  END IF;
END $check914$;

-- ── the suspension branch, re-emitted with its precondition ────────────────
-- What this replaces: public._settlement_escalation_sweep() whole, as 830 left
-- it (830:81 is its last definition on master; 529, 395 and the baseline are
-- earlier versions of the same function). Nothing else patches it: checked
-- against master, the only open changes touching driver_obligations are 907's
-- reassign release and this file.
--
-- Why it is replaced rather than guarded from outside: step 2 of the sweep sums
-- every open or disputed platform-owed obligation and suspends the captain once
-- that total passes settlement_suspension_amount. It reads no due date, no
-- reminder and no complaint, so the first run after any debt suspends him. The
-- postcheck below can only refuse a schedule that arms the escalation without
-- the reminder ladder, which is not the same thing as the branch having an order.
--
-- The change is three predicates, all on the same ladder. (1) An obligation
-- counts toward suspension only once it has already produced its ops complaint
-- (escalated_at IS NOT NULL, set in step 1 of this same sweep after due_at +
-- settlement_escalation_hours). A debt created this morning is therefore not a
-- suspension on the next run; it walks the rungs. (2) Disputed obligations stop
-- counting toward suspension, at the rung and at the expiry: a captain is not
-- suspended over a debt he is contesting, and a dispute must not extend a
-- suspension the dispute was meant to pause. (3) The complaint rung consults the
-- reminder record, so a reminder that never went out delays escalation - with a
-- floor under it, because a predicate that waits on another job's stamp turns a
-- stopped reminder sweep into a ladder that stalls silently.
--
-- Everything else in the body is 830's, unchanged: the complaint insert, the
-- cash warning, the suspension window and the reactivation branch. The
-- reactivation sum is NOT filtered - it decides when a suspension lifts, and a
-- debt that is still outstanding should keep him suspended whether or not it has
-- been complained about yet.
DO $check_830$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public._settlement_escalation_sweep()') IS NULL THEN
    RAISE EXCEPTION '914 precondition: public._settlement_escalation_sweep() does not exist. 830 has not been applied; re-read both before re-running.';
  END IF;
  v_src := pg_get_functiondef('public._settlement_escalation_sweep()'::regprocedure);
  IF position('HAVING sum(o.amount) FILTER (WHERE o.status IN (''open'',''disputed'')) > v_amount' IN v_src) = 0 THEN
    RAISE EXCEPTION '914 precondition: the live _settlement_escalation_sweep does not carry 830''s suspension sum. It was changed after 830; re-read the current body and 914 before re-running, because this replacement would silently revert that change.';
  END IF;
  IF position('escalated_at IS NOT NULL' IN v_src) > 0 THEN
    RAISE EXCEPTION '914 precondition: _settlement_escalation_sweep already filters on escalated_at. 914 has already been applied, or another change made the same fix; re-read both before re-running.';
  END IF;
END $check_830$;

CREATE OR REPLACE FUNCTION public._settlement_escalation_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  ob RECORD;
  v_count integer := 0;
  v_driver RECORD;
  v_amount numeric;
  v_days integer;
BEGIN
  PERFORM set_config('app.escalation_rpc', 'true', true);
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  -- 1) Overdue individual obligations -> ops complaint (unchanged behavior)
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.owed_to = 'platform'
       AND o.escalated_at IS NULL
       AND o.due_at + make_interval(hours => COALESCE(v_cfg.settlement_escalation_hours, 24)) < now()
       -- The reminder record, with a floor under it. A debt escalates once a
       -- reminder actually went out, or once it is one more escalation window
       -- past the rung that would have sent it. The comment on the reminder
       -- rule is right that an armed cron row is not evidence a reminder was
       -- sent - but a predicate that waits for a stamp the reminder sweep owns
       -- means a stopped sweep holds every debt on the reminder rung for ever,
       -- and nothing reports it. The floor is the ladder's own window doubled,
       -- not a new number: it delays escalation by exactly the interval the
       -- ladder already gives a captain between rungs, and the worst case is a
       -- complaint filed without a reminder, which he can still answer.
       AND (o.reminded_overdue_at IS NOT NULL
            OR o.due_at + make_interval(hours => 2 * COALESCE(v_cfg.settlement_escalation_hours, 24)) < now())
  LOOP
    INSERT INTO public.complaints
      (order_id, ride_id, complainant_id, respondent_id, reporter_id,
       complaint_type, category, subject, description, status, priority)
    VALUES
      (ob.order_id, ob.ride_id, ob.driver_uid, ob.driver_uid, ob.driver_uid,
       'driver', 'settlement_overdue',
       'مديونية كاش متأخرة',
       'الكابتن متأخر عن توريد ' || ob.amount::text || ' ' || ob.currency ||
         ' (نوع: ' || ob.kind || '، مستحق لـ ' || ob.owed_to || ') منذ ' ||
         ob.due_at::date::text || '.',
       'pending', 'high');
    UPDATE public.driver_obligations SET escalated_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- 1b) Early cash warning (SPEC-17) lives in _cash_warning_sweep() so it can also run alone.
  v_count := v_count + public._cash_warning_sweep();

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status = 'open') AS outstanding
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.owed_to = 'platform'
       -- A disputed debt does not suspend and does not count toward the total
       -- that decides suspension: a captain is not suspended over money he is
       -- contesting, and the dispute is what pauses the ladder. That exclusion
       -- is the WHERE itself - disputed rows never enter the group - so the sum
       -- above and the HAVING below say 'open' too. Three clauses in one branch
       -- disagreeing about whether a disputed debt counts is how the next reader
       -- ships the opposite of what this says.
       -- The ladder is debt, reminder, complaint, suspension, in that order.
       -- A debt that has not yet produced its ops complaint is still on a rung
       -- above this one, so it does not count toward the suspension total.
       -- Without this, a debt created this morning suspends a captain on the
       -- next run of this sweep, before the reminder and before the complaint.
       AND o.escalated_at IS NOT NULL
     GROUP BY o.driver_id, d.user_id
    HAVING sum(o.amount) FILTER (WHERE o.status = 'open') > v_amount
  LOOP
    -- Skip if already suspended for settlement and still within the window
    IF EXISTS (
      SELECT 1 FROM public.drivers d
      WHERE d.id = v_driver.driver_id
        AND d.settlement_suspended_until IS NOT NULL
        AND d.settlement_suspended_until > now()
    ) THEN
      CONTINUE;
    END IF;

    UPDATE public.drivers
       SET settlement_suspended_until = now() + make_interval(days => v_days),
           is_online = false
     WHERE id = v_driver.driver_id;
    UPDATE public.users
       SET account_status = 'suspended'
     WHERE id = v_driver.driver_uid
       AND account_status = 'active';

    INSERT INTO public.notifications (user_id, title, body, type, data, priority)
    VALUES (
      v_driver.driver_uid,
      'إيقاف مؤقت لمدة ' || v_days || ' أيام',
      'تم إيقاف حسابك ' || v_days || ' أيام لأن المديونية غير الموردة تجاوزت ' ||
        v_amount::text || ' جنيه. الإجمالي القائم: ' ||
        COALESCE(v_driver.outstanding,0)::text || ' جنيه. قم بالتوريد لاستعادة حسابك.',
      'settlement_suspension',
      jsonb_build_object('driver_id', v_driver.driver_id,
                         'outstanding', v_driver.outstanding,
                         'suspended_days', v_days),
      'high');
    v_count := v_count + 1;

    -- Ops audit trail (kept from previous behavior)
    IF NOT EXISTS (
      SELECT 1 FROM public.complaints c
       WHERE c.respondent_id = v_driver.driver_uid
         AND c.category = 'settlement_suspension_review'
         AND c.status IN ('pending','investigating','escalated','open')
    ) THEN
      INSERT INTO public.complaints
        (complainant_id, respondent_id, reporter_id, complaint_type, category,
         subject, description, status, priority)
      VALUES
        (v_driver.driver_uid, v_driver.driver_uid, v_driver.driver_uid,
         'driver', 'settlement_suspension_review',
         'إيقاف كابتن لتجاوز حد التسوية',
         'تم إيقاف الكابتن ' || v_days || ' أيام: مديونية غير موردة ' ||
           COALESCE(v_driver.outstanding,0)::text || ' جنيه (الحد: ' || v_amount::text || ').',
         'pending', 'urgent');
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- 3) Reactivate drivers whose suspension expired and balance is back in limit.
  --    If still over the limit at expiry, extend the suspension another window.
  FOR v_driver IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.settlement_suspended_until,
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status = 'open'
                        AND o.owed_to = 'platform'), 0) AS outstanding
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
  LOOP
    IF v_driver.outstanding > v_amount THEN
      UPDATE public.drivers
         SET settlement_suspended_until = now() + make_interval(days => v_days)
       WHERE id = v_driver.driver_id;
      v_count := v_count + 1;
    ELSE
      UPDATE public.drivers SET settlement_suspended_until = NULL WHERE id = v_driver.driver_id;
      -- Do not revive a user suspended by ops for a different reason.
      UPDATE public.users
         SET account_status = 'active'
       WHERE id = v_driver.driver_uid
         AND account_status = 'suspended'
         AND NOT EXISTS (
           SELECT 1 FROM public.sanctions s
            WHERE s.target_user_id = v_driver.driver_uid
              AND s.is_active);
      INSERT INTO public.notifications (user_id, title, body, type, data, priority)
      VALUES (
        v_driver.driver_uid,
        'تمت استعادة حسابك',
        'انتهت فترة الإيقاف ومديونيتك الحالية ' || v_driver.outstanding::text ||
          ' جنيه ضمن الحد المسموح. يمكنك استقبال الطلبات من جديد.',
        'settlement_reactivation',
        jsonb_build_object('driver_id', v_driver.driver_id,
                           'outstanding', v_driver.outstanding),
        'high');
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- 4) Direct payments: a customer-marked transfer the merchant has not answered inside the
  --    window becomes a dispute for the owner (owner decision 2026-11-30).
  v_count := v_count + public._direct_payment_sweep();

  RETURN v_count;
END;
$function$
;

-- ── postcheck: the rungs cannot be armed out of order ──────────────────────
-- 914 makes a remainder owed to the platform, and the only thing between that
-- debt and a captain's account is the order the sweeps run in: a reminder
-- first, then the ops complaint, then the five days. Neither sweep is scheduled
-- today - 530 deliberately keeps the suspension path off the timer, and 879
-- moved the reminder ladder into its own function without scheduling it - so
-- this guard is about the day someone arms them.
--
-- If _settlement_escalation_sweep is scheduled while _obligation_reminder_sweep
-- is not, the first run after any debt pushes a captain's aggregate past
-- settlement_suspension_amount suspends him, with no reminder and no complaint
-- ever sent, for any debt of any size, including one created that morning.
-- Nobody would choose that on purpose, so it is refused here instead of
-- discovered later. This block schedules nothing and changes no threshold.
DO $check_sweep_order$
DECLARE
  v_escalation boolean := false;
  v_reminder boolean := false;
BEGIN
  IF to_regclass('cron.job') IS NULL THEN
    RETURN;
  END IF;
  -- active matters: pg_cron keeps a deactivated job as a row with active =
  -- false, so a deactivated reminder job would otherwise satisfy the guard while
  -- no reminder ever runs. Both predicates read the same column for that reason.
  SELECT EXISTS (SELECT 1 FROM cron.job j WHERE j.command ILIKE '%_settlement_escalation_sweep%' AND j.active),
         EXISTS (SELECT 1 FROM cron.job j WHERE j.command ILIKE '%_obligation_reminder_sweep%' AND j.active)
    INTO v_escalation, v_reminder;
  IF v_escalation AND NOT v_reminder THEN
    RAISE EXCEPTION '914 postcheck: _settlement_escalation_sweep is scheduled and _obligation_reminder_sweep is not. A captain would be suspended with no reminder and no complaint first. Arm the reminder ladder in the same change.';
  END IF;
END $check_sweep_order$;

-- ── postcheck: the suspension branch has its precondition ─────────────────
-- The guard above is about the schedule; this one is about the branch. If the
-- replacement above did not land, or a later migration re-emits 830's body, the
-- sweep goes back to suspending on a debt created that morning and nothing else
-- in this file would notice.
DO $check_suspension_precondition$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public._settlement_escalation_sweep()') IS NULL THEN
    RAISE EXCEPTION '914 postcheck: _settlement_escalation_sweep is missing';
  END IF;
  v_src := pg_get_functiondef('public._settlement_escalation_sweep()'::regprocedure);
  IF position('AND o.escalated_at IS NOT NULL' IN v_src) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the suspension branch does not require an ops complaint before it suspends. A debt created this morning would suspend a captain on the next run.';
  END IF;
  IF position('HAVING sum(o.amount) FILTER (WHERE o.status = ''open'') > v_amount' IN v_src) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the suspension sum is not the narrowed one this file installs, which counts open debts only. A later migration has re-emitted 830''s body, or the replacement above did not land; re-read the body.';
  END IF;
  IF position('o.reminded_overdue_at IS NOT NULL' IN v_src) = 0 THEN
    RAISE EXCEPTION '914 postcheck: the complaint rung does not consult the reminder record, so a reminder that never went out would not delay escalation; re-read the body.';
  END IF;
END $check_suspension_precondition$;
