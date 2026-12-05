-- Rollback for 749: settlement goes back to the pre-749 model (migration 161/595
-- goods + commission obligation rows, platform 12h window, 5% delivery-quote
-- leg). All 749 tables, functions, and columns are dropped; the patched
-- function bodies are restored to their pre-749 text.
--
-- WARNING: after this rollback R5-OF-01 is open again by design: the goods
-- obligation is owed to the platform/direct again with due_at from the
-- platform settlement_remittance_due_hours (12h live), the 'commission'
-- obligation row is created again, the merchant pays the 5% delivery-quote
-- leg again, and the merchant guarantee, the insurance capacity check, the
-- QR-scan proof, the trip-start QR, the tips ledger, stop remittance, the
-- three-level rates/graces, and the settlement request are all gone. The
-- dispatch gate goes back to the platform window (not the merchant's 2h).
-- That is the pre-749 behaviour, restored deliberately.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.
--
-- ANCHORING (read before running): the four function-body restores in
-- sections 4a-4d strip text that migration 749 inserted. Their anchor
-- constants are PLACEHOLDERS until the integration step fills them from
-- supabase/migrations/749_settlement_fix.sql: each block RAISES an
-- exception (and restores nothing) when its 749 anchor is still the
-- placeholder or is not found exactly once in the installed body. Do NOT
-- run this rollback until Gate 1 has pinned the 749 post-image (md5 +
-- length) of _record_order_settlement, _record_delivery_earnings,
-- _direct_commission_post, _merchant_lock_state, and
-- _dispatch_delivery_internal, and the pre-749 bodies they restore to.
-- The drops in sections 1-3 need no anchoring and are safe to run as-is.
-- Section 4a-bis is a fifth body restore and sits inside the two functions
-- section 4a already patches: it puts the commission back into the earnings
-- INSERT of _record_order_settlement and _record_delivery_earnings, which
-- 749's gross-earnings patch changed after 4a's anchors were satisfied.
--
-- WHAT IS *NOT* DROPPED HERE (and why — §4j v6/v10, design §4l/§4p):
-- - merchants.remittance_window_hours: NEVER ADDED by 749 (the window is a
--   fixed 2h platform constant, §4a). There is nothing to drop.
-- - merchants.shop_qr_token: NEVER ADDED by 749 (Q-4 chose the settlement
--   request, not cash-at-shop, §4p). There is nothing to drop, and no
--   shop-QR RPCs to restore.
-- - The direct withdrawal RPCs (driver_insurance_withdraw_request,
--   merchant_insurance_withdraw_request, merchant_confirm_wallet_operation):
--   NEVER BUILT by 749 (superseded by the settlement request, §4l/§4u).
--   The rollback therefore cannot "revert the withdrawal" to them; the
--   settlement-request objects are dropped and withdrawal has no RPC until
--   one is built. Flagged for Gate 1.
-- - The v9 reverts (amount column on merchant_remittance_tokens, p_mode on
--   merchant_stop_remittance) and the v11 reverts (settlement_requests
--   columns, v10 RPC signatures) are SUBSUMED by dropping the token table,
--   the stop-remittance RPC, the settlement_requests table, and both
--   settlement RPCs wholesale below.
--
-- ADDITIONS BEYOND §4j (flagged for Gate 1 — §4j does not list them, but
-- leaving them would leave 749 machinery behind with no callers):
-- - commission_rates + _resolve_commission_rate + owner_set_commission_rate
--   and its three wrappers (§4f): a new table/RPCs 749 creates; the QR-scan
--   deduction was their only caller, and it is dropped here.
-- - _dispatch_delivery_internal: the insurance capacity check 749 inserts
--   into the dispatch gate (§4m) is stripped; otherwise dispatch would call
--   the dropped _driver_insurance_available and fail every cash dispatch.
--
-- No data migration: no obligation rows are modified by this rollback —
-- only new rows going forward use the old model; rows created under 749
-- keep their owed_to/due_at/settled_via.

-- ============================================================
-- Section 0 — unschedule the 749 cron job
-- ============================================================
-- The sweep function is dropped in section 3. A cron entry left behind points
-- at a function that no longer exists and errors every ten minutes forever,
-- which is exactly the noise that hides the next real failure.
DO $cron$
BEGIN
  IF to_regproc('cron.unschedule') IS NOT NULL
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'driver-wallet-notify-sweep') THEN
    PERFORM cron.unschedule('driver-wallet-notify-sweep');
  END IF;
END
$cron$;

-- ============================================================
-- Section 1 — drop the 749 columns (before their tables)
-- ============================================================

ALTER TABLE public.orders DROP COLUMN IF EXISTS batch_id;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_used_at;
ALTER TABLE public.delivery_batches DROP COLUMN IF EXISTS insurance_warning_accepted;
ALTER TABLE public.delivery_batches DROP COLUMN IF EXISTS insurance_shortfall;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS settled_amount;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS shortfall;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS cash_topup_amount;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS actual_amount;
-- §4f2 (LESSON-033): the episode-start grace snapshots (749-new columns).
ALTER TABLE public.driver_commission_accounts DROP COLUMN IF EXISTS grace_hours_at_start;
ALTER TABLE public.merchant_commission_accounts DROP COLUMN IF EXISTS grace_hours_at_start;
-- The two 749 triggers on PRE-EXISTING tables (rides/orders) must go before
-- section 3 drops _trg_driver_lock_assignment (DROP FUNCTION would fail on
-- the dependency). Triggers on 749-new ledger tables disappear with the
-- DROP TABLE in section 2 and need no explicit drop.
DROP TRIGGER IF EXISTS aa_driver_lock_rides ON public.rides;
DROP TRIGGER IF EXISTS aa_driver_lock_orders ON public.orders;
-- The insurance reservation trigger sits on orders too. Left behind, every
-- assignment of a captain to a non-batch cash order fails on a dropped
-- function: the emergency path would break the exact flow it exists for.
DROP TRIGGER IF EXISTS ab_order_driver_insurance_reserve ON public.orders;
-- settled_via = 'stop_remittance' / 'stop_remittance_cash' are VALUES on
-- settled rows, not objects: nothing to drop, no data migration (see header).

