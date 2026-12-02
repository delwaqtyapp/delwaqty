-- 616 (money path, needs a reviewer other than the author): close the remaining
-- silent commission-rate paths found by the commissions re-check (N1–N4).
--
-- N1 High: merchant_complete_order (baseline) silently recorded 3% via
--   COALESCE(get_commission_rate('merchant', ...), 3). Now a missing rate
--   RAISES 'COMMISSION_RATE_MISSING merchant' (595 pattern) and the whole
--   completion rolls back, so the order stays open instead of settling at a
--   made-up 3%. Ownership check now uses _is_merchant_owner_only (589
--   pattern) instead of is_merchant_owner: the regional-admin conflation
--   (finding 12) is closed for this path here, because Area D's 607 swap
--   would otherwise be silently reverted if 616 landed after 607. 607's
--   swap loop skips an already-patched body cleanly (v_cnt = 0 branch).
-- N2 High: legacy complete_delivery(uuid) (533 body) is a third silent-rate
--   path — COALESCE(..., 0), unrounded commission, gross = total_amount
--   (includes the delivery fee), no ON CONFLICT. 591 already revoked EXECUTE
--   from authenticated (service_role only) and no in-repo caller exists
--   (Dart calls only the 5-arg ride overload; tests use the ride overload).
--   The function is DROPPED. Its owner-only LEGACY_RETIRED gate is gone
--   with it; no-ride assignments must use complete_delivery_no_code.
-- N3 Medium: platform_commission_for_reference was a writer disguised as a
--   reader — granted to authenticated, INSERTs a platform_commissions row on
--   every call using total_amount as gross and currency 'EGP' (migration 500
--   rewrote the baseline 'SAR' body to EGP; the app has not launched in
--   Saudi Arabia, so EGP is the only currency in use). No caller
--   exists anywhere in the repo (SQL, Dart, Edge Functions, web). DROPPED.
--   Readers should use my_order_commission / platform_commissions SELECT.
-- N4 Medium: direct orders never appeared in platform_commissions /
--   my_order_commission — _direct_commission_post wrote only the merchant
--   ledger. 604 (platform branch, not yet merged) routes the post through
--   get_commission_rate with fail-loud but adds no platform row. This
--   migration redefines _direct_commission_post from the 604 body verbatim
--   plus a platform_commissions INSERT for both legs (merchant 'order' row
--   on subtotal, driver 'order_driver' row on the delivery fee/quote),
--   ON CONFLICT DO NOTHING, currency EGP like settlement. If 604 never
--   lands, 616 also carries its fail-loud + confirmed-only behaviour; if
--   604 lands first, 616 re-applies the same body plus the rows.
--
-- Apply order: 604 first, then 616. The number is 616 (not 600) so that a
-- sorted apply (CI, a fresh database) runs it after 604 and 607; 604 redefines
-- _direct_commission_post and would otherwise replace the N4 rows added here.
--
-- Guard note: md5 A0 pins are not used here — the repo's own recorded pins
-- do not reproduce from file text (591's pin for complete_delivery(uuid)
-- still differs from the md5 of the body extracted from the migration
-- files at HEAD 1da91534). The platform branch's pin did reproduce once
-- re-pinned to raw md5(prosrc) in its 604 renumber (see that migration's
-- A0 note). Guards below are structural position() checks on the known
-- pre-fix bodies, plus idempotency markers.
-- Re-runnable. No top-level BEGIN/COMMIT (applier wraps).
DO $a0$
DECLARE
  v_src text;
