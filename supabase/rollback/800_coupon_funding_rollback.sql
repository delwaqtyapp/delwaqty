-- Rollback for 800: the coupon funder column goes, and the settlement maths goes
-- back to pricing everything off the list price.
--
-- WARNING - what reopens:
-- * a merchant-funded coupon no longer lowers the commission or the shop's
--   credit, so the shop pays commission on money it never received, and the
--   captain's obligation goes back to the pre-coupon subtotal he never collected;
-- * a platform-funded coupon leaves the shop short by the coupon value with
--   nobody owing it - the platform stops booking the discount it paid;
-- * an expired coupon is reported as COUPON_COUPON_EXPIRED again;
-- * a preview screen can no longer call apply_coupon (218's revoke returns).
--
-- WHAT IT DOES NOT DO:
-- * it does not re-settle anything already settled. Past orders keep the money
--   that actually moved;
-- * it keeps the merchant_cash_ledger kind check that accepts 'platform_coupon':
--   rows written under 800 carry that kind, and narrowing the check would fail
--   on live data;
-- * it drops funded_by, which loses which coupons were platform funded. Take a
--   copy first if that matters:
--     CREATE TABLE public.coupons_funded_by_backup AS
--       SELECT id, merchant_id, funded_by FROM public.coupons;
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 1. apply_coupon goes back to being unreachable ──────────────────────
REVOKE ALL ON FUNCTION public.apply_coupon(text, numeric) FROM PUBLIC, anon, authenticated;

-- ─── 2. the expiry prefix goes back ──────────────────────────────────────
DO $rb_expiry$
DECLARE
  v_def text; v_sig regprocedure; v_n integer;
  v_r constant text := $q$      -- 800: redeem_coupon's reasons already start with 'coupon_'
      -- ('coupon_expired'), so this used to raise COUPON_COUPON_EXPIRED.
      raise exception '%', case when upper(v_coupon->>'reason') like 'COUPON[_]%'
                                 then upper(v_coupon->>'reason')
                                 else 'COUPON_' || upper(v_coupon->>'reason') end;$q$;
  v_a constant text := $q$      raise exception 'COUPON_%', upper(v_coupon->>'reason');$q$;
BEGIN
  -- Resolve create_order by name: its argument list has changed since 800 was
  -- written. The count guard is the safety: it refuses rather than picking an
  -- overload, and removing it is not a simplification.
  SELECT count(*) INTO v_n FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: expected exactly 1 public.create_order, found %', v_n;
  END IF;
  SELECT p.oid::regprocedure INTO v_sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  v_def := pg_get_functiondef(v_sig);
  IF position('COUPON[_]%' in v_def) = 0 THEN
    RAISE NOTICE '800 rollback: create_order does not carry the 800 form';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: the create_order anchor is not present exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END
$rb_expiry$;

-- ─── 3. the QR-scan split goes back ──────────────────────────────────────
DO $rb_scan$
DECLARE v_def text;
  v_r3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_m_base numeric;$q$;
  v_a3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric;$q$;
  v_r4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  -- 800: the captain's base (p_goods_total) is what he collected. The
  -- merchant's base is that plus any coupon the platform funded, because the
  -- platform paid that money and still charges its rate on it.
  v_m_base := p_goods_total + COALESCE(public._order_platform_coupon(p_order), 0);
  v_mc := round(v_m_base * v_mr / 100, 2);$q$;
  v_a4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_r5 constant text := $q$  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);
  -- 800: 749 assigns this call's result and raises the merchant's commission
  -- notice only when the ledger row was actually created (`IF v_mw IS NOT NULL`).
  -- The assignment is kept here for that reason: a bare PERFORM would compile
  -- and would silently stop the merchant hearing the amount.
  -- 800: a platform-funded coupon is the platform's share of the bill; pay it
  -- into the shop's goods money, once per order (_merchant_cash_credit is
  -- idempotent per (order, kind)).
  PERFORM public._merchant_cash_credit(p_merchant,
            COALESCE(public._order_platform_coupon(p_order), 0),
            p_order, 'platform_coupon', 'platform-funded coupon', NULL);$q$;
  v_a5 constant text := $q$  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);$q$;
  v_r6 constant text := $q$          'order', p_order, v_m_base, v_mr,
          v_mc, v_m_base - v_mc, 'EGP', 'settled', now())$q$;
  v_a6 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE NOTICE '800 rollback: _749_post_remittance_commissions does not carry the 800 form';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r3, ''))) / length(v_r3) <> 1
     OR (length(v_def) - length(replace(v_def, v_r4, ''))) / length(v_r4) <> 1
     OR (length(v_def) - length(replace(v_def, v_r5, ''))) / length(v_r5) <> 1
     OR (length(v_def) - length(replace(v_def, v_r6, ''))) / length(v_r6) <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: a remittance anchor is not present exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(replace(replace(v_def, v_r3, v_a3), v_r4, v_a4), v_r5, v_a5), v_r6, v_a6);