-- ============================================================
-- Section 2 — drop the 749 tables
-- ============================================================
-- The one 749 view goes before the table it reads: DROP TABLE would fail on
-- the dependency, and a rollback that stops halfway is worse than one that
-- was never run.
DROP VIEW IF EXISTS public.driver_insurance_shortfall_daily;

DROP TABLE IF EXISTS public.settlement_requests;
DROP TABLE IF EXISTS public.grace_periods;
DROP TABLE IF EXISTS public.commission_rates;
DROP TABLE IF EXISTS public.driver_tips_ledger;
DROP TABLE IF EXISTS public.driver_remittance_extensions;
DROP TABLE IF EXISTS public.merchant_trip_tokens;
DROP TABLE IF EXISTS public.merchant_remittance_tokens;
DROP TABLE IF EXISTS public.delivery_batches;
DROP TABLE IF EXISTS public.insurance_settings;
DROP TABLE IF EXISTS public.merchant_insurance_withdrawals;
DROP TABLE IF EXISTS public.merchant_insurance_topups;
DROP TABLE IF EXISTS public.merchant_insurance_ledger;
DROP TABLE IF EXISTS public.merchant_insurance_accounts;
DROP TABLE IF EXISTS public.driver_insurance_withdrawals;
DROP TABLE IF EXISTS public.driver_insurance_topups;
DROP TABLE IF EXISTS public.driver_insurance_reservations;
-- The countable record of uncovered assignments (decision of 2026-12-05
-- 19:29:19 by main):
-- one row per (order, arm), written by the reservation trigger before it warns.
DROP TABLE IF EXISTS public.driver_insurance_shortfall_events;
DROP TABLE IF EXISTS public.driver_insurance_ledger;
DROP TABLE IF EXISTS public.driver_insurance_accounts;
DROP TABLE IF EXISTS public.driver_wallet_notices;
DROP TABLE IF EXISTS public.driver_commission_topups;
DROP TABLE IF EXISTS public.driver_commission_ledger;
DROP TABLE IF EXISTS public.driver_wallet_limits;
DROP TABLE IF EXISTS public.driver_wallet_settings;
DROP TABLE IF EXISTS public.driver_commission_accounts;
DROP TABLE IF EXISTS public.merchant_cash_payout_requests;
DROP TABLE IF EXISTS public.merchant_cash_ledger;
DROP TABLE IF EXISTS public.merchant_cash_balances;

-- ============================================================
-- Section 3 — drop the 749 functions (by name, any signature)
-- ============================================================
-- A wrong-signature DROP FUNCTION IF EXISTS would silently leave the
-- function behind, so this block drops every overload of each 749-new
-- function name in public, then the postcheck below raises if any name
-- still exists. (749 creates exactly one overload of each name.)

DO $rollback$
DECLARE
  r record;
  v_names constant text[] := ARRAY[
    -- QR remittance (§4c) + stop remittance (§4n)
    '_trg_order_driver_insurance_reserve',
    'merchant_request_cash_payout',
    'owner_review_merchant_cash_payout',
    'merchant_create_remittance_token',
    'captain_confirm_remittance_qr',
    'merchant_stop_remittance',
    -- The cash fare is not withdrawable (read-side filter, added with the fix)
    '_driver_withdrawable_balance',
    -- Captain commission account (§4e)
    '_dwallet_limits',
    '_driver_lock_state',
    '_dwallet_post',
    'driver_request_commission_topup',
    'admin_review_driver_commission_topup',
    'driver_accepting_orders',
    'owner_unlock_driver',
    'owner_adjust_driver_commission_account',
    '_driver_wallet_notify_sweep',
    'owner_set_driver_wallet_limits',
    -- Three-level commission rates (§4f) — beyond §4j, see header
    '_resolve_commission_rate',
    'owner_set_commission_rate',
    'owner_set_platform_rate',
    'owner_set_governorate_rate',
    'owner_set_individual_rate',
    -- Three-level graces (§4f2)
    '_resolve_grace_hours',
    'owner_set_grace_hours',
    'owner_set_platform_grace',
    'owner_set_region_grace',
    'owner_set_individual_grace',
    -- Captain insurance (§4l)
    '_driver_insurance_available',
    '_driver_insurance_reserve',
    '_driver_insurance_release',
    '_driver_insurance_consume',
    'driver_insurance_topup_request',
    'owner_review_driver_insurance_topup',
    'admin_review_driver_insurance_withdraw',
    'admin_settle_from_insurance',
    -- Remittance extension (§4a): the request and the merchant's grant
    'driver_request_remittance_extension',
    'merchant_grant_remittance_extension',
    -- Tips (§4e)
    'driver_record_tip',
    -- Trip-start QR + liability (§4s/§4t)
    'merchant_create_trip_token',
    'captain_confirm_trip_start',
    'admin_settle_customer_refusal',
    '_749_trip_token_ok',
    '_749_no_scan_penalty',
    '_749_no_scan_penalty_for_ride',
    '_749_no_scan_penalty_admin_due',
    -- Merchant insurance (§4u)
    'merchant_insurance_topup_request',
    'owner_review_merchant_insurance_topup',
    'admin_review_merchant_insurance_withdraw',
    'admin_settle_customer_refund_from_merchant_insurance',
    '_merchant_insurance_suggestion',
    -- Owner toggle (§4v)
    'owner_set_insurance_enabled',
    'owner_set_insurance_minimums',
    -- Settlement request (§4p)
    'request_insurance_settlement',
    'owner_decide_settlement_request',
    'edit_settlement_request_number',
    -- Integration: helpers + batch/delivery RPCs the first draft missed
    '_749_clean_text',
    '_749_driver_withdrawal_region',
    '_749_merchant_withdrawal_region',
    '_749_obligation_region',
    '_749_order_debit_region',
    '_749_order_merchant_region',
    '_749_post_remittance_commissions',
    '_749_settle_obligation',
    '_749_settlement_request_region',
    '_dinsurance_append_only',
    '_driver_insurance_reserve_capped',
    '_driver_insurance_status',
    '_driver_insurance_withdrawal_suspended',
    '_driver_region',
    '_dwallet_append_only',
    '_insurance_enabled',
    '_merchant_cash_credit',
    '_merchant_insurance_withdrawal_suspended',
    '_merchant_region',
    '_minsurance_append_only',
    '_order_goods_value',
    '_region_governorate_id',
    '_trg_driver_lock_assignment',
    'captain_confirm_delivery_code',
    'driver_accept_batch',
    'driver_release_insurance_for_order',
    'driver_reserve_for_order',
    'merchant_accept_underinsured_captain',
    'merchant_create_delivery_batch',
    'merchant_insurance_status'
  ];
