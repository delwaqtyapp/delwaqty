-- 894: the 833 hook from 749's design note. Settlement follows the handoff
--      confirmation the app already calls.
--
-- 749 hung the captain's commission on _749_settle_obligation, not on the QR
-- scan, and said so: the charge follows settlement wherever settlement
-- happens. Its design note then named a 833 migration that would make
-- confirm_handoff (533) call that primitive, because confirm_handoff is the
-- path the product actually takes - the captain's "سلّمت الكاش للمحل" and the
-- shop's "استلمت" - and it settles nothing today.
--
-- That migration was never written. This is it, numbered 894 because 833 is
-- below everything already applied; a file numbered 833 would sort under 877,
-- 881 and 888 and would never run on an environment that already has them.
--
-- What it does: in the same transaction where a handoff reaches
-- both_confirmed, the order's open 'goods' obligation is settled through
-- _749_settle_obligation, which posts the captain's commission and the
-- merchant's in one place. The amount is the full obligation amount, because
-- that is the only amount two confirmations can attest. A shortfall is one
-- party's claim and stays with merchant_stop_remittance, which carries the
-- amount and the mode.
--
-- A half-confirmed handoff settles nothing: one side saying "I handed it over"
-- or "I received it" is not a handover, and paying a captain for one the
-- merchant never accepted is the failure this shape exists to prevent.
--
-- No second guard is needed for a repeat confirm: _749_settle_obligation acts
-- only on an obligation whose status is still open, so the second call finds
-- nothing to settle and posts nothing. The response says already.
--
-- The producer (review on #759). A cash order's handoff row had no producer in
-- the running system: 533 inserts one only for a flow-2 order - a row in
-- order_direct_payments, which start_direct_payment alone writes, and flow 2 is
-- off platform-wide behind platform_settings.direct_payment_live - and what it
-- writes into amount is the delivery fee, not the goods. So the path this file
-- completes was unreachable for the order it exists for. The goods obligation is
-- the money the captain actually hands the merchant, so the handoff row is now
-- created where that obligation is created and carries the obligation's own
-- amount; the two cannot drift apart.
--
-- The insurance hold. The captain's insurance reservation is placed when he
-- accepts the order and released by whoever settles it: captain_confirm_remittance_qr
-- does it (749:2197) and so do merchant_stop_remittance and
-- admin_settle_from_insurance. _749_settle_obligation itself does not, so a
-- handoff confirmed through this path settled the money and left the captain's
-- hold standing. It is released here now, by the same function those paths use.
--
-- Lock order (review on #759). Two pairs of functions took the same two rows in
-- opposite order, which is a deadlock, and a deadlock in settlement holds a
-- wallet lock while it hangs. One global order, highest first:
--   orders, driver_obligations, driver_insurance_accounts,
--   driver_insurance_reservations, direct_handoffs,
--   merchant_commission_accounts, driver_commission_accounts,
--   platform_commissions.
-- A row earlier in that list is taken before a row later in it, always, and a
-- path that needs a later row takes the earlier ones first even when it will not
-- use them until the end. A path that takes the handoff row before the insurance
-- pair is the reversal this order exists to prevent.
-- What each path takes, as it stands in this deploy set:
--   merchant_stop_remittance and admin_settle_from_insurance take the orders
--   row, then the obligation, then the insurance pair. Both are 749's bodies on
--   master: 907 renames merchant_stop_remittance to five arguments and inserts
--   its expected-captain guard, but the lock order it runs is still 749's.
--   captain_confirm_remittance_qr and captain_confirm_delivery_code take the
--   obligation, then the insurance pair, then the handoff row; the QR scan does
--   not take the orders row yet, and that gap is named in 913's header.
--   confirm_handoff takes the orders row, the obligation, the insurance account,
--   the reservation and then the handoff row.
-- This file's first revision patched confirm_handoff to take the obligation and
-- then the handoff row, and only reached the insurance account inside the
-- settlement block: the reversal above, in the one function this file rewrites.
-- The header said so and the body did it anyway. The body now takes the order.
-- The first revision did hold the orders row, but it reached it at the end,
-- through the poster on its way to the merchant wallet: held for the last third
-- of the transaction instead of the first. Holding a row is not the same as
-- holding it first, so the order the markers come out in is the check, and it
-- has to be strictly ascending: orders, obligation, account, reservation,
-- handoff row, settle, release.
-- Inside the insurance pair the account row comes before the reservation row:
-- 749's rule for every helper in it, and 877's for the release. This list had
-- those two the wrong way round until it was corrected here.
-- supabase/harness/877_lock_order_harness.sh proves the pair by probing it from
-- a third session while the release is blocked.
-- The wallet pair is fixed in the poster, which every one of these paths calls:
-- it takes the merchant wallet before the driver wallet, and stop_remittance and
-- admin_settle_from_insurance already take the merchant wallet first through
-- _merchant_cash_credit.
--
-- ORDER BY does not buy the lock order here, and the reason is not the one this
-- paragraph used to give. PostgreSQL sorts before it locks - the plan is
-- LockRows over Sort, so the rows are locked in the sorted sequence and not in
-- scan order - but a sort is not stable, so rows that share the ordering key
-- come back in an order nothing pins: a different plan on the other session (an
-- index scan on one side, a sort on the other) or a row written between the two
-- scans can hand the two sessions opposite orders for the same keys.
-- `WHERE driver_id = ANY(...) ORDER BY driver_id FOR UPDATE` orders by the
-- captain, a captain holds several of these rows, and so the keys are not
-- unique and the order is not fixed. A multi-row lock is one statement per row,
-- in ascending key order, the way 907's Cycle B does it: that holds whatever
-- the keys are. Ordering by a unique, immutable key inside one statement would
-- fix the order as well; these rows are keyed by captain, so it does not.

-- ── the producer ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._cash_handoff_from_goods_obligation()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE;
BEGIN
  IF NEW.kind <> 'goods' OR NEW.order_id IS NULL OR NEW.merchant_id IS NULL THEN RETURN NEW; END IF;
  -- owed to the merchant is the case where the captain holds the shop's money
  IF NEW.owed_to IS DISTINCT FROM 'merchant' THEN RETURN NEW; END IF;
  SELECT * INTO o FROM public.orders WHERE id = NEW.order_id;
  IF NOT FOUND OR o.driver_id IS NULL OR COALESCE(o.payment_method, '') <> 'cash' THEN RETURN NEW; END IF;
  INSERT INTO public.direct_handoffs (order_id, merchant_id, driver_id, amount)
  VALUES (NEW.order_id, NEW.merchant_id, o.driver_id, NEW.amount)
  ON CONFLICT (order_id) DO NOTHING;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._cash_handoff_from_goods_obligation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS cash_handoff_after_goods_obligation ON public.driver_obligations;
CREATE TRIGGER cash_handoff_after_goods_obligation
  AFTER INSERT ON public.driver_obligations
  FOR EACH ROW WHEN (NEW.kind = 'goods')
  EXECUTE FUNCTION public._cash_handoff_from_goods_obligation();

DO $handoff$
DECLARE
  v_def text;
  v_a_decl constant text := $q$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;$q$;
  -- the handoff row is taken after the obligation and after the insurance pair,
  -- never before: the obligation is the money row and every settlement path
  -- starts there
  v_a_lock constant text := $q$  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
  v_r_lock constant text := $q$  -- 894: the global order, taken in full before the handoff row. The captain is
  -- written on the handoff row and nowhere else this function can reach before
  -- locking, so it is read unlocked here; the handoff row itself is taken under
  -- its own lock at the end of this block, with the two checked against each
  -- other by the confirmation below.
  SELECT driver_id INTO v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  PERFORM 1 FROM public.orders WHERE id = p_order_id FOR UPDATE;
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  IF v_drv IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
    PERFORM 1 FROM public.driver_insurance_reservations
     WHERE order_id = p_order_id AND driver_id = v_drv FOR UPDATE;
  END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
  v_r_decl constant text := $q$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894$q$;
  v_a_ret constant text := $q$  RETURN jsonb_build_object('ok', true);$q$;
  v_r_ret constant text := $q$  -- 894 (the 833 hook from 749's design note): both sides confirmed the
  -- handover, so the order's goods obligation settles here and the commission
  -- is charged once, through the same primitive the QR scan uses. A
  -- half-confirmed handoff never reaches this block.
  SELECT state, driver_id INTO v_state, v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF v_state = 'both_confirmed' THEN
    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    IF v_ob_id IS NOT NULL THEN
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);$q$;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('handoff_confirmed' in v_def) > 0 THEN
    RAISE NOTICE '894: confirm_handoff already settles the handoff';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '894: confirm_handoff DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_ret, ''))) / length(v_a_ret) <> 1 THEN
    RAISE EXCEPTION '894: confirm_handoff RETURN anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_lock, ''))) / length(v_a_lock) <> 1 THEN
    RAISE EXCEPTION '894: confirm_handoff lock anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(replace(v_def, v_a_decl, v_r_decl), v_a_lock, v_r_lock), v_a_ret, v_r_ret);
END $handoff$;

-- ── the wallet lock order ────────────────────────────────────────────────
-- Every settlement path ends in the poster, so the poster is where the wallet
-- pair is ordered once for all of them: merchant wallet first, driver wallet
-- second. The merchant row is created if it does not exist yet, exactly as
-- _mwallet_post would, so that the lock exists to be taken.
DO $wallet_order$
DECLARE
  v_def text;
  v_a constant text := $q$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  v_r constant text := $q$  -- 894: the merchant wallet is the higher-ranked lock in the global order
  -- (obligations, handoffs, insurance reservations, insurance accounts,
  -- merchant wallet, driver wallet, platform_commissions), so it is taken
  -- before any driver lock. stop_remittance and admin_settle_from_insurance
  -- already take it first through _merchant_cash_credit; the QR scan and the
  -- handoff confirmation did not, and two settlements on one order then
  -- deadlock on the two wallet rows while holding one of them.
  INSERT INTO public.merchant_commission_accounts (merchant_id)
  VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  PERFORM 1 FROM public.merchant_commission_accounts
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('the merchant wallet is the higher-ranked lock' in v_def) > 0 THEN
    RAISE NOTICE '894: the poster already takes the merchant wallet first';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '894: poster anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_a, v_r);
END $wallet_order$;

DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_post text := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
BEGIN
  IF position('public._749_settle_obligation' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not settle through _749_settle_obligation');
  END IF;
  IF position('handoff_confirmed' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not mark the settlement path');
  END IF;
  IF position('v_ob_amount, v_ob_amount, 0, 0' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not settle the full obligation amount');
  END IF;
  IF position('public._driver_insurance_release' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff settles the handoff without releasing the insurance hold');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'cash_handoff_after_goods_obligation' AND NOT tgisinternal) THEN
    v_bad := array_append(v_bad, 'the cash handoff producer trigger is missing');
  END IF;
  IF position('kind = ''goods'' FOR UPDATE' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not lock the goods obligation');
  END IF;
  IF position('FROM public.orders WHERE id = p_order_id FOR UPDATE' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not take the orders row');
  ELSIF position('FROM public.orders WHERE id = p_order_id FOR UPDATE' in v_def)
        > position('PERFORM 1 FROM public.driver_obligations' in v_def) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the obligation before the orders row');
  END IF;
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not lock the insurance account');
  ELSIF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_def)
        > position('SELECT * INTO h FROM public.direct_handoffs' in v_def) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the handoff row before the insurance account');
  END IF;
  IF position('FROM public.driver_insurance_reservations' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not lock the insurance reservation');
  ELSIF position('FROM public.driver_insurance_reservations' in v_def)
        > position('SELECT * INTO h FROM public.direct_handoffs' in v_def) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the handoff row before the insurance reservation');
  END IF;
  IF position('the merchant wallet is the higher-ranked lock' in v_post) = 0 THEN
    v_bad := array_append(v_bad, 'the poster does not take the merchant wallet before the driver wallet');
  END IF;
  IF position('merchant_commission_accounts' in v_post) > position('_dwallet_post' in v_post) THEN
    v_bad := array_append(v_bad, 'the merchant wallet lock sits after the driver debit in the poster');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '894 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