END
$rb_scan$;

-- ─── 4b. the earnings gate goes back ─────────────────────────────────────
DO $rb_gate$
DECLARE v_def text;
  v_r constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0) - v_credit, 0) > 0 THEN$q$;
  v_a constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position(v_r in v_def) = 0 THEN
    RAISE NOTICE '800 rollback: the earnings gate does not carry the 800 form';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: the earnings gate is not present exactly once';
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END
$rb_gate$;

-- ─── 4. the captain goods base goes back ─────────────────────────────────
DO $rb_goods$
DECLARE v_def text;
  v_r constant text := $q$        -- 800: a coupon is money someone already took off the bill.
        -- The captain only ever collected the discounted goods, so his
        -- obligation is what he holds — never the pre-coupon subtotal.
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);$q$;
  v_a constant text := $q$        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800: a coupon is money' in v_def) = 0 THEN
    RAISE NOTICE '800 rollback: the captain goods base does not carry the 800 form';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: the goods-base anchor is not present exactly once';
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END
$rb_goods$;

-- ─── 5. the merchant commission base goes back ───────────────────────────
DO $rb_base$
DECLARE v_def text; v_hits integer; v_ind text; v_r text; v_a text;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800: a merchant-funded coupon means' in v_def) = 0 THEN
    RAISE NOTICE '800 rollback: the merchant base does not carry the 800 form';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, 'v_order.coupon_id', ''))) / length('v_order.coupon_id');
  IF v_hits > 0 THEN
    v_ind := '        ';
    v_a := v_ind || 'v_gross := COALESCE(v_order.subtotal, 0);';
    v_r := v_ind || E'-- 800: a merchant-funded coupon means the shop set a lower\n'
        || v_ind || E'-- price, so the platform charges its rate on what the customer actually\n'
        || v_ind || E'-- paid for goods. A platform-funded coupon is the platform''s own money,\n'
        || v_ind || E'-- so the base stays the full goods value.\n'
        || v_ind || E'v_gross := COALESCE(v_order.subtotal, 0);\n'
        || v_ind || E'IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0\n'
        || v_ind || E'   AND EXISTS (SELECT 1 FROM public.coupons c\n'
        || v_ind || E'                WHERE c.id = v_order.coupon_id AND c.funded_by = ''merchant'') THEN\n'
        || v_ind || E'  v_gross := GREATEST(v_gross - v_order.discount, 0);\n'
        || v_ind || E'END IF;';
  ELSE
    v_ind := '      ';
    v_a := v_ind || 'v_gross := COALESCE(o.subtotal, 0);';
    v_r := v_ind || E'-- 800: a merchant-funded coupon means the shop set a lower\n'
        || v_ind || E'-- price, so the platform charges its rate on what the customer actually\n'
        || v_ind || E'-- paid for goods. A platform-funded coupon is the platform''s own money,\n'
        || v_ind || E'-- so the base stays the full goods value.\n'
        || v_ind || E'v_gross := COALESCE(o.subtotal, 0);\n'
        || v_ind || E'IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0\n'
        || v_ind || E'   AND EXISTS (SELECT 1 FROM public.coupons c\n'
        || v_ind || E'                WHERE c.id = o.coupon_id AND c.funded_by = ''merchant'') THEN\n'
        || v_ind || E'  v_gross := GREATEST(v_gross - o.discount, 0);\n'
        || v_ind || E'END IF;';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
    RAISE EXCEPTION '800 rollback aborted: the merchant-base anchor is not present exactly once';
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END
$rb_base$;

-- ─── 6. the objects 800 added ────────────────────────────────────────────
DROP FUNCTION IF EXISTS public._order_platform_coupon(uuid);

ALTER TABLE public.coupons DROP CONSTRAINT IF EXISTS coupons_funded_by_matches_merchant;
ALTER TABLE public.coupons DROP CONSTRAINT IF EXISTS coupons_funded_by_check;
ALTER TABLE public.coupons DROP COLUMN IF EXISTS funded_by;

-- ─── 7. postchecks ───────────────────────────────────────────────────────
DO $rb_post$
DECLARE v_n integer; v_def text;
BEGIN
  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '800 rollback postcheck: _order_platform_coupon survived';
  END IF;
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema='public' AND table_name='coupons' AND column_name='funded_by';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '800 rollback postcheck: coupons.funded_by survived';
  END IF;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800:' in v_def) > 0 THEN
    RAISE EXCEPTION '800 rollback postcheck: _record_order_settlement still carries the 800 patch';
  END IF;
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('800:' in v_def) > 0 THEN
    RAISE EXCEPTION '800 rollback postcheck: _749_post_remittance_commissions still carries the 800 patch';
  END IF;
  IF has_function_privilege('authenticated','public.apply_coupon(text,numeric)','EXECUTE') THEN
    RAISE EXCEPTION '800 rollback postcheck: authenticated can still call apply_coupon';
  END IF;
END
$rb_post$;