BEGIN
  FOR r IN
    SELECT p.oid, p.proname
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname = ANY (v_names)
  LOOP
    EXECUTE format('DROP FUNCTION %s', r.oid::regprocedure);
    RAISE NOTICE '749 rollback: dropped %', r.oid::regprocedure;
  END LOOP;
END
$rollback$;

-- ============================================================
-- Section 4a — restore the goods obligation leg + the 'commission'
-- obligation row (_record_order_settlement + _record_delivery_earnings)
-- ============================================================
-- 749 (P-ORD / P-RIDE) patched five anchors in each function:
--   A1: settlement_remittance_due_hours SELECT -> fixed 2h (Q-1).
--   A2: goods = total_amount + platform_credit - delivery_fee -> subtotal only.
--   A3: goods INSERT (owed_to CASE + due now()+v_due_hours) ->
--       owed_to='merchant', due = cash_collected_at + 2h.
--   A4: model-A merchant_ledger credit condition -> + AND NOT v_is_cash.
--   A5: 'commission' obligation INSERT -> removed (comment only).
-- The rollback reverses each anchor (r -> a) with exactly-once
-- checks. Anchors are copied verbatim from 749_settlement_fix.sql
-- (P-ORD / P-RIDE blocks); the order and ride legs differ in
-- variable names, so each function has its own anchor set.
-- Post-image / pre-image md5s are NOT hardcoded: the 749 A0 block
-- prints live pins at apply time (md5/length via RAISE NOTICE);
-- the exactly-once checks + postchecks below are the guard.

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$        -- 749: fixed 2h remittance window (Q-1 DECIDED 22:21 EET, §4a).
        -- The platform setting settlement_remittance_due_hours is no longer
        -- used for the goods leg; it stays as a fallback only for
        -- obligations created before 749.
        v_due_hours := 2;$q$;
  c_a1 constant text := $q$        SELECT settlement_remittance_due_hours INTO v_due_hours
          FROM public._settlement_settings();
        v_due_hours := COALESCE(v_due_hours, 24);$q$;
  c_r2 constant text := $q$        -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
        -- never the 15 EGP delivery fee, never tips. The 395 gift is
        -- still netted below (v_goods = v_goods_pre - v_credit).
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  c_a2 constant text := $q$        v_goods_pre := GREATEST(
          COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)
          - COALESCE(o.delivery_fee, 0), 0);$q$;
  c_r3 constant text := $q$            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours')$q$;
  c_a3 constant text := $q$            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
             now() + make_interval(hours => v_due_hours))$q$;
  c_r4 constant text := $q$        -- 749: the model-A merchant_ledger credit for the goods leg STOPS
        -- for cash goods (§4b) — the merchant receives the cash directly
        -- from the captain, so the platform does not owe him the goods
        -- money. The ledger stays for online/non-cash orders, unchanged.
        IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN$q$;
  c_a4 constant text := $q$        IF v_merchant_model IS DISTINCT FROM 'direct' THEN$q$;
  c_r5 constant text := $q$  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.$q$;
  c_a5 constant text := $q$  -- Driver-side commission on cash orders is debt until remitted.
  IF v_is_cash AND v_driver_commission > 0 THEN
    SELECT settlement_remittance_due_hours INTO v_due_hours
      FROM public._settlement_settings();
    INSERT INTO public.driver_obligations
      (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
       owed_to, due_at)
    VALUES
      (o.driver_id, NULL, p_order_id, o.merchant_id, 'commission',
       v_driver_commission, v_currency, 'platform',
       now() + make_interval(hours => COALESCE(v_due_hours, 24)))
    ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;
  END IF;$q$;
