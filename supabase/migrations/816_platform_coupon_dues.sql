-- 816 — the platform's coupon debt is recorded at completion, and paid at the
-- next settlement moment.
--
-- ONE DEBT PER ORDER, IN ONE PLACE. This file records the platform's coupon debt to a shop for
-- the cash and direct models, where the shop's money arrives as the driver's remittance of a
-- discounted total. The platform model does not need it and must not get it: there the shop's
-- credit is computed on orders.subtotal (595:367, credit at 595:458), so the shop is already whole
-- and 822 books the platform's coupon cost in platform_subsidies instead. Every call site of
-- _749_post_remittance_commissions is driven by a driver_obligations row, and the only writer of a
-- goods obligation is the cash branch of _record_order_settlement (595:395-417), so a
-- platform-model order cannot reach the insert below. Both files require 800.
--
-- REQUIRES 800 (and therefore 749). 800 replaces 772 rather than stacking on it;
-- this file is written against the body 749 + 800 leave behind, and it refuses
-- to run if 800 is not applied.
--
-- THE ZERO PATH (read this before changing the guard)
-- _749_post_remittance_commissions returns early when p_goods_total <= 0, which
-- is why a fully discounted order never reaches the coupon credit. The guard
-- cannot simply become < 0: the zero path is reachable from an obligation row
-- (000_baseline:255 constrains driver_obligations.amount with CHECK (amount >= 0),
-- not > 0, and no writer refuses zero), and at zero the old body would also
-- debit the captain 7% of the delivery fee, confirm order_direct_payments (which
-- fires direct_commission_after_payment and charges the merchant commission on
-- the pre-discount subtotal) and write a settled platform_commissions row of
-- gross 0. Only _mwallet_post and _merchant_cash_credit are no-ops at zero. So
-- 816 narrows the zero path to the coupon legs: the captain legs run only when
-- p_goods_total > 0, and at zero the function proceeds only when the order
-- carries a PLATFORM-funded coupon.
--
-- THE FUNDER SIGNAL IS coupons.funded_by, and only funded_by.
-- _order_platform_coupon is defined twice in this chain: 772 defines it reading
-- coupons.merchant_id IS NULL, and 800_coupon_funding redefines it reading
-- coupons.funded_by, because the merchant_id inference gets the
-- shop-coupon-funded-by-the-platform case wrong (800's own comment says so).
-- funded_by arrives with 800 (PR 659): ADD COLUMN, backfilled from merchant_id,
-- NOT NULL DEFAULT 'merchant', plus coupons_funded_by_check
-- (IN ('merchant','platform')) and coupons_funded_by_matches_merchant, which ties
-- funded_by = 'platform' to merchant_id IS NULL. 816 requires 800, so it reads
-- the authoritative signal through _order_platform_coupon, and a shop-funded
-- discount never fires the zero path: a merchant must not be credited twice for
-- a discount the merchant already paid for. Do not replace this predicate with
-- merchant_id IS NULL — that is the inference 800 exists to correct, and the
-- precondition gate below fails if the live body has gone back to it.
--
-- THE BACKFILL, PER ENVIRONMENT (do not generalise this line)
-- PROD: coupons has zero rows (red team, 2026-12-05 17:00), so 800's backfill has
-- nothing to derive there and nothing to get wrong, and every coupon that will
-- ever exist gets funded_by written explicitly by whoever creates it.
-- STAGING: coupons has nine rows, and 800's backfill derives funded_by from
-- merchant_id for all nine. On staging the backfill is NOT a no-op: it labels
-- those nine rows from the very inference 800 exists to correct. Anyone running
-- 800 on staging should read those nine rows afterwards rather than assume they
-- came out right.
--
-- SEQUENCING: 816 is after 749 and after 659/800. Prod is at 757 and master's
-- tail is 757, so none of this applies anywhere until 659 lands. The gate below
-- is what refuses to run 816 against a database where only 772 was applied.
--
-- COMMISSION_RATE_MISSING: on the zero path the merchant rate is now resolved
-- where it used to return early, so a coupon order in a database with no
-- platform merchant rate raises _resolve_commission_rate's exception at the
-- sweep instead of quietly paying nothing. That is deliberate — a silent
-- zero-rate coupon payout is the worse failure — and the pgTAP test covers it.
--
-- THE GAP THIS CLOSES-- THE GAP THIS CLOSES-- THE GAP THIS CLOSES
-- A platform-funded coupon is paid to the shop in exactly one place today:
-- inside _749_post_remittance_commissions, at the QR-scan remittance of an
-- order that has a goods obligation. An order whose platform coupon covers the
-- whole subtotal has a goods obligation of zero, so _record_order_settlement
-- creates no obligation row (595: IF v_goods > 0), the remittance loop never
-- reaches that order, and the shop eats the entire coupon. Nothing anywhere
-- recorded that the platform owed it. That is the bug: not a wrong number, an
-- obligation that was never written down.
--
-- WHAT THIS DOES
-- 1. platform_coupon_dues: one row per order at completion, the platform's debt
--    to that shop. It moves no balance. It is created whether or not the order
--    will ever reach a remittance, so the debt is visible from the moment the
--    order is complete.
-- 2. _816_pay_platform_coupon_dues(merchant): pays every unsettled due for that
--    merchant. It does not re-implement the arithmetic: it calls
--    _749_post_remittance_commissions with a goods total of 0, which after 800
--    is the same rate resolution, the same commission base (0 + platform
--    coupon), the same _mwallet_post debit and the same _merchant_cash_credit
--    as the QR-scan path. One arithmetic, two entry points.
-- 3. The payment moment: an AFTER INSERT trigger on merchant_cash_ledger. Any
--    money landing in the shop's goods ledger (a remittance, a payout, an
--    adjustment) pays the pending dues for that merchant first. The sweep's own
--    inserts fire at trigger depth 2 and are ignored, so there is no recursion.
-- 4. Idempotency: the due row is unique on order_id; the credit row is unique
--    on (order_id, kind) in merchant_cash_ledger, the index that already exists;
--    settled_at is stamped only when the credit row is actually present. The
--    remittance path and the sweep cannot both pay the same order, whichever
--    runs first.
--
-- OWNER DECISION 2026-12-05 (do not reopen): the platform charges the merchant's
-- commission rate on the coupon it funded, the same base 800 uses for an order
-- that has goods. The reason is consistency, not revenue: the same coupon must
-- not be commissioned on an order with goods and free on an order without. So
-- the shop receives the gross coupon less the merchant's rate on it, and the
-- due row stores the GROSS so the arithmetic stays readable row by row.
--
-- ANCHOR PROOF for the _record_order_settlement patch below. The anchor is the
-- last two lines of the function body, the closing comment line of the block
-- 749 itself writes in place of the removed commission obligation, followed by
-- the function's final END;. I rebuilt both worlds from the constants in the
-- files (595's body, then 749's five replaces, then 800's replaces, each
-- matching exactly once) and counted the anchor: exactly 1 in the 749-only body
-- and exactly 1 in the 749+800 body. Because the anchor is 749's own text, a
-- database without 749 fails loudly here instead of writing a due row in the
-- wrong place. No migration pins the post-749 prosrc md5 of this function
-- (checked across 636, 659, 662, 681, 793, 803), so this patch breaks no pin.
--
-- No top-level BEGIN/COMMIT.

