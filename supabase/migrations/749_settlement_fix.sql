-- 749: settlement fix — R5-OF-01 (dispatch blocked by overdue cash obligations).
--
-- After this migration the only thing between an uncovered captain and a
-- dispatched order is the dispatch gate and the batch path. Any path that
-- writes driver_id around both gets a warning and no refusal.
--
-- Design v12 (~/workspace/delwaqty-settlement-fix/DESIGN.md), APPROVED by the
-- owner 01:35 EET 2026-12-05 (v11 was approved 00:47; v12 revises the
-- §4q-vs-§4n excess rule per his 01:21 decision). Base: master e8917ec1
-- (re-anchored 2026-12-05 ~01:40 EET — Gate 1 on v12 FAILED 01:36 on the
-- stale 2baa6310 base; all other checks PASSED). ADR-170.
-- Numbers: migration 749, ADR-170. (748 is TAKEN by #594 — never use it.
-- Never use banned 694-697, 699, 701-703.)
--
-- LOCK ORDER (money path; read this before adding a lock to any helper here).
-- Every function in this file that touches a driver_insurance_reservations row
-- takes the driver_insurance_accounts row for that driver FIRST. Line numbers
-- below were re-derived by reading this file at master 9b71c32f, not shifted
-- by eye; numbers drift, so the function name is the durable handle.
-- _driver_insurance_reserve locks the account at 1417 and inserts the
-- reservation at 1419; _driver_insurance_reserve_capped at 1466 and 1468;
-- _driver_insurance_consume at 1527 and 1530. _driver_insurance_release was
-- the one exception (reservation 1495, account 1497), and two lock orders
-- over the same two rows is a deadlock, not a slowdown: a release (remittance
-- QR scan, cancellation, return) that meets a consume for the same captain and
-- order closes the cycle, and the deadlock detector aborts one of them. One
-- captain holding several orders at once is ordinary traffic, so the meeting is
-- ordinary too. Migration 877 re-emits release with the account first, so after
-- 877 every path agrees. ANY THIRD FUNCTION that reaches for a reservation
-- takes the account first, or the inversion comes back. Both orders are proven
-- with two real sessions in supabase/harness/877_lock_order_harness.sh: 40P01
-- on the old order, block-then-complete on the new one.
--
-- What this builds, in the design's build order (§4k step 1):
--   (a) captain insurance account + reservations + capacity check (§4l-4m,
--       incl. the under-insured reservation cap);
--   (b) captain commission account (§4e) + three-level commission rates +
--       resolver (§4f) + three-level grace + resolver + owner RPCs (§4f2) +
--       QR remittance — the token carries the ACTUAL amount the merchant
--       entered, v9 (§4c) + auto-recharge + remittance (merchant gets all
--       cash, insurance restored) + same-day re-deposit + money split
--       (goods subtotal only) + tips ledger (no commission, ever) +
--       stop remittance with the two paths, v9 (§4n);
--   (c) guarantee payout (§4o) + stop remittance as the immediate,
--       merchant-triggered guarantee payout (§4n/§4o);
--   (d) wallet ops — top-up via transfer+screenshot+owner; withdrawal via
--       the settlement request with account number + two confirmations +
--       half-hour edit window, v11 (§4p);
--   (e) batching + dispatch warning (§4q);
--   (f) trip-start QR + packaging check + 10 EGP penalty + liability +
--       customer-refusal deduction + customer delivery code (§4s-4t);
--   (g) merchant insurance + owner toggle (§4u-4v).
--
-- Hard rules honoured (see DESIGN.md §4 + task):
--   * NO top-level BEGIN/COMMIT (migration lint — migrations from 470 have none).
--   * NO unquoted PostgREST values escaped with backslash — values are
--     stripped of , ( ) " before use where they reach PostgREST-facing text
--     (see _749_clean_text, used on free-text inputs stored in ledger rows).
--   * The 5% delivery-quote leg is REMOVED from _direct_commission_post (Q-5).
--     The 'commission' obligation row is NO LONGER created. The goods
--     obligation is owed_to='merchant' always, due_at = cash_collected_at +
--     2 hours (fixed platform constant — NO merchants.remittance_window_hours
--     column). The goods obligation amount is the goods subtotal ONLY (never
--     the 15 EGP delivery fee, never tips).
--   * Stop-remittance settlement is WALLET-TO-WALLET (captain's insurance ->
--     merchant's wallet); the platform NEVER pays from its own funds.
--   * Tips: captain gets them in full, NO platform commission, ever.
--   * The remittance QR token carries the ACTUAL amount the merchant entered
--     (validated > 0 and <= open obligations total).
--   * The shop QR (merchants.shop_qr_token) is DROPPED — not built.
--   * The direct withdrawal RPCs (driver_insurance_withdraw_request,
--     merchant_insurance_withdraw_request, merchant_confirm_wallet_operation)
--     are NOT built — withdrawal is the settlement request only.
--   * The v6 owner_set_commission_rates is NOT built — the three-level
--     setter replaces it.
--   * Existing functions are patched with the anchor/replace + exactly-once
--     guard pattern used by 708 — never rewritten wholesale. The old live
--     image is pinned in a comment before each replace (function md5 +
--     length are read live in the A0 block and recorded in the postcheck
--     NOTICE; md5(prosrc) does not reproduce from file text, per 708/616,
--     so pins are read from live, not computed here).
--   * Idempotency: ledger posts unique per (order, kind); a second scan of
--     the same token is a no-op; a second release is a no-op.
--   * Remittance window: 2 hours, because that is his number and not ours.
--     On 2026-12-03 00:48:51 he said the captain's account starts to pause if
--     the shop has not confirmed receipt within two hours, that inside those
--     two hours he must have reached the shop and remitted or the merchant
--     extends the time, and that the merchant sets that extension from the
--     cashier page and the service-provider page. The code carried 3 for a
--     while; that was our reading of the window, not his, and the constant
--     below is his 2 again. The merchant's 1-hour extension is a separate
--     lever he described in the same message, not the reason the window is
--     2: 2 plus a granted hour is 2 and then a grant, not the old 3.
--     wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM3RDY2RDE4QTY0MzhCRDlGRUQ2RkIxMzdDNUU1ODAA
--   * Seeds: commission_rates (platform, driver, NULL, 7) and (platform,
--     merchant, NULL, 3); grace_periods (platform, NULL, NULL, 12).
--     The 5% leg is NOT seeded.
--   * All six §5 choices are decided (his 2h of 2026-12-03 00:48:51, recorded as
--     Q-1 at 22:21, + 1h steps on
--     merchant agreement;
--     Q-2 12h grace three-level flexible; Q-3 operating slot 7%; Q-4 top-up
--     transfer+screenshot+owner, withdrawal via settlement request; Q-5 5%
--     removed, three-level rates; Q-6 nudge only).
--
-- ASSUMPTIONS (defaults where the design left a Gate-1 confirmation open;
-- each is flagged ASSUMPTION-749-n and listed in build/ASSUMPTIONS.md):
--   A1 stop-remittance merchant credit destination: a NEW merchant_cash_balances
--      row (goods money, not a commission — NOT merchant_commission_accounts,
--      NOT a revived model-A merchant_ledger goods credit).
--   A2 shortfall exceeding available insurance (RESOLVED 01:21 EET — owner's
--      decision): admin notified + case to dispute; merchant's credit is
--      CAPPED at the captain's available insurance; the excess is the
--      MERCHANT's loss (he accepted the under-insured captain after BOTH
--      notifications — warning + floating, §4q). The platform bears NOTHING.
--   A3 grace_hours columns in the limits tables: KEPT as documentation/seed
--      source; the resolver reads grace_periods only.
--   A4 settlement-request payout channel: transfer to the submitted
--      payout_account_number via the existing *_insurance_withdrawals path
--      (status 'paid' when sent).
--   A5 partial-amount parameter on request_insurance_settlement: NO (amount =
--      full available insurance at request time).
--   A6 governorate/region id source: users.region_id (merchant owner user /
--      driver user), the same source _mwallet_limits (533) already uses.
--   A7 _driver_insurance_available returns (balance, reserved, available) via
--      OUT params, as designed; call sites read o_available.
--   A8 no live order-accept RPC exists in the reference files, so the
--      reservation is created by the NEW driver_reserve_for_order /
--      driver_accept_batch RPCs, which the app accept flow must call.
--   A9 customer 'delivering' notification: fires AUTOMATICALLY via the
--      sync_linked_delivery_order trigger (217) when the ride goes inTrip
--      (verification finding 2) — no notification is sent from the 749
--      trip-start RPC and no customer user-id column is needed in SQL.
--  A10 order_items columns (order_id, product_id, quantity) + products.price
--      are assumed for the merchant insurance suggestion query (§4u).
--  A11 orders.status 'ready' is assumed as the pre-dispatch status for
--      refused batch orders returning to the queue; a refused order is
--      marked 'cancelled' (the live orders_status_check has no 'returned'
--      status — A11 corrected round 22). A refused order WITH a linked ride
--      keeps the ride flow's status (only batch_id is cleared) — Gate 1
--      confirms the refused-order ride handling.
--  A12 the guarantee payout posts both commissions (flagged assumption in
--      §4o: the sale is complete, both sides' profits are realised).
--  A13 driver/merchant region for the resolvers is read at call time from
--      users.region_id; a missing region falls back to the platform row.
--  A14 _merchant_lock_state now reads the resolved grace via the patched
--      _mwallet_limits (§4f2: every 12h reads the resolver).
--  A15 no local Postgres exists in this build VM, so this file was NOT
--      executed against a live DB here; Gate 1 must run it against the
--      staging DB and the pgTAP plan (§4i) before merge.
--  A16 merchant_stop_remittance 'cash' path: shortfall column records the
--      cash-covered shortfall and cash_topup_amount the same value, while
--      settled_amount is the full expected amount (§4i test wording).
--  A17 the customer credit leg of a merchant-insurance refund follows the
--      EXISTING refund flow (cash-refund policy D-16 / batch B7a); the
--      insurance is only the FUNDING source, not a new refund policy.
--  A18 RESOLVED 2026-12-05 ~01:40 EET (re-anchor): start_trip does NOT
--      accept the token — _verify_delivery_handoff (144) checks ONLY the
--      delivery_handoff_challenges pickup code, never merchant_trip_tokens,
--      so the PERFORM in captain_confirm_trip_start silently discarded
--      start_trip's INVALID_OR_LOCKED_PICKUP_CODE and the ride never went
--      inTrip. Fixed with the P-TRIP anchor patch below (helper
--      _749_trip_token_ok + the pickup check accepts a live trip token for
--      the ride's batch as the OTP proof; the 706 price guard is untouched).
--      Test §4s (A18) asserts the ride goes inTrip on one token scan.
--  A19 TENSION RESOLVED 01:21 EET (owner's decision): §4q says the merchant
--      bears under-insured risk; §4n said the platform absorbs the excess.
--      The owner decided the MERCHANT bears the excess (the platform sent him
--      BOTH a warning notification AND a floating notification before he
--      accepted). This file follows the resolution (merchant's credit capped
--      at the captain's available insurance; excess is the merchant's loss;
--      platform bears nothing).
--  A20 _region_governorate_id walks parent_region_id up to the governorate
--      ancestor (regions types per 030). public.is_admin() and
--      public.write_audit(...) are used as in 065/533; Gate 1 confirms
--      both signatures live.
--  A21 merchant_staff shape (merchant_id, user_id, role) is assumed for the
--      cashier/branch_manager trip-token authorization (verification
--      finding 3); kitchen is EXCLUDED; no new permission code invented.
--      The information_schema guard keeps the RPC safe if the table is absent.
--  A22 legacy limits: only merchant_wallet_limits exists live (only seeded
--      row (NULL, 12, 500)); driver_wallet_limits is created by this
--      migration. The DB holder must list live per-region rows at Gate 1.
--  A23 driver_accept_batch reserves per order in sequence; if a later order
--      fails the strict reserve, earlier reservations stay held (the
--      captain releases them via driver_release_insurance_for_order).
--  A24 rates seed 7/3 confirmed as repo seed values (049); live values are
--      unreadable via anon (RLS) — Gate 1 confirms live via admin panel /
--      DB holder (verification finding 7).
--
-- Rollback: drop the 749 tables/functions (see DESIGN.md §4j) and restore
-- the patched functions from their pre-749 definitions (kept in the repo
-- history: 533 + 708 + 161 + 614 + 706 as applied on master e8917ec1).
-- No data migration: existing open obligations keep their old due_at/owed_to.

-- ── A0: preconditions (fail loudly if the live body drifted) ───────────────
DO $a0$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._record_order_settlement(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _record_order_settlement(uuid) is missing';
  END IF;
  IF to_regprocedure('public._record_delivery_earnings(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _record_delivery_earnings(uuid) is missing';
  END IF;
  IF to_regprocedure('public._dispatch_delivery_internal(uuid,numeric,integer)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _dispatch_delivery_internal(uuid,numeric,integer) is missing';
  END IF;
  IF to_regprocedure('public._direct_commission_post(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _direct_commission_post(uuid) is missing';
  END IF;
  IF to_regprocedure('public._mwallet_limits(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _mwallet_limits(uuid) is missing';
  END IF;
  IF to_regprocedure('public.start_trip(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '749 A0: start_trip(uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 A0: _is_owner_uid(uuid) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'cash_collected_at') THEN
    RAISE EXCEPTION '749 A0: orders.cash_collected_at is missing (apply 392 first)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'subtotal') THEN
    RAISE EXCEPTION '749 A0: orders.subtotal is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'settled_via') THEN
    RAISE EXCEPTION '749 A0: driver_obligations.settled_via is missing (apply 161 first)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'settlement_model') THEN
    RAISE EXCEPTION '749 A0: merchants.settlement_model is missing (apply 161 first)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'users'
                    AND column_name = 'region_id') THEN
    RAISE EXCEPTION '749 A0: users.region_id is missing (region source for resolvers)';
  END IF;
  -- Pin the old live images (read from live, per 708/616: md5(prosrc) does
  -- not reproduce from file text). Recorded here so the postcheck NOTICE
  -- and the merge review can compare before/after.
  FOR v_def IN
    SELECT pg_get_functiondef(oid) FROM pg_proc
     WHERE oid IN ('public._record_order_settlement(uuid)'::regprocedure,
                   'public._record_delivery_earnings(uuid)'::regprocedure,
                   'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure,
                   'public._direct_commission_post(uuid)'::regprocedure,
                   'public._mwallet_limits(uuid)'::regprocedure,
                   'public.start_trip(uuid,uuid,text)'::regprocedure)
  LOOP
    RAISE NOTICE '749 A0 live pin: md5=% len=%',
      md5(v_def), length(v_def);
  END LOOP;
  -- The 708 gate must still be present (749 patches around it, never over it).
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) = 0 THEN
    RAISE EXCEPTION '749 A0: 708 gate missing from _record_order_settlement (body drifted)';
  END IF;
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) = 0 THEN
    RAISE EXCEPTION '749 A0: 708 gate missing from _record_delivery_earnings (body drifted)';
  END IF;
  -- P-TRIP base: start_trip must be the 614 body + the 706 price guard
  -- (706 patched it after 614); the patch anchors on the pickup check below it.
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  IF position('706: the captain cannot pick up' in v_def) = 0 THEN
    RAISE EXCEPTION '749 A0: 706 price guard missing from start_trip (body drifted)';
  END IF;
END $a0$;

-- ── Shared helpers ─────────────────────────────────────────────────────────
-- Strip characters that must never reach an unquoted PostgREST value or a
-- ledger reason: , ( ) " — the 749 lesson (unquoted values cannot be escaped
-- with a backslash, so the characters are stripped first).
CREATE OR REPLACE FUNCTION public._749_clean_text(p_text text)
 RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT left(translate(COALESCE(p_text, ''), ',()"', ''), 300);
$function$;
REVOKE ALL ON FUNCTION public._749_clean_text(text) FROM PUBLIC, anon, authenticated;

-- Region source for the resolvers (ASSUMPTION A6/A13): users.region_id, the
-- same source _mwallet_limits (533) already uses.
CREATE OR REPLACE FUNCTION public._merchant_region(p_merchant uuid)
 RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT u.region_id FROM public.merchants m
   JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = p_merchant;
$function$;
REVOKE ALL ON FUNCTION public._merchant_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_region(p_driver uuid)
 RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT u.region_id FROM public.drivers d
   JOIN public.users u ON u.id = d.user_id WHERE d.id = p_driver;
$function$;
REVOKE ALL ON FUNCTION public._driver_region(uuid) FROM PUBLIC, anon, authenticated;

-- ── Region resolvers for the money gates (749 review fix, security) ────────
-- Every money gate below used to call
--   has_permission('FINANCIAL_SETTLEMENT_APPROVE')
-- with ONE argument. That resolves to the p_region_id DEFAULT NULL overload,
-- and 648's grant check treats a NULL region as "any grant row counts", so a
-- grant scoped to another governorate approved this region's money. The gate
-- now passes the region of the ACCOUNT THE MONEY LEAVES (the debit side):
--   * captain-side settlement  -> the captain's region (_driver_region)
--   * merchant-side settlement -> the merchant's region (_merchant_region)
--   * settlement request       -> the requesting account's region
-- Each resolver resolves the account's region, then falls back to the ROOT
-- region when it cannot be resolved (no row, no owner user, users.region_id
-- NULL), the same rule _ops_scope_region (361) applies to the 803 gates: an
-- unknown region is country-level business, so a root-scoped grant satisfies it
-- and a governorate-scoped grant does not. Prod has no region on any captain or
-- merchant, so a hard refusal here would have switched settlement off for every
-- live account. The caller REFUSES only when even the root cannot be resolved,
-- rather than passing NULL on to has_permission, which would put us back in the
-- hole.
-- plpgsql, not sql: three of these read tables this migration creates further
-- down the file, and a sql body is resolved at CREATE time.
CREATE OR REPLACE FUNCTION public._749_obligation_region(p_obligation_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT COALESCE(public._driver_region(ob.driver_id), public._merchant_region(ob.merchant_id))
    INTO v FROM public.driver_obligations ob WHERE ob.id = p_obligation_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_obligation_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_order_debit_region(p_order_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT COALESCE(public._driver_region(o.driver_id), public._merchant_region(o.merchant_id))
    INTO v FROM public.orders o WHERE o.id = p_order_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_order_debit_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_order_merchant_region(p_order_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT public._merchant_region(o.merchant_id)
    INTO v FROM public.orders o WHERE o.id = p_order_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_order_merchant_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_driver_withdrawal_region(p_withdrawal_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT public._driver_region(w.driver_id)
    INTO v FROM public.driver_insurance_withdrawals w WHERE w.id = p_withdrawal_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_driver_withdrawal_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_merchant_withdrawal_region(p_withdrawal_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT public._merchant_region(w.merchant_id)
    INTO v FROM public.merchant_insurance_withdrawals w WHERE w.id = p_withdrawal_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_merchant_withdrawal_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_settlement_request_region(p_request_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT CASE WHEN sr.requester_type = 'driver' THEN public._driver_region(sr.requester_id)
              ELSE public._merchant_region(sr.requester_id) END
    INTO v FROM public.settlement_requests sr WHERE sr.id = p_request_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_settlement_request_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._order_goods_value(p_order_id uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(subtotal, 0) FROM public.orders WHERE id = p_order_id;
$function$;
REVOKE ALL ON FUNCTION public._order_goods_value(uuid) FROM PUBLIC, anon, authenticated;

-- ── §4v: owner toggle — insurance_settings (owner-only, no client grants) ──
CREATE TABLE IF NOT EXISTS public.insurance_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  -- Owner ruling 2026-12-05: the feature ships OFF. Cover can only be created by
  -- an owner approving a captain's manual bank transfer, there is no captain
  -- top-up flow in the app and no single-order shortfall acceptance for the
  -- merchant, so an enabled default would refuse every cash assignment on the
  -- main road. Turn it on when the app can top it up.
  insurance_enabled boolean NOT NULL DEFAULT false,
  merchant_insurance_minimum numeric(12,2) NOT NULL DEFAULT 200 CHECK (merchant_insurance_minimum >= 0),
  captain_insurance_minimum numeric(12,2) NOT NULL DEFAULT 500 CHECK (captain_insurance_minimum >= 0),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.insurance_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
-- A database that ran an earlier draft of this file has the row already, so the
-- column default is set explicitly. Existing rows are never flipped: an owner
-- who has already turned insurance on keeps it on.
ALTER TABLE public.insurance_settings ALTER COLUMN insurance_enabled SET DEFAULT false;
REVOKE ALL ON TABLE public.insurance_settings FROM PUBLIC, anon, authenticated;
ALTER TABLE public.insurance_settings ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: a deleted settings row must not silently arm
  -- a guard the product cannot satisfy.
  SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.owner_set_insurance_enabled(p_enabled boolean, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_enabled IS NULL OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET insurance_enabled = p_enabled,
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  PERFORM public.write_audit('INSURANCE_TOGGLE', 'insurance_settings', '1',
    jsonb_build_object('enabled', p_enabled, 'reason', public._749_clean_text(p_reason)));
  RETURN jsonb_build_object('ok', true, 'insurance_enabled', p_enabled);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_insurance_minimums(p_merchant_min numeric, p_captain_min numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_merchant_min IS NULL OR p_merchant_min < 0 OR p_captain_min IS NULL OR p_captain_min < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_minimum = round(p_merchant_min, 2),
    captain_insurance_minimum = round(p_captain_min, 2),
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  PERFORM public.write_audit('INSURANCE_MINIMUMS', 'insurance_settings', '1',
    jsonb_build_object('merchant_min', p_merchant_min, 'captain_min', p_captain_min));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── §4f: commission_rates — THREE-LEVEL (platform → governorate → individual)
CREATE TABLE IF NOT EXISTS public.commission_rates (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  scope text NOT NULL CHECK (scope IN ('platform', 'governorate', 'individual')),
  entity_type text NOT NULL CHECK (entity_type IN ('driver', 'merchant', 'shop', 'service')),
  entity_id uuid,
  rate_pct numeric(5,2) NOT NULL CHECK (rate_pct BETWEEN 0 AND 50),
  set_by uuid NOT NULL,
  set_at timestamptz NOT NULL DEFAULT now(),
  reason text CHECK (reason IS NULL OR length(reason) <= 300),
  CHECK ((scope = 'platform' AND entity_id IS NULL) OR scope <> 'platform')
);
CREATE UNIQUE INDEX IF NOT EXISTS commission_rates_scope_entity_uidx
  ON public.commission_rates (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)));
REVOKE ALL ON TABLE public.commission_rates FROM PUBLIC, anon, authenticated;
ALTER TABLE public.commission_rates ENABLE ROW LEVEL SECURITY;

-- Most specific wins: individual → governorate → platform. Never hardcoded;
-- errors if no platform row exists (seeded at migration time, §4f).
CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rate numeric;
BEGIN
  IF p_entity_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  -- Verification finding 4: users.region_id may be any hierarchy level
  -- (governorate/markaz/city/district/area), so the governorate override
  -- lookup normalises it to the governorate ancestor first.
  IF p_governorate_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'governorate' AND entity_type = p_entity_type
       AND entity_id = public._region_governorate_id(p_governorate_id);
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  SELECT rate_pct INTO v_rate FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', p_entity_type;
  END IF;
  RETURN v_rate;
END;
$function$;
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.owner_set_commission_rate(p_scope text, p_entity_type text, p_entity_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_scope NOT IN ('platform', 'governorate', 'individual')
     OR p_entity_type NOT IN ('driver', 'merchant', 'shop', 'service')
     OR p_rate_pct IS NULL OR p_rate_pct NOT BETWEEN 0 AND 50 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF p_scope = 'platform' AND p_entity_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_ENTITY_MUST_BE_NULL');
  END IF;
  IF p_scope IN ('governorate', 'individual') AND p_entity_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ENTITY_REQUIRED');
  END IF;
  IF p_scope = 'governorate' AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'driver' AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'merchant' AND NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES (p_scope, p_entity_type, p_entity_id, round(p_rate_pct, 2), auth.uid(), public._749_clean_text(p_reason))
  ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET rate_pct = EXCLUDED.rate_pct, set_by = auth.uid(), set_at = now(), reason = EXCLUDED.reason;
  PERFORM public.write_audit('COMMISSION_RATE_SET', 'commission_rates', COALESCE(p_entity_id::text, p_entity_type),
    jsonb_build_object('scope', p_scope, 'entity_type', p_entity_type, 'rate_pct', p_rate_pct));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_platform_rate(p_entity_type text, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_commission_rate('platform', p_entity_type, NULL, p_rate_pct, p_reason);
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_governorate_rate(p_entity_type text, p_governorate_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_commission_rate('governorate', p_entity_type, p_governorate_id, p_rate_pct, p_reason);
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_individual_rate(p_entity_type text, p_entity_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_commission_rate('individual', p_entity_type, p_entity_id, p_rate_pct, p_reason);
$function$;

-- ── §4f2: grace_periods — THREE-LEVEL (platform → region → individual) ─────
CREATE TABLE IF NOT EXISTS public.grace_periods (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  scope text NOT NULL CHECK (scope IN ('platform', 'region', 'individual')),
  entity_type text CHECK (entity_type IS NULL OR entity_type IN ('driver', 'merchant', 'shop', 'service')),
  entity_id uuid,
  grace_hours integer NOT NULL CHECK (grace_hours BETWEEN 1 AND 720),
  set_by uuid NOT NULL,
  set_at timestamptz NOT NULL DEFAULT now(),
  reason text CHECK (reason IS NULL OR length(reason) <= 300),
  CHECK ((scope = 'platform' AND entity_id IS NULL) OR scope <> 'platform'),
  CHECK ((scope = 'platform' AND entity_type IS NULL AND entity_id IS NULL)
      OR (scope = 'platform' AND entity_type IS NOT NULL AND entity_id IS NULL)
      OR scope <> 'platform')
);
CREATE UNIQUE INDEX IF NOT EXISTS grace_periods_scope_entity_uidx
  ON public.grace_periods (scope, (COALESCE(entity_type, '')), (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)));
REVOKE ALL ON TABLE public.grace_periods FROM PUBLIC, anon, authenticated;
ALTER TABLE public.grace_periods ENABLE ROW LEVEL SECURITY;

-- Most specific wins: individual → region → platform per-category →
-- platform global default (12h, seeded). A grace change applies only to
-- clocks started after the change (the episode fixes its grace at start).
CREATE OR REPLACE FUNCTION public._resolve_grace_hours(p_entity_type text, p_entity_id uuid, p_region_id uuid)
 RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_h integer;
BEGIN
  IF p_entity_id IS NOT NULL THEN
    SELECT grace_hours INTO v_h FROM public.grace_periods
     WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id;
    IF v_h IS NOT NULL THEN RETURN v_h; END IF;
  END IF;
  IF p_region_id IS NOT NULL THEN
    SELECT grace_hours INTO v_h FROM public.grace_periods
     WHERE scope = 'region' AND entity_type = p_entity_type AND entity_id = p_region_id;
    IF v_h IS NOT NULL THEN RETURN v_h; END IF;
  END IF;
  IF p_entity_type IS NOT NULL THEN
    SELECT grace_hours INTO v_h FROM public.grace_periods
     WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL;
    IF v_h IS NOT NULL THEN RETURN v_h; END IF;
  END IF;
  SELECT grace_hours INTO v_h FROM public.grace_periods
   WHERE scope = 'platform' AND entity_type IS NULL AND entity_id IS NULL;
  IF v_h IS NULL THEN
    RAISE EXCEPTION '749: no platform grace row (seed missing)';
  END IF;
  RETURN v_h;
END;
$function$;
REVOKE ALL ON FUNCTION public._resolve_grace_hours(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.owner_set_grace_hours(p_scope text, p_entity_type text, p_entity_id uuid, p_grace_hours integer, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_scope NOT IN ('platform', 'region', 'individual')
     OR (p_entity_type IS NOT NULL AND p_entity_type NOT IN ('driver', 'merchant', 'shop', 'service'))
     OR p_grace_hours IS NULL OR p_grace_hours NOT BETWEEN 1 AND 720 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF p_scope = 'platform' AND p_entity_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_ENTITY_MUST_BE_NULL');
  END IF;
  IF p_scope IN ('region', 'individual') AND p_entity_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ENTITY_REQUIRED');
  END IF;
  IF p_scope = 'region' AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'driver' AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'merchant' AND NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.grace_periods (scope, entity_type, entity_id, grace_hours, set_by, reason)
  VALUES (p_scope, p_entity_type, p_entity_id, p_grace_hours, auth.uid(), public._749_clean_text(p_reason))
  ON CONFLICT (scope, (COALESCE(entity_type, '')), (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET grace_hours = EXCLUDED.grace_hours, set_by = auth.uid(), set_at = now(), reason = EXCLUDED.reason;
  PERFORM public.write_audit('GRACE_SET', 'grace_periods', COALESCE(p_entity_id::text, p_entity_type, 'global'),
    jsonb_build_object('scope', p_scope, 'entity_type', p_entity_type, 'grace_hours', p_grace_hours));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_platform_grace(p_entity_type text, p_grace_hours integer, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_grace_hours('platform', p_entity_type, NULL, p_grace_hours, p_reason);
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_region_grace(p_entity_type text, p_region_id uuid, p_grace_hours integer, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_grace_hours('region', p_entity_type, p_region_id, p_grace_hours, p_reason);
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_individual_grace(p_entity_type text, p_entity_id uuid, p_grace_hours integer, p_reason text)
 RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.owner_set_grace_hours('individual', p_entity_type, p_entity_id, p_grace_hours, p_reason);
$function$;

-- ── §4e: captain commission account (mirror of the merchant's 533 account) ──
CREATE TABLE IF NOT EXISTS public.driver_commission_accounts (
  driver_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0,
  grace_started_at timestamptz,
  -- §4f2 (LESSON-033): the grace the episode started with. _dwallet_post
  -- writes it when an episode starts; _dwallet_limits reads it while the
  -- episode runs, so a later grace change never rewrites a running clock.
  grace_hours_at_start integer,
  locked_at timestamptz,
  lock_count integer NOT NULL DEFAULT 0,
  override_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
-- §4f2 (LESSON-033): the merchant twin of grace_hours_at_start.
-- merchant_commission_accounts is pre-749 (533), so the column arrives by
-- ALTER, not by CREATE. _mwallet_post writes it; _mwallet_limits reads it.
ALTER TABLE public.merchant_commission_accounts ADD COLUMN IF NOT EXISTS grace_hours_at_start integer;
CREATE TABLE IF NOT EXISTS public.driver_commission_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  driver_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('topup','commission','commission_reversal','adjust','trip_start_no_scan_penalty')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind IN ('topup','adjust')) OR order_id IS NOT NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS driver_commission_ledger_order_kind_uidx
  ON public.driver_commission_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS driver_commission_ledger_driver_idx
  ON public.driver_commission_ledger (driver_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.driver_commission_topups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0 AND amount <= 1000000),
  reference text CHECK (reference IS NULL OR length(reference) <= 120),
  proof_path text CHECK (proof_path IS NULL OR length(proof_path) <= 300),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS driver_commission_topups_status_idx
  ON public.driver_commission_topups (status, created_at);

CREATE TABLE IF NOT EXISTS public.driver_wallet_notices (
  driver_id uuid NOT NULL,
  episode_start timestamptz NOT NULL,
  state text NOT NULL,
  sent_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (driver_id, episode_start, state)
);

CREATE TABLE IF NOT EXISTS public.driver_wallet_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  driver_commission_pct numeric(5,2) NOT NULL DEFAULT 7 CHECK (driver_commission_pct BETWEEN 0 AND 50),
  unlock_buffer numeric(10,2) NOT NULL DEFAULT 0 CHECK (unlock_buffer >= 0),
  warn_lead_hours integer NOT NULL DEFAULT 2 CHECK (warn_lead_hours BETWEEN 0 AND 48),
  lock_enabled boolean NOT NULL DEFAULT true,
  override_hours integer NOT NULL DEFAULT 24 CHECK (override_hours BETWEEN 1 AND 168),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.driver_wallet_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- ASSUMPTION A3: grace_hours is KEPT here as documentation/seed source;
-- the lock-state functions read the RESOLVED grace (grace_periods) only.
CREATE TABLE IF NOT EXISTS public.driver_wallet_limits (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  region_id uuid REFERENCES public.regions(id) ON DELETE CASCADE,
  grace_hours integer NOT NULL CHECK (grace_hours BETWEEN 1 AND 168),
  debt_cap numeric(10,2) NOT NULL CHECK (debt_cap BETWEEN 0 AND 100000),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS driver_wallet_limits_region_uidx
  ON public.driver_wallet_limits ((COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid)));
INSERT INTO public.driver_wallet_limits (region_id, grace_hours, debt_cap)
SELECT NULL, 12, 500 WHERE NOT EXISTS (SELECT 1 FROM public.driver_wallet_limits WHERE region_id IS NULL);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['driver_commission_accounts','driver_commission_ledger','driver_commission_topups',
    'driver_wallet_notices','driver_wallet_settings','driver_wallet_limits'] LOOP
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

-- Captain reads his own commission account + ledger rows.
DROP POLICY IF EXISTS driver_commission_read_own ON public.driver_commission_accounts;
CREATE POLICY driver_commission_read_own ON public.driver_commission_accounts
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS driver_commission_ledger_read_own ON public.driver_commission_ledger;
CREATE POLICY driver_commission_ledger_read_own ON public.driver_commission_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public._dwallet_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'driver wallet history is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._dwallet_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dcl_append_only ON public.driver_commission_ledger;
CREATE TRIGGER dcl_append_only BEFORE UPDATE OR DELETE ON public.driver_commission_ledger
  FOR EACH ROW EXECUTE FUNCTION public._dwallet_append_only();
DROP TRIGGER IF EXISTS dcl_no_truncate ON public.driver_commission_ledger;
CREATE TRIGGER dcl_no_truncate BEFORE TRUNCATE ON public.driver_commission_ledger
  FOR EACH STATEMENT EXECUTE FUNCTION public._dwallet_append_only();

-- grace_hours is the RESOLVED grace (§4f2); debt_cap still comes from here.
CREATE OR REPLACE FUNCTION public._dwallet_limits(p_driver uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_region uuid;
BEGIN
  v_region := public._driver_region(p_driver);
  SELECT l.debt_cap INTO o_debt_cap FROM public.driver_wallet_limits l WHERE l.region_id = v_region;
  IF o_debt_cap IS NULL THEN
    SELECT l.debt_cap INTO o_debt_cap FROM public.driver_wallet_limits l WHERE l.region_id IS NULL;
  END IF;
  o_debt_cap := COALESCE(o_debt_cap, 500);
  o_grace_hours := public._resolve_grace_hours('driver', p_driver, v_region);
  -- §4f2 (LESSON-033): a running episode keeps the grace it started with.
  -- The snapshot wins over the resolver while an episode runs.
  o_grace_hours := COALESCE((SELECT a.grace_hours_at_start FROM public.driver_commission_accounts a WHERE a.driver_id = p_driver AND a.grace_started_at IS NOT NULL AND a.grace_hours_at_start IS NOT NULL), o_grace_hours);
END;
$function$;
REVOKE ALL ON FUNCTION public._dwallet_limits(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_lock_state(p_driver uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.driver_commission_accounts%ROWTYPE;
  s public.driver_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.driver_commission_accounts WHERE driver_id = p_driver;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.driver_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._dwallet_limits(p_driver);
  v_debt := GREATEST(-a.balance, 0);
  v_end := a.grace_started_at + make_interval(hours => v_grace);
  IF s.lock_enabled IS NOT TRUE OR (a.override_until IS NOT NULL AND a.override_until > now()) THEN
    v_state := 'grace';
  ELSIF v_debt <= 0 THEN
    v_state := 'grace';
  ELSIF now() >= v_end OR v_debt >= v_cap THEN
    v_state := 'locked';
  ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN
    v_state := 'warning';
  ELSE
    v_state := 'grace';
  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_lock_state(uuid) FROM PUBLIC, anon, authenticated;

-- Posts one ledger entry under the account row lock; idempotent per (order, kind).
CREATE OR REPLACE FUNCTION public._dwallet_post(p_driver uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.driver_commission_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_commission_accounts WHERE driver_id = p_driver FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.driver_commission_ledger (driver_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_driver, p_kind, p_order, p_amount, v_new, public._749_clean_text(p_reason), p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.driver_wallet_settings WHERE id = 1;
  UPDATE public.driver_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- §4f2 (LESSON-033): snapshot the grace at episode start (the resolver
    -- value NOW); clear it when the episode clears; keep it while it runs.
    grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('driver', p_driver, public._driver_region(p_driver))
                                WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE driver_id = p_driver;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._dwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- Suspended after a withdrawal settlement + resolved grace with no recharge
-- (§4p): NOT a closure — a top-up back above the minimum clears it, because
-- the check below is balance-based.
-- NOTE (LESSON-011): plpgsql, NOT sql — its tables (driver_insurance_accounts
-- line 1024, driver_insurance_withdrawals line 1079) are created LATER in this
-- file; a LANGUAGE sql body would fail at CREATE with 42P01. Do not "simplify"
-- this back to LANGUAGE sql.
CREATE OR REPLACE FUNCTION public._driver_insurance_withdrawal_suspended(p_driver uuid)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.driver_insurance_withdrawals w
     WHERE w.driver_id = p_driver AND w.status = 'paid'
       AND w.recharge_grace_ends_at IS NOT NULL AND w.recharge_grace_ends_at < now()
       AND COALESCE((SELECT balance FROM public.driver_insurance_accounts a WHERE a.driver_id = p_driver), 0)
           < COALESCE((SELECT captain_insurance_minimum FROM public.insurance_settings WHERE id = 1), 500)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_accepting_orders(p_driver_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((SELECT d.status = 'online'
                          AND (public._driver_lock_state(d.id)->>'state') IS DISTINCT FROM 'locked'
                          AND NOT public._driver_insurance_withdrawal_suspended(d.id)
                     FROM public.drivers d WHERE d.id = p_driver_id), false);
$function$;

CREATE OR REPLACE FUNCTION public.driver_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.drivers WHERE id = v_d FOR UPDATE;
  IF (SELECT count(*) FROM public.driver_commission_topups WHERE driver_id = v_d AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.driver_commission_topups (driver_id, amount, reference, proof_path, requested_by)
  VALUES (v_d, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من كابتن', 'كابتن طلب شحن رصيد العمولة ' || round(p_amount, 2)::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

-- Owner approves/rejects (top-up is transfer + proof screenshot, §4p; the
-- OWNER adds the deposit from his account — never the requester himself).
CREATE OR REPLACE FUNCTION public.admin_review_driver_commission_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.driver_commission_topups%ROWTYPE; v_new numeric; v_user uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.driver_commission_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = t.driver_id;
  IF v_user = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.driver_commission_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    v_new := public._dwallet_post(t.driver_id, 'topup', t.amount, NULL, 'topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_user, CASE WHEN p_approve THEN 'تم شحن رصيد العمولة' ELSE 'تم رفض طلب شحن الرصيد' END,
          CASE WHEN p_approve THEN 'اتضاف ' || t.amount::text || ' جنيه لرصيد العمولة.' ELSE 'طلب الشحن اترفض.' END,
          'commission_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_unlock_driver(p_driver_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_h integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT override_hours INTO v_h FROM public.driver_wallet_settings WHERE id = 1;
  UPDATE public.driver_commission_accounts SET override_until = now() + make_interval(hours => v_h), updated_at = now()
   WHERE driver_id = p_driver_id AND grace_started_at IS NOT NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_IN_DEBT'); END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT d.user_id, 'المنصة فتحت حسابك مؤقتاً', 'سدّد رصيد العمولة خلال ' || v_h::text || ' ساعة علشان الحساب يفضل مفتوح.', 'wallet_unlocked',
         jsonb_build_object('driver_id', d.id), 'high', true FROM public.drivers d WHERE d.id = p_driver_id AND d.user_id IS NOT NULL;
  RETURN jsonb_build_object('ok', true, 'hours', v_h);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_adjust_driver_commission_account(p_driver_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_new numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_amount IS NULL OR p_amount = 0 OR abs(p_amount) > 1000000 OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_new := public._dwallet_post(p_driver_id, 'adjust', round(p_amount, 2), NULL, left(btrim(p_reason), 300), auth.uid());
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_driver_wallet_limits(p_region_id uuid, p_grace_hours integer, p_debt_cap numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_grace_hours IS NULL OR p_grace_hours NOT BETWEEN 1 AND 168 OR p_debt_cap IS NULL OR p_debt_cap NOT BETWEEN 0 AND 100000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE');
  END IF;
  IF p_region_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  INSERT INTO public.driver_wallet_limits (region_id, grace_hours, debt_cap, updated_by)
  VALUES (p_region_id, p_grace_hours, round(p_debt_cap, 2), auth.uid())
  ON CONFLICT ((COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET grace_hours = EXCLUDED.grace_hours, debt_cap = EXCLUDED.debt_cap, updated_by = auth.uid(), updated_at = now();
  -- ASSUMPTION A3: the grace_hours written here is the seed/documentation
  -- value only; the live grace is the resolved grace in grace_periods.
  -- (A NULL region is the global default row — no region grace to seed.)
  IF p_region_id IS NOT NULL THEN
    INSERT INTO public.grace_periods (scope, entity_type, entity_id, grace_hours, set_by, reason)
    VALUES ('region', 'driver', p_region_id, p_grace_hours, auth.uid(), 'seeded from driver_wallet_limits')
    ON CONFLICT (scope, (COALESCE(entity_type, '')), (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)))
    DO NOTHING;
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Grace/lock sweep for captains (mirror of 533 _wallet_notify_sweep): the
-- notification shows the RESOLVED grace hours (§4f2), never a hardcoded 12.
CREATE OR REPLACE FUNCTION public._driver_wallet_notify_sweep()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r RECORD; v_state jsonb; v_s text; v_user uuid; v_n integer := 0; v_ins integer;
BEGIN
  FOR r IN SELECT a.driver_id, a.grace_started_at FROM public.driver_commission_accounts a WHERE a.grace_started_at IS NOT NULL LOOP
   BEGIN
    v_state := public._driver_lock_state(r.driver_id);
    v_s := v_state->>'state';
    SELECT user_id INTO v_user FROM public.drivers WHERE id = r.driver_id;
    IF v_s IN ('grace', 'warning', 'locked') THEN
      INSERT INTO public.driver_wallet_notices (driver_id, episode_start, state) VALUES (r.driver_id, r.grace_started_at, v_s)
      ON CONFLICT DO NOTHING;
      GET DIAGNOSTICS v_ins = ROW_COUNT;
      IF v_ins > 0 THEN
        v_n := v_n + 1;
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        VALUES (v_user,
          CASE v_s WHEN 'grace' THEN 'رصيد العمولة تحت الصفر' WHEN 'warning' THEN 'الحساب هيتقفل قريب' ELSE 'الحساب اتقفل لنقص رصيد العمولة' END,
          CASE v_s WHEN 'locked' THEN 'اشحن رصيد العمولة عشان الحساب يفتح تاني.'
                   ELSE 'محفظتك فاضية — قدامك ' || (v_state->>'grace_hours') || ' ساعة تشحن، وإلا حسابك هيبقى أوفلاين ومش هتستقبل طلبات' END,
          'wallet_' || v_s, jsonb_build_object('driver_id', r.driver_id), 'high', true);
        IF v_s = 'locked' THEN
          INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
          SELECT u.id, 'كابتن اتقفل لنقص رصيد العمولة', 'مديونية ' || (v_state->>'debt') || ' جنيه.', 'wallet_locked_owner',
                 jsonb_build_object('driver_id', r.driver_id), 'normal', true FROM public.users u WHERE u.role = 'owner';
        END IF;
      END IF;
      IF v_s = 'locked' THEN
        UPDATE public.driver_commission_accounts SET locked_at = COALESCE(locked_at, now()),
               lock_count = lock_count + CASE WHEN locked_at IS NULL THEN 1 ELSE 0 END WHERE driver_id = r.driver_id;
        -- A locked captain goes offline (dispatch requires status='online').
        -- He toggles himself back online after topping up; the lock only blocks.
        UPDATE public.drivers SET status = 'offline' WHERE id = r.driver_id AND status = 'online';
      END IF;
    END IF;
   EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '749 driver wallet sweep driver %: %', r.driver_id, SQLERRM;
   END;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_wallet_notify_sweep() FROM PUBLIC, anon, authenticated;

-- Lock enforcement on assignment (mirror of 533 _trg_wallet_lock_orders):
-- a locked / withdrawal-suspended captain cannot be assigned a ride/order.
CREATE OR REPLACE FUNCTION public._trg_driver_lock_assignment()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid;
BEGIN
  v_d := NEW.driver_id;
  IF v_d IS NOT NULL AND OLD.driver_id IS DISTINCT FROM NEW.driver_id THEN
    IF (public._driver_lock_state(v_d)->>'state') = 'locked'
       OR public._driver_insurance_withdrawal_suspended(v_d) THEN
      RAISE EXCEPTION 'WALLET_LOCKED';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_driver_lock_assignment() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS aa_driver_lock_rides ON public.rides;
CREATE TRIGGER aa_driver_lock_rides BEFORE UPDATE OF driver_id ON public.rides
  FOR EACH ROW EXECUTE FUNCTION public._trg_driver_lock_assignment();
DROP TRIGGER IF EXISTS aa_driver_lock_orders ON public.orders;
CREATE TRIGGER aa_driver_lock_orders BEFORE UPDATE OF driver_id ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._trg_driver_lock_assignment();

-- ── ASSUMPTION A1: merchant_cash_balances (goods money, NOT a commission) ───
-- The merchant's wallet for goods money moved wallet-to-wallet from the
-- captain's insurance (stop remittance shortfall, guarantee payout, customer
-- refusal compensation). NOT merchant_commission_accounts (that is the 3%
-- wallet) and NOT a revived model-A merchant_ledger goods credit.
CREATE TABLE IF NOT EXISTS public.merchant_cash_balances (
  merchant_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.merchant_cash_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('stop_remittance_shortfall','guarantee_payout','customer_refusal','merchant_borne_excess','adjust')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_cash_ledger_order_kind_uidx
  ON public.merchant_cash_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS merchant_cash_ledger_merchant_idx
  ON public.merchant_cash_ledger (merchant_id, created_at DESC);
REVOKE ALL ON TABLE public.merchant_cash_balances FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.merchant_cash_ledger FROM PUBLIC, anon, authenticated;
ALTER TABLE public.merchant_cash_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_cash_ledger ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS merchant_cash_balances_read_own ON public.merchant_cash_balances;
CREATE POLICY merchant_cash_balances_read_own ON public.merchant_cash_balances
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));
DROP POLICY IF EXISTS merchant_cash_ledger_read_own ON public.merchant_cash_ledger;
CREATE POLICY merchant_cash_ledger_read_own ON public.merchant_cash_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public._merchant_cash_credit(p_merchant uuid, p_amount numeric, p_order uuid, p_kind text, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_new numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_cash_balances (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT balance INTO v_new FROM public.merchant_cash_balances WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := COALESCE(v_new, 0) + p_amount;
  INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, public._749_clean_text(p_reason), p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.merchant_cash_balances SET balance = v_new, updated_at = now() WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_cash_credit(uuid, numeric, uuid, text, text, uuid) FROM PUBLIC, anon, authenticated;

-- ── §4l: captain insurance account (the deposit + capacity) ────────────────
CREATE TABLE IF NOT EXISTS public.driver_insurance_accounts (
  driver_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
  reserved numeric(12,2) NOT NULL DEFAULT 0 CHECK (reserved >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (reserved <= balance)
);
CREATE TABLE IF NOT EXISTS public.driver_insurance_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  driver_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('topup','withdraw','reserve','release','guarantee_payout','adjust')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reserved_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS driver_insurance_ledger_order_kind_uidx
  ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS driver_insurance_ledger_driver_idx
  ON public.driver_insurance_ledger (driver_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.driver_insurance_reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  order_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount >= 0),
  status text NOT NULL DEFAULT 'held' CHECK (status IN ('held','released','consumed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  released_at timestamptz,
  consumed_at timestamptz,
  UNIQUE (order_id)
);
CREATE INDEX IF NOT EXISTS driver_insurance_reservations_driver_idx
  ON public.driver_insurance_reservations (driver_id, status);

-- Decision of 2026-12-05 19:03 by main, adopting this team's recommendation: a
-- single-order assignment to a captain without cover WARNS instead of refusing.
-- Rationale: when the owner switches insurance on, the platform has to be able
-- to say how many assignments went out uncovered and for how much, per captain
-- and per day, or the toggle is switched on blind. That countable record is the
-- purpose of the warning. The refusals that stop an uncovered delivery are the
-- dispatch gate and the batch path. A RAISE WARNING only reaches the Postgres log,
-- so every uncovered assignment also lands here. One row per (order, arm): the
-- INSERT arm and the UPDATE (assign) arm are different events and both count.
-- The batch path does NOT write here — it returns before this point and its
-- shortfall is already recorded on delivery_batches (insurance_warning_accepted,
-- insurance_shortfall), which the daily view below unions in.
CREATE TABLE IF NOT EXISTS public.driver_insurance_shortfall_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  merchant_id uuid,
  arm text NOT NULL CHECK (arm IN ('insert','assign')),
  is_batch boolean NOT NULL DEFAULT false,
  batch_id uuid,
  goods_value numeric(12,2) NOT NULL CHECK (goods_value >= 0),
  available_at numeric(12,2) NOT NULL DEFAULT 0 CHECK (available_at >= 0),
  shortfall numeric(12,2) NOT NULL CHECK (shortfall > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (order_id, arm)
);
CREATE INDEX IF NOT EXISTS driver_insurance_shortfall_events_driver_idx
  ON public.driver_insurance_shortfall_events (driver_id, created_at DESC);
REVOKE ALL ON TABLE public.driver_insurance_shortfall_events FROM PUBLIC, anon, authenticated;
ALTER TABLE public.driver_insurance_shortfall_events ENABLE ROW LEVEL SECURITY;
-- no policy on purpose: owner/admin side only, like the rest of the insurance
-- ledger surface. The admin panel reads it through the daily view below.

CREATE TABLE IF NOT EXISTS public.driver_insurance_topups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0 AND amount <= 1000000),
  reference text CHECK (reference IS NULL OR length(reference) <= 120),
  proof_path text CHECK (proof_path IS NULL OR length(proof_path) <= 300),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS driver_insurance_topups_status_idx
  ON public.driver_insurance_topups (status, created_at);

CREATE TABLE IF NOT EXISTS public.driver_insurance_withdrawals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','paid')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  paid_at timestamptz,
  recharge_grace_ends_at timestamptz,
  settlement_request_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS driver_insurance_withdrawals_driver_idx
  ON public.driver_insurance_withdrawals (driver_id, status);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['driver_insurance_accounts','driver_insurance_ledger','driver_insurance_reservations',
    'driver_insurance_topups','driver_insurance_withdrawals'] LOOP
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;
-- The captain reads his own insurance rows (accounts, ledger, reservations,
-- top-ups, withdrawals); the owner/admin reads all via SECURITY DEFINER RPCs.
DROP POLICY IF EXISTS driver_insurance_account_read_own ON public.driver_insurance_accounts;
CREATE POLICY driver_insurance_account_read_own ON public.driver_insurance_accounts
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS driver_insurance_ledger_read_own ON public.driver_insurance_ledger;
CREATE POLICY driver_insurance_ledger_read_own ON public.driver_insurance_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS driver_insurance_reservations_read_own ON public.driver_insurance_reservations;
CREATE POLICY driver_insurance_reservations_read_own ON public.driver_insurance_reservations
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public._dinsurance_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'driver insurance history is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._dinsurance_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dil_append_only ON public.driver_insurance_ledger;
CREATE TRIGGER dil_append_only BEFORE UPDATE OR DELETE ON public.driver_insurance_ledger
  FOR EACH ROW EXECUTE FUNCTION public._dinsurance_append_only();
DROP TRIGGER IF EXISTS dil_no_truncate ON public.driver_insurance_ledger;
CREATE TRIGGER dil_no_truncate BEFORE TRUNCATE ON public.driver_insurance_ledger
  FOR EACH STATEMENT EXECUTE FUNCTION public._dinsurance_append_only();

-- The three numbers: available = balance - reserved.
CREATE OR REPLACE FUNCTION public._driver_insurance_available(p_driver uuid,
  OUT o_balance numeric, OUT o_reserved numeric, OUT o_available numeric)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  SELECT balance, reserved INTO o_balance, o_reserved
    FROM public.driver_insurance_accounts WHERE driver_id = p_driver;
  o_balance := COALESCE(o_balance, 0);
  o_reserved := COALESCE(o_reserved, 0);
  o_available := o_balance - o_reserved;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_available(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_insurance_status(p_driver uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_b numeric; v_r numeric; v_a numeric; v_min numeric;
BEGIN
  SELECT o_balance, o_reserved, o_available INTO v_b, v_r, v_a FROM public._driver_insurance_available(p_driver);
  SELECT captain_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  RETURN jsonb_build_object('ok', true, 'driver_id', p_driver, 'balance', v_b,
    'reserved', v_r, 'available', v_a, 'minimum', COALESCE(v_min, 500),
    'enabled', public._insurance_enabled(),
    'withdrawal_suspended', public._driver_insurance_withdrawal_suspended(p_driver));
END;
$function$;

-- Strict reserve: all-or-nothing. Returns false when available < amount.
CREATE OR REPLACE FUNCTION public._driver_insurance_reserve(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_id uuid; r public.driver_insurance_reservations%ROWTYPE;
BEGIN
  IF p_amount IS NULL OR p_amount < 0 THEN RETURN false; END IF;
  IF p_amount = 0 THEN RETURN true; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  IF a.balance - a.reserved < p_amount THEN RETURN false; END IF;
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (p_driver, p_order, round(p_amount, 2), 'held')
  ON CONFLICT (order_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    -- The order already carries a reservation row. Two cases, and they are not
    -- the same thing:
    --   * held for THIS captain  - a replay; reserve nothing, report held.
    --   * anything else          - a REASSIGN. The previous captain's hold was
    --     released (status 'released'), the row stays because order_id is
    --     UNIQUE and is then taken over below, and
    --     the new captain was covered for nothing: the released row blocked the
    --     insert and the guard above returned false. Take the row over instead.
    SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order FOR UPDATE;
    IF FOUND AND r.driver_id = p_driver AND r.status = 'held' THEN RETURN true; END IF;
    IF FOUND THEN
      UPDATE public.driver_insurance_reservations
         SET driver_id = p_driver, amount = round(p_amount, 2), status = 'held',
             released_at = NULL, consumed_at = NULL
       WHERE order_id = p_order;
    END IF;
  END IF;
  -- reserved moves only by the amount of a held row, so it can never exceed
  -- what the held rows actually hold - unless something writes reserved
  -- directly. Nothing in production does. A test that resets reserved while
  -- rows stay held is the one way to break that invariant, and it is how three
  -- fixture sections came to assert against money that was not there.
  UPDATE public.driver_insurance_accounts SET reserved = reserved + round(p_amount, 2), updated_at = now()
   WHERE driver_id = p_driver;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'reserve', p_order, round(p_amount, 2), a.balance, a.reserved + round(p_amount, 2), 'order acceptance')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_reserve(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- Capped reserve (under-insured assignment, §4m/§4q): reserves at most the
-- available insurance; the uncovered part is never reserved (merchant's risk).
-- Returns the amount actually reserved (0..p_amount).
CREATE OR REPLACE FUNCTION public._driver_insurance_reserve_capped(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_cap numeric; v_id uuid;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  v_cap := LEAST(round(p_amount, 2), GREATEST(a.balance - a.reserved, 0));
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (p_driver, p_order, v_cap, 'held')
  ON CONFLICT (order_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT amount INTO v_cap FROM public.driver_insurance_reservations
     WHERE order_id = p_order AND driver_id = p_driver AND status = 'held';
    RETURN COALESCE(v_cap, 0);
  END IF;
  IF v_cap > 0 THEN
    UPDATE public.driver_insurance_accounts SET reserved = reserved + v_cap, updated_at = now()
     WHERE driver_id = p_driver;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (p_driver, 'reserve', p_order, v_cap, a.balance, a.reserved + v_cap, 'order acceptance (capped at available insurance)')
    ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  END IF;
  RETURN v_cap;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_reserve_capped(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- Idempotent release (auto-recharge, §4n): a second release is a no-op.
CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  UPDATE public.driver_insurance_reservations SET status = 'released', released_at = now()
   WHERE order_id = p_order;
  UPDATE public.driver_insurance_accounts SET reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
   WHERE driver_id = p_driver;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Consume: guarantee payout path (§4o/§4n). Debits the balance AND consumes
-- the reservation. Only if balance >= amount (guaranteed by §4l's hard rule
-- for reserved orders; callers cap + flag when it is not).
CREATE OR REPLACE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_take numeric; v_free numeric; v_want numeric; v_uid uuid;
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  -- The reservation for THIS order is read before the take is computed: the
  -- money it holds is this order's own and may be spent on this order.
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  -- FREE COVER, and the reason this guard exists: the balance is not all
  -- spendable. Everything reserved for OTHER open orders is promised to those
  -- orders, and driver_insurance_accounts enforces CHECK (reserved <= balance).
  -- The old body took LEAST(p_amount, a.balance) and updated balance alone in
  -- the no-reservation branch, so a captain holding cover for other orders got
  -- a 23514 out of a live money RPC - a 500 on his screen - and, in the held
  -- branch, could still push reserved above balance. Taking at most the free
  -- cover makes both branches safe by arithmetic, not by luck:
  --   held:  new balance B-t, new reserved R-r, and t <= B-(R-r) so R-r <= B-t
  --   else:  new balance B-t, new reserved R,   and t <= B-R     so R   <= B-t
  v_free := a.balance - GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0);
  v_want := round(p_amount, 2);
  v_take := LEAST(v_want, GREATEST(v_free, 0));
  -- Nothing free is a real state, not an error: the captain's cover is fully
  -- committed to other orders. He is told, in his own language, what was not
  -- covered and who carries it, and the callers' excess arithmetic follows the
  -- returned 0. A refusal he can read, never a constraint violation.
  IF v_take <= 0 THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
    IF v_uid IS NOT NULL THEN
      -- Idempotent per order through the table's own once-only mechanism: the
      -- deterministic idempotency_key below plus ON CONFLICT DO NOTHING, so the
      -- DATABASE enforces it and a replayed consume writes one notice whatever
      -- the isolation level. It is a transactional row, so it rolls back with
      -- the money it describes and cannot announce a charge that failed.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك مش مغطي المبلغ',
              'تأمينك محجوز لطلبات تانية، فمقدرش يغطي ' || trim(to_char(v_want, 'FM999990.##')) ||
              ' جنيه على الطلب ' || left(p_order::text, 8) || '. المبلغ ده على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', 0),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
    RETURN 0;
  END IF;
  IF FOUND AND r.status = 'held' THEN
    UPDATE public.driver_insurance_reservations SET status = 'consumed', consumed_at = now() WHERE order_id = p_order;
    -- LESSON-032: the reservation is DONE at consume time (every consume
    -- call site settles the obligation right after), so free the FULL
    -- reservation. Freeing only v_take strands the remainder forever,
    -- because _driver_insurance_release refuses non-'held' rows.
    UPDATE public.driver_insurance_accounts
       SET balance = balance - v_take, reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
     WHERE driver_id = p_driver;
  ELSE
    UPDATE public.driver_insurance_accounts SET balance = balance - v_take, updated_at = now() WHERE driver_id = p_driver;
  END IF;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'guarantee_payout', p_order, -v_take, a.balance - v_take,
          GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0),
          'guarantee payout to merchant')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- Partial cover is as visible to him as none: he is told the part his cover
  -- did not reach, because the merchant will raise it with him.
  IF v_take < v_want THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
    IF v_uid IS NOT NULL THEN
      -- Same key as the zero-cover notice: one row per order, enforced by the
      -- unique index, silent on a replay.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك غطى جزء من المبلغ',
              'تأمينك غطى ' || trim(to_char(v_take, 'FM999990.##')) || ' من ' ||
              trim(to_char(v_want, 'FM999990.##')) || ' جنيه على الطلب ' || left(p_order::text, 8) ||
              '. الباقي على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', v_take),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  END IF;
  RETURN v_take;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_consume(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- Top-up request: transfer to the platform's InstaPay/Vodafone Cash number
-- (01065872071) + proof screenshot; the OWNER adds the deposit (§4p).
-- A lone sub-minimum deposit from zero is rejected; incremental top-ups that
-- reach the minimum are accepted (ASSUMPTION, see ASSUMPTIONS.md).
CREATE OR REPLACE FUNCTION public.driver_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT captain_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 500);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id = v_d;
  IF COALESCE(v_bal, 0) + round(p_amount, 2) < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id = v_d AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.driver_insurance_topups (driver_id, amount, reference, proof_path, requested_by)
  VALUES (v_d, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن فلوس تأمين من كابتن', 'كابتن طلب شحن فلوس التأمين ' || round(p_amount, 2)::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_review_driver_insurance_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.driver_insurance_topups%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE; v_user uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.driver_insurance_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = t.driver_id;
  IF v_user = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.driver_insurance_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    -- Same-day re-deposit (§4n): the balance is the SUM of all approved
    -- top-ups — a new deposit NEVER overwrites the previous one (no 'drop').
    INSERT INTO public.driver_insurance_accounts (driver_id, balance) VALUES (t.driver_id, 0)
    ON CONFLICT (driver_id) DO NOTHING;
    SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = t.driver_id FOR UPDATE;
    UPDATE public.driver_insurance_accounts SET balance = balance + t.amount, updated_at = now() WHERE driver_id = t.driver_id;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason, actor_id)
    VALUES (t.driver_id, 'topup', NULL, t.amount, a.balance + t.amount, a.reserved, 'insurance topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_user, CASE WHEN p_approve THEN 'تم شحن فلوس التأمين' ELSE 'تم رفض طلب شحن التأمين' END,
          CASE WHEN p_approve THEN 'تم شحن فلوس التأمين — ' || t.amount::text || ' جنيه — تقدر تبدأ شغل.' ELSE 'طلب شحن التأمين اترفض.' END,
          'insurance_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Payout leg for the settlement request (§4p/ASSUMPTION A4): the withdrawal
-- row is created at settlement-request approval (status 'pending'); this RPC
-- is the payout step — on approval the balance decreases, the ledger gets
-- 'withdraw', status becomes 'paid' when the money is sent to
-- payout_account_number. Only the FREE (available) insurance can be withdrawn.
CREATE OR REPLACE FUNCTION public.admin_review_driver_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.driver_insurance_withdrawals%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE; v_user uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): the grant must cover the region of the ACCOUNT
  -- THE MONEY LEAVES (the captain's), not a NULL region that accepts any grant
  -- row. An unresolvable region refuses loudly; it never falls back to NULL.
  IF public._749_driver_withdrawal_region(p_withdrawal_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the withdrawal''s captain region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_driver_withdrawal_region(p_withdrawal_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO w FROM public.driver_insurance_withdrawals WHERE id = p_withdrawal_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF w.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = w.driver_id;
  IF p_approve THEN
    SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = w.driver_id FOR UPDATE;
    IF a.balance - a.reserved < w.amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_RESERVED',
        'available', a.balance - a.reserved, 'requested', w.amount);
    END IF;
    v_grace := public._resolve_grace_hours('driver', w.driver_id, public._driver_region(w.driver_id));
    UPDATE public.driver_insurance_accounts SET balance = balance - w.amount, updated_at = now() WHERE driver_id = w.driver_id;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason, actor_id)
    VALUES (w.driver_id, 'withdraw', NULL, -w.amount, a.balance - w.amount, a.reserved, 'insurance settlement payout', auth.uid());
    UPDATE public.driver_insurance_withdrawals SET status = 'paid', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300), paid_at = now(),
      recharge_grace_ends_at = now() + make_interval(hours => v_grace)
     WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم تحويل فلوس التأمين', 'اتحول ' || w.amount::text || ' جنيه على الرقم اللي بعتّه. قدامك ' || v_grace::text || ' ساعة تشحن تاني وإلا الحساب هيبقى أوفلاين.',
            'insurance_settlement_paid', jsonb_build_object('withdrawal_id', w.id, 'grace_hours', v_grace), 'high', true);
  ELSE
    UPDATE public.driver_insurance_withdrawals SET status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300) WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم رفض تحويل فلوس التأمين', 'تحويل فلوس التأمين اترفض.', 'insurance_settlement_paid',
            jsonb_build_object('withdrawal_id', w.id, 'approved', false), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── §4e (tips): separate ledger, NO commission, ever ───────────────────────
CREATE TABLE IF NOT EXISTS public.driver_tips_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  driver_id uuid NOT NULL,
  order_id uuid,
  source text NOT NULL CHECK (source IN ('customer', 'merchant')),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS driver_tips_ledger_driver_idx
  ON public.driver_tips_ledger (driver_id, created_at DESC);
-- 749 fix round: one tip per (order, source). Without this a caller can
-- repeat the same tip on the same order and inflate the captain's balance.
CREATE UNIQUE INDEX IF NOT EXISTS driver_tips_ledger_one_per_source_uidx
  ON public.driver_tips_ledger (order_id, source)
  WHERE order_id IS NOT NULL;
REVOKE ALL ON TABLE public.driver_tips_ledger FROM PUBLIC, anon, authenticated;
ALTER TABLE public.driver_tips_ledger ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS driver_tips_read_own ON public.driver_tips_ledger;
CREATE POLICY driver_tips_read_own ON public.driver_tips_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

-- A tip is never deducted from, and never added to, the remittance amount;
-- it never touches the commission account, the insurance account, or the
-- goods obligation. There is no 'commission' kind in this ledger by design.
CREATE OR REPLACE FUNCTION public.driver_record_tip(p_order_id uuid, p_amount numeric, p_source text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_bal numeric; v_cust uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_source NOT IN ('customer', 'merchant') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_SOURCE');
  END IF;
  -- The caller is the customer (p_source='customer') or the merchant
  -- (p_source='merchant'); the captain is resolved from the order.
  IF p_order_id IS NOT NULL THEN
    SELECT driver_id, user_id INTO v_d, v_cust FROM public.orders WHERE id = p_order_id;
    IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
    IF p_source = 'customer' THEN
      -- 749 fix round: the payer must be the order's customer. orders.user_id
      -- is the customer column (000_baseline orders DDL). The old body did
      -- nothing here, so any signed-in user could tip any order.
      IF v_cust IS DISTINCT FROM auth.uid() THEN
        RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
      END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = (SELECT merchant_id FROM public.orders WHERE id = p_order_id) AND m.owner_user_id = auth.uid()) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- Shop-to-captain tip with no order: the caller must be a merchant; the
    -- captain is the merchant's currently assigned driver — not resolvable
    -- here, so a shop tip always carries an order. Rejected without one.
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_REQUIRED');
  END IF;
  -- 749 fix round: one tip per (order, source). The unique index is the race
  -- guard; this pre-check (and the catch below) return a clean code instead of
  -- a raw 23505, so a double tap on the tip button is not an error screen.
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger
              WHERE order_id = p_order_id AND source = p_source) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO v_bal FROM public.driver_tips_ledger WHERE driver_id = v_d;
  BEGIN
    INSERT INTO public.driver_tips_ledger (driver_id, order_id, source, amount, balance_after, reason, actor_id)
    VALUES (v_d, p_order_id, p_source, round(p_amount, 2), v_bal + round(p_amount, 2), 'tip — no commission, ever', auth.uid());
  EXCEPTION WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END;
  RETURN jsonb_build_object('ok', true, 'driver_id', v_d, 'tips_balance', v_bal + round(p_amount, 2));
END;
$function$;

-- ── §4a: the extension is the MERCHANT's to grant, one request per day ─────
-- Owner rule (Dec 2-3): the shop can extend the captain's remittance window by
-- agreement, in one-hour steps. The captain may ASK once per Cairo day and the
-- request alone moves nothing. Before this, the captain added 30 minutes to his
-- own due_at and the merchant was told afterwards: the party holding the cash
-- gave himself more time, and 30 was our number, not the owner's.
CREATE TABLE IF NOT EXISTS public.driver_remittance_extensions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  obligation_id uuid NOT NULL REFERENCES public.driver_obligations(id),
  requested_at timestamptz NOT NULL DEFAULT now(),
  granted_at timestamptz,
  new_due_at timestamptz
);
-- An environment that took the earlier shape has granted_at/new_due_at NOT
-- NULL; relax them so a request can be recorded before anyone grants it.
ALTER TABLE public.driver_remittance_extensions
  ADD COLUMN IF NOT EXISTS requested_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.driver_remittance_extensions ALTER COLUMN granted_at DROP NOT NULL;
ALTER TABLE public.driver_remittance_extensions ALTER COLUMN new_due_at DROP NOT NULL;
-- NOTE: the day is the Africa/Cairo calendar day (same convention as the
-- settlement-request requested_time derivation, §4u). DATE(granted_at) must
-- NOT be used here: DATE(timestamptz) is STABLE (session-timezone
-- dependent), and index expressions must be IMMUTABLE (42P17).
DROP INDEX IF EXISTS driver_remittance_extensions_one_per_day_uidx;
CREATE UNIQUE INDEX IF NOT EXISTS driver_remittance_extensions_one_request_per_day_uidx
  ON public.driver_remittance_extensions (driver_id, ((requested_at AT TIME ZONE 'Africa/Cairo')::date));
CREATE INDEX IF NOT EXISTS driver_remittance_extensions_obligation_idx
  ON public.driver_remittance_extensions (obligation_id);
REVOKE ALL ON TABLE public.driver_remittance_extensions FROM PUBLIC, anon, authenticated;
ALTER TABLE public.driver_remittance_extensions ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.driver_request_remittance_extension(p_obligation_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE; v_d uuid; v_m_user uuid; v_proposed timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.due_at <= now() THEN RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OVERDUE'); END IF;
  IF EXISTS (SELECT 1 FROM public.driver_remittance_extensions
              WHERE driver_id = v_d
                AND (requested_at AT TIME ZONE 'Africa/Cairo')::date = (now() AT TIME ZONE 'Africa/Cairo')::date) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'EXTENSION_ALREADY_REQUESTED_TODAY');
  END IF;
  -- The request moves NOTHING. due_at changes only when the merchant grants.
  v_proposed := ob.due_at + interval '1 hour';
  INSERT INTO public.driver_remittance_extensions (driver_id, obligation_id, requested_at)
  VALUES (v_d, p_obligation_id, now());
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = ob.merchant_id;
  IF v_m_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_m_user, 'الكابتن طلب تمديد المهلة ساعة',
            'الكابتن طلب تمديد المهلة ساعة — الميعاد الحالي ' || to_char(ob.due_at AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI'),
            'remittance_extension_request',
            jsonb_build_object('obligation_id', p_obligation_id, 'current_due_at', ob.due_at, 'proposed_due_at', v_proposed),
            'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'requested', true, 'due_at', ob.due_at, 'proposed_due_at', v_proposed);
END;
$function$;

-- The merchant's answer. One hour per grant, only against a pending request,
-- only while the obligation is open and not yet overdue.
CREATE OR REPLACE FUNCTION public.merchant_grant_remittance_extension(p_obligation_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE; v_m uuid; v_req public.driver_remittance_extensions%ROWTYPE;
        v_new timestamptz; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.merchant_id IS DISTINCT FROM v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT * INTO v_req FROM public.driver_remittance_extensions
   WHERE obligation_id = p_obligation_id AND granted_at IS NULL
   ORDER BY requested_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_PENDING_REQUEST'); END IF;
  IF ob.due_at <= now() THEN RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OVERDUE'); END IF;
  v_new := ob.due_at + interval '1 hour';
  UPDATE public.driver_obligations SET due_at = v_new, updated_at = now() WHERE id = p_obligation_id;
  UPDATE public.driver_remittance_extensions SET granted_at = now(), new_due_at = v_new WHERE id = v_req.id;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  IF v_d_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_d_user, 'المحل وافق على التمديد',
            'المحل مدّد المهلة ساعة — الميعاد الجديد ' || to_char(v_new AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI'),
            'remittance_extension_granted',
            jsonb_build_object('obligation_id', p_obligation_id, 'new_due_at', v_new), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'new_due_at', v_new);
END;
$function$;

-- ── §4b/§4i: settlement bookkeeping columns on driver_obligations ──────────
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS settled_amount numeric CHECK (settled_amount IS NULL OR settled_amount >= 0),
  ADD COLUMN IF NOT EXISTS shortfall numeric CHECK (shortfall IS NULL OR shortfall >= 0),
  ADD COLUMN IF NOT EXISTS actual_amount numeric CHECK (actual_amount IS NULL OR actual_amount >= 0),
  ADD COLUMN IF NOT EXISTS cash_topup_amount numeric CHECK (cash_topup_amount IS NULL OR cash_topup_amount >= 0);

-- ── Shared settlement helpers (used by the QR scan, stop remittance, and ───
--    the guarantee payout — one debit/credit path, three triggers) ───────────
-- The one settle primitive every path uses, and therefore the one place that
-- can guarantee the commission is charged once.
--
-- Why here and not in the callers (design note 2026-12-05, not an owner decision): the
-- charge used to hang on captain_confirm_remittance_qr, which needs a merchant
-- remittance token, and the driver app has no scanner - a real handover is the
-- captain's "سلّمت الكاش للمحل" and the shop's "استلمت", both confirm_handoff
-- (533), which settles nothing. So on the path the product actually takes, the
-- 7% was never charged at all. Hanging the post on the primitive instead means
-- the charge follows settlement wherever it happens: the QR scan, merchant
-- stop-remittance, admin settle-from-insurance, and 833's confirm_handoff
-- extension, which calls this function and so inherits the charge without
-- having to remember it.
--
-- It cannot double-charge: _749_post_remittance_commissions is idempotent per
-- (order, kind) on driver_commission_ledger's unique index, so the explicit
-- calls that remain in the three callers become no-ops on the second attempt.
CREATE OR REPLACE FUNCTION public._749_settle_obligation(p_obligation_id uuid, p_settled_via text,
  p_actual_amount numeric, p_settled_amount numeric, p_shortfall numeric, p_cash_topup numeric)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE;
BEGIN
  UPDATE public.driver_obligations SET status = 'settled', settled_at = now(),
    settled_via = p_settled_via, actual_amount = p_actual_amount,
    settled_amount = p_settled_amount, shortfall = p_shortfall, cash_topup_amount = p_cash_topup,
    updated_at = now()
   WHERE id = p_obligation_id AND status = 'open'
  RETURNING * INTO ob;
  -- Only a row that actually transitioned, and only the goods leg: the sale
  -- completed, so both commissions post on the settled goods total.
  IF FOUND AND ob.kind = 'goods' AND ob.order_id IS NOT NULL THEN
    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._749_settle_obligation(uuid, text, numeric, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated;

-- Both commissions post on the settled GOODS total (the sale happened):
-- captain at the resolved driver rate, merchant at the resolved merchant
-- rate (5% leg removed by 749, §4f). The merchant leg ALWAYS posts
-- DIRECTLY here, for every order — cash or direct (owner model, voice
-- 12:19 EET 2026-12-05: cash is never touched by the platform; the
-- deduction comes from the pre-charged wallets at the QR scan). There is
-- NO dependence on the direct-payments row or on _direct_commission_post:
-- the row, when present, is only confirmed (state machine), and
-- _direct_commission_post is never called from 749 — its live
-- preconditions (order 'delivered' AND row state 'confirmed', 616)
-- silently skip the merchant 3% otherwise (the exact silent-skip class
-- of A25/LESSON-030/039). Both legs are idempotent per (order, kind).
CREATE OR REPLACE FUNCTION public._749_post_remittance_commissions(p_driver uuid, p_merchant uuid, p_order uuid, p_goods_total numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
BEGIN
  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));
  -- Owner decision 2026-12-05: the captain's commission base is the DELIVERY FEE,
  -- the same base _record_delivery_earnings uses for the 'order_driver' row. One
  -- base, both places. The goods total is the merchant's base, not the captain's.
  SELECT COALESCE(o.delivery_fee, 0) INTO v_base FROM public.orders o WHERE o.id = p_order;
  v_base := COALESCE(v_base, 0);
  v_dc := round(v_base * v_dr / 100, 2);
  IF v_dc > 0 THEN
    PERFORM public._dwallet_post(p_driver, 'commission', -v_dc, p_order, 'remittance QR scan', NULL);
  END IF;
  -- NOTE (owner decision 2026-12-05 14:40:58): the captain's platform_commissions
  -- 'order_driver' row is written at delivery by _record_delivery_earnings (595),
  -- on the delivery fee. The scan debit above now uses that same base, so the
  -- charge and the recorded row agree. It is still not written twice: the row
  -- belongs to delivery, the debit to the scan.
  -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM4MjU2MjUyOTBDQUI4NDc1Q0Q5NDdGN0ZGNDRBRDAA
  -- The direct-payments row, when it exists, is only confirmed (state
  -- machine) — it never gates the money (owner model 2026-12-05 12:19:44).
  -- The confirm is narrowed to the states that mean a payment is real or in
  -- flight. Before this, the WHERE was `state <> 'confirmed'`, which also flipped
  -- cancelled, disputed, closed_unpaid and awaiting_quote rows to confirmed — and
  -- the direct_commission_after_payment trigger (533) charges the merchant
  -- commission on every transition into 'confirmed', so a cancelled direct
  -- payment was billed. confirmed_at was never set either, so a confirmed row
  -- carried no time. §4c asserts awaiting_payment -> confirmed at the scan and
  -- that behaviour is kept.
  UPDATE public.order_direct_payments
     SET state = 'confirmed',
         confirmed_at = COALESCE(confirmed_at, now()),
         updated_at = now()
   WHERE order_id = p_order
     AND state IN ('awaiting_payment', 'paid_marked');
  -- Merchant leg: ALWAYS direct, every order (round 26 restructure,
  -- owner 2026-12-05 12:19:44 — zero dependence on the direct-payments
  -- row or on _direct_commission_post's preconditions). _mwallet_post is
  -- idempotent per (order, kind) (533), so a double call cannot
  -- double-deduct.
  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);
  -- Decision of 2026-12-05 22:25 by main: the merchant wallet may go negative
  -- when the commission is taken at QR withdrawal. The shortfall is a recorded
  -- debt against the next top-up and must be visible in the merchant's wallet;
  -- it is never absorbed silently. A negative balance may not block a
  -- settlement the shop itself confirmed - a captain stuck holding a debt for a
  -- shop that did confirm is the failure this whole block exists to end.
  -- The merchant hears the exact amount in the same breath as the settlement,
  -- and only when the post actually created the ledger row, so a replay sends
  -- no second notice.
  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);
  IF v_mw IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT m.owner_user_id, 'خصم عمولة المنصة',
           'تم خصم ' || trim(to_char(v_mc, 'FM999990.##')) || ' جنيه عمولة المنصة على الطلب ' ||
             left(p_order::text, 8) || '. رصيد محفظتك: ' || trim(to_char(v_mw, 'FM999990.##')) || ' جنيه.',
           'merchant_commission',
           jsonb_build_object('order_id', p_order, 'amount', v_mc, 'balance', v_mw),
           'normal', true
      FROM public.merchants m
     WHERE m.id = p_merchant AND m.owner_user_id IS NOT NULL;
  END IF;
  -- The delivery-time row for this order already exists with status 'computed'
  -- on the same unique key, so INSERT ... ON CONFLICT DO NOTHING below left it
  -- computed forever: no function ever settles a merchant row, so the merchant's
  -- summary reported money he had actually paid as still pending. Settle the row
  -- we find. The amounts are left exactly as the delivery-time writer computed
  -- them (and, after 800, as the coupon-aware base priced them); only the state
  -- and the time move. The INSERT below still covers an order that has no
  -- delivery-time row at all.
  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES ((SELECT owner_user_id FROM public.merchants WHERE id = p_merchant),
          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())
  ON CONFLICT (reference_type, reference_id) DO NOTHING;
  RETURN jsonb_build_object('ok', true, 'driver_rate', v_dr, 'driver_commission', v_dc,
    'merchant_rate', v_mr, 'merchant_commission', v_mc);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_post_remittance_commissions(uuid, uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- ── §4c: remittance tokens (one row per QR shown; single-use, 10 min) ──────
CREATE TABLE IF NOT EXISTS public.merchant_remittance_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  token text NOT NULL UNIQUE,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_remittance_tokens_merchant_idx
  ON public.merchant_remittance_tokens (merchant_id, created_at DESC);
REVOKE ALL ON TABLE public.merchant_remittance_tokens FROM PUBLIC, anon, authenticated;
ALTER TABLE public.merchant_remittance_tokens ENABLE ROW LEVEL SECURITY;

-- The merchant counts the cash first (§4h) and enters the ACTUAL amount
-- that arrived (v9). The token carries that actual amount — never the
-- expected amount on the captain's screen. Validated > 0 and <= the open
-- obligations total for this merchant (the per-captain check re-runs at scan).
CREATE OR REPLACE FUNCTION public.merchant_create_remittance_token(p_actual_amount numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_open numeric; v_tok text;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_actual_amount IS NULL OR p_actual_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO v_open FROM public.driver_obligations
   WHERE merchant_id = v_m AND kind = 'goods' AND status = 'open';
  IF v_open <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_OBLIGATIONS'); END IF;
  IF round(p_actual_amount, 2) > v_open THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH', 'open_total', v_open);
  END IF;
  v_tok := encode(extensions.gen_random_bytes(18), 'hex');
  INSERT INTO public.merchant_remittance_tokens (merchant_id, token, amount, expires_at, created_by)
  VALUES (v_m, v_tok, round(p_actual_amount, 2), now() + interval '10 minutes', auth.uid());
  RETURN jsonb_build_object('ok', true, 'token', v_tok, 'amount', round(p_actual_amount, 2),
    'expires_at', now() + interval '10 minutes');
END;
$function$;

-- The heart of the fix (§4c/§4n): one transaction settles the obligations
-- up to the token's ACTUAL amount, posts both commissions, releases the
-- insurance reservations (auto-recharge), and confirms the handoffs.
-- Shortfall (token amount < open total) is settled from the captain's
-- insurance wallet-to-wallet (stop-remittance path (a), §4n) — the captain
-- agreed to scan the QR for the actual amount.
CREATE OR REPLACE FUNCTION public.captain_confirm_remittance_qr(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  tok public.merchant_remittance_tokens%ROWTYPE;
  v_d uuid; v_m uuid; v_m_user uuid; v_d_user uuid;
  v_total numeric := 0; v_cash_left numeric; v_settled numeric := 0;
  v_short_total numeric := 0; v_consumed_total numeric := 0; v_excess_total numeric := 0;
  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ins jsonb; v_ins_off boolean;
  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  -- 749 (round 26, LESSON-040): the toggle state at scan time — when OFF
  -- there is no warning path (driver_accept_batch short-circuits), so the
  -- shortfall texts must not claim the merchant accepted after warnings.
  v_ins_off := NOT public._insurance_enabled();
  IF p_token IS NULL OR btrim(p_token) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  SELECT * INTO tok FROM public.merchant_remittance_tokens WHERE token = btrim(p_token) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  -- Idempotent: a second scan of the same token is a no-op.
  IF tok.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'amount', tok.amount, 'merchant_id', tok.merchant_id);
  END IF;
  IF tok.expires_at < now() THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_EXPIRED'); END IF;
  v_m := tok.merchant_id;
  SELECT COALESCE(sum(amount), 0) INTO v_total FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open';
  IF v_total <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_OBLIGATIONS'); END IF;
  IF tok.amount > v_total THEN RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH', 'open_total', v_total); END IF;

  UPDATE public.merchant_remittance_tokens SET used_at = now() WHERE id = tok.id;
  v_cash_left := tok.amount;

  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE LOOP
    v_cash := LEAST(v_cash_left, ob.amount);
    v_short := ob.amount - v_cash;
    v_cash_left := v_cash_left - v_cash;
    v_settled := v_settled + ob.amount;
    IF v_short = 0 THEN
      PERFORM public._749_settle_obligation(ob.id, 'merchant_qr_scan', v_cash, ob.amount, 0, 0);
    ELSE
      -- Stop-remittance path (a): the shortfall moves from the captain's
      -- insurance directly to the merchant's wallet, CAPPED at the captain's
      -- available insurance (RESOLVED 01:21 EET — the excess is the
      -- merchant's loss; the platform bears nothing; admin notified of the
      -- dispute, but the merchant is NOT credited the excess).
      v_consumed := public._driver_insurance_consume(v_d, ob.order_id, v_short);
      v_excess := v_short - v_consumed;
      v_consumed_total := v_consumed_total + v_consumed;
      v_short_total := v_short_total + v_short;
      v_excess_total := v_excess_total + v_excess;
      PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
        'stop remittance shortfall — QR scan', NULL);
      IF v_excess > 0 THEN
        INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
        SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
               COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
               'merchant bore the excess: accepted the under-insured captain for this batch', NULL
         WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                            WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        SELECT u.id, 'نقص تأمين — حالة نزاع', CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,
               'insurance_shortfall_dispute', jsonb_build_object('driver_id', v_d, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
          FROM public.users u WHERE u.role = 'owner';
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);
    END IF;
    -- Auto-recharge (§4n): the reservation releases, capacity comes back.
    IF ob.order_id IS NOT NULL THEN
      PERFORM public._driver_insurance_release(v_d, ob.order_id);
      UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
        driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
       WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
      -- Merchant receipt confirmation → the merchant's 3% posts (§4c/§4e).
      -- Q2 (owner 2026-12-05 12:19:44,
      -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNDQ0U1QkZFMEIwMUVCRTJBQkY4QjI5N0Y3QkQwQjAA):
      -- the notification below must claim the deduction ONLY if it actually
      -- posted — read the returned merchant_commission, never assume it.
      v_comm := public._749_post_remittance_commissions(v_d, v_m, ob.order_id, ob.amount);
      v_mc_total := v_mc_total + COALESCE((v_comm->>'merchant_commission')::numeric, 0);
      v_dc_total := v_dc_total + COALESCE((v_comm->>'driver_commission')::numeric, 0);
    END IF;
  END LOOP;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'استلمت فلوسك من الكابتن',
          'استلمت ' || (tok.amount + v_consumed_total)::text || ' جنيه من الكابتن' ||
          CASE WHEN v_mc_total > 0 THEN ' — تم خصم عمولة ' || round(v_mc_total, 2)::text || ' جنيه.' ELSE ' — لم يتم خصم عمولة.' END ||
          CASE WHEN v_excess_total > 0 THEN CASE WHEN v_ins_off THEN ' النقص (' || v_excess_total::text || ' جنيه) عليك — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' END ELSE '' END,
          'remittance_received', jsonb_build_object('driver_id', v_d, 'settled_total', v_settled, 'merchant_borne_excess', v_excess_total), true);
  -- The captain's 7% claim stays unconditional (Q2): the driver leg posts
  -- unconditionally at the top of _749_post_remittance_commissions for
  -- every settled obligation (ob.amount > 0, so the skipped path cannot
  -- occur here) — the claim is always true, unlike the merchant leg.
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'سلّمت الفلوس للتاجر',
          'سلّمت الفلوس للتاجر — تم خصم عمولة ' || round(v_dc_total, 2)::text || ' جنيه — محفظة التأمين اتشحنت تاني.',
          'remittance_delivered', jsonb_build_object('merchant_id', v_m, 'settled_total', v_settled), true);
  SELECT jsonb_build_object('ok', true, 'settled_total', v_settled,
    'cash_received', tok.amount, 'shortfall_from_insurance', v_short_total,
    'merchant_borne_excess', v_excess_total,
    'insurance', jsonb_build_object('balance', (SELECT o_balance FROM public._driver_insurance_available(v_d)),
      'reserved', (SELECT o_reserved FROM public._driver_insurance_available(v_d)),
      'available', (SELECT o_available FROM public._driver_insurance_available(v_d)))) INTO v_ins;
  RETURN v_ins;
END;
$function$;

-- ── §4n/§4o: stop remittance — merchant-triggered, immediate ──────────────
-- p_mode 'insurance' (path (a)): shortfall from the captain's insurance to
-- the merchant's wallet. p_mode 'cash' (path (b)): the captain paid the
-- shortfall from his own pocket in cash — NO insurance deduction, NO platform
-- wallet credit; the merchant already has the full cash in hand.
CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric;
  v_consumed numeric; v_excess numeric; v_d_user uuid; v_m_user uuid;
  v_order_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_mode NOT IN ('insurance', 'cash') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MODE'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  IF p_actual_amount IS NULL OR p_actual_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  -- The order row, then the obligation (round 27). admin_settle_customer_refusal
  -- takes the orders row first and the captain's account after it, and 904's
  -- scan takes the orders rows of its set before the account as well; a settle
  -- that locked the obligation first and asked for the order afterwards would
  -- hold one row the other path locks second and wait for the row it locks
  -- first - one pair of rows in two orders, which is a deadlock, not a wait.
  --
  -- The order id is read unlocked because the obligation lock has to come after
  -- the order lock, and the row that names the order is the row this call is
  -- about. It cannot move under the read: an obligation's order_id is set at
  -- insert and never updated.
  SELECT o.order_id INTO v_order_id FROM public.driver_obligations o WHERE o.id = p_obligation_id;
  IF v_order_id IS NOT NULL THEN
    PERFORM 1 FROM public.orders WHERE id = v_order_id FOR UPDATE;
  END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.merchant_id <> v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.kind <> 'goods' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND'); END IF;
  IF round(p_actual_amount, 2) > ob.amount THEN RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH'); END IF;
  IF round(p_actual_amount, 2) = ob.amount THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'code', 'NO_SHORTFALL');
  END IF;
  v_short := ob.amount - round(p_actual_amount, 2);

  IF p_mode = 'insurance' THEN
    -- 749 (round 26, LESSON-040): the toggle is a kill-switch — the
    -- insurance path is a guarantee payout (§4v), unavailable while OFF.
    -- The merchant picks 'cash' instead. Cash mode is NEVER blocked.
    IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
    v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, v_short);
    v_excess := v_short - v_consumed;
    PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
      'stop remittance — ' || public._749_clean_text(p_reason), auth.uid());
    IF v_excess > 0 THEN
      -- RESOLVED 01:21 EET: the merchant's credit is CAPPED at the captain's
      -- available insurance; the excess is the MERCHANT's loss (he accepted
      -- the under-insured captain after BOTH notifications — warning +
      -- floating, §4q). The platform bears NOTHING. The excess is recorded
      -- as an informational ledger row (balance unchanged) + admin notified.
      INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
      SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
             COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
             'merchant bore the excess: accepted the under-insured captain for this batch', auth.uid()
       WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                          WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT u.id, 'نقص تأمين — حالة نزاع', 'وقف توريد: التأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',
             'insurance_shortfall_dispute', jsonb_build_object('driver_id', ob.driver_id, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
        FROM public.users u WHERE u.role = 'owner';
    END IF;
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0);
  ELSE
    -- Path (b): settled in full in cash — no insurance deduction, no credit.
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short);
  END IF;

  IF ob.order_id IS NOT NULL THEN
    PERFORM public._driver_insurance_release(ob.driver_id, ob.order_id);
    UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
      driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
     WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    PERFORM public._749_post_remittance_commissions(ob.driver_id, v_m, ob.order_id, ob.amount);
  END IF;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;
  IF p_mode = 'insurance' THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_m_user, 'تم تسوية النقص', 'تم تسوية النقص — ' || v_consumed::text || ' جنيه اتخصمت من تأمين الكابتن واتضافت لمحفظتك.' ||
            CASE WHEN v_excess > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,
            'stop_remittance', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short, 'merchant_borne_excess', v_excess), true);
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين — وردت أقل من المطلوب.',
            'stop_remittance', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
  ELSE
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_m_user, 'تم الاستلام كاش بالكامل', 'الكابتن دفع النقص كاش — استلمت فلوسك بالكامل.',
            'stop_remittance_cash', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_d_user, 'تمت التسوية كاش', 'دفعت النقص كاش للتاجر — مفيش خصم من التأمين.',
            'stop_remittance_cash', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'settled_via',
    CASE WHEN p_mode = 'insurance' THEN 'stop_remittance' ELSE 'stop_remittance_cash' END,
    'shortfall', v_short,
    'credited_from_insurance', CASE WHEN p_mode = 'insurance' THEN v_consumed ELSE 0 END,
    'merchant_borne_excess', CASE WHEN p_mode = 'insurance' THEN v_excess ELSE 0 END);
END;
$function$;

-- ── §4o: merchant guarantee — admin-triggered at the suspension review ─────
-- Wallet-to-wallet: captain's insurance → merchant's wallet. The platform
-- never pays from its own funds. Skips already-settled obligations, so a
-- stop remittance never double-pays at the suspension review.
CREATE OR REPLACE FUNCTION public.admin_settle_from_insurance(p_obligation_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob public.driver_obligations%ROWTYPE; v_consumed numeric; v_excess numeric;
  v_d_user uuid; v_m_user uuid; v_order_id uuid;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the obligation's
  -- captain (the insurance account debited), merchant as fallback.
  IF public._749_obligation_region(p_obligation_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the obligation''s captain or merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_obligation_region(p_obligation_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  -- The order row, then the obligation (round 27), for the reason spelled out in
  -- merchant_stop_remittance: admin_settle_customer_refusal and 904's scan both
  -- take the orders row before the captain's account, and a path that took the
  -- obligation first would meet them with the pair in the other order.
  SELECT o.order_id INTO v_order_id FROM public.driver_obligations o WHERE o.id = p_obligation_id;
  IF v_order_id IS NOT NULL THEN
    PERFORM 1 FROM public.orders WHERE id = v_order_id FOR UPDATE;
  END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status = 'settled' THEN RETURN jsonb_build_object('ok', true, 'already', true, 'settled_via', ob.settled_via); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.kind <> 'goods' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND'); END IF;
  v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, ob.amount);
  v_excess := ob.amount - v_consumed;
  -- RESOLVED 01:21 EET: the merchant's credit is CAPPED at the captain's
  -- available insurance; the excess is the MERCHANT's loss (he accepted the
  -- under-insured captain after BOTH notifications — warning + floating).
  -- The platform bears NOTHING.
  PERFORM public._merchant_cash_credit(ob.merchant_id, v_consumed, ob.order_id, 'guarantee_payout',
    'guarantee payout — ' || public._749_clean_text(p_reason), auth.uid());
  IF v_excess > 0 THEN
    INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    SELECT ob.merchant_id, 'merchant_borne_excess', ob.order_id, v_excess,
           COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = ob.merchant_id), 0),
           'merchant bore the excess: accepted the under-insured captain for this batch', auth.uid()
     WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                        WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'نقص تأمين — حالة نزاع', 'ضمان تاجر: التأمين مش مغطي المبلغ (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',
           'insurance_shortfall_dispute', jsonb_build_object('driver_id', ob.driver_id, 'merchant_id', ob.merchant_id, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;
  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0);
  IF ob.order_id IS NOT NULL THEN
    PERFORM public._driver_insurance_release(ob.driver_id, ob.order_id);
    UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
      driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
     WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    -- ASSUMPTION A12: the sale is complete, so both commissions post.
    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
  END IF;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = ob.merchant_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'تم تعويضك من فلوس تأمين الكابتن', 'تم تعويضك ' || v_consumed::text || ' جنيه من فلوس تأمين الكابتن.' ||
          CASE WHEN v_excess > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,
          'insurance_guarantee', jsonb_build_object('obligation_id', ob.id, 'merchant_borne_excess', v_excess), true);
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين عشان ما وردتش فلوس التاجر.',
          'insurance_guarantee', jsonb_build_object('obligation_id', ob.id), true);
  RETURN jsonb_build_object('ok', true, 'paid', v_consumed, 'consumed_from_insurance', v_consumed, 'merchant_borne_excess', v_excess);
END;
$function$;

-- ── §4p: settlement request (طلب تسوية) — the ONLY withdrawal path, v11 ────
-- Top-up is transfer + proof screenshot + owner adds it (§4p, §4l/§4u).
-- Withdrawal: the requester picks the time (today / tomorrow / specific /
-- IMMEDIATELY), submits the account number he wants to receive on (after
-- TWO confirmation messages in the app), the owner/admin approves fully or
-- postpones WITH a reason, and replies with a transfer timeframe. Half-hour
-- edit window on the number; after it, the request locks and payment starts.
CREATE TABLE IF NOT EXISTS public.settlement_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requester_id uuid NOT NULL,
  requester_type text NOT NULL CHECK (requester_type IN ('driver', 'merchant')),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  requested_at timestamptz NOT NULL,
  requested_time text NOT NULL CHECK (requested_time IN ('today', 'tomorrow', 'specific', 'immediate')),
  payout_account_number text NOT NULL CHECK (length(btrim(payout_account_number)) >= 5),
  edit_deadline timestamptz NOT NULL DEFAULT (now() + interval '30 minutes'),
  promised_transfer_window text CHECK (promised_transfer_window IS NULL OR length(promised_transfer_window) <= 120),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'postponed')),
  postponement_reason text CHECK (postponement_reason IS NULL OR length(postponement_reason) <= 300),
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS settlement_requests_one_pending_uidx
  ON public.settlement_requests (requester_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS settlement_requests_status_idx
  ON public.settlement_requests (status, created_at DESC);
REVOKE ALL ON TABLE public.settlement_requests FROM PUBLIC, anon, authenticated;
ALTER TABLE public.settlement_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS settlement_requests_read_own ON public.settlement_requests;
CREATE POLICY settlement_requests_read_own ON public.settlement_requests
  FOR SELECT USING (
    (requester_type = 'driver' AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = requester_id AND d.user_id = auth.uid()))
    OR (requester_type = 'merchant' AND EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = requester_id AND m.owner_user_id = auth.uid()))
  );

-- ASSUMPTION A5: NO partial-amount parameter — amount = full available
-- insurance at request time.
CREATE OR REPLACE FUNCTION public.request_insurance_settlement(p_requested_at timestamptz, p_payout_account_number text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_m uuid; v_type text; v_amt numeric; v_time text; v_id uuid; v_acct text;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_d IS NOT NULL THEN
    v_type := 'driver';
    SELECT o_available INTO v_amt FROM public._driver_insurance_available(v_d);
  ELSIF v_m IS NOT NULL THEN
    v_type := 'merchant';
    SELECT COALESCE(balance, 0) INTO v_amt FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  ELSE
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER_OR_MERCHANT');
  END IF;
  IF p_requested_at IS NULL OR p_requested_at < now() - interval '5 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REQUESTED_AT_IN_PAST');
  END IF;
  v_acct := btrim(COALESCE(p_payout_account_number, ''));
  IF char_length(v_acct) < 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NUMBER_REQUIRED');
  END IF;
  IF v_amt IS NULL OR v_amt <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_AVAILABLE_INSURANCE');
  END IF;
  IF EXISTS (SELECT 1 FROM public.settlement_requests
              WHERE requester_id = COALESCE(v_d, v_m) AND status = 'pending') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PENDING_REQUEST_EXISTS');
  END IF;
  -- requested_time derived from requested_at (Africa/Cairo calendar day):
  -- 'immediate' within 5 minutes of submission, else today/tomorrow/specific.
  IF p_requested_at <= now() + interval '5 minutes' THEN v_time := 'immediate';
  ELSIF (p_requested_at AT TIME ZONE 'Africa/Cairo')::date = (now() AT TIME ZONE 'Africa/Cairo')::date THEN v_time := 'today';
  ELSIF (p_requested_at AT TIME ZONE 'Africa/Cairo')::date = ((now() AT TIME ZONE 'Africa/Cairo')::date + 1) THEN v_time := 'tomorrow';
  ELSE v_time := 'specific'; END IF;
  INSERT INTO public.settlement_requests (requester_id, requester_type, amount, requested_at, requested_time,
    payout_account_number, edit_deadline)
  VALUES (COALESCE(v_d, v_m), v_type, round(v_amt, 2), p_requested_at, v_time, v_acct, now() + interval '30 minutes')
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب تسوية تأمين جديد', 'طلب تسوية تأمين بمبلغ ' || round(v_amt, 2)::text || ' جنيه.',
         'settlement_request', jsonb_build_object('request_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'amount', round(v_amt, 2), 'requested_time', v_time);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_decide_settlement_request(p_request_id uuid, p_decision text, p_reason text DEFAULT NULL, p_transfer_window text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.settlement_requests%ROWTYPE; v_user uuid; v_wid uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the requesting
  -- account (the account the money leaves).
  IF public._749_settlement_request_region(p_request_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the requesting account''s region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_settlement_request_region(p_request_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_decision NOT IN ('approved', 'postponed') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION'); END IF;
  SELECT * INTO r FROM public.settlement_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF p_decision = 'postponed' AND char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF p_decision = 'approved' AND char_length(btrim(COALESCE(p_transfer_window, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TRANSFER_WINDOW_REQUIRED');
  END IF;
  IF r.requester_type = 'driver' THEN
    SELECT user_id INTO v_user FROM public.drivers WHERE id = r.requester_id;
  ELSE
    SELECT owner_user_id INTO v_user FROM public.merchants WHERE id = r.requester_id;
  END IF;
  -- 749 review fix (security): no self-approval. A country admin who also owns
  -- the requesting account holds FINANCIAL_SETTLEMENT_APPROVE for his own
  -- region, so without this line he approves his own settlement request and the
  -- region-scoped grant above is satisfied by the same person on both sides.
  IF v_user IS NOT NULL AND v_user = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'detail', 'self_approval_blocked');
  END IF;
  IF p_decision = 'approved' THEN
    UPDATE public.settlement_requests SET status = 'approved', decided_by = auth.uid(), decided_at = now(),
      promised_transfer_window = left(btrim(p_transfer_window), 120) WHERE id = p_request_id;
    -- Payout leg (ASSUMPTION A4): a row in the corresponding
    -- *_insurance_withdrawals table, 'pending' until the money is sent;
    -- the transfer goes to payout_account_number.
    IF r.requester_type = 'driver' THEN
      INSERT INTO public.driver_insurance_withdrawals (driver_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('driver', r.requester_id, public._driver_region(r.requester_id));
    ELSE
      INSERT INTO public.merchant_insurance_withdrawals (merchant_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('merchant', r.requester_id, public._merchant_region(r.requester_id));
    END IF;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تمت الموافقة على طلب التسوية',
            'هنحوّل لك فلوس التأمين خلال ' || btrim(p_transfer_window) || '. قدامك ' || v_grace::text || ' ساعة تشحن تاني بعد التحويل وإلا الحساب هيبقى أوفلاين.',
            'settlement_approved', jsonb_build_object('request_id', p_request_id, 'withdrawal_id', v_wid, 'transfer_window', p_transfer_window), 'high', true);
    RETURN jsonb_build_object('ok', true, 'withdrawal_id', v_wid);
  ELSE
    UPDATE public.settlement_requests SET status = 'postponed', decided_by = auth.uid(), decided_at = now(),
      postponement_reason = left(btrim(p_reason), 300) WHERE id = p_request_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم تأجيل طلب التسوية', 'تم تأجيل طلب التسوية: ' || left(btrim(p_reason), 300),
            'settlement_postponed', jsonb_build_object('request_id', p_request_id), 'normal', true);
    RETURN jsonb_build_object('ok', true);
  END IF;
END;
$function$;

-- Half-hour edit window: only the requester, only while pending, only
-- before edit_deadline. After the deadline the request locks and the
-- settlement/payment proceeds on the locked number.
CREATE OR REPLACE FUNCTION public.edit_settlement_request_number(p_request_id uuid, p_new_number text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.settlement_requests%ROWTYPE; v_ok boolean := false; v_new text;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO r FROM public.settlement_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.requester_type = 'driver' THEN
    v_ok := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = r.requester_id AND d.user_id = auth.uid());
  ELSE
    v_ok := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = r.requester_id AND m.owner_user_id = auth.uid());
  END IF;
  IF NOT v_ok THEN RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  IF r.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF now() >= r.edit_deadline THEN RETURN jsonb_build_object('ok', false, 'code', 'EDIT_WINDOW_CLOSED'); END IF;
  v_new := btrim(COALESCE(p_new_number, ''));
  IF char_length(v_new) < 5 THEN RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NUMBER_REQUIRED'); END IF;
  UPDATE public.settlement_requests SET payout_account_number = v_new WHERE id = p_request_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── §4u: merchant insurance account (guarantees the CUSTOMER) ─────────────
CREATE TABLE IF NOT EXISTS public.merchant_insurance_accounts (
  merchant_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.merchant_insurance_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('topup','withdraw','refund_payout','adjust')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_insurance_ledger_order_kind_uidx
  ON public.merchant_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS merchant_insurance_ledger_merchant_idx
  ON public.merchant_insurance_ledger (merchant_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.merchant_insurance_topups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0 AND amount <= 1000000),
  reference text CHECK (reference IS NULL OR length(reference) <= 120),
  proof_path text CHECK (proof_path IS NULL OR length(proof_path) <= 300),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_insurance_topups_status_idx
  ON public.merchant_insurance_topups (status, created_at);

CREATE TABLE IF NOT EXISTS public.merchant_insurance_withdrawals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','paid')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  paid_at timestamptz,
  recharge_grace_ends_at timestamptz,
  settlement_request_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_insurance_withdrawals_merchant_idx
  ON public.merchant_insurance_withdrawals (merchant_id, status);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_insurance_accounts','merchant_insurance_ledger',
    'merchant_insurance_topups','merchant_insurance_withdrawals'] LOOP
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;
DROP POLICY IF EXISTS merchant_insurance_account_read_own ON public.merchant_insurance_accounts;
CREATE POLICY merchant_insurance_account_read_own ON public.merchant_insurance_accounts
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));
DROP POLICY IF EXISTS merchant_insurance_ledger_read_own ON public.merchant_insurance_ledger;
CREATE POLICY merchant_insurance_ledger_read_own ON public.merchant_insurance_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public._minsurance_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'merchant insurance history is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._minsurance_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS mil_append_only ON public.merchant_insurance_ledger;
CREATE TRIGGER mil_append_only BEFORE UPDATE OR DELETE ON public.merchant_insurance_ledger
  FOR EACH ROW EXECUTE FUNCTION public._minsurance_append_only();
DROP TRIGGER IF EXISTS mil_no_truncate ON public.merchant_insurance_ledger;
CREATE TRIGGER mil_no_truncate BEFORE TRUNCATE ON public.merchant_insurance_ledger
  FOR EACH STATEMENT EXECUTE FUNCTION public._minsurance_append_only();

-- Suggested amount: the price of his most-ordered product (one meal) in the
-- last 30 days; the 200 EGP minimum when he has no orders yet. The merchant
-- may put higher or lower — only the minimum is a hard rule.
-- ASSUMPTION A10: order_items(order_id, product_id, quantity) + products.price.
CREATE OR REPLACE FUNCTION public._merchant_insurance_suggestion(p_merchant uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_price numeric; v_min numeric;
BEGIN
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 200);
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'order_items') THEN
    SELECT p.price INTO v_price FROM public.order_items oi
      JOIN public.products p ON p.id = oi.product_id
      JOIN public.orders o ON o.id = oi.order_id
     WHERE o.merchant_id = p_merchant AND o.created_at >= now() - interval '30 days'
     GROUP BY p.id, p.price ORDER BY SUM(oi.quantity) DESC NULLS LAST, COUNT(*) DESC LIMIT 1;
  END IF;
  RETURN GREATEST(COALESCE(v_price, v_min), v_min);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_suggestion(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_insurance_status(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_bal numeric; v_min numeric; v_grace integer;
BEGIN
  IF p_merchant_id IS NOT NULL THEN v_m := p_merchant_id;
  ELSE SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid(); END IF;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF p_merchant_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = v_m AND m.owner_user_id = auth.uid())
     AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_grace := public._resolve_grace_hours('merchant', v_m, public._merchant_region(v_m));
  RETURN jsonb_build_object('ok', true, 'merchant_id', v_m, 'balance', COALESCE(v_bal, 0),
    'minimum', COALESCE(v_min, 200), 'suggested', public._merchant_insurance_suggestion(v_m),
    'below_minimum', COALESCE(v_bal, 0) < COALESCE(v_min, 200),
    'nudge_hours', v_grace, 'enabled', public._insurance_enabled(),
    'withdrawal_suspended', public._merchant_insurance_withdrawal_suspended(v_m));
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 200);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  IF COALESCE(v_bal, 0) + round(p_amount, 2) < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.merchant_insurance_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount, reference, proof_path, requested_by)
  VALUES (v_m, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن تأمين تاجر', 'تاجر طلب شحن فلوس التأمين ' || round(p_amount, 2)::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_review_merchant_insurance_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.merchant_insurance_topups%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.merchant_insurance_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = t.merchant_id;
  IF v_owner = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_insurance_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    INSERT INTO public.merchant_insurance_accounts (merchant_id, balance) VALUES (t.merchant_id, 0)
    ON CONFLICT (merchant_id) DO NOTHING;
    SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = t.merchant_id FOR UPDATE;
    UPDATE public.merchant_insurance_accounts SET balance = balance + t.amount, updated_at = now() WHERE merchant_id = t.merchant_id;
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (t.merchant_id, 'topup', NULL, t.amount, a.balance + t.amount, 'insurance topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_owner, CASE WHEN p_approve THEN 'تم شحن فلوس التأمين' ELSE 'تم رفض طلب شحن التأمين' END,
          CASE WHEN p_approve THEN 'اتضاف ' || t.amount::text || ' جنيه لفلوس تأمين المحل.' ELSE 'طلب شحن التأمين اترفض.' END,
          'insurance_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Payout leg for the merchant settlement request (mirror of the driver leg).
CREATE OR REPLACE FUNCTION public.admin_review_merchant_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.merchant_insurance_withdrawals%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_owner uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_merchant_withdrawal_region(p_withdrawal_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the withdrawal''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_merchant_withdrawal_region(p_withdrawal_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO w FROM public.merchant_insurance_withdrawals WHERE id = p_withdrawal_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF w.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = w.merchant_id;
  IF p_approve THEN
    SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = w.merchant_id FOR UPDATE;
    IF COALESCE(a.balance, 0) < w.amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
        'balance', COALESCE(a.balance, 0), 'requested', w.amount);
    END IF;
    v_grace := public._resolve_grace_hours('merchant', w.merchant_id, public._merchant_region(w.merchant_id));
    UPDATE public.merchant_insurance_accounts SET balance = balance - w.amount, updated_at = now() WHERE merchant_id = w.merchant_id;
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (w.merchant_id, 'withdraw', NULL, -w.amount, a.balance - w.amount, 'insurance settlement payout', auth.uid());
    UPDATE public.merchant_insurance_withdrawals SET status = 'paid', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300), paid_at = now(),
      recharge_grace_ends_at = now() + make_interval(hours => v_grace)
     WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'تم تحويل فلوس التأمين', 'اتحول ' || w.amount::text || ' جنيه على الرقم اللي بعتّه. قدامك ' || v_grace::text || ' ساعة تشحن تاني.',
            'insurance_settlement_paid', jsonb_build_object('withdrawal_id', w.id, 'grace_hours', v_grace), 'high', true);
  ELSE
    UPDATE public.merchant_insurance_withdrawals SET status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300) WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'تم رفض تحويل فلوس التأمين', 'تحويل فلوس التأمين اترفض.', 'insurance_settlement_paid',
            jsonb_build_object('withdrawal_id', w.id, 'approved', false), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public._merchant_insurance_withdrawal_suspended(p_merchant uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.merchant_insurance_withdrawals w
     WHERE w.merchant_id = p_merchant AND w.status = 'paid'
       AND w.recharge_grace_ends_at IS NOT NULL AND w.recharge_grace_ends_at < now()
       AND COALESCE((SELECT balance FROM public.merchant_insurance_accounts a WHERE a.merchant_id = p_merchant), 0)
           < COALESCE((SELECT merchant_insurance_minimum FROM public.insurance_settings WHERE id = 1), 200)
  );
$function$;

-- Customer refund funded by the merchant's insurance (§4u/§4t): the refund
-- is on the GOODS price only — never a tip (tips were the captain's).
-- Capped by the balance; an insufficient balance blocks with the shortfall.
-- The customer credit itself follows the existing refund flow (cash-refund
-- policy D-16 / batch B7a); the insurance is the FUNDING source, not a new
-- refund policy — see ASSUMPTIONS.md (A17).
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_order_merchant_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_merchant_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The ledger insert below is
  -- swallowed by ON CONFLICT DO NOTHING, so without this guard the balance
  -- drops twice with no second ledger row. 'refund_payout' is written only
  -- by this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL. It was
  -- bounded only by the merchant's insurance balance, so an admin could refund
  -- far more than the customer ever paid. orders.total_amount is the order's
  -- own total (subtotal + delivery_fee + tax - discount, NOT NULL).
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'. The
  -- ORDER_NOT_PAID guard above is what actually stops an unpaid refund; this
  -- clause keeps the write itself from ever claiming one.
  UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid';
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;

-- ── §4q: multi-drop batching + §4m capacity reservation at acceptance ──────
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS batch_id uuid;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_code text;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_code_used_at timestamptz;
CREATE UNIQUE INDEX IF NOT EXISTS orders_delivery_code_uidx
  ON public.orders (delivery_code) WHERE delivery_code IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.delivery_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  driver_id uuid,
  status text NOT NULL DEFAULT 'assigned' CHECK (status IN ('assigned','delivering','completed','cancelled')),
  insurance_warning_accepted boolean NOT NULL DEFAULT false,
  insurance_shortfall numeric(12,2) NOT NULL DEFAULT 0 CHECK (insurance_shortfall >= 0),
  started_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz
);
CREATE INDEX IF NOT EXISTS delivery_batches_merchant_idx ON public.delivery_batches (merchant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS delivery_batches_driver_idx ON public.delivery_batches (driver_id, created_at DESC);
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_batch_id_fk;
ALTER TABLE public.orders ADD CONSTRAINT orders_batch_id_fk
  FOREIGN KEY (batch_id) REFERENCES public.delivery_batches(id) ON DELETE SET NULL;
REVOKE ALL ON TABLE public.delivery_batches FROM PUBLIC, anon, authenticated;
ALTER TABLE public.delivery_batches ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS delivery_batches_read_merchant ON public.delivery_batches;
CREATE POLICY delivery_batches_read_merchant ON public.delivery_batches
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));

-- "How many assignments went out uncovered, for how much, per captain per day"
-- in exactly one place, so the admin panel and any report cannot drift. Both
-- arms: the single-order path from its event rows, the batch path from the
-- batch's own accepted shortfall. is_batch keeps them separable — the batch
-- path has a merchant acceptance behind it and the single path does not.
CREATE OR REPLACE VIEW public.driver_insurance_shortfall_daily AS
WITH single_arm AS (
  SELECT e.driver_id, date_trunc('day', e.created_at) AS day, false AS is_batch,
         count(*) AS assignments, sum(e.shortfall) AS uncovered_amount
    FROM public.driver_insurance_shortfall_events e
   GROUP BY 1,2,3
), batch_arm AS (
  SELECT b.driver_id, date_trunc('day', b.created_at) AS day, true AS is_batch,
         count(*) AS assignments, sum(b.insurance_shortfall) AS uncovered_amount
    FROM public.delivery_batches b
   WHERE b.driver_id IS NOT NULL
     AND b.insurance_warning_accepted
     AND b.insurance_shortfall > 0
   GROUP BY 1,2,3
)
SELECT driver_id, day, is_batch, assignments, uncovered_amount FROM single_arm
UNION ALL
SELECT driver_id, day, is_batch, assignments, uncovered_amount FROM batch_arm;
REVOKE ALL ON public.driver_insurance_shortfall_daily FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS delivery_batches_read_driver ON public.delivery_batches;
CREATE POLICY delivery_batches_read_driver ON public.delivery_batches
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

-- The merchant groups ready orders into a batch (5, 6, 10 at once — his
-- choice, no fixed size). The dispatch assigns the batch to ONE captain.
CREATE OR REPLACE FUNCTION public.merchant_create_delivery_batch(p_order_ids uuid[], p_driver_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_b uuid; v_oid uuid; v_n integer := 0; v_goods numeric := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_order_ids IS NULL OR array_length(p_order_ids, 1) IS NULL OR array_length(p_order_ids, 1) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  IF p_driver_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.delivery_batches (merchant_id, driver_id) VALUES (v_m, p_driver_id) RETURNING id INTO v_b;
  FOREACH v_oid IN ARRAY p_order_ids LOOP
    UPDATE public.orders SET batch_id = v_b
     WHERE id = v_oid AND merchant_id = v_m AND batch_id IS NULL;
    IF FOUND THEN
      v_n := v_n + 1;
      v_goods := v_goods + COALESCE(public._order_goods_value(v_oid), 0);
    END IF;
  END LOOP;
  IF v_n = 0 THEN
    DELETE FROM public.delivery_batches WHERE id = v_b;
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'batch_id', v_b, 'orders', v_n, 'goods_total', v_goods);
END;
$function$;

-- Under-insured acceptance (4q): the merchant accepts an under-insured
-- captain knowing the shortfall - HE bears the risk AND the excess
-- (RESOLVED 01:21 EET). Recorded on the batch row.
--
-- HONESTY NOTE (verifier finding C): this RPC does NOT send a warning
-- before the acceptance. The app's dispatch screen shows the batch
-- shortfall and the merchant taps accept; the notification rows written
-- here record THAT acceptance, not a prior warning. Earlier text here and
-- in the merchant notification claimed the platform had sent a warning
-- and a floating alert first. It had not, and a charge must never rest on
-- something that did not happen. The text now states only what is true.
-- If the owner decides the warning must be gated, add
-- insurance_warning_sent_at plus a request RPC and require it here.
CREATE OR REPLACE FUNCTION public.merchant_accept_underinsured_captain(p_batch_id uuid, p_driver_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE b public.delivery_batches%ROWTYPE; v_m uuid; v_m_user uuid; v_goods numeric; v_avail numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, owner_user_id INTO v_m, v_m_user FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  -- 749 (round 26, LESSON-040): recording a warning-acceptance for a
  -- closed feature is incoherent — its flags are inert while OFF
  -- (driver_accept_batch short-circuits).
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND OR b.merchant_id <> v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F3 FIX (trio security review, #611): batch-status check — only a batch
  -- still awaiting assignment (status 'assigned') can be (re)assigned to a
  -- captain. Without it this RPC could overwrite driver_id on a batch
  -- already delivering / completed / cancelled. Same guard as
  -- driver_accept_batch.
  IF b.status <> 'assigned' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT COALESCE(sum(subtotal), 0) INTO v_goods FROM public.orders WHERE batch_id = p_batch_id;
  SELECT o_available INTO v_avail FROM public._driver_insurance_available(p_driver_id);
  UPDATE public.delivery_batches SET driver_id = p_driver_id,
    insurance_warning_accepted = true, insurance_shortfall = GREATEST(v_goods - COALESCE(v_avail, 0), 0)
   WHERE id = p_batch_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT d.user_id, 'التأمين مش مغطي المبلغ',
         'المبلغ أعلى من فلوس التأمين اللي في محفظتك بـ ' || GREATEST(v_goods - COALESCE(v_avail, 0), 0)::text || ' جنيه — وافقت تتحمل المخاطرة.',
         'insurance_warning', jsonb_build_object('batch_id', p_batch_id, 'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0)), 'high', true
    FROM public.drivers d WHERE d.id = p_driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_m_user, 'وافقت على كابتن تأمينه مش مغطي المبلغ',
          'وافقت على الكابتن ده وتأمينه مش مغطي المبلغ — النقص ' || GREATEST(v_goods - COALESCE(v_avail, 0), 0)::text || ' جنيه عليك لو الكابتن ورد أقل.',
          'insurance_warning', jsonb_build_object('batch_id', p_batch_id, 'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0)), 'high', true);
  RETURN jsonb_build_object('ok', true, 'goods_total', v_goods, 'available', COALESCE(v_avail, 0),
    'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0));
END;
$function$;

-- Reservation at acceptance (§4m, ASSUMPTION A8: no live accept RPC exists
-- in the reference files, so the app accept flow calls this RPC).
-- Strict: insufficient available insurance rejects with INSURANCE_INSUFFICIENT
-- and tells the captain how much more he needs (§4r). Non-cash orders do
-- not reserve. A 6-digit delivery code is generated per order here.
CREATE OR REPLACE FUNCTION public.driver_reserve_for_order(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_goods numeric; v_ok boolean; v_code text; v_tries integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);
  END IF;
  IF lower(COALESCE(o.payment_method, '')) <> 'cash' THEN
    RETURN jsonb_build_object('ok', true, 'non_cash', true);
  END IF;
  v_goods := public._order_goods_value(p_order_id);
  v_ok := public._driver_insurance_reserve(v_d, p_order_id, v_goods);
  IF NOT v_ok THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT',
      'needed', v_goods,
      'shortfall', v_goods - COALESCE((SELECT o_available FROM public._driver_insurance_available(v_d)), 0));
  END IF;
  -- 6-digit delivery code, random, unique, one-time use, never repeats (§4t).
  IF o.delivery_code IS NULL THEN
    LOOP
      v_code := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');
      UPDATE public.orders SET delivery_code = v_code WHERE id = p_order_id AND delivery_code IS NULL;
      EXIT WHEN FOUND;
      v_tries := v_tries + 1;
      IF v_tries > 20 THEN RETURN jsonb_build_object('ok', false, 'code', 'CODE_GEN_FAILED'); END IF;
    END LOOP;
  END IF;
  RETURN jsonb_build_object('ok', true, 'reserved', v_goods);
END;
$function$;

-- Batch accept: one reservation per order (strict — the whole batch or a
-- clear rejection). Under-insured batches go through
-- merchant_accept_underinsured_captain + the capped reserve below.
CREATE OR REPLACE FUNCTION public.driver_accept_batch(p_batch_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE b public.delivery_batches%ROWTYPE; v_d uuid; o RECORD; v_total numeric := 0; v_avail numeric;
  v_code text; v_tries integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF b.status <> 'assigned' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  SELECT COALESCE(sum(subtotal), 0) INTO v_total FROM public.orders
   WHERE batch_id = p_batch_id AND lower(COALESCE(payment_method, '')) = 'cash';
  SELECT o_available INTO v_avail FROM public._driver_insurance_available(v_d);
  IF COALESCE(v_avail, 0) < v_total AND NOT b.insurance_warning_accepted THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT',
      'needed', v_total, 'shortfall', v_total - COALESCE(v_avail, 0));
  END IF;
  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash' ORDER BY created_at LOOP
    IF b.insurance_warning_accepted THEN
      PERFORM public._driver_insurance_reserve_capped(v_d, o.id, public._order_goods_value(o.id));
    ELSE
      IF NOT public._driver_insurance_reserve(v_d, o.id, public._order_goods_value(o.id)) THEN
        RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT', 'order_id', o.id);
      END IF;
    END IF;
    -- 6-digit delivery code per order (§4t); batch orders may not carry
    -- driver_id yet, so the code is generated here, not via
    -- driver_reserve_for_order (which requires the assigned driver).
    IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id = o.id AND delivery_code IS NOT NULL) THEN
      v_tries := 0;
      LOOP
        v_code := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');
        UPDATE public.orders SET delivery_code = v_code WHERE id = o.id AND delivery_code IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.orders x WHERE x.delivery_code = v_code);
        EXIT WHEN FOUND;
        v_tries := v_tries + 1;
        IF v_tries > 20 THEN RETURN jsonb_build_object('ok', false, 'code', 'CODE_GEN_FAILED'); END IF;
      END LOOP;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'batch_id', p_batch_id, 'goods_total', v_total);
END;
$function$;

-- Release helper for cancellations / returns (app calls it from the cancel
-- and return flows; the QR scan releases via _driver_insurance_release).
CREATE OR REPLACE FUNCTION public.driver_release_insurance_for_order(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  -- F1 FIX (trio security review, #611): the old check skipped entirely
  -- when the caller was not a driver (v_d IS NULL), so ANY authenticated
  -- user could release any order's insurance reservation (defeating the
  -- §4m capacity control). Allowed callers are ONLY: the assigned driver,
  -- the order's merchant owner, or owner/admin.
  IF NOT (
    (v_d IS NOT NULL AND o.driver_id = v_d)
    OR EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = auth.uid())
    OR public._is_owner_uid(auth.uid())
    OR public.is_admin()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── §4s: trip-start QR + packaging check ───────────────────────────────────
CREATE TABLE IF NOT EXISTS public.merchant_trip_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  batch_id uuid REFERENCES public.delivery_batches(id),
  token text NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_trip_tokens_batch_idx
  ON public.merchant_trip_tokens (batch_id, created_at DESC);
REVOKE ALL ON TABLE public.merchant_trip_tokens FROM PUBLIC, anon, authenticated;
ALTER TABLE public.merchant_trip_tokens ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.merchant_create_trip_token(p_batch_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; b public.delivery_batches%ROWTYPE; v_tok text; v_is_staff boolean := false;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = p_batch_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_m := b.merchant_id;
  -- Authorized: the merchant owner OR staff with role cashier/branch_manager
  -- (verification finding 3: staff auth is role-based, 442; kitchen is
  -- EXCLUDED; no new permission code is invented). The merchant_staff table
  -- shape (merchant_id, user_id, role) is a Gate-1 confirmation — the
  -- information_schema guard below keeps this safe if the table is absent.
  IF EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = v_m AND m.owner_user_id = auth.uid()) THEN
    NULL;
  ELSIF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'merchant_staff')
        AND EXISTS (SELECT 1 FROM public.merchant_staff s
                     WHERE s.merchant_id = v_m AND s.user_id = auth.uid()
                       AND s.role IN ('cashier', 'branch_manager')) THEN
    v_is_staff := true;
  ELSE
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF b.status NOT IN ('assigned', 'delivering') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  v_tok := encode(extensions.gen_random_bytes(18), 'hex');
  INSERT INTO public.merchant_trip_tokens (merchant_id, batch_id, token, expires_at, created_by)
  VALUES (v_m, p_batch_id, v_tok, now() + interval '10 minutes', auth.uid());
  RETURN jsonb_build_object('ok', true, 'token', v_tok, 'expires_at', now() + interval '10 minutes');
END;
$function$;

-- The scan is the captain's signature that the packaging is good (§4t):
-- accepted orders start their trip, refused orders return to the merchant's
-- queue. VERIFICATION FINDING 2 — REUSE the existing pickup machine, do NOT
-- invent a parallel transition: each accepted order's ride is driven through
-- public.start_trip(p_ride_id, p_driver_id, p_otp) (614, arrived→inTrip),
-- with the 749 trip token in place of the OTP as the pickup proof; the
-- sync_linked_delivery_order trigger (217) maps inTrip→orders 'delivering',
-- and the customer 'delivering' notification + i18n fire automatically
-- (135 + 495) — NO new notification is sent here, and NO direct
-- orders.status write is made for a linked delivery (503 blocks it with
-- USE_ASSIGNED_DELIVERY_FLOW). A batch loops its rides through the same
-- machine. Orders with NO linked ride (no-ride deliveries) are set to
-- 'delivering' directly. The linked-ride transition runs through start_trip
-- with the token as the OTP proof — see the P-TRIP anchor patch below (A18
-- RESOLVED: _verify_delivery_handoff checks only the pickup challenge code,
-- so the patch lets a live trip token verify the pickup).
CREATE OR REPLACE FUNCTION public.captain_confirm_trip_start(p_token text, p_accepted_order_ids uuid[])
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  tok public.merchant_trip_tokens%ROWTYPE; v_d uuid; v_d_user uuid; v_m_user uuid;
  b public.delivery_batches%ROWTYPE; v_oid uuid; v_ride uuid; v_accepted integer := 0; v_refused integer := 0;
  -- 749 review fix (PR 636 claim 1): start_trip's result is read, so a failed
  -- start rolls the attempt back instead of leaving the token consumed.
  v_start jsonb; v_fail text; v_rows integer; v_done uuid[] := ARRAY[]::uuid[];
  v_released integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_token IS NULL OR btrim(p_token) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  SELECT * INTO tok FROM public.merchant_trip_tokens WHERE token = btrim(p_token) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  IF tok.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'batch_id', tok.batch_id);
  END IF;
  IF tok.expires_at < now() THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_EXPIRED'); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = tok.batch_id FOR UPDATE;
  IF NOT FOUND OR b.merchant_id IS DISTINCT FROM tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID');
  END IF;
  -- 749 review fix (PR 636 claim 1): a start_trip that does not start the ride
  -- must not burn the batch token. start_trip RETURNS {success:false,reason:...}
  -- instead of raising, so the old PERFORM left the token consumed, the order
  -- counted and the merchant told the trip began while the ride never went
  -- inTrip. The token stamp and every start now run in a subtransaction: the
  -- first failure rolls the whole attempt back — token unused, no ride moved,
  -- nothing counted, no notification — and comes back as START_TRIP_FAILED, so
  -- the captain can scan the same token again. Retrying without the dead order
  -- moves it to the refused loop below, which clears it and releases its hold.
  BEGIN
    UPDATE public.merchant_trip_tokens SET used_at = now() WHERE id = tok.id;
    -- Accepted orders: drive the existing rides transition (token replaces OTP);
    -- liability transfers at the scan (§4t). The reservations already held
    -- from acceptance (§4m) stay held until the remittance QR scan (§4n).
    FOREACH v_oid IN ARRAY COALESCE(p_accepted_order_ids, ARRAY[]::uuid[]) LOOP
      CONTINUE WHEN v_oid = ANY (v_done);   -- a repeated id is still one order
      v_done := v_done || v_oid;
      SELECT id INTO v_ride FROM public.rides WHERE order_id = v_oid AND driver_id = v_d;
      IF v_ride IS NOT NULL THEN
        v_start := public.start_trip(v_ride, v_d, p_token);
        IF COALESCE((v_start->>'success')::boolean, false) IS NOT TRUE THEN
          v_fail := COALESCE(v_start->>'reason', 'NO_REASON');
          RAISE EXCEPTION '749: start_trip refused order % (%)', v_oid, v_fail USING ERRCODE = 'P7491';
        END IF;
      ELSE
        UPDATE public.orders SET status = 'delivering'
         WHERE id = v_oid AND batch_id = tok.batch_id AND driver_id = v_d
           AND NOT EXISTS (SELECT 1 FROM public.rides r WHERE r.order_id = v_oid);
        GET DIAGNOSTICS v_rows = ROW_COUNT;
        IF v_rows = 0 THEN
          v_fail := 'ORDER_NOT_IN_BATCH';
          RAISE EXCEPTION '749: order % is not an accepted order of batch %', v_oid, tok.batch_id USING ERRCODE = 'P7491';
        END IF;
      END IF;
      v_accepted := v_accepted + 1;
    END LOOP;
  EXCEPTION WHEN SQLSTATE 'P7491' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'START_TRIP_FAILED',
      'reason', v_fail, 'batch_id', tok.batch_id, 'order_id', v_oid,
      'message', 'لم تبدأ الرحلة. امسح كود بدء الرحلة مرة أخرى.');
  END;
  -- Refused / reduced orders: back to the merchant's queue, not the captain's.
  -- batch_id is always cleared; status returns to 'ready' only when no ride
  -- is linked (a linked ride's status belongs to the ride flow — Gate 1
  -- confirms the refused-order ride handling, see ASSUMPTIONS.md A11).
  FOR v_oid IN SELECT id FROM public.orders WHERE batch_id = tok.batch_id
                AND (p_accepted_order_ids IS NULL OR NOT (id = ANY (p_accepted_order_ids))) LOOP
    UPDATE public.orders SET batch_id = NULL,
      status = CASE WHEN EXISTS (SELECT 1 FROM public.rides r WHERE r.order_id = v_oid)
                    THEN status ELSE 'ready' END
     WHERE id = v_oid;
    -- 749 review fix (PR 636 claim 3): a refused order never reaches the
    -- remittance QR scan (§4n) that releases an accepted order's §4m hold, so
    -- its insurance reservation is released here. Left alone it strands the
    -- captain's reserved capacity for good. The RPC is the same entry the
    -- captain uses by hand; it is a no-op when nothing is held.
    IF COALESCE((public.driver_release_insurance_for_order(v_oid)->>'ok')::boolean, false) THEN
      v_released := v_released + 1;
    END IF;
    v_refused := v_refused + 1;
  END LOOP;
  UPDATE public.delivery_batches SET status = 'delivering', started_at = COALESCE(started_at, now())
   WHERE id = tok.batch_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = tok.merchant_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'الكابتن بدأ الرحلة', 'الكابتن بدأ الرحلة — ' || v_accepted::text || ' طلبات.' ||
          CASE WHEN v_refused > 0 THEN ' ورفض ' || v_refused::text || ' طلبات.' ELSE '' END,
          'trip_started', jsonb_build_object('batch_id', tok.batch_id, 'accepted', v_accepted, 'refused', v_refused), true);
  RETURN jsonb_build_object('ok', true, 'batch_id', tok.batch_id, 'accepted', v_accepted, 'refused', v_refused,
    'insurance_released', v_released);
END;
$function$;

-- ── 749 review fix: verify the splice actually landed (fails the migration
--    loudly instead of shipping the old body) ────────────────────────────────
DO $p_trip2_check$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure);
  IF position('749 review fix (PR 636 claim 1)' in v_def) = 0 THEN
    RAISE EXCEPTION '749: captain_confirm_trip_start does not carry the PR 636 claim 1 fix (splice missing or stale)';
  END IF;
  IF position('public.driver_release_insurance_for_order(v_oid)' in v_def) = 0 THEN
    RAISE EXCEPTION '749: captain_confirm_trip_start does not release the refused order insurance (PR 636 claim 3)';
  END IF;
  IF position('PERFORM public.start_trip(v_ride, v_d, p_token);' in v_def) > 0 THEN
    RAISE EXCEPTION '749: captain_confirm_trip_start still discards start_trip''s result';
  END IF;
END $p_trip2_check$;

-- ── The no-scan penalty, in one place, reachable from every route ─────────
-- The captain scans the trip-start token before he leaves the shop. If the
-- batch has no used token, 10 EGP comes off HIS wallet, once per order; the
-- merchant pays nothing for the captain forgetting (owner decision
-- 2026-12-05 14:43:56). The merchant's separate exposure for declaring fewer
-- orders than left his shop is a different mechanism and is not built here.
-- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMxMEU0QjIwQTczOTlBNjlBNEFBMzEzNTc4RjQzMUQA
--
-- This is a function, not an inline block in the code-confirmation RPC,
-- because that RPC is not the only way a delivery closes: complete_delivery
-- (dropoff code) and complete_delivery_no_code (photo + reason) both close
-- the ride and record the earnings without passing through it. Inline, the
-- photo route was a free bypass — never scan, always close with a photo.
-- Both routes now call this, at the earnings call they both make.
--
-- Idempotent by construction: _dwallet_post inserts with
-- ON CONFLICT (order_id, kind) DO NOTHING and returns NULL when it did not
-- post, so a second route (or a replayed call) charges nothing and sends no
-- second notification.
-- The one rule: is a no-scan penalty due for this order? No batch, no rule;
-- a used trip-start token, nothing due; a ledger row already there (charged by
-- another route), nothing due.
CREATE OR REPLACE FUNCTION public._749_no_scan_penalty_admin_due(p_order_id uuid)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE;
BEGIN
  IF p_order_id IS NULL THEN RETURN false; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.batch_id IS NULL OR o.driver_id IS NULL THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
              WHERE order_id = p_order_id AND kind = 'trip_start_no_scan_penalty') THEN
    RETURN false;
  END IF;
  RETURN NOT EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                      WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_no_scan_penalty_admin_due(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._749_no_scan_penalty(p_order_id uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_driver uuid; v_d_user uuid; v_new numeric;
BEGIN
  IF NOT public._749_no_scan_penalty_admin_due(p_order_id) THEN RETURN false; END IF;
  SELECT o.driver_id, d.user_id INTO v_driver, v_d_user
    FROM public.orders o JOIN public.drivers d ON d.id = o.driver_id
   WHERE o.id = p_order_id;
  v_new := public._dwallet_post(v_driver, 'trip_start_no_scan_penalty', -10, p_order_id,
    'trip_start_no_scan_penalty — no trip-start QR scan', NULL);
  IF v_new IS NULL THEN RETURN false; END IF;  -- already charged for this order
  IF v_d_user IS NOT NULL THEN
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_d_user, 'تم خصم 10 جنيه — ما مسحتش QR بدء الرحلة',
          'تم خصم 10 جنيه من محفظتك عشان ما مسحتش QR بدء الرحلة قبل ما تتحرك.', 'trip_start_penalty',
          jsonb_build_object('order_id', p_order_id), 'normal', true);
  END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._749_no_scan_penalty(uuid) FROM PUBLIC, anon, authenticated;

-- The ride completion routes carry a ride id, not an order id.
CREATE OR REPLACE FUNCTION public._749_no_scan_penalty_for_ride(p_ride_id uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_order uuid;
BEGIN
  IF p_ride_id IS NULL THEN RETURN false; END IF;
  SELECT order_id INTO v_order FROM public.rides WHERE id = p_ride_id;
  RETURN public._749_no_scan_penalty(v_order);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_no_scan_penalty_for_ride(uuid) FROM PUBLIC, anon, authenticated;

-- ── §4t: customer delivery code + 10 EGP no-scan penalty + refusal ────────
-- The customer gives the 6-digit code (or shows a QR); the captain enters /
-- scans it to confirm delivery. Consumed on first use — never works twice.
-- Penalty trigger: at this confirmation, if no trip-start token was used
-- for the batch, 10 EGP is deducted from the captain's wallet (ledger kind
-- 'trip_start_no_scan_penalty'). The captain only: the merchant is not
-- punished for the captain forgetting to scan (owner decision 2026-12-05
-- 14:43:56, same message as above: wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMxMEU0QjIwQTczOTlBNjlBNEFBMzEzNTc4RjQzMUQA).
-- The merchant has a separate exposure for declaring fewer orders than left
-- his shop; that is a different mechanism and is not built here.
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.delivery_code IS NULL OR o.delivery_code <> btrim(COALESCE(p_code, '')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;
  UPDATE public.orders SET delivery_code_used_at = now() WHERE id = p_order_id;
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning — a penalty is due for this order — whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned));
END;
$function$;
-- ── The two ride completion routes must charge the same penalty ────────────
-- complete_delivery (dropoff code) and complete_delivery_no_code (photo +
-- reason) both end with the earnings call below and neither touches
-- captain_confirm_delivery_code. Patched at that call, which each makes
-- exactly once, so the penalty follows the delivery whichever way the captain
-- closed it — the photo route is no longer a free bypass.
DO $nopenalty$
DECLARE
  v_def text;
  v_marker constant text := $q$749: the no-scan penalty follows the delivery$q$;
  v_a constant text := $q$PERFORM public._record_delivery_earnings(p_ride_id);$q$;
  v_r constant text := $q$PERFORM public._record_delivery_earnings(p_ride_id);
  -- 749: the no-scan penalty follows the delivery, not the code entry: a
  -- captain who closes with a photo pays it too (see _749_no_scan_penalty).
  PERFORM public._749_no_scan_penalty_for_ride(p_ride_id);$q$;
  v_sig text;
BEGIN
  IF to_regprocedure('public._749_no_scan_penalty_for_ride(uuid)') IS NULL THEN
    RAISE EXCEPTION '749: _749_no_scan_penalty_for_ride is missing';
  END IF;
  FOREACH v_sig IN ARRAY ARRAY['public.complete_delivery(uuid,uuid,text,numeric,text)',
                               'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'] LOOP
    v_def := pg_get_functiondef(v_sig::regprocedure);
    IF position(v_marker in v_def) = 0 THEN
      IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
        RAISE EXCEPTION '749: no-scan penalty anchor not found exactly once in % (body drifted)', v_sig;
      END IF;
      EXECUTE replace(v_def, v_a, v_r);
    END IF;
    IF position(v_marker in pg_get_functiondef(v_sig::regprocedure)) = 0 THEN
      RAISE EXCEPTION '749 postcheck: % does not charge the no-scan penalty', v_sig;
    END IF;
  END LOOP;
END
$nopenalty$;

-- ── An admin close records the skipped scan instead of charging for it ─────
-- Decision of 2026-12-05 22:25 by main: an admin force-close is a platform
-- action and is not charged to the merchant. It is not the
-- captain skipping a scan, so nothing is deducted on that route. It is not
-- left silent either: the admin action log carries the actor, and the response
-- says penalty_applied false with reason admin_closed, so an admin route can
-- never quietly clean up a captain's route.
--
-- admin_update_delivery_status already refuses order-linked rides
-- (LINKED_TO_ORDER), so today this can only fire for a ride with no order,
-- where nothing is due. It is here so that relaxing that guard cannot open a
-- silent hole.
DO $adminnoscan$
DECLARE
  v_def text;
  v_a1 constant text := $q$    jsonb_build_object('status', p_status),$q$;
  v_r1 constant text := $q$    jsonb_build_object('status', p_status)
      || CASE WHEN public._749_no_scan_penalty_admin_due(
                    (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
              THEN jsonb_build_object('no_scan_penalty', 'admin_closed', 'penalty_applied', false)
              ELSE '{}'::jsonb END,$q$;
  v_a2 constant text := $q$  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status);$q$;
  v_r2 constant text := $q$  -- 749: an admin close is not a captain skipping a scan: nothing is
  -- charged here, and the response says so (see _749_no_scan_penalty_admin_due).
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status)
    || CASE WHEN public._749_no_scan_penalty_admin_due(
                  (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
            THEN jsonb_build_object('penalty_applied', false, 'penalty_reason', 'admin_closed')
            ELSE '{}'::jsonb END;$q$;
BEGIN
  IF to_regprocedure('public._749_no_scan_penalty_admin_due(uuid)') IS NULL THEN
    RAISE EXCEPTION '749: _749_no_scan_penalty_admin_due is missing';
  END IF;
  v_def := pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure);
  IF position('749: an admin close is not a captain skipping a scan' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '749: admin log anchor not found exactly once (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '749: admin return anchor not found exactly once (body drifted)';
    END IF;
    v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
    EXECUTE v_def;
  END IF;
  IF position('749: an admin close is not a captain skipping a scan' in pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: admin close still silent about the skipped scan';
  END IF;
END
$adminnoscan$;

-- Customer refusal of an open order (§4t): the captain's fault (he accepted
-- it without checking) — UNLESS the merchant takes it back with no problem,
-- in which case there is NO deduction. The admin reviews the case and calls
-- this RPC only when the merchant refuses to take it back (or the goods are
-- lost/spoiled): the goods value is deducted from the captain's insurance
-- and the merchant is made whole from it. If the customer already PAID, the
-- refund comes from the MERCHANT's insurance (§4u) via
-- admin_settle_customer_refund_from_merchant_insurance (called separately
-- by the admin after this RPC; the customer credit follows the existing
-- refund flow — see A17).
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refusal(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_consumed numeric; v_excess numeric; v_d_user uuid; v_m_user uuid; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the captain whose
  -- insurance is debited, merchant as fallback.
  IF public._749_order_debit_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s captain or merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_debit_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS NULL OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The driver-side ledger insert
  -- inside _driver_insurance_consume is swallowed by ON CONFLICT DO NOTHING,
  -- so without this guard the insurance balance drops twice with no second
  -- ledger row. The merchant_cash_ledger 'customer_refusal' row is written
  -- only by this RPC (via _merchant_cash_credit), so its presence means
  -- this order was already settled as a refusal. The status check covers
  -- the zero-consume case (no ledger row is written when the driver had no
  -- balance to consume). ROUND-22 FIX: the status is 'cancelled', NOT
  -- 'returned' — the live orders_status_check allows only
  -- pending/confirmed/preparing/ready/delivering/delivered/cancelled
  -- (migration 383), so 'returned' raised 23514 (21st CI failure).
  SELECT amount INTO v_prev FROM public.merchant_cash_ledger
   WHERE order_id = p_order_id AND kind = 'customer_refusal' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL OR o.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'deducted', COALESCE(v_prev, 0));
  END IF;
  -- 749 review fix (security): the deduction is capped at the ORDER TOTAL. The
  -- RPC accepted any p_amount above zero, so a country admin could deduct
  -- 10,000 against a 50 EGP order. orders.total_amount is the order's own
  -- total (subtotal + delivery_fee + tax - discount, NOT NULL) — the amount the
  -- customer was charged. _order_goods_value (the goods subtotal) is the wrong
  -- ceiling here: it excludes delivery, which the customer also paid.
  -- 749 review fix (second pass): the ceiling is GREATEST(total_amount,
  -- delivery_fee), not total_amount alone. A fully discounted order has
  -- total_amount 0 but can still owe the 15 EGP delivery fee on a refusal — the
  -- owner's rule (customer who refuses pays the delivery fee only) — so a hard
  -- ceiling at total_amount would refuse the one charge that is actually owed.
  -- The refund RPC keeps total_amount: a refund can never exceed what the
  -- customer paid.
  IF round(p_amount, 2) > GREATEST(o.total_amount, COALESCE(o.delivery_fee, 0)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2),
      'order_total', GREATEST(o.total_amount, COALESCE(o.delivery_fee, 0)));
  END IF;
  v_consumed := public._driver_insurance_consume(o.driver_id, p_order_id, round(p_amount, 2));
  v_excess := round(p_amount, 2) - v_consumed;
  PERFORM public._merchant_cash_credit(o.merchant_id, v_consumed, p_order_id, 'customer_refusal',
    'customer refusal — ' || public._749_clean_text(p_reason), auth.uid());
  IF v_excess > 0 THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'نقص تأمين — حالة نزاع', 'رفض عميل: التأمين مش مغطي المبلغ (' || v_excess::text || ' جنيه).',
           'insurance_shortfall_dispute', jsonb_build_object('driver_id', o.driver_id, 'merchant_id', o.merchant_id, 'order_id', p_order_id, 'excess', v_excess), 'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;
  -- ASSUMPTION A11 (CORRECTED round 22): a refused order is marked
  -- 'cancelled' — 'returned' is NOT a legal order status (orders_status_check,
  -- migration 383). The refusal is identified by the 'customer_refusal'
  -- ledger row (primary) or the cancelled status (zero-consume case, above).
  UPDATE public.orders SET status = 'cancelled' WHERE id = p_order_id;
  PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = o.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = o.merchant_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين — الطلب كان مفتوح والعميل رفض يستلمه.',
          'customer_refusal', jsonb_build_object('order_id', p_order_id, 'amount', v_consumed), true);
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'تم تعويضك من فلوس تأمين الكابتن', 'تم تعويضك ' || v_consumed::text || ' جنيه من فلوس تأمين الكابتن.',
          'customer_refusal', jsonb_build_object('order_id', p_order_id, 'amount', v_consumed), true);
  RETURN jsonb_build_object('ok', true, 'deducted', v_consumed, 'uncovered_excess', v_excess);
END;
$function$;

-- ── Verification finding 4: governorate ancestor walk ──────────────────────
-- public.regions (030): types governorate/markaz/city/district/area, 27
-- governorates seeded with deterministic UUIDs. Person region is
-- users.region_id (nullable); drivers/merchants have NO region column.
-- This walks parent_region_id up to the governorate ancestor (NULL when the
-- region is unknown or the chain is broken — the resolver then falls back
-- to the platform row).
CREATE OR REPLACE FUNCTION public._region_governorate_id(p_region_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_cur uuid := p_region_id; v_type text; v_parent uuid; v_i integer := 0;
BEGIN
  IF p_region_id IS NULL THEN RETURN NULL; END IF;
  LOOP
    SELECT type, parent_region_id INTO v_type, v_parent FROM public.regions WHERE id = v_cur;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v_type = 'governorate' THEN RETURN v_cur; END IF;
    IF v_parent IS NULL THEN RETURN NULL; END IF;
    v_cur := v_parent;
    v_i := v_i + 1;
    IF v_i > 10 THEN RETURN NULL; END IF;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public._region_governorate_id(uuid) FROM PUBLIC, anon, authenticated;

-- Verification finding 5 / ASSUMPTION A3: grace_hours columns are KEPT as
-- documentation/seed source; the resolver reads grace_periods only.
COMMENT ON COLUMN public.merchant_wallet_limits.grace_hours IS
  '749 DEPRECATED as a live read: kept as the pre-749 seed source only; the live grace is the resolved grace in grace_periods (§4f2).';
COMMENT ON COLUMN public.driver_wallet_limits.grace_hours IS
  '749 DEPRECATED as a live read: kept as the pre-749 seed source only; the live grace is the resolved grace in grace_periods (§4f2).';

-- ── Patches (708 anchor/replace + exactly-once guard pattern) ─────────────
-- P-ORD: _record_order_settlement — goods to merchant, due +2h from
-- collection, subtotal only, no model-A ledger credit for cash, no
-- 'commission' obligation row.
DO $p_ord$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        SELECT settlement_remittance_due_hours INTO v_due_hours
          FROM public._settlement_settings();
        v_due_hours := COALESCE(v_due_hours, 24);$q$;
  v_r1 constant text := $q$        -- 749: fixed 2h remittance window (owner 2026-12-03 00:48:51, wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM3RDY2RDE4QTY0MzhCRDlGRUQ2RkIxMzdDNUU1ODAA; his 2h of 2026-12-03 00:48:51, recorded as Q-1 at 22:21, §4a).
        -- The platform setting settlement_remittance_due_hours is no longer
        -- used for the goods leg; it stays as a fallback only for
        -- obligations created before 749.
        v_due_hours := 2;$q$;
  v_a2 constant text := $q$        v_goods_pre := GREATEST(
          COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)
          - COALESCE(o.delivery_fee, 0), 0);$q$;
  v_r2 constant text := $q$        -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
        -- never the 15 EGP delivery fee, never tips. The 395 gift is
        -- still netted below (v_goods = v_goods_pre - v_credit).
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  v_a3 constant text := $q$            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
             now() + make_interval(hours => v_due_hours))$q$;
  v_r3 constant text := $q$            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours')$q$;
  v_a4 constant text := $q$        IF v_merchant_model IS DISTINCT FROM 'direct' THEN$q$;
  v_r4 constant text := $q$        -- 749: the model-A merchant_ledger credit for the goods leg STOPS
        -- for cash goods (§4b) — the merchant receives the cash directly
        -- from the captain, so the platform does not owe him the goods
        -- money. The ledger stays for online/non-cash orders, unchanged.
        IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN$q$;
  v_a5 constant text := $q$  -- Driver-side commission on cash orders is debt until remitted.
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
  v_r5 constant text := $q$  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('749: fixed 2h remittance window' in v_def) > 0 THEN
    RAISE NOTICE '749: _record_order_settlement already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749: _record_order_settlement is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _record_order_settlement anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '749: _record_order_settlement anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '749: _record_order_settlement anchor A3 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION '749: _record_order_settlement anchor A4 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION '749: _record_order_settlement anchor A5 not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(replace(replace(replace(v_def, v_a1, v_r1), v_a2, v_r2), v_a3, v_r3), v_a4, v_r4), v_a5, v_r5);
  EXECUTE v_new;
  IF position('749: fixed 2h remittance window' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _record_order_settlement patch did not land';
  END IF;
END $p_ord$;

-- P-RIDE: _record_delivery_earnings — same five changes, ride-scoped.
DO $p_ride$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$          SELECT settlement_remittance_due_hours INTO v_due_hours
            FROM public._settlement_settings();
          v_due_hours := COALESCE(v_due_hours, 24);$q$;
  v_r1 constant text := $q$          -- 749: fixed 2h remittance window (owner 2026-12-03 00:48:51, wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM3RDY2RDE4QTY0MzhCRDlGRUQ2RkIxMzdDNUU1ODAA; his 2h of 2026-12-03 00:48:51, recorded as Q-1 at 22:21, §4a).
          v_due_hours := 2;$q$;
  v_a2 constant text := $q$          v_goods_pre := GREATEST(
            COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)
            - COALESCE(v_order.delivery_fee, 0), 0);$q$;
  v_r2 constant text := $q$          -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
          -- never the 15 EGP delivery fee, never tips. The 395 gift is
          -- still netted below (v_goods = v_goods_pre - v_credit).
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;
  v_a3 constant text := $q$              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
               now() + make_interval(hours => v_due_hours))$q$;
  v_r3 constant text := $q$              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               'merchant',
               COALESCE(v_order.cash_collected_at, now()) + interval '2 hours')$q$;
  v_a4 constant text := $q$          IF v_merchant_model IS DISTINCT FROM 'direct' THEN$q$;
  v_r4 constant text := $q$          -- 749: the model-A merchant_ledger credit for the goods leg STOPS
          -- for cash goods (§4b) — the merchant receives the cash directly
          -- from the captain. The ledger stays for online/non-cash orders.
          IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN$q$;
  v_a5 constant text := $q$  -- Cash rides of any kind: the platform's driver-side commission is debt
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
  v_r5 constant text := $q$  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.$q$;
  -- Round 3 (verifier finding 4): the delivery-time order_driver row used
  -- get_commission_rate, the 590 single source, so a governorate or per-captain
  -- rate never reached the accounting row while the QR debit (which already
  -- uses the resolver) charged the resolved one. Same resolver on both sides
  -- now. The BASE is deliberately unchanged (the delivery fee) - which base is
  -- right is still the owner's open decision.
  v_a6 constant text := $q$  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);$q$;
  v_r6 constant text := $q$  -- 749: the delivery-time row uses the SAME resolver the QR debit uses,
  -- so a governorate or per-captain rate reaches the accounting row too.
  -- r.driver_id, not v_driver_uid: _resolve_commission_rate's individual lookup
  -- keys commission_rates.entity_id on drivers.id, and _driver_region joins
  -- drivers d ON d.id = p_driver. v_driver_uid is the captain's users.id, so
  -- passing it made the individual lookup miss, skipped the governorate lookup
  -- (the region came back NULL) and quietly returned the platform rate — the
  -- silent fall-through this patch exists to remove, moved one id type away.
  v_rate := public._resolve_commission_rate('driver', r.driver_id, public._driver_region(r.driver_id));
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', r.driver_id;
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('749: fixed 2h remittance window' in v_def) > 0 THEN
    RAISE NOTICE '749: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749: _record_delivery_earnings is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A3 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A4 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A5 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings anchor A6 not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(replace(replace(replace(replace(v_def, v_a1, v_r1), v_a2, v_r2), v_a3, v_r3), v_a4, v_r4), v_a5, v_r5), v_a6, v_r6);
  EXECUTE v_new;
  IF position('749: fixed 2h remittance window' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings patch did not land';
  END IF;
  IF position('the SAME resolver the QR debit uses' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _record_delivery_earnings still uses the single-source rate';
  END IF;
END $p_ride$;

-- P-DIRECT: _direct_commission_post — resolved merchant rate + 5% leg removed.
DO $p_dir$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);$q$;
  v_r1 constant text := $q$  -- 749: the merchant rate is the RESOLVED three-level rate (§4f), never
  -- the 590 single source (get_commission_rate seeds the platform row only).
  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_a2 constant text := $q$  IF o.driver_id IS NOT NULL THEN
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
  v_r2 constant text := $q$  -- 749: the 5% delivery-quote leg is REMOVED (Q-5 DECIDED 00:15 EET).
  -- The merchant pays the resolved merchant rate (default 3% at the
  -- platform level) on the subtotal ONLY. The 616 N4 driver 'order_driver'
  -- accounting row goes with the leg (it mirrored the removed debit).$q$;
BEGIN
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position('749: the merchant rate is the RESOLVED three-level rate' in v_def) > 0 THEN
    RAISE NOTICE '749: _direct_commission_post already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749: _direct_commission_post is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _direct_commission_post anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '749: _direct_commission_post anchor A2 not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_new;
  IF position('749: the merchant rate is the RESOLVED three-level rate' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _direct_commission_post patch did not land';
  END IF;
END $p_dir$;

-- P-MWALLET: _mwallet_limits — the merchant grace now reads the resolver (§4f2).
DO $p_mw$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  o_grace_hours := COALESCE(o_grace_hours, 12);
  o_debt_cap := COALESCE(o_debt_cap, 500);$q$;
  v_r1 constant text := $q$  o_debt_cap := COALESCE(o_debt_cap, 500);
  -- 749: the grace is the RESOLVED three-level grace (§4f2). The
  -- limits-table grace_hours is the pre-749 seed source only (kept as
  -- documentation, ASSUMPTION A3) and is no longer read.
  o_grace_hours := public._resolve_grace_hours('merchant', p_merchant, v_region);
  -- 749 (§4f2, LESSON-033): a running episode keeps the grace it started
  -- with. The snapshot wins over the resolver while an episode runs.
  o_grace_hours := COALESCE((SELECT a.grace_hours_at_start FROM public.merchant_commission_accounts a WHERE a.merchant_id = p_merchant AND a.grace_started_at IS NOT NULL AND a.grace_hours_at_start IS NOT NULL), o_grace_hours);$q$;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure);
  IF position('749: the grace is the RESOLVED three-level grace' in v_def) > 0 THEN
    RAISE NOTICE '749: _mwallet_limits already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _mwallet_limits anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
  IF position('749: the grace is the RESOLVED three-level grace' in pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _mwallet_limits patch did not land';
  END IF;
END $p_mw$;

-- P-MWALLET2 (§4f2, LESSON-033): _mwallet_post must SNAPSHOT the grace at
-- episode start, like _dwallet_post. _mwallet_limits reads the snapshot
-- (P-MWALLET extension above) while an episode runs.
DO $function$
DECLARE
  v_def text;
  v_new text;
  v_a1 constant text := $q$    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$q$;
  v_r1 constant text := $q$    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- 749: snapshot the grace at episode start (§4f2, LESSON-033 — the
    -- resolver value NOW); clear it when the episode clears; keep it
    -- while it runs.
    grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,$q$;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position('749: snapshot the grace at episode start' in v_def) > 0 THEN
    RAISE NOTICE '749: _mwallet_post already patched (P-MWALLET2)';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _mwallet_post anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
END;
$function$;

-- P-DISPATCH: _dispatch_delivery_internal — gate kept, re-aimed at the 2h
-- merchant deadline + insurance capacity check (§4m) + withdrawal
-- suspension (§4p) + driver lock-state check (§4e, LESSON-019). Ceiling
-- 1000 and escalation clocks are unchanged.
DO $p_disp$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  v_ceiling numeric;$q$;
  v_r1 constant text := $q$  v_ceiling numeric;
  v_goods_value numeric;$q$;
  v_a2 constant text := $q$  IF v_is_cash THEN
    SELECT settlement_driver_cash_ceiling INTO v_ceiling
      FROM public._settlement_settings();
    v_ceiling := COALESCE(v_ceiling, 1000);
  END IF;$q$;
  v_r2 constant text := $q$  IF v_is_cash THEN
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
  v_a3 constant text := $q$      -- Settlement gate (cash only): no overdue open obligation and the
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
  -- ASSUMPTION, and everything the reservation trigger does rests on it: after
  -- 749 applies, the only things standing between an uncovered captain and a
  -- dispatched order are THIS gate and the batch path. The trigger's two arms
  -- warn and record; they do not refuse. If a future change ever opens a path
  -- around both - a manual admin dispatch, a captain transfer, anything that
  -- writes orders.driver_id without passing through here or driver_accept_batch
  -- - the trigger will warn and let the uncovered assignment through.
  v_r3 constant text := $q$      -- Settlement gate (cash only): no overdue open obligation and the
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
BEGIN
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  IF position('749: the gate is KEPT and re-aimed' in v_def) > 0 THEN
    RAISE NOTICE '749: _dispatch_delivery_internal already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure) THEN
    RAISE EXCEPTION '749: _dispatch_delivery_internal is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: _dispatch_delivery_internal anchor A1 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '749: _dispatch_delivery_internal anchor A2 not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '749: _dispatch_delivery_internal anchor A3 not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(replace(v_def, v_a1, v_r1), v_a2, v_r2), v_a3, v_r3);
  EXECUTE v_new;
  IF position('749: the gate is KEPT and re-aimed' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: _dispatch_delivery_internal patch did not land';
  END IF;
END $p_disp$;

-- P-TRIP helper: is this text a live 749 trip-start token for this ride's
-- batch? (A18 — start_trip accepts the token as the pickup OTP proof.)
-- Deliberately NOT checking used_at: captain_confirm_trip_start marks the
-- token used BEFORE calling start_trip (and calls start_trip once per
-- accepted order in the batch), so by the time this runs the token IS used.
-- Single-use is enforced by captain_confirm_trip_start (a second call
-- returns 'already'); the ride-status guard in start_trip stops a replayed
-- token re-driving a transition. Expiry IS checked (10-minute tokens).
CREATE OR REPLACE FUNCTION public._749_trip_token_ok(p_ride_id uuid, p_token text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.merchant_trip_tokens t
     JOIN public.delivery_batches b ON b.id = t.batch_id
     JOIN public.orders o ON o.batch_id = b.id
     JOIN public.rides r ON r.order_id = o.id
    WHERE r.id = p_ride_id
      AND b.driver_id = r.driver_id
      AND t.token = btrim(p_token)
      AND t.expires_at > now()
  );
$function$;
REVOKE ALL ON FUNCTION public._749_trip_token_ok(uuid, text) FROM PUBLIC, anon, authenticated;

-- P-TRIP: start_trip — the 749 trip token is the pickup proof (§4s, A18).
-- _verify_delivery_handoff (144) checks ONLY the delivery_handoff_challenges
-- pickup code, so without this patch the PERFORM in captain_confirm_trip_start
-- silently discarded start_trip's INVALID_OR_LOCKED_PICKUP_CODE and a linked
-- ride never went inTrip (the customer never saw 'delivering'). The token is
-- checked FIRST so a valid scan never touches (or locks) the challenge row.
-- The 706 price guard above the pickup check is untouched.
DO $p_trip$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  IF NOT public._verify_delivery_handoff(p_ride_id,'pickup',p_otp) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_PICKUP_CODE');
  END IF;$q$;
  v_r1 constant text := $q$  -- 749: the trip-start QR token is the pickup proof for batched orders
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
BEGIN
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  IF position('749: the trip-start QR token is the pickup proof' in v_def) > 0 THEN
    RAISE NOTICE '749: start_trip already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.start_trip(uuid,uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION '749: start_trip is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '749: start_trip anchor A1 not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
  IF position('749: the trip-start QR token is the pickup proof' in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749: start_trip patch did not land';
  END IF;
END $p_trip$;

-- ── Grants (client RPCs; owner/admin gates live inside the functions) ─────
DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'owner_set_insurance_enabled(boolean,text)','owner_set_insurance_minimums(numeric,numeric)',
    'owner_set_commission_rate(text,text,uuid,numeric,text)','owner_set_platform_rate(text,numeric,text)',
    'owner_set_governorate_rate(text,uuid,numeric,text)','owner_set_individual_rate(text,uuid,numeric,text)',
    'owner_set_grace_hours(text,text,uuid,integer,text)','owner_set_platform_grace(text,integer,text)',
    'owner_set_region_grace(text,uuid,integer,text)','owner_set_individual_grace(text,uuid,integer,text)',
    'driver_accepting_orders(uuid)','driver_request_commission_topup(numeric,text,text)',
    'admin_review_driver_commission_topup(uuid,boolean,text)','owner_unlock_driver(uuid,text)',
    'owner_adjust_driver_commission_account(uuid,numeric,text)','owner_set_driver_wallet_limits(uuid,integer,numeric)',
    'driver_insurance_topup_request(numeric,text,text)','owner_review_driver_insurance_topup(uuid,boolean,text)',
    'admin_review_driver_insurance_withdraw(uuid,boolean,text)','driver_record_tip(uuid,numeric,text)',
    'driver_request_remittance_extension(uuid)','merchant_grant_remittance_extension(uuid)','merchant_create_remittance_token(numeric)',
    'captain_confirm_remittance_qr(text)','merchant_stop_remittance(uuid,numeric,text,text)',
    'admin_settle_from_insurance(uuid,text)','request_insurance_settlement(timestamptz,text)',
    'owner_decide_settlement_request(uuid,text,text,text)','edit_settlement_request_number(uuid,text)',
    'merchant_insurance_status(uuid)','merchant_insurance_topup_request(numeric,text,text)',
    'owner_review_merchant_insurance_topup(uuid,boolean,text)','admin_review_merchant_insurance_withdraw(uuid,boolean,text)',
    'admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)',
    'merchant_create_delivery_batch(uuid[],uuid)','merchant_accept_underinsured_captain(uuid,uuid)',
    'driver_reserve_for_order(uuid)','driver_accept_batch(uuid)','driver_release_insurance_for_order(uuid)',
    'merchant_create_trip_token(uuid)','captain_confirm_trip_start(text,uuid[])',
    'captain_confirm_delivery_code(uuid,text)','admin_settle_customer_refusal(uuid,numeric,text)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', f);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION public._driver_wallet_notify_sweep() FROM PUBLIC, anon, authenticated;

-- ── Seeds ──────────────────────────────────────────────────────────────────
-- Commission rates (platform level): captain 7%, merchant 3% (repo seed
-- values confirmed, 049: driver 7.00, merchant 3.00 — verification finding 7;
-- live values are unreadable via anon and must be confirmed at Gate 1 via
-- the admin panel / DB holder). The 5% leg is NOT seeded. set_by is the zero
-- UUID for seed rows (no owner uid exists at migration time).
INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
SELECT 'platform', 'driver', NULL, 7, '00000000-0000-0000-0000-000000000000'::uuid, 'migration 749 seed'
WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL);
INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
SELECT 'platform', 'merchant', NULL, 3, '00000000-0000-0000-0000-000000000000'::uuid, 'migration 749 seed'
WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL);
-- Grace periods: platform global default 12h (Q-2 DECIDED 00:32 EET).
INSERT INTO public.grace_periods (scope, entity_type, entity_id, grace_hours, set_by, reason)
SELECT 'platform', NULL, NULL, 12, '00000000-0000-0000-0000-000000000000'::uuid, 'migration 749 seed — Q-2 default 12h'
WHERE NOT EXISTS (SELECT 1 FROM public.grace_periods WHERE scope = 'platform' AND entity_type IS NULL AND entity_id IS NULL);
-- Legacy per-region grace rows: only merchant_wallet_limits exists live
-- (finding 5 — only seeded row is (NULL, 12, 500); driver_wallet_limits is
-- created by this migration). Seed whatever per-region rows exist; the DB
-- holder must list live per-region rows at Gate 1.
INSERT INTO public.grace_periods (scope, entity_type, entity_id, grace_hours, set_by, reason)
SELECT 'region', 'merchant', region_id, grace_hours, '00000000-0000-0000-0000-000000000000'::uuid, 'seeded from merchant_wallet_limits (749)'
FROM public.merchant_wallet_limits WHERE region_id IS NOT NULL
ON CONFLICT (scope, (COALESCE(entity_type, '')), (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid))) DO NOTHING;

-- ══════════ 749 fix round 2 — items 3/4/5 ══════════════════════════════════
-- 3. The captain grace/lock sweep had no caller: _driver_wallet_notify_sweep
--    was defined and locked down, but nothing scheduled it, so the resolved
--    grace warning and the wallet lock never fired. Scheduled the way 530
--    schedules _direct_and_warning_sweep, tolerating a database without
--    pg_cron (the migration must not fail there).
DO $cron$
BEGIN
  BEGIN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'driver-wallet-notify-sweep';
    PERFORM cron.schedule('driver-wallet-notify-sweep', '*/10 * * * *',
      $cmd$SELECT public._driver_wallet_notify_sweep()$cmd$);
    RAISE NOTICE '749 fix: driver-wallet-notify-sweep scheduled every 10 minutes';
  EXCEPTION WHEN undefined_table OR undefined_function OR invalid_schema_name OR insufficient_privilege THEN
    RAISE NOTICE '749 fix: pg_cron unavailable, driver-wallet-notify-sweep NOT scheduled (%)', SQLERRM;
  END;
END
$cron$;

-- 4. Insurance cover only existed on the batch path: a cash order assigned
--    outside a batch (admin assignment, manual dispatch) carried no goods
--    reservation, so the captain could hold uninsured cash. This trigger
--    reserves on assignment for the non-batch cash path. Idempotent: an
--    existing reservation for the order is never touched, and
--    _driver_insurance_reserve is itself ON CONFLICT (order_id) DO NOTHING.
--    BOTH arms WARN on a short cover instead of refusing (decision of
--    2026-12-05 19:03, UPDATE arm proposed by this team and accepted 19:29:19).
--    The first round refused on UPDATE OF driver_id
--    because that is where every real assignment happens - accept_order (230)
--    and accept_ride_request (217) both assign with an UPDATE - on the theory
--    that an uninsured captain holding cash is the risk worth stopping. The
--    premise was wrong: _driver_insurance_topup_apply is the only function that
--    ever writes cover, it is reachable only from
--    owner_review_driver_insurance_topup approving a captain's manual bank
--    transfer, and nothing on the order-to-captain path writes cover. With the
--    refusal in place and insurance enabled, every cash assignment in the
--    product failed for every captain without an owner-approved top-up, and no
--    single order had a shortfall-acceptance path to authorise it - the merchant
--    could not either. That is the main road, not an edge case, so it warns.
--    The batch path keeps its hard refusal: there
--    delivery_batches.insurance_warning_accepted gives the merchant a real way
--    to authorise an uncovered assignment (driver_accept_batch, A23), and this
--    trigger steps aside for batches before it reaches either arm.
--    driver_reserve_for_order still returns INSURANCE_INSUFFICIENT to the app,
--    so a captain is told the exact amount he is short and can top up. Insurance
--    also ships disabled by default until the app can top it up: see the
--    insurance_settings default below.
CREATE OR REPLACE FUNCTION public._trg_order_driver_insurance_reserve()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_goods numeric; v_ok boolean; v_prev uuid; v_accepted boolean;
BEGIN
  -- Round 3 (verifier finding 2): the trigger had three holes.
  --   (a) a failed reserve only raised a WARNING, so an uncovered captain was
  --       assigned and nobody was told: an UPDATE assignment is now refused
  --       unless the merchant explicitly accepted the shortfall for that batch
  --       (an INSERT warns instead - see the header above this function);
  --   (b) it fired only on UPDATE OF driver_id, so an order INSERTed already
  --       assigned never reserved at all: it now fires on INSERT too.
  --       READ THIS BEFORE BUILDING ON THE INSERT ARM (traced 2026-12-05):
  --       no production writer inserts an order with driver_id set. Every live
  --       create path - create_order and its redefinitions, the 523 admin path,
  --       the 526 auto-accept path - inserts without driver_id, orders has no
  --       client INSERT policy, and every assignment is an UPDATE after the row
  --       exists (the accept RPCs, sync_linked_delivery_order, admin assign).
  --       The INSERT arm is therefore reachable today only from manual or admin
  --       SQL, and from tests. It is kept as a guard rather than deleted
  --       (decision of 2026-12-05 19:03 by main): an admin path that creates an order for
  --       a customer with the captain already chosen is a real thing this
  --       platform will want, and this arm is the only thing that would
  --       reserve for it.
  --       A future writer that sets driver_id at INSERT needs no change here:
  --       the reserve happens in this arm. A later accept cannot double it -
  --       the reservation is keyed UNIQUE(order_id) and _driver_insurance_reserve
  --       returns early on an existing held row for the same captain.
  --       The trap this creates for tests: a fixture that INSERTs an order with
  --       driver_id set is exercising THIS arm, not driver_accept_batch. Three
  --       sections of 749_settlement_fix_test.sql read the arm's reservation as
  --       if it were the accept's, and one of them reported a plausible number
  --       that measured the wrong function entirely; see the 4q section there.
  --   (c) nothing released the previous captain's hold, so a reassigned order
  --       kept the first captain's insurance held forever while the second
  --       captain was covered for nothing: the old hold is released first.
  IF TG_OP = 'UPDATE' THEN
    IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
    v_prev := OLD.driver_id;
  END IF;
  IF v_prev IS NOT NULL THEN
    PERFORM public._driver_insurance_release(v_prev, NEW.id);
  END IF;
  IF NEW.driver_id IS NULL THEN RETURN NEW; END IF;
  -- Batch orders reserve per order inside driver_accept_batch (A23).
  IF NEW.batch_id IS NOT NULL THEN RETURN NEW; END IF;
  IF lower(COALESCE(NEW.payment_method, '')) <> 'cash' THEN RETURN NEW; END IF;
  IF NOT public._insurance_enabled() THEN RETURN NEW; END IF;
  -- Held for THIS captain only: a released row from the previous captain must
  -- not stop the new captain from being covered (a reassign would otherwise
  -- leave him uncovered, which is what this trigger exists to prevent).
  IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations
              WHERE order_id = NEW.id AND driver_id = NEW.driver_id AND status = 'held') THEN RETURN NEW; END IF;
  v_goods := public._order_goods_value(NEW.id);
  v_ok := public._driver_insurance_reserve(NEW.driver_id, NEW.id, v_goods);
  IF NOT v_ok THEN
    -- A batch whose merchant was warned and accepted the shortfall in writing
    -- (the 4q path) goes through with its own warning. Everything that reaches
    -- this point is a single, non-batch order, and that path has no acceptance
    -- route at all, so it warns rather than refuses (decision of 2026-12-05 19:03):
    -- a refusal here is a refusal of every cash assignment in the product.
    SELECT COALESCE(b.insurance_warning_accepted, false) INTO v_accepted
      FROM public.delivery_batches b WHERE b.id = NEW.batch_id;
    IF COALESCE(v_accepted, false) THEN
      RAISE WARNING '749 fix: order % assigned to captain % with % goods uncovered — merchant accepted the shortfall', NEW.id, NEW.driver_id, v_goods;
      RETURN NEW;
    END IF;
    -- The countable record. The warning below only reaches the log; this row is
    -- what the daily view counts per captain per day (decision of 2026-12-05
    -- 19:03 by main).
    INSERT INTO public.driver_insurance_shortfall_events
      (order_id, driver_id, merchant_id, arm, is_batch, batch_id, goods_value, available_at, shortfall)
    SELECT NEW.id, NEW.driver_id, NEW.merchant_id,
           CASE WHEN TG_OP = 'INSERT' THEN 'insert' ELSE 'assign' END,
           NEW.batch_id IS NOT NULL, NEW.batch_id, v_goods,
           COALESCE(a.o_available, 0),
           GREATEST(v_goods - COALESCE(a.o_available, 0), 0)
      FROM public._driver_insurance_available(NEW.driver_id) a
     WHERE GREATEST(v_goods - COALESCE(a.o_available, 0), 0) > 0
    ON CONFLICT (order_id, arm) DO NOTHING;
    IF TG_OP = 'INSERT' THEN
      RAISE WARNING 'INSURANCE_SHORTFALL_ON_INSERT: order % was created already assigned to captain % with % goods uncovered and no reservation; not refused here, because no product path creates an order with a driver', NEW.id, NEW.driver_id, v_goods;
      RETURN NEW;
    END IF;
    RAISE WARNING 'INSURANCE_SHORTFALL_ON_ASSIGN: order % assigned to captain % with % goods uncovered and no reservation; insurance is off by default and no single-order shortfall acceptance exists, so this warns instead of refusing (driver_reserve_for_order still returns INSURANCE_INSUFFICIENT to the app)', NEW.id, NEW.driver_id, v_goods;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_order_driver_insurance_reserve() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS ab_order_driver_insurance_reserve ON public.orders;
-- INSERT too: an order created already assigned (admin assignment, seeded
-- dispatch, a replayed order) never fired the UPDATE-only trigger and carried
-- no goods reservation at all.
CREATE TRIGGER ab_order_driver_insurance_reserve AFTER INSERT OR UPDATE OF driver_id ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._trg_order_driver_insurance_reserve();

-- 5. Goods money in merchant_cash_balances had no way out: _merchant_cash_credit
--    is credit-only and the only withdrawal path built was the insurance
--    settlement pot. A merchant requests a payout, the owner approves it, and
--    only the approval debits the balance (money leaves the platform).
CREATE TABLE IF NOT EXISTS public.merchant_cash_payout_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  account text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  requested_by uuid,
  reviewed_by uuid,
  reviewed_at timestamptz,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_cash_payout_requests_merchant_idx
  ON public.merchant_cash_payout_requests (merchant_id, created_at DESC);
-- One open request per merchant: a second pending request would double-spend
-- the same balance.
CREATE UNIQUE INDEX IF NOT EXISTS merchant_cash_payout_requests_one_pending_uidx
  ON public.merchant_cash_payout_requests (merchant_id) WHERE status = 'pending';
REVOKE ALL ON TABLE public.merchant_cash_payout_requests FROM PUBLIC, anon, authenticated;
ALTER TABLE public.merchant_cash_payout_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests;
CREATE POLICY merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));
-- The goods-money ledger needs a payout kind before a debit can be recorded.
-- The original CHECK is dropped by definition (not by guessed name), then
-- re-added with the same values plus 'payout'.
DO $ck$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%stop_remittance_shortfall%' LOOP
    EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$ck$;
ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
  CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                  'merchant_borne_excess', 'adjust', 'payout'));

CREATE OR REPLACE FUNCTION public.merchant_request_cash_payout(p_amount numeric, p_account text, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_bal numeric; v_id uuid; v_acc text; v_n integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_merchant_id IS NULL THEN
    SELECT count(*) INTO v_n FROM public.merchants WHERE owner_user_id = auth.uid();
    IF v_n = 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
    IF v_n > 1 THEN RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT', 'merchant_count', v_n); END IF;
    SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  ELSE
    SELECT id INTO v_m FROM public.merchants WHERE id = p_merchant_id AND owner_user_id = auth.uid();
    IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_acc := public._749_clean_text(p_account);
  IF length(v_acc) < 4 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ACCOUNT'); END IF;
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id = v_m;
  IF COALESCE(v_bal, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', COALESCE(v_bal, 0));
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_payout_requests WHERE merchant_id = v_m AND status = 'pending') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REQUEST_PENDING');
  END IF;
  INSERT INTO public.merchant_cash_payout_requests (merchant_id, amount, account, requested_by)
  VALUES (v_m, round(p_amount, 2), v_acc, auth.uid()) RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب صرف كاش من تاجر',
         'التاجر طلب صرف ' || round(p_amount, 2)::text || ' جنيه من رصيد الكاش.',
         'merchant_cash_payout_request',
         jsonb_build_object('request_id', v_id, 'merchant_id', v_m, 'amount', round(p_amount, 2)), 'high', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'request_id', v_id, 'amount', round(p_amount, 2), 'status', 'pending');
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_review_merchant_cash_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.merchant_cash_payout_requests%ROWTYPE; v_bal numeric; v_new numeric; v_reason text; v_user uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  v_reason := public._749_clean_text(p_reason);
  SELECT * INTO r FROM public.merchant_cash_payout_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', r.status); END IF;
  SELECT owner_user_id INTO v_user FROM public.merchants WHERE id = r.merchant_id;
  IF NOT COALESCE(p_approve, false) THEN
    UPDATE public.merchant_cash_payout_requests
       SET status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(), reason = v_reason, updated_at = now()
     WHERE id = r.id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'طلب صرف الكاش اترفض',
            'طلب صرف ' || r.amount::text || ' جنيه اترفض.' || CASE WHEN v_reason <> '' THEN ' السبب: ' || v_reason ELSE '' END,
            'merchant_cash_payout', jsonb_build_object('request_id', r.id, 'approved', false), 'normal', true);
    RETURN jsonb_build_object('ok', true, 'status', 'rejected');
  END IF;
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id = r.merchant_id FOR UPDATE;
  IF COALESCE(v_bal, 0) < r.amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', COALESCE(v_bal, 0), 'amount', r.amount);
  END IF;
  v_new := v_bal - r.amount;
  UPDATE public.merchant_cash_balances SET balance = v_new, updated_at = now() WHERE merchant_id = r.merchant_id;
  INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (r.merchant_id, 'payout', NULL, -r.amount, v_new,
          public._749_clean_text('cash payout to ' || r.account || CASE WHEN v_reason <> '' THEN ' — ' || v_reason ELSE '' END),
          auth.uid());
  UPDATE public.merchant_cash_payout_requests
     SET status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(), reason = v_reason, updated_at = now()
   WHERE id = r.id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_user, 'تم صرف الكاش',
          'تم صرف ' || r.amount::text || ' جنيه من رصيد الكاش. الرصيد المتبقي ' || v_new::text || ' جنيه.',
          'merchant_cash_payout', jsonb_build_object('request_id', r.id, 'approved', true, 'amount', r.amount), 'normal', true);
  RETURN jsonb_build_object('ok', true, 'status', 'approved', 'balance', v_new);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) TO authenticated;

-- ── Postcheck ──────────────────────────────────────────────────────────────
DO $post$
DECLARE v_def text;
BEGIN
  IF position('749: fixed 2h remittance window' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _record_order_settlement patch missing';
  END IF;
  IF position('749: fixed 2h remittance window' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _record_delivery_earnings patch missing';
  END IF;
  IF position('Driver-side commission on cash orders is debt until remitted' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '749 postcheck: _record_order_settlement still creates the commission obligation';
  END IF;
  IF position('Cash rides of any kind: the platform''s driver-side commission is debt' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '749 postcheck: _record_delivery_earnings still creates the commission obligation';
  END IF;
  IF position('749: the merchant rate is the RESOLVED three-level rate' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _direct_commission_post patch missing';
  END IF;
  IF position('delivery_commission'', -v_d' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '749 postcheck: _direct_commission_post still posts the 5%% leg';
  END IF;
  IF position('749: the grace is the RESOLVED three-level grace' in pg_get_functiondef('public._mwallet_limits(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _mwallet_limits patch missing';
  END IF;
  IF position('749: snapshot the grace at episode start' in pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _mwallet_post patch (P-MWALLET2) missing';
  END IF;
  IF position('749: the gate is KEPT and re-aimed' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: _dispatch_delivery_internal patch missing';
  END IF;
  IF position('749: the trip-start QR token is the pickup proof' in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: start_trip P-TRIP patch missing';
  END IF;
  IF position('706: the captain cannot pick up' in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: 706 price guard lost in start_trip';
  END IF;
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: 708 gate lost in _record_order_settlement';
  END IF;
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: 708 gate lost in _record_delivery_earnings';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749 postcheck: _record_order_settlement lost SECURITY DEFINER';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749 postcheck: _record_delivery_earnings lost SECURITY DEFINER';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure) THEN
    RAISE EXCEPTION '749 postcheck: _dispatch_delivery_internal lost SECURITY DEFINER';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '749 postcheck: _direct_commission_post lost SECURITY DEFINER';
  END IF;
  -- Seeds resolve to the decided defaults.
  IF public._resolve_commission_rate('driver', NULL, NULL) <> 7 THEN
    RAISE EXCEPTION '749 postcheck: platform driver rate is not 7';
  END IF;
  IF public._resolve_commission_rate('merchant', NULL, NULL) <> 3 THEN
    RAISE EXCEPTION '749 postcheck: platform merchant rate is not 3';
  END IF;
  IF public._resolve_grace_hours(NULL, NULL, NULL) <> 12 THEN
    RAISE EXCEPTION '749 postcheck: platform grace is not 12';
  END IF;
  -- Insurance ships OFF until the app can top a captain up (owner ruling
  -- 2026-12-05 20:29:06 and 20:42:55). If this ever fires, do not "fix" it by
  -- restoring the old ON assertion: the ON assertion was the bug.
  -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMyOURCRDkzRDM3MzM2NDk3OUY5RjVGQTJBOTUwMTkA
  -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNGRTFENjIwQjVBRjY3OTBFODk3REJFRTY2MDg1MjQ0
  IF public._insurance_enabled() THEN
    RAISE EXCEPTION '749 postcheck: insurance toggle must be OFF by default - insurance ships off until the app can top a captain up (owner ruling 2026-12-05 20:42:55); restoring the old ON assertion would re-arm a guard nothing in the product can satisfy';
  END IF;
  -- New objects exist.
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'aa_driver_lock_rides') THEN
    RAISE EXCEPTION '749 postcheck: aa_driver_lock_rides trigger missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'aa_driver_lock_orders') THEN
    RAISE EXCEPTION '749 postcheck: aa_driver_lock_orders trigger missing';
  END IF;
  IF to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: captain_confirm_remittance_qr missing';
  END IF;
  IF to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: merchant_stop_remittance missing';
  END IF;
  IF to_regprocedure('public.request_insurance_settlement(timestamptz,text)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: request_insurance_settlement missing';
  END IF;
  IF to_regprocedure('public.captain_confirm_trip_start(text,uuid[])') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: captain_confirm_trip_start missing';
  END IF;
  IF to_regprocedure('public._749_trip_token_ok(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: _749_trip_token_ok missing';
  END IF;
  IF to_regprocedure('public._749_no_scan_penalty(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: _749_no_scan_penalty missing';
  END IF;
  IF to_regprocedure('public._749_no_scan_penalty_for_ride(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: _749_no_scan_penalty_for_ride missing';
  END IF;
  IF to_regprocedure('public._749_no_scan_penalty_admin_due(uuid)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: _749_no_scan_penalty_admin_due missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'ab_order_driver_insurance_reserve') THEN
    RAISE EXCEPTION '749 postcheck: ab_order_driver_insurance_reserve trigger missing';
  END IF;
  IF to_regprocedure('public.merchant_request_cash_payout(numeric,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: merchant_request_cash_payout missing';
  END IF;
  IF to_regprocedure('public.owner_review_merchant_cash_payout(uuid,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '749 postcheck: owner_review_merchant_cash_payout missing';
  END IF;
  IF (SELECT column_default FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'insurance_settings'
         AND column_name = 'insurance_enabled') NOT LIKE '%false%' THEN
    RAISE EXCEPTION '749 postcheck: insurance_enabled must default to false (owner ruling 2026-12-05 20:42:55)';
  END IF;
  RAISE NOTICE '749 postcheck: OK — settlement fix applied (ADR-170)';
END $post$;

-- ── Owner decision 2026-12-05 14:52:10 (wamid …QUNBNTMyOUIw…): ONE
-- commission charge per order, taken at the QR scan ──────────────
-- The captain is charged commission once, in his prepaid commission wallet at
-- the QR scan. driver_earnings must not deduct it again: before this, a cash
-- order deducted 7% of the delivery fee from the withdrawable balance AND
-- debited 7% of the goods from the prepaid wallet — the same captain paying
-- twice on two different bases. Earnings now record the GROSS fare, so the
-- withdrawal balance (SUM(driver_earnings.amount), 225/231) is gross too.
-- The base is the delivery fee, not the goods value: the captain collects 15
-- EGP per customer for delivery, those 15s are recorded as platform earnings,
-- and once they reach 100 EGP the 7% comes off (owner ruling 2026-12-05
-- 14:40:58, wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM4MjU2MjUyOTBDQUI4NDc1Q0Q5NDdGN0ZGNDRBRDAA).
-- Consequence: when the base settles, only the wallet debit moves, because
-- the earnings side no longer carries a rate.
--
-- The rule, corrected. His part is the 7% on the delivery fee (2026-12-05
-- 12:19:44, wamid …QUNDQ0U1QkZF…) and the charge at the QR (14:52:10, wamid
-- …QUNBNTMyOUIw…); the net-of-gross treatment below is this team's refinement,
-- 2026-12-05, and is not his: the earnings row
-- is GROSS only where a remittance scan will actually carry the debit, and NET
-- everywhere else. That predicate is v_is_cash AND v_goods > 0, not v_is_cash
-- alone: the scan needs a merchant token, and a token needs open 'goods'
-- obligations (749:1919, 749:1968), so it exists only for a cash order with a
-- goods obligation above zero.
--   * card or wallet order  -> no goods obligation, no scan -> NET.
--   * cash order fully covered by platform credit -> v_goods is 0, no
--     obligation row -> no scan -> NET.
--   * cash order with goods -> the scan charges the 7% in the prepaid wallet
--     -> GROSS, so it is not charged twice.
-- Writing those gross would delete the commission instead of moving it, exactly
-- as it did for rides: a ride has no scan either, so RIDE earnings stay NET of
-- commission, exactly as on master, and the ride 'commission' obligation row
-- stays gone because the deduction lives in the earnings row, not in a debt.
-- 708 asserts all four cases.
DO $gross_earnings$
DECLARE
  v_def text;
  v_a1 constant text := $q$  INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
  VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
          'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;$q$;
  v_r1 constant text := $q$  -- 749: GROSS only where the remittance scan will actually carry the debit,
  -- NET everywhere else. The scan needs a merchant token, and a token needs open
  -- 'goods' obligations (749:1919, 749:1968), so it exists only for a cash order
  -- whose goods obligation is above zero. A card or wallet order has no scan; a
  -- cash order fully covered by platform credit has no obligation row. Writing
  -- either gross would delete the commission instead of moving it.
  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN
    INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
    VALUES (o.driver_id, p_order_id, 'trip', v_gross, v_currency,
            'Order delivery fee ' || v_gross::text || ' (commission charged once in the prepaid wallet at the QR scan)')
    ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;
  ELSE
    INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
    VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
            'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
    ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('commission charged once in the prepaid wallet' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '749: gross-earnings anchor (orders) not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a1, v_r1);
  END IF;
  -- Both branches must be there: the gross one where the scan carries the
  -- debit, and the net one everywhere else. A body with only the gross branch
  -- is the defect this rule exists to prevent.
  IF position('GROSS only where the remittance scan' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0
     OR position('% platform commission' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: order earnings must be gross only where the scan carries the debit, net everywhere else';
  END IF;
  -- Ride earnings must still DEDUCT: if this ever fires, someone has made rides
  -- gross again and nothing charges the commission on a ride.
  IF position('Delivery fare ' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0
     OR position('% platform commission' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: ride earnings must stay NET of commission (nothing charges a ride)';
  END IF;
END
$gross_earnings$;

-- ── The cash fare is already in his hand, so it is not withdrawable ───────
-- _record_order_settlement writes a 'trip' row for every delivered order, cash
-- or not, and request_withdrawal (423) treated the withdrawable balance as
-- SUM(driver_earnings.amount). On a cash order the captain has already taken
-- the delivery fee from the customer, so that row let him withdraw the same
-- money a second time; the gross change above made it worse (13.95 -> 15.00 an
-- order). Prod on 2026-12-05: 13 cash orders, 13 trip rows of 13.95, and one
-- captain whose whole 181.35 withdrawable balance was cash he already held.
--
-- The trip row stays: it is the earnings record and the source for every stat.
-- The filter is on the read side, in ONE function that every reader calls, so
-- the correction applies to history too and the readers cannot drift apart.
-- That includes the three functions that return a 'balance' key to the app:
-- wallet detail, performance and dashboard stats all report the same number
-- after this block (749 review, second round).
--
-- The withdrawal rows carry no order_id, so the joins are LEFT and those rows
-- keep counting: an inner join would drop them and let a captain withdraw the
-- same balance over and over.
CREATE OR REPLACE FUNCTION public._driver_withdrawable_balance(p_driver uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(SUM(de.amount), 0)
       - COALESCE(SUM(CASE WHEN de.type = 'trip'
                            AND (o.payment_method = 'cash' OR r.payment_method = 'cash')
                           THEN de.amount ELSE 0 END), 0)
    FROM public.driver_earnings de
    LEFT JOIN public.orders o ON o.id = de.order_id
    LEFT JOIN public.rides  r ON r.id = de.ride_id
   WHERE de.driver_id = p_driver;
$function$;
REVOKE ALL ON FUNCTION public._driver_withdrawable_balance(uuid) FROM PUBLIC, anon, authenticated;

-- The readers of that balance: the two money paths (request_withdrawal,
-- admin_review_withdrawal) and the three functions that return a 'balance'
-- key to the app (get_driver_wallet_detail, get_driver_performance,
-- driver_dashboard_stats). Each is patched by anchor so a drifted body fails
-- loudly instead of quietly keeping the old sum, and after this block all
-- three display readers report the same number.
DO $cash_fare$
DECLARE
  v_def text;
  -- 423: the balance check in request_withdrawal.
  v_a1 constant text := $q$  SELECT COALESCE(SUM(amount), 0) INTO v_balance FROM public.driver_earnings WHERE driver_id = p_driver_id;$q$;
  v_r1 constant text := $q$  -- 749: the cash fare the captain already collected is not withdrawable
  -- (_driver_withdrawable_balance). The withdrawal debits still count.
  v_balance := public._driver_withdrawable_balance(p_driver_id);$q$;
  -- 601: the cached counter, recomputed from the ledger when a request is rejected.
  v_a2 constant text := $q$       SET earnings_balance = (SELECT COALESCE(SUM(amount), 0)
                                 FROM public.driver_earnings
                                WHERE driver_id = v_req.driver_id)$q$;
  v_r2 constant text := $q$       SET earnings_balance = public._driver_withdrawable_balance(v_req.driver_id)$q$;
  -- 231: the balance the captain sees in his wallet.
  v_a3 constant text := $q$  -- Ledger truth: full driver_earnings sum, not drivers.earnings_balance.
  SELECT COALESCE(SUM(amount), 0) INTO v_balance
  FROM driver_earnings WHERE driver_id = p_driver_id;$q$;
  v_r3 constant text := $q$  -- Ledger truth, with the cash fare left out: it is already in the
  -- captain's hand (749, _driver_withdrawable_balance), not drivers.earnings_balance.
  v_balance := public._driver_withdrawable_balance(p_driver_id);$q$;
  -- 231 again: driver_dashboard_stats returns the same 'balance' key from the
  -- same sum, written in its own shape, so it needs its own anchor.
  v_a4 constant text := $q$  SELECT COALESCE(SUM(amount), 0) INTO v_balance FROM driver_earnings
    WHERE driver_id = p_driver_id;$q$;
  v_r4 constant text := $q$  v_balance := public._driver_withdrawable_balance(p_driver_id);$q$;
  -- driver_dashboard_stats is the one reader that is SECURITY INVOKER, so the
  -- helper is not callable from it: 749 revokes execute on the helper from
  -- PUBLIC, anon and authenticated. Its two siblings are already definer.
  -- Same posture as they have, with search_path pinned. The function's own
  -- owner check (v_owner IS DISTINCT FROM auth.uid() -> forbidden) is what
  -- keeps a definer body from reading another captain's ledger.
  v_a5 constant text := $q$ RETURNS jsonb
 LANGUAGE plpgsql
AS $function$$q$;
  v_r5 constant text := $q$ RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$$q$;
  -- driver_dashboard_stats also gates differently from its two siblings: it
  -- reads the driver row and compares, instead of deciding in the read, and
  -- it has no platform-owner bypass. One shape for all three readers.
  v_a6 constant text := $q$  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;$q$;
  v_r6 constant text := $q$  -- 749: the same gate as get_driver_wallet_detail and get_driver_performance.
  -- The ownership decision is the read itself, and the platform owner passes
  -- like he does on those two readers: the owner account holds every
  -- permission, so the captain's own stats are not an exception.
  IF NOT (EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.id = p_driver_id AND d.user_id = auth.uid()
      ) OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public.request_withdrawal(uuid,double precision,text,text)'::regprocedure);
  IF position('_driver_withdrawable_balance' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '749: request_withdrawal balance anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a1, v_r1);
  END IF;

  v_def := pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure);
  IF position('_driver_withdrawable_balance' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '749: the rejection recompute anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a2, v_r2);
  END IF;

  v_def := pg_get_functiondef('public.get_driver_wallet_detail(uuid)'::regprocedure);
  IF position('_driver_withdrawable_balance' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '749: get_driver_wallet_detail balance anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a3, v_r3);
  END IF;

  -- get_driver_performance carries the identical three lines as the wallet
  -- detail, so the same anchor pair patches it. The guard is per function,
  -- not per file: the anchor text occurs twice across 231.
  v_def := pg_get_functiondef('public.get_driver_performance(uuid)'::regprocedure);
  IF position('_driver_withdrawable_balance' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '749: get_driver_performance balance anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a3, v_r3);
  END IF;

  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  IF position('_driver_withdrawable_balance' in v_def) = 0 THEN
    IF position('SECURITY DEFINER' in v_def) = 0 THEN
      IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
        RAISE EXCEPTION '749: driver_dashboard_stats header anchor not found exactly once (body drifted)';
      END IF;
      v_def := replace(v_def, v_a5, v_r5);
    END IF;
    IF position('_is_owner_uid(auth.uid())' in v_def) = 0 THEN
      IF (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1 THEN
        RAISE EXCEPTION '749: driver_dashboard_stats gate anchor not found exactly once (body drifted)';
      END IF;
      v_def := replace(v_def, v_a6, v_r6);
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
      RAISE EXCEPTION '749: driver_dashboard_stats balance anchor not found exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_a4, v_r4);
  END IF;

  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.request_withdrawal(uuid,double precision,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: request_withdrawal still counts the cash fare as withdrawable';
  END IF;
  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: the rejection recompute still uses the unfiltered sum';
  END IF;
  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.get_driver_wallet_detail(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: the wallet detail still counts the cash fare as withdrawable';
  END IF;
  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.get_driver_performance(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: get_driver_performance still counts the cash fare as withdrawable';
  END IF;
  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: driver_dashboard_stats still counts the cash fare as withdrawable';
  END IF;
  -- The invoker body would fail at call time, not at patch time: the helper is
  -- not executable by authenticated. Prove the posture landed.
  IF position('SECURITY DEFINER' in
              pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: driver_dashboard_stats is still SECURITY INVOKER and cannot call the helper';
  END IF;
  IF position('_is_owner_uid(auth.uid())' in
              pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '749 postcheck: driver_dashboard_stats still gates differently from its two siblings';
  END IF;
END
$cash_fare$;

-- ── wallet_transactions_user_type_ref_uniq and credit rows ──────────────────
-- This index keys on (user_id, type, reference_id) with no reference_type, so it
-- cannot tell a refund from a second credit of the same type. It stays for debit
-- rows, where user_id and reference_id are both set and it does idempotency work
-- nothing else replaces.
--
-- Credit rows carry user_id (610, M4/M7), and their idempotency never depended
-- on them not doing so: wallet_transactions_credit_ref_uniq is
-- UNIQUE (wallet_id, type, reference_type, reference_id) and type is in the key,
-- so a credit and a refund for the same order cannot collide. _wallet_credit
-- also checks that key itself under the wallet row lock. An earlier comment here
-- claimed credits must leave user_id NULL; that was the 601 rule, 610 replaced
-- it, and the claim was wrong about the collision. Still open: a credit with
-- reference_id NULL is guarded by neither the index (WHERE reference_id IS NOT
-- NULL) nor the in-function check.
COMMENT ON INDEX public.wallet_transactions_user_type_ref_uniq IS
  'Kept for debit rows, where user_id and reference_id are both set. Credit rows carry user_id (610) and are made idempotent by wallet_transactions_credit_ref_uniq on (wallet_id, type, reference_type, reference_id) plus the reference-aware check inside _wallet_credit, not by leaving user_id NULL. A credit with reference_id NULL is covered by neither.';

-- ── postcheck: no assignment guard compares with <> ────────────────────────
-- `driver_id <> v_d` is NULL, not true, when the row's driver_id is NULL, so the
-- refusal branch never fires for an unassigned order. driver_id is set to NULL
-- on reassignment and on cancellation, so this is a reachable state: a captain
-- holding an order id could act on an order that no longer has a captain. Every
-- guard below is IS DISTINCT FROM now, and this check keeps a later whole-body
-- rewrite from putting `<>` back.
DO $check_null_guards$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_f text;
  v_def text;
BEGIN
  FOREACH v_f IN ARRAY ARRAY[
    'public.driver_request_remittance_extension(uuid)',
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)'
  ] LOOP
    v_def := pg_get_functiondef(v_f::regprocedure);
    IF position('IS DISTINCT FROM v_d' in v_def) = 0 THEN
      v_bad := array_append(v_bad, v_f || ' does not compare the assignment with IS DISTINCT FROM');
    END IF;
    IF position('<> v_d' in v_def) > 0 THEN
      v_bad := array_append(v_bad, v_f || ' still compares the assignment with <> and cannot refuse an unassigned order');
    END IF;
  END LOOP;
  IF position('b.merchant_id IS DISTINCT FROM tok.merchant_id' in
              pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'captain_confirm_trip_start compares the token merchant with <>');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '749 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END
$check_null_guards$;

-- ── postcheck: the remittance scan's obligation order is a total order ─────
-- due_at and created_at are not unique - two obligations can share both - and a
-- sort is not stable, so on those keys alone the scan locks tied rows in an
-- order nothing pins and two scans can disagree. The id is what makes the order
-- total; 904 replaces this loop with a set lock that keeps the same three keys.
DO $check_loop_order$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE LOOP' in v_def) = 0 THEN
    RAISE EXCEPTION '749 postcheck: the remittance scan locks its obligation set on keys that are not unique';
  END IF;
END
$check_loop_order$;