BEGIN
  IF position($q$749: fixed 2h remittance window$q$ in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _record_order_settlement already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_order_settlement anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r2, ''))) / length(c_r2) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_order_settlement anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r3, ''))) / length(c_r3) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_order_settlement anchor A3 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r4, ''))) / length(c_r4) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_order_settlement anchor A4 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r5, ''))) / length(c_r5) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_order_settlement anchor A5 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(replace(replace(replace(v_def, c_r1, c_a1), c_r2, c_a2), c_r3, c_a3), c_r4, c_a4), c_r5, c_a5);
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position($q$749: fixed 2h remittance window$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _record_order_settlement';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _record_order_settlement';
  END IF;
  IF position(c_a2 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A2 missing in _record_order_settlement';
  END IF;
  IF position(c_a3 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A3 missing in _record_order_settlement';
  END IF;
  IF position(c_a4 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A4 missing in _record_order_settlement';
  END IF;
  IF position(c_a5 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A5 missing in _record_order_settlement';
  END IF;
END
$rollback$;

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$          -- 749: fixed 2h remittance window (Q-1 DECIDED 22:21 EET, §4a).
          v_due_hours := 2;$q$;
  c_a1 constant text := $q$          SELECT settlement_remittance_due_hours INTO v_due_hours
            FROM public._settlement_settings();
          v_due_hours := COALESCE(v_due_hours, 24);$q$;
  c_r2 constant text := $q$          -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
          -- never the 15 EGP delivery fee, never tips. The 395 gift is
          -- still netted below (v_goods = v_goods_pre - v_credit).
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;
  c_a2 constant text := $q$          v_goods_pre := GREATEST(
            COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)
            - COALESCE(v_order.delivery_fee, 0), 0);$q$;
  c_r3 constant text := $q$              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               'merchant',
               COALESCE(v_order.cash_collected_at, now()) + interval '2 hours')$q$;
  c_a3 constant text := $q$              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
               now() + make_interval(hours => v_due_hours))$q$;
  c_r4 constant text := $q$          -- 749: the model-A merchant_ledger credit for the goods leg STOPS
          -- for cash goods (§4b) — the merchant receives the cash directly
          -- from the captain. The ledger stays for online/non-cash orders.
          IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN$q$;
  c_a4 constant text := $q$          IF v_merchant_model IS DISTINCT FROM 'direct' THEN$q$;
  c_r5 constant text := $q$  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.$q$;
  c_a5 constant text := $q$  -- Cash rides of any kind: the platform's driver-side commission is debt
  -- until remitted (pure cash rides have no goods obligation).
  IF v_is_cash AND v_driver_commission > 0 THEN
    SELECT settlement_remittance_due_hours INTO v_due_hours
      FROM public._settlement_settings();
    INSERT INTO public.driver_obligations
      (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
       owed_to, due_at)
    VALUES
      (r.driver_id, p_ride_id, r.order_id, r.merchant_id, 'commission',
       v_driver_commission, v_currency, 'platform',
       now() + make_interval(hours => COALESCE(v_due_hours, 24)))
    ON CONFLICT (ride_id, kind) WHERE ride_id IS NOT NULL DO NOTHING;
  END IF;$q$;
BEGIN
  IF position($q$749: fixed 2h remittance window$q$ in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _record_delivery_earnings already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_delivery_earnings anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r2, ''))) / length(c_r2) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_delivery_earnings anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r3, ''))) / length(c_r3) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_delivery_earnings anchor A3 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r4, ''))) / length(c_r4) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_delivery_earnings anchor A4 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r5, ''))) / length(c_r5) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _record_delivery_earnings anchor A5 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(replace(replace(replace(v_def, c_r1, c_a1), c_r2, c_a2), c_r3, c_a3), c_r4, c_a4), c_r5, c_a5);
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position($q$749: fixed 2h remittance window$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _record_delivery_earnings';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _record_delivery_earnings';
  END IF;
  IF position(c_a2 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A2 missing in _record_delivery_earnings';
  END IF;
  IF position(c_a3 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A3 missing in _record_delivery_earnings';
  END IF;
  IF position(c_a4 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A4 missing in _record_delivery_earnings';
  END IF;
  IF position(c_a5 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A5 missing in _record_delivery_earnings';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4a-bis — put the commission back into the two earnings
-- INSERTs: _record_order_settlement(uuid) and
-- _record_delivery_earnings(uuid)
-- ============================================================
-- 749's last change to these two bodies was the gross-earnings patch (its own
-- DO $gross_earnings$ block in the migration). It replaced the net
-- "... less N% platform commission" INSERT in BOTH functions with a GROSS
-- INSERT, because the captain is charged commission once, in his prepaid
-- wallet at the QR scan. Section 4a above restores the 2h window, the goods
-- basis, the merchant-ledger leg and the commission obligation row, and it
-- does NOT touch these two INSERTs. So without this section a rollback leaves
-- earnings recording gross instead of net: half of the double-charge fix
-- still standing after the rollback, and the withdrawable balance
-- (SUM(driver_earnings.amount)) too high by the commission on every trip.
--
-- The two functions this section restores, one at a time:
--   public._record_order_settlement(uuid)   — the order path, 'Order delivery fee'
--   public._record_delivery_earnings(uuid)  — the ride path,  'Delivery fare'
--
-- Anchors are the exact GROSS text 749 wrote; each replacement is the exact
-- pre-749 NET text. The pre-749 text is not a reconstruction: it is the same
-- constant 749 anchored on, so 749 could only have applied on a body that
-- matched it byte for byte.
--
-- Postchecks: the 749 marker is gone from both bodies, the net INSERT is back
-- exactly once in each, and each body digests back to its own prod pre-749
-- value, pinned per function on md5(pg_get_functiondef(...)) — the digest
-- 749's own guards read, and stable against search_path and comment-format
-- differences that md5(prosrc) picks up:
--
--   _record_order_settlement(uuid)   prod pre-749  0ad8d1d672ca88fb976521ca8050cd2c
--                                    post-749      4f48c9e8263a994b24d07d77c63ffea9
--   _record_delivery_earnings(uuid)  prod pre-749  fd478213da7dff1aae918da26752ebf3
--                                    post-749      9ee6644cbc20b92eb86d948b106c52aa
--
-- The post-749 values are here so a reader can tell a body that is still
-- patched from one that is not; the rollback only asserts the pre-749 values.
-- Do not confuse them with cda11033edef554be925ca6c3cc82e59 and
-- 1c66822d3c90c8ecdf9994641b0dd9ea: those are the AFTER-749-THEN-INCOMPLETE-
-- ROLLBACK state, which is the bug this section fixes, and they are not an
-- expectation anywhere.

DO $gross_revert$
DECLARE
  v_def text;
  v_md5 text;
  c_r1 constant text := $q$  -- 749: GROSS. The single commission charge is the prepaid wallet debit at
  -- the QR scan; deducting it here as well charged the captain twice.
  INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
  VALUES (o.driver_id, p_order_id, 'trip', v_gross, v_currency,
          'Order delivery fee ' || v_gross::text || ' (commission charged once in the prepaid wallet at the QR scan)')
  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;$q$;
  c_a1 constant text := $q$  INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
  VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
          'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;$q$;
  c_r2 constant text := $q$  -- 749: GROSS, same reason as the order path.
  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (r.driver_id, p_ride_id, 'trip', v_gross, v_currency,
          'Delivery fare ' || v_gross::text || ' (commission charged once in the prepaid wallet at the QR scan)')
  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;$q$;
  c_a2 constant text := $q$  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (r.driver_id, p_ride_id, 'trip', v_gross - v_commission, v_currency,
          'Delivery fare ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;$q$;
  c_r3 constant text := $q$  -- 749: the delivery-time row uses the SAME resolver the QR debit uses,
  -- so a governorate or per-captain rate reaches the accounting row too.
  v_rate := public._resolve_commission_rate('driver', v_driver_uid, public._driver_region(v_driver_uid));
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', v_driver_uid;
  END IF;$q$;
  c_a3 constant text := $q$  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);$q$;
BEGIN
  -- order path
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('commission charged once in the prepaid wallet' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
      RAISE EXCEPTION '749 rollback aborted: gross-earnings anchor (orders) not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, c_r1, c_a1);
  ELSE
    RAISE NOTICE '749 rollback: _record_order_settlement gross-earnings patch already reverted';
  END IF;

  -- ride path
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('commission charged once in the prepaid wallet' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, c_r2, ''))) / length(c_r2) <> 1 THEN
      RAISE EXCEPTION '749 rollback aborted: gross-earnings anchor (rides) not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, c_r2, c_a2);
  ELSE
    RAISE NOTICE '749 rollback: _record_delivery_earnings gross-earnings patch already reverted';
  END IF;


  -- 749 also swapped the driver-rate resolver in this body (§4f). Restore
  -- the 590 single-source call; the pre-749 body has no resolver branch.
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position(c_r3 in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, c_r3, ''))) / length(c_r3) <> 1 THEN
      RAISE EXCEPTION '749 rollback aborted: driver-rate anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, c_r3, c_a3);
  END IF;

  -- postcheck 1: no gross-earnings marker survives in either body
  IF position('commission charged once in the prepaid wallet' in
              pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0
     OR position('commission charged once in the prepaid wallet' in
                pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: an earnings function still records the gross fare';
  END IF;

  -- postcheck 2: the pre-749 net INSERT is back, exactly once, in each body
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_a1, ''))) / length(c_a1) <> 1 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: the pre-749 net earnings INSERT is not back in _record_order_settlement';
  END IF;
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_a2, ''))) / length(c_a2) <> 1 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: the pre-749 net earnings INSERT is not back in _record_delivery_earnings';
  END IF;

  -- postcheck 3: each body digests back to its own prod pre-749 value
  v_md5 := md5(pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure));
  IF v_md5 IS DISTINCT FROM '0ad8d1d672ca88fb976521ca8050cd2c' THEN
    RAISE EXCEPTION '749 rollback postcheck failed: _record_order_settlement is not back to its prod pre-749 body (pg_get_functiondef md5 %, expected 0ad8d1d672ca88fb976521ca8050cd2c)', v_md5;
  END IF;
  v_md5 := md5(pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure));
  IF v_md5 IS DISTINCT FROM 'fd478213da7dff1aae918da26752ebf3' THEN
    RAISE EXCEPTION '749 rollback postcheck failed: _record_delivery_earnings is not back to its prod pre-749 body (pg_get_functiondef md5 %, expected fd478213da7dff1aae918da26752ebf3)', v_md5;
  END IF;

  RAISE NOTICE '749 rollback: gross-earnings patch reverted in _record_order_settlement and _record_delivery_earnings';