-- ─── 0. preconditions: 800 must be here ────────────────────────────────────
DO $pre$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NULL THEN
    RAISE EXCEPTION '816: _order_platform_coupon is missing — 800 must be applied before 816';
  END IF;
  -- A function existing is not 800 being applied: 772 defines the same name
  -- reading merchant_id IS NULL. Three checks, and the message names the one
  -- that failed, so this can never run 816 off the inference 800 corrects.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'coupons'
                    AND column_name = 'funded_by') THEN
    RAISE EXCEPTION '816: coupons.funded_by is missing — 800_coupon_funding is not applied (772 alone is not enough)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.coupons'::regclass
                    AND conname = 'coupons_funded_by_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                     WHERE conrelid = 'public.coupons'::regclass
                       AND conname = 'coupons_funded_by_matches_merchant') THEN
    RAISE EXCEPTION '816: the funded_by constraints are missing — 800_coupon_funding is not fully applied';
  END IF;
  v_def := pg_get_functiondef('public._order_platform_coupon(uuid)'::regprocedure);
  IF position('funded_by' in v_def) = 0 THEN
    RAISE EXCEPTION '816: the live _order_platform_coupon does not read funded_by — it is 772''s merchant_id version, 800 must be applied';
  END IF;
  IF to_regprocedure('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)') IS NULL THEN
    RAISE EXCEPTION '816: _749_post_remittance_commissions is missing — 749 must be applied before 816';
  END IF;
  IF to_regprocedure('public._record_order_settlement(uuid)') IS NULL THEN
    RAISE EXCEPTION '816: _record_order_settlement is missing';
  END IF;
END
$pre$;