BEGIN
  -- N1: merchant_complete_order must be the known baseline body (3% fallback)
  -- or already fail-loud (616 applied).
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '616 A0: merchant_complete_order(uuid) is missing';
  END IF;
  IF position('COMMISSION_RATE_MISSING' IN v_src) = 0
     AND position(', 3)' IN v_src) = 0 THEN
    RAISE EXCEPTION '616 A0: merchant_complete_order changed since review; re-review before applying';
  END IF;

  -- N2: legacy complete_delivery(uuid) must be the known 533 body
  -- (LEGACY_RETIRED gate) or already dropped.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.complete_delivery(uuid)'::regprocedure;
  IF v_src IS NOT NULL AND position('LEGACY_RETIRED' IN v_src) = 0 THEN
    RAISE EXCEPTION '616 A0: complete_delivery(uuid) changed since review; re-review before applying';
  END IF;

  -- N3: platform_commission_for_reference must be the known 500 body
  -- ('EGP') or already dropped. Migration 500 changed only the currency
  -- literal (SAR -> EGP, 2 lines, same length; baseline md5(prosrc)
  -- 5034c51e…, 500 md5(prosrc) aaa1b5ca…). Per owner decision 2026-12-02:
  -- EGP only — the app has not launched in Saudi Arabia, so a 'SAR' body
  -- is no longer accepted and must be re-reviewed, not silently passed.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.platform_commission_for_reference(text, uuid)'::regprocedure;
  IF v_src IS NOT NULL
     AND position('''EGP''' IN v_src) = 0 THEN
    RAISE EXCEPTION '616 A0: platform_commission_for_reference changed since review; re-review before applying';
  END IF;

  -- N4: _direct_commission_post must be the 533 body (global settings) or
  -- the 604 body (single source + fail-loud) or already the 616 body.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '616 A0: _direct_commission_post(uuid) is missing';
  END IF;
  IF position('merchant_wallet_settings' IN v_src) = 0
     AND position('604_PLATFORM_TOP_VULNS' IN v_src) = 0
     AND position('616_COMMISSIONS_N1_N4' IN v_src) = 0 THEN
    RAISE EXCEPTION '616 A0: _direct_commission_post changed since review; re-review before applying';
  END IF;
END $a0$;

-- ── N1: merchant_complete_order — fail loud on a missing rate ──────────────
CREATE OR REPLACE FUNCTION public.merchant_complete_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_merchant_uid uuid;
  v_merchant_type text;
  v_rate numeric;
  v_commission numeric;