END
$gross_revert$;

-- ============================================================
-- Section 4b — restore the 5% delivery-quote leg in
-- _direct_commission_post
-- ============================================================
-- 749 (P-DIRECT) patched two anchors: A1 (merchant rate: 590 single
-- source -> resolved three-level rate) and A2 (the 5%
-- delivery-quote leg + its 616 N4 accounting row -> removed,
-- comment only). The rollback reverses both (Q-5: the merchant
-- pays via the 590 rate + the 5% leg again, i.e. the 616 body).

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$  -- 749: the merchant rate is the RESOLVED three-level rate (§4f), never
  -- the 590 single source (get_commission_rate seeds the platform row only).
  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  c_a1 constant text := $q$  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);$q$;
  c_r2 constant text := $q$  -- 749: the 5% delivery-quote leg is REMOVED (Q-5 DECIDED 00:15 EET).
  -- The merchant pays the resolved merchant rate (default 3% at the
  -- platform level) on the subtotal ONLY. The 616 N4 driver 'order_driver'
  -- accounting row goes with the leg (it mirrored the removed debit).$q$;
  c_a2 constant text := $q$  IF o.driver_id IS NOT NULL THEN
    SELECT q.fee INTO v_base FROM public.order_delivery_quotes q WHERE q.order_id = p_order_id AND q.status = 'accepted';
    v_base := COALESCE(v_base, o.delivery_fee, 0);
    SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = o.driver_id;
    v_d_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
    IF v_d_rate IS NULL THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', v_driver_uid;
    END IF;
    v_d := round(v_base * v_d_rate / 100, 2);
    PERFORM public._mwallet_post(o.merchant_id, 'delivery_commission', -v_d, p_order_id, 'order delivered', NULL);
    -- 616 N4: driver leg of the direct order, mirroring settlement's
    -- 'order_driver' row (gross = delivery fee / accepted quote).
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status, fulfilled_at)
    VALUES (v_driver_uid, 'order_driver', p_order_id, v_base, v_d_rate,
            v_d, v_base - v_d, 'EGP', 'settled', now())
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;$q$;
BEGIN
  IF position($q$749: the merchant rate is the RESOLVED three-level rate$q$ in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _direct_commission_post already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _direct_commission_post anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r2, ''))) / length(c_r2) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _direct_commission_post anchor A2 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(v_def, c_r1, c_a1), c_r2, c_a2);
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position($q$749: the merchant rate is the RESOLVED three-level rate$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _direct_commission_post';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _direct_commission_post';
  END IF;
  IF position(c_a2 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A2 missing in _direct_commission_post';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4c — revert _mwallet_limits to the grace_hours column
-- ============================================================
-- 749 (P-MWALLET, v10 §4f2) made _mwallet_limits read the resolved
-- three-level grace (_resolve_grace_hours) instead of the
-- grace_hours column. _merchant_lock_state reads the grace VIA
-- _mwallet_limits (it was never patched directly), so reverting
-- _mwallet_limits restores the old behaviour for it automatically.
-- (An earlier draft of this section targeted _merchant_lock_state;
-- that was wrong — 749 never patched _merchant_lock_state, and the
-- merchant _wallet_notify_sweep was never patched either. The
-- 749-new _driver_wallet_notify_sweep is dropped in section 3.)
-- The grace_hours columns are KEPT (deprecated, seed source only).

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$  o_debt_cap := COALESCE(o_debt_cap, 500);
  -- 749: the grace is the RESOLVED three-level grace (§4f2). The
  -- limits-table grace_hours is the pre-749 seed source only (kept as
  -- documentation, ASSUMPTION A3) and is no longer read.
  o_grace_hours := public._resolve_grace_hours('merchant', p_merchant, v_region);
  -- 749 (§4f2, LESSON-033): a running episode keeps the grace it started
  -- with. The snapshot wins over the resolver while an episode runs.
  o_grace_hours := COALESCE((SELECT a.grace_hours_at_start FROM public.merchant_commission_accounts a WHERE a.merchant_id = p_merchant AND a.grace_started_at IS NOT NULL AND a.grace_hours_at_start IS NOT NULL), o_grace_hours);$q$;
  c_a1 constant text := $q$  o_grace_hours := COALESCE(o_grace_hours, 12);
  o_debt_cap := COALESCE(o_debt_cap, 500);$q$;
BEGIN
  IF position($q$749: the grace is the RESOLVED three-level grace$q$ in pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _mwallet_limits already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _mwallet_limits anchor A1 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, c_r1, c_a1);
  v_def := pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure);
  IF position($q$749: the grace is the RESOLVED three-level grace$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _mwallet_limits';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _mwallet_limits';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4c2 — revert the _mwallet_post episode-start snapshot (P-MWALLET2)
-- ============================================================
-- 749 (P-MWALLET2, v12 §4f2, LESSON-033) added a grace_hours_at_start
-- snapshot line to _mwallet_post's UPDATE. Reverting restores the
-- pre-749 UPDATE (no snapshot column write). The grace_hours_at_start
-- column itself is dropped in section 1.

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- 749: snapshot the grace at episode start (§4f2, LESSON-033 — the
    -- resolver value NOW); clear it when the episode clears; keep it
    -- while it runs.
    grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,$q$;
  c_a1 constant text := $q$    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$q$;
BEGIN
  IF position($q$749: snapshot the grace at episode start$q$ in pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _mwallet_post already reverted (P-MWALLET2 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _mwallet_post anchor A1 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, c_r1, c_a1);
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position($q$749: snapshot the grace at episode start$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _mwallet_post';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _mwallet_post';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4d — strip the 749 additions from _dispatch_delivery_internal
-- ============================================================
-- 749 (P-DISPATCH, §4d/§4m/§4p) patched three anchors: A1 (adds the
-- v_goods_value declaration), A2 (adds the goods-value SELECT),
-- A3 (the gate: adds the withdrawal-suspension check + the
-- insurance capacity check + the owner-toggle bypass + the driver
-- lock-state check (§4e, LESSON-019)). The rollback
-- reverses all three, leaving the gate as it was: the overdue test
-- + the 1000 ceiling, cash only. (§4j does not list this strip;
-- it is required for a working dispatch after rollback — leaving
-- the check would make dispatch call the dropped
-- _driver_insurance_available.)

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$  v_ceiling numeric;
  v_goods_value numeric;$q$;
  c_a1 constant text := $q$  v_ceiling numeric;$q$;
  c_r2 constant text := $q$  IF v_is_cash THEN
    SELECT settlement_driver_cash_ceiling INTO v_ceiling
      FROM public._settlement_settings();
    v_ceiling := COALESCE(v_ceiling, 1000);
  END IF;
  -- 749: goods value for the capacity check (§4m/§4q): the batch's TOTAL goods
  -- value when the linked order belongs to a batch, else the linked order's
  -- subtotal (delivery fee excluded). NULL for pure rides (no goods).
  -- (LESSON-028: the gate must sum the batch, not the single linked order.)
  IF v_is_cash THEN
    SELECT CASE WHEN v_ride.order_id IS NULL THEN NULL ELSE COALESCE(SUM(o.subtotal), 0) END
      INTO v_goods_value FROM public.orders o
     WHERE o.id = v_ride.order_id
        OR o.batch_id = (SELECT batch_id FROM public.orders WHERE id = v_ride.order_id AND batch_id IS NOT NULL);
  END IF;$q$;
  c_a2 constant text := $q$  IF v_is_cash THEN
    SELECT settlement_driver_cash_ceiling INTO v_ceiling
      FROM public._settlement_settings();
    v_ceiling := COALESCE(v_ceiling, 1000);
  END IF;$q$;
  c_r3 constant text := $q$      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      -- 749: the gate is KEPT and re-aimed (§4d): due_at is now the fixed
      -- 2h merchant deadline (§4a), and a third condition is added — the
      -- insurance capacity check (§4m): available insurance >= the order's
      -- goods value. Under-insured captains are skipped, not blocked. When
      -- the owner toggle is OFF, the capacity check is skipped (the dispatch
      -- falls back to the old gate). A withdrawal-suspended captain (§4p)
      -- is not offered cash orders. A locked captain (§4e) is not offered
      -- cash orders either — the lock is checked here directly, not via the
      -- sweep (LESSON-019).
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
          AND NOT public._driver_insurance_withdrawal_suspended(d.id)
          AND (public._driver_lock_state(d.id)->>'state') IS DISTINCT FROM 'locked'
          AND (
            NOT public._insurance_enabled()
            OR v_goods_value IS NULL
            OR (SELECT o_available FROM public._driver_insurance_available(d.id)) >= v_goods_value
          )
        )
      )$q$;
  c_a3 constant text := $q$      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
        )
      )$q$;