-- ─── 1. the debt, written at completion ────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.platform_coupon_dues (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  gross_amount numeric(12,2) NOT NULL CHECK (gross_amount > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  settled_at timestamptz,
  settled_ledger_id bigint
);
CREATE INDEX IF NOT EXISTS platform_coupon_dues_open_idx
  ON public.platform_coupon_dues (merchant_id, created_at) WHERE settled_at IS NULL;
REVOKE ALL ON TABLE public.platform_coupon_dues FROM PUBLIC, anon, authenticated;
ALTER TABLE public.platform_coupon_dues ENABLE ROW LEVEL SECURITY;

-- ─── 2. paying them ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._816_pay_platform_coupon_dues(p_merchant uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r RECORD; v_ledger bigint; v_paid integer := 0; v_left integer := 0;
BEGIN
  IF p_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'paid', 0, 'pending', 0);
  END IF;
  FOR r IN
    SELECT d.order_id, d.gross_amount, o.driver_id
      FROM public.platform_coupon_dues d
      JOIN public.orders o ON o.id = d.order_id
     WHERE d.merchant_id = p_merchant AND d.settled_at IS NULL
     ORDER BY d.created_at
  LOOP
    -- The same call the QR-scan path makes, with the goods total the captain
    -- actually collected: zero. 800 prices the merchant base as
    -- 0 + platform coupon and posts both rows; 816's patch to that function
    -- keeps the captain legs off the zero path, so nothing here can debit the
    -- captain. Both writers are idempotent per (order, kind), so a due the
    -- remittance path already paid is a no-op here and simply gets stamped.
    PERFORM public._749_post_remittance_commissions(r.driver_id, p_merchant, r.order_id, 0);
    SELECT id INTO v_ledger
      FROM public.merchant_cash_ledger
     WHERE merchant_id = p_merchant AND order_id = r.order_id AND kind = 'platform_coupon'
     LIMIT 1;
    IF v_ledger IS NOT NULL THEN
      UPDATE public.platform_coupon_dues
         SET settled_at = now(), settled_ledger_id = v_ledger
       WHERE order_id = r.order_id AND settled_at IS NULL;
      v_paid := v_paid + 1;
    ELSE
      v_left := v_left + 1;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'paid', v_paid, 'pending', v_left);