BEGIN
  -- 616_COMMISSIONS_N1_N4
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF NOT public._is_merchant_owner_only(v_order.merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF v_order.status = 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_DONE');
  END IF;
  IF v_order.status NOT IN ('ready','delivering') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'BAD_STATE');
  END IF;
  -- Ride-linked orders complete through the driver handoff flow,
  -- which verifies the recipient OTP and records both legs.
  IF EXISTS (SELECT 1 FROM public.rides r WHERE r.order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'USE_ASSIGNED_DELIVERY_FLOW');
  END IF;

  UPDATE public.orders
     SET status = 'delivered', updated_at = now()
   WHERE id = p_order_id;

  -- Merchant leg: subtotal minus the merchant commission rate.
  SELECT owner_user_id, type INTO v_merchant_uid, v_merchant_type
    FROM public.merchants WHERE id = v_order.merchant_id;
  -- 616 N1: a missing rate now fails loud (595 pattern) instead of silently
  -- recording 3%. The raise rolls the status update above back with it,
  -- so the order stays open and the gap is visible and fixable.
  v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant/% USING ERRCODE = ''P0001''', v_merchant_uid;
  END IF;
  v_commission := public.calculate_commission(COALESCE(v_order.subtotal,0), v_rate);
  INSERT INTO public.platform_commissions(
      member_id, reference_type, reference_id, gross_amount, commission_rate,
      commission_amount, net_amount, currency, status)
  VALUES (
      v_merchant_uid, 'order', p_order_id, COALESCE(v_order.subtotal,0), v_rate,
      v_commission, COALESCE(v_order.subtotal,0) - v_commission,
      'EGP', 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_complete_order(uuid) FROM PUBLIC;

-- ── N2: drop the legacy order-level complete_delivery(uuid) ────────────────
-- 591 revoked it from app roles; no in-repo caller remains (Dart and tests
-- use only the 5-arg ride overload and complete_delivery_no_code).
DROP FUNCTION IF EXISTS public.complete_delivery(uuid);

-- ── N3: drop the writer disguised as a reader ─────────────────────────────
-- No caller exists anywhere in the repo (SQL, Dart, Edge Functions, web).
DROP FUNCTION IF EXISTS public.platform_commission_for_reference(text, uuid);

-- ── N4: direct commission also posts platform_commissions rows ─────────────
-- Body is the 604 rewrite verbatim (single-source rates, fail-loud, debit
-- only on 'confirmed'), plus the platform rows. If 604 never lands, this
-- also carries its behaviour; if 604 lands first, this re-applies the same
-- body plus the rows.
CREATE OR REPLACE FUNCTION public._direct_commission_post(p_order_id uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE; d public.order_direct_payments%ROWTYPE;
  v_m numeric; v_d numeric; v_base numeric;
  v_m_rate numeric; v_d_rate numeric;
  v_merchant_owner uuid; v_driver_uid uuid;
BEGIN
  -- 616_COMMISSIONS_N1_N4 (body from 604_PLATFORM_TOP_VULNS)
  -- Lock order everywhere: orders row first, then the account row (inside _mwallet_post).
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.merchant_id IS NULL THEN RETURN; END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  -- 604: debit only on the settled state. 'confirmed' is the only state in
  -- which the merchant was actually paid; awaiting_quote, awaiting_payment,
  -- paid_marked and disputed have not settled, so they post nothing.
  IF NOT FOUND OR d.state IS DISTINCT FROM 'confirmed' THEN RETURN; END IF;

  -- 604: rate from the commission single source (590), not the global
  -- merchant_wallet_settings percentages. A missing rate fails loud (595
  -- pattern) instead of silently recording 0%.
  SELECT owner_user_id INTO v_merchant_owner FROM public.merchants WHERE id = o.merchant_id;
  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);
  IF v_m_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant/direct_payment/% USING ERRCODE = ''P0001''', v_merchant_owner;
  END IF;
  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);
  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);
  -- 616 N4: rows are written as 'settled' (fulfilled_at = now()), never
  -- 'computed': the commission was debited from the merchant wallet just
  -- above, and the merchant already paid the driver directly, so
  -- finalize_driver_earnings (which pays out every 'computed', unlinked row
  -- by member_id) must not see these rows or the driver is paid twice.
  -- 616 N4: direct orders must also appear in platform_commissions /
  -- my_order_commission, like settlement-written orders. _record_order_settlement
  -- returns early for direct orders, so this is the only place the row lands.
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES (v_merchant_owner, 'order', p_order_id, COALESCE(o.subtotal, 0), v_m_rate,
          v_m, COALESCE(o.subtotal, 0) - v_m, 'EGP', 'settled', now())
  ON CONFLICT (reference_type, reference_id) DO NOTHING;
  IF o.driver_id IS NOT NULL THEN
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
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_commission_post(uuid) FROM PUBLIC, anon, authenticated;

-- 604 guard, repeated for this migration's new dependency: settlement must
-- refuse to run without open-ended merchant + driver rules.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND NOT EXISTS (
    SELECT 1 FROM public.commission_rules
     WHERE entity_type = 'account_type' AND entity_key = 'merchant'
       AND is_active AND effective_to IS NULL) THEN
    RAISE EXCEPTION '616: open-ended merchant commission rule is missing; cannot apply direct-commission fail-loud';
  END IF;
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND NOT EXISTS (
    SELECT 1 FROM public.commission_rules
     WHERE entity_type = 'account_type' AND entity_key = 'driver'
       AND is_active AND effective_to IS NULL) THEN
    RAISE EXCEPTION '616: open-ended driver commission rule is missing; cannot apply direct-commission fail-loud';
  END IF;
END $guard$;

-- EGP only (owner decision 2026-12-02): the app has not launched in Saudi
-- Arabia, so no 'SAR' anywhere. The baseline stamped currency DEFAULT
-- 'SAR' on every money table; a writer that omits currency would silently
-- record SAR rows. Flip the defaults to 'EGP' (writers already pass EGP
-- explicitly, so this only closes the silent fallback). Re-runnable: SET
-- DEFAULT to the same value is a no-op on repeat runs.
ALTER TABLE public.commission_rules ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.platform_commissions ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.platform_settlements ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.regional_collections ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.topup_requests ALTER COLUMN currency SET DEFAULT 'EGP';