BEGIN
  IF position($q$749: the gate is KEPT and re-aimed$q$ in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: _dispatch_delivery_internal already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _dispatch_delivery_internal anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r2, ''))) / length(c_r2) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _dispatch_delivery_internal anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, c_r3, ''))) / length(c_r3) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: _dispatch_delivery_internal anchor A3 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(replace(v_def, c_r1, c_a1), c_r2, c_a2), c_r3, c_a3);
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  IF position($q$749: the gate is KEPT and re-aimed$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in _dispatch_delivery_internal';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in _dispatch_delivery_internal';
  END IF;
  IF position(c_a2 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A2 missing in _dispatch_delivery_internal';
  END IF;
  IF position(c_a3 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A3 missing in _dispatch_delivery_internal';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4e — strip the P-TRIP patch from start_trip
-- ============================================================
-- 749 (P-TRIP, §4s/A18) patched one anchor in start_trip: the pickup check
-- (the 749 trip token verifies the pickup alongside the
-- delivery-handoff challenge code). The rollback reverses it, leaving the
-- pickup check as it was (challenge code only) — the 706 price guard above
-- it is NOT touched (749 never patched it, and it must survive the rollback
-- or the price agreement breaks). The helper _749_trip_token_ok is dropped
-- in section 3.

DO $rollback$
DECLARE
  v_def text;
  c_r1 constant text := $q$  -- 749: the trip-start QR token is the pickup proof for batched orders
  -- (A18): a live merchant_trip_tokens token for this ride's batch verifies
  -- the pickup exactly like the delivery-handoff challenge code — the token
  -- replaces the OTP. The token is checked FIRST so a valid scan never
  -- touches (or locks) the challenge row. Single-use is enforced by
  -- captain_confirm_trip_start (it marks the token used before calling
  -- start_trip; a second call returns 'already'), and the ride-status
  -- guard above stops a replayed token re-driving a transition. The 706
  -- price guard above is untouched.
  IF NOT public._749_trip_token_ok(p_ride_id, p_otp)
     AND NOT public._verify_delivery_handoff(p_ride_id,'pickup',p_otp) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_PICKUP_CODE');
  END IF;$q$;
  c_a1 constant text := $q$  IF NOT public._verify_delivery_handoff(p_ride_id,'pickup',p_otp) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_PICKUP_CODE');
  END IF;$q$;
BEGIN
  IF position($q$749: the trip-start QR token is the pickup proof$q$ in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE NOTICE '749 rollback: start_trip already reverted (749 marker absent)';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, c_r1, ''))) / length(c_r1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: start_trip anchor A1 not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, c_r1, c_a1);
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  IF position($q$749: the trip-start QR token is the pickup proof$q$ in v_def) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 text still present in start_trip';
  END IF;
  IF position(c_a1 in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: pre-749 anchor A1 missing in start_trip';
  END IF;
  IF position('706: the captain cannot pick up' in v_def) = 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 706 price guard lost in start_trip';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 4f — strip the no-scan penalty from the ride completion routes
-- ============================================================
-- 749 patched complete_delivery and complete_delivery_no_code so the no-scan
-- penalty follows the delivery, not only the code entry: without it the photo
-- route (complete_delivery_no_code) closed a batched delivery and paid the
-- captain the same as one who scanned. The rollback removes the two added
-- lines from each body. The helpers _749_no_scan_penalty and
-- _749_no_scan_penalty_for_ride are dropped in section 3, together with
-- captain_confirm_delivery_code, their other caller.

DO $rollback$
DECLARE
  v_def text;
  v_sig text;
  v_pen constant text := $q$
  -- 749: the no-scan penalty follows the delivery, not the code entry: a
  -- captain who closes with a photo pays it too (see _749_no_scan_penalty).
  PERFORM public._749_no_scan_penalty_for_ride(p_ride_id);$q$;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY['public.complete_delivery(uuid,uuid,text,numeric,text)',
                               'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'] LOOP
    v_def := pg_get_functiondef(v_sig::regprocedure);
    IF position(v_pen in v_def) = 0 THEN
      RAISE NOTICE '749 rollback: % already reverted (penalty call absent)', v_sig;
      CONTINUE;
    END IF;
    IF (length(v_def) - length(replace(v_def, v_pen, ''))) / length(v_pen) <> 1 THEN
      RAISE EXCEPTION '749 rollback aborted: penalty call in % not found exactly once', v_sig;
    END IF;
    EXECUTE replace(v_def, v_pen, '');
    IF position('_749_no_scan_penalty' in pg_get_functiondef(v_sig::regprocedure)) > 0 THEN
      RAISE EXCEPTION '749 rollback postcheck failed: penalty call still present in %', v_sig;
    END IF;
  END LOOP;
END
$rollback$;

-- ============================================================
-- Section 4g — strip the admin-close record from admin_update_delivery_status
-- ============================================================
-- 749 made the admin close report the skipped scan instead of charging for it:
-- the action log gains a no_scan_penalty marker and the response gains
-- penalty_applied false / penalty_reason admin_closed. The rollback removes
-- both. The helper _749_no_scan_penalty_admin_due is dropped in section 3.

DO $rollback$
DECLARE
  v_def text;
  v_a1 constant text := $q$    jsonb_build_object('status', p_status)
      || CASE WHEN public._749_no_scan_penalty_admin_due(
                    (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
              THEN jsonb_build_object('no_scan_penalty', 'admin_closed', 'penalty_applied', false)
              ELSE '{}'::jsonb END,$q$;
  v_r1 constant text := $q$    jsonb_build_object('status', p_status),$q$;
  v_a2 constant text := $q$  -- 749: an admin close is not a captain skipping a scan: nothing is
  -- charged here, and the response says so (see _749_no_scan_penalty_admin_due).
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status)
    || CASE WHEN public._749_no_scan_penalty_admin_due(
                  (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
            THEN jsonb_build_object('penalty_applied', false, 'penalty_reason', 'admin_closed')
            ELSE '{}'::jsonb END;$q$;
  v_r2 constant text := $q$  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status);$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure);
  IF position('749: an admin close is not a captain skipping a scan' in v_def) = 0 THEN
    RAISE NOTICE '749 rollback: admin_update_delivery_status already reverted';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: admin log anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '749 rollback aborted: admin return anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(v_def, v_a2, v_r2), v_a1, v_r1);
  IF position('_749_no_scan_penalty_admin_due' in pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '749 rollback postcheck failed: admin close still calls the 749 helper';
  END IF;
END
$rollback$;

-- ============================================================
-- Section 5 — postcheck: no 749 object may remain
-- ============================================================

DO $rollback$
DECLARE
  v_left_tables text;
  v_left_funcs text;
BEGIN
  SELECT string_agg(n, ', ') INTO v_left_tables FROM (VALUES
    ('settlement_requests'), ('grace_periods'), ('commission_rates'),
    ('driver_tips_ledger'), ('driver_remittance_extensions'),
    ('merchant_trip_tokens'), ('merchant_remittance_tokens'),
    ('delivery_batches'), ('insurance_settings'),
    ('merchant_insurance_withdrawals'), ('merchant_insurance_topups'),
    ('merchant_insurance_ledger'), ('merchant_insurance_accounts'),
    ('driver_insurance_withdrawals'), ('driver_insurance_topups'),
    ('driver_insurance_reservations'), ('driver_insurance_ledger'),
    ('driver_insurance_accounts'), ('driver_wallet_notices'),
    ('driver_commission_topups'), ('driver_commission_ledger'),
    ('driver_wallet_limits'), ('driver_wallet_settings'),
    ('driver_commission_accounts'),
    ('merchant_cash_balances'), ('merchant_cash_ledger')) AS t(n)
  WHERE to_regclass('public.' || n) IS NOT NULL;

  SELECT string_agg(p.proname, ', ') INTO v_left_funcs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN (
      '_trg_order_driver_insurance_reserve',
    'merchant_request_cash_payout',
    'owner_review_merchant_cash_payout',
    'merchant_create_remittance_token', 'captain_confirm_remittance_qr',
      'merchant_stop_remittance', '_dwallet_limits', '_driver_lock_state',
      '_dwallet_post', 'driver_request_commission_topup',
      'admin_review_driver_commission_topup', 'driver_accepting_orders',
      'owner_unlock_driver', 'owner_adjust_driver_commission_account',
      '_driver_wallet_notify_sweep', 'owner_set_driver_wallet_limits',
      '_resolve_commission_rate', 'owner_set_commission_rate',
      'owner_set_platform_rate', 'owner_set_governorate_rate',
      'owner_set_individual_rate', '_resolve_grace_hours',
      'owner_set_grace_hours', 'owner_set_platform_grace',
      'owner_set_region_grace', 'owner_set_individual_grace',
      '_driver_insurance_available', '_driver_insurance_reserve',
      '_driver_insurance_release', '_driver_insurance_consume',
      'driver_insurance_topup_request', 'owner_review_driver_insurance_topup',
      'admin_review_driver_insurance_withdraw',
      'driver_request_remittance_extension', 'merchant_grant_remittance_extension', 'driver_record_tip',
      'merchant_create_trip_token', 'captain_confirm_trip_start',
      'admin_settle_customer_refusal', '_749_trip_token_ok',
      '_749_no_scan_penalty', '_749_no_scan_penalty_for_ride',
      '_749_no_scan_penalty_admin_due',
      'merchant_insurance_topup_request',
      'owner_review_merchant_insurance_topup',
      'admin_review_merchant_insurance_withdraw',
      'admin_settle_customer_refund_from_merchant_insurance',
      '_merchant_insurance_suggestion', 'owner_set_insurance_enabled',
      'owner_set_insurance_minimums', 'request_insurance_settlement',
      'owner_decide_settlement_request', 'edit_settlement_request_number',
      'admin_settle_from_insurance',
      '_749_clean_text', '_749_driver_withdrawal_region',
      '_749_merchant_withdrawal_region', '_749_obligation_region',
      '_749_order_debit_region', '_749_order_merchant_region',
      '_749_post_remittance_commissions', '_749_settle_obligation',
      '_749_settlement_request_region', '_dinsurance_append_only',
      '_driver_insurance_reserve_capped', '_driver_insurance_status',
      '_driver_insurance_withdrawal_suspended', '_driver_region',
      '_dwallet_append_only', '_insurance_enabled', '_merchant_cash_credit',
      '_merchant_insurance_withdrawal_suspended', '_merchant_region',
      '_minsurance_append_only', '_order_goods_value', '_region_governorate_id',
      '_trg_driver_lock_assignment', 'captain_confirm_delivery_code',
      'driver_accept_batch', 'driver_release_insurance_for_order',
      'driver_reserve_for_order', 'merchant_accept_underinsured_captain',
      'merchant_create_delivery_batch', 'merchant_insurance_status');

  IF v_left_tables IS NOT NULL THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 tables still present: %', v_left_tables;
  END IF;
  IF v_left_funcs IS NOT NULL THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 functions still present: %', v_left_funcs;
  END IF;

  -- The 749-new columns must be gone too.
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('batch_id', 'delivery_code', 'delivery_code_used_at'))
     OR EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'delivery_batches'
                AND column_name IN ('insurance_warning_accepted', 'insurance_shortfall'))
     OR EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                AND column_name IN ('settled_amount', 'shortfall', 'actual_amount', 'cash_topup_amount')) THEN
    RAISE EXCEPTION '749 rollback postcheck failed: 749 columns still present';
  END IF;
END
$rollback$;