END;
$function$;
REVOKE ALL ON FUNCTION public._816_pay_platform_coupon_dues(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 3. the payment moment: any money landing in the shop's goods ledger ───
CREATE OR REPLACE FUNCTION public._816_trg_pay_coupon_dues()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Depth 1 is the real insert; the sweep's own rows fire at depth 2 and are
  -- ignored, so paying a due can never recurse into paying itself.
  IF pg_trigger_depth() = 1 AND NEW.merchant_id IS NOT NULL THEN
    PERFORM public._816_pay_platform_coupon_dues(NEW.merchant_id);
  END IF;
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public._816_trg_pay_coupon_dues() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS merchant_cash_ledger_pay_coupon_dues ON public.merchant_cash_ledger;
CREATE TRIGGER merchant_cash_ledger_pay_coupon_dues
  AFTER INSERT ON public.merchant_cash_ledger
  FOR EACH ROW EXECUTE FUNCTION public._816_trg_pay_coupon_dues();

-- ─── 4. the due row, written inside the completion path ────────────────────
-- Anchored on 749's own closing comment line plus the function's final END;
-- (see ANCHOR PROOF above). Exactly once in the 749 body and in the 749+800 body.
DO $p_due$
DECLARE
  v_def text; v_new text;
  v_a constant text := $q$  -- recorded rows above keep being written for accounting.
END;$q$;
  v_r constant text := $q$  -- recorded rows above keep being written for accounting.

  -- 816: the platform's coupon debt to the shop is written HERE, at completion,
  -- not only at a remittance that a zero-goods order never reaches. No balance
  -- moves: this row is the obligation, and _816_pay_platform_coupon_dues pays it
  -- at the merchant's next settlement moment. ON CONFLICT makes it once per
  -- order however many times the settlement path runs (708's cash replay).
  IF COALESCE(public._order_platform_coupon(p_order_id), 0) > 0 THEN
    INSERT INTO public.platform_coupon_dues (order_id, merchant_id, gross_amount)
    SELECT o.id, o.merchant_id, public._order_platform_coupon(o.id)
      FROM public.orders o
     WHERE o.id = p_order_id AND o.merchant_id IS NOT NULL
    ON CONFLICT (order_id) DO NOTHING;
  END IF;
END;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('816: the platform''s coupon debt to the shop is written HERE' in v_def) > 0 THEN
    RAISE NOTICE '816: _record_order_settlement already carries the due-row write';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '816: _record_order_settlement anchor (749 tail comment + END) not found exactly once — is 749 applied?';
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
  IF position('816: the platform''s coupon debt to the shop is written HERE'
              in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '816: the due-row write did not land in _record_order_settlement';
  END IF;
END
$p_due$;

-- ─── 5. the sweep may pass a zero goods total, coupon legs only ───────────
-- Three exact-count anchors inside the post-800 body of
-- _749_post_remittance_commissions. Each is checked for exactly one hit and the
-- result is re-read afterwards, so a drifted body stops the migration instead of
-- rewriting the wrong money path.
DO $p_zero$
DECLARE
  v_def text; v_hits integer;
  -- A1: the guard itself.
  v_a1 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_r1 constant text := $q$  -- 816: a zero goods total is a real settlement when the platform funded
  -- the coupon; a shop-funded discount is the shop's own money and must not
  -- fire this path (coupons.funded_by = 'merchant'). Only a negative total is
  -- nonsense. See the header and _816_pay_platform_coupon_dues.
  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total < 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
  IF p_goods_total = 0 AND COALESCE(public._order_platform_coupon(p_order), 0) <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  -- A2/A3: the captain legs, wrapped so the zero path never moves captain money.
  v_a2 constant text := $q$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  v_r2 constant text := $q$  -- 816: the captain legs run only when the captain actually collected
  -- goods. On the zero path the sweep must never debit a delivery-fee commission.
  IF p_goods_total > 0 THEN
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  v_a3 constant text := $q$  UPDATE public.order_direct_payments
     SET state = 'confirmed',
         confirmed_at = COALESCE(confirmed_at, now()),
         updated_at = now()
   WHERE order_id = p_order
     AND state IN ('awaiting_payment', 'paid_marked');$q$;
  v_r3 constant text := $q$  UPDATE public.order_direct_payments
     SET state = 'confirmed',
         confirmed_at = COALESCE(confirmed_at, now()),
         updated_at = now()
   WHERE order_id = p_order
     AND state IN ('awaiting_payment', 'paid_marked');
  END IF; -- 816: end of the captain-only legs$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('816: a zero goods total is a real settlement' in v_def) > 0 THEN
    RAISE NOTICE '816: _749_post_remittance_commissions already carries the zero-path patch';
    RETURN;
  END IF;
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '816: 800 is not applied to _749_post_remittance_commissions — 800 must land first';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816: zero-path anchor A1 (guard) found % times, expected 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816: zero-path anchor A2 (captain rate) found % times, expected 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816: zero-path anchor A3 (direct-payments confirm) found % times, expected 1', v_hits;
  END IF;
  v_def := replace(replace(replace(v_def, v_a1, v_r1), v_a2, v_r2), v_a3, v_r3);
  EXECUTE v_def;
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('816: a zero goods total is a real settlement' in v_def) = 0 THEN
    RAISE EXCEPTION '816: the zero-path guard patch did not land';
  END IF;
  IF position('816: end of the captain-only legs' in v_def) = 0 THEN
    RAISE EXCEPTION '816: the captain-leg wrap did not land';
  END IF;
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '816: the patch dropped 800''s merchant base — refusing to continue';
  END IF;
END
$p_zero$;

-- ─── 6. postchecks ─────────────────────────────────────────────────────────
DO $post$
DECLARE v_n integer; v_def text;
BEGIN
  IF to_regclass('public.platform_coupon_dues') IS NULL THEN
    RAISE EXCEPTION '816 postcheck: platform_coupon_dues is missing';
  END IF;

  SELECT count(*) INTO v_n FROM pg_trigger
   WHERE tgrelid = 'public.merchant_cash_ledger'::regclass
     AND tgname = 'merchant_cash_ledger_pay_coupon_dues' AND NOT tgisinternal;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '816 postcheck: the payment trigger is missing on merchant_cash_ledger';
  END IF;

  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('816: the platform''s coupon debt to the shop is written HERE' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: the completion path does not write the due row';
  END IF;
  IF position('800: a coupon is money' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: 800 is not applied to _record_order_settlement';
  END IF;

  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('816: a zero goods total is a real settlement' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: the zero-goods guard is unchanged';
  END IF;
  IF position('816: end of the captain-only legs' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: the captain legs are not wrapped';
  END IF;
  IF position('public._order_platform_coupon(p_order)' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: the zero path does not test the coupon funder';
  END IF;
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '816 postcheck: 800 is not applied to _749_post_remittance_commissions';
  END IF;

  IF has_function_privilege('authenticated', 'public._816_pay_platform_coupon_dues(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '816 postcheck: authenticated can call the sweep directly';
  END IF;
  IF has_table_privilege('authenticated', 'public.platform_coupon_dues', 'SELECT') THEN
    RAISE EXCEPTION '816 postcheck: authenticated can read the dues table';
  END IF;
END
$post$;
