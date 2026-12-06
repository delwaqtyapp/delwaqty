-- 800 — a coupon says who funded it, and the settlement maths follows that.
--
-- The model (owner decision 2026-12-05):
--   merchant-funded  the shop set a lower price. Both the commission and the
--                    shop's goods credit are priced off the DISCOUNTED goods.
--   platform-funded  the platform paid the discount. The shop is left whole
--                    (the discount is credited into its goods money) and the
--                    commission is charged on the full goods value, because
--                    the platform paid that money.
-- A coupon never changes what the captain owes: his obligation is always the
-- goods money he actually collected.
--
-- Standing hazard: every new ledger kind now needs an entry in 851's decided-kind list,
-- and nothing enforces that except the from-scratch CI build. A kind added below 851
-- trips 851's tripwire during `supabase db start`, which fails the whole pgTAP job
-- before a single test runs; an environment where 851 has already run never sees it.
-- If that coupling becomes a nuisance, the fix is to move 851's list into a table the
-- guard reads, not to renumber the migration: renumbering above the tripwire means the
-- tripwire never inspects the new kind, which is the one thing it exists to prevent.
--
-- The rule the constraint enforces, in words: a merchant-funded coupon MUST
-- name its shop; a platform-funded coupon MAY name one or may be platform-wide.
-- The invariant is that a coupon cannot contradict the shop it belongs to, not
-- that a platform discount is always platform-wide. (Owner ruling 2026-12-05.)
--
-- Before this, nothing recorded which of the two a coupon is; merchant_id NULL
-- was read as "platform". This migration adds the column, keeps it honest with
-- the shop it belongs to, and drives the settlement off it.
--
-- It carries 772's settlement changes (see the PR body for which parts of 772
-- this replaces and which it keeps) and two smaller repairs on the same path:
--   * an expired coupon reached the app as COUPON_COUPON_EXPIRED, because
--     create_order raised 'COUPON_%' around a reason that already began
--     'coupon_';
--   * apply_coupon was revoked from authenticated by 218, so a preview screen
--     could not call it at all.
--
-- Stacks on 749: the functions patched below are created there. No top-level
-- BEGIN/COMMIT.

-- ─── 1. who funded the coupon ────────────────────────────────────────────
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS funded_by text;

-- Backfill from the only signal that exists today: a coupon with a merchant is
-- that shop's coupon; a coupon with none is the platform's.
UPDATE public.coupons
   SET funded_by = CASE WHEN merchant_id IS NULL THEN 'platform' ELSE 'merchant' END
 WHERE funded_by IS NULL;

ALTER TABLE public.coupons ALTER COLUMN funded_by SET DEFAULT 'merchant';
ALTER TABLE public.coupons ALTER COLUMN funded_by SET NOT NULL;

DO $ck_funder$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.coupons'::regclass AND conname = 'coupons_funded_by_check') THEN
    ALTER TABLE public.coupons ADD CONSTRAINT coupons_funded_by_check
      CHECK (funded_by IN ('merchant','platform'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.coupons'::regclass AND conname = 'coupons_funded_by_matches_merchant') THEN
    -- The column cannot contradict the shop it belongs to: a merchant-funded
    -- coupon must name its shop. A platform-funded coupon may name one (a
    -- platform discount on a single shop's orders is an ordinary promotion) or
    -- name none (a platform-wide one). Nothing else is a contradiction.
    ALTER TABLE public.coupons ADD CONSTRAINT coupons_funded_by_matches_merchant
      CHECK ((funded_by = 'merchant' AND merchant_id IS NOT NULL)
          OR (funded_by = 'platform'));
  END IF;
END
$ck_funder$;

-- ─── 2. the shop's goods-money ledger learns a coupon kind ───────────────
DO $ck_ledger$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%stop_remittance_shortfall%' LOOP
    EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$ck_ledger$;
ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT IF EXISTS merchant_cash_ledger_kind_check;
ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
  CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                  'merchant_borne_excess', 'adjust', 'payout', 'platform_coupon'));

-- ─── 3. the platform's share of this order's bill ────────────────────────
-- Reads funded_by, not merchant_id: a shop coupon the platform funded is a
-- platform cost, and that is exactly the case the old inference got wrong.
CREATE OR REPLACE FUNCTION public._order_platform_coupon(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
  SELECT COALESCE(o.discount, 0)
    FROM public.orders o
    JOIN public.coupons c ON c.id = o.coupon_id
   WHERE o.id = p_order AND c.funded_by = 'platform';
$function$;
REVOKE ALL ON FUNCTION public._order_platform_coupon(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 4. the captain owes the goods money he collected, not the list price ─
DO $p_goods$
DECLARE v_def text; v_new text;
  v_a1 constant text := $q$        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  v_r1 constant text := $q$        -- 800: a coupon is money someone already took off the bill.
        -- The captain only ever collected the discounted goods, so his
        -- obligation is what he holds — never the pre-coupon subtotal.
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800: a coupon is money' in v_def) > 0 THEN
    RAISE NOTICE '800: _record_order_settlement goods base already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '800: _record_order_settlement anchor (goods base) not found exactly once — is 749 applied?';
  END IF;
  EXECUTE replace(v_def, v_a1, v_r1);
END
$p_goods$;

-- ─── 4b. the captain's earnings are gross only where the goods obligation exists ─
-- 749 writes driver_earnings gross when a QR scan will carry the commission, and
-- decides that from subtotal minus the platform credit. Section 4 now subtracts
-- the coupon from the goods obligation too, so a coupon that covers the goods
-- creates no obligation and no scan, and the gross earnings row would leave the
-- captain's commission deferred to a remittance that never runs. The gate uses
-- the same expression as the obligation, so the two cannot disagree.
-- The count guard is the safety: it refuses rather than patching a body it does
-- not recognise, and removing it is not a simplification.
DO $p_gate$
DECLARE v_def text;
  v_a constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN$q$;
  v_r constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0) - v_credit, 0) > 0 THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '800: earnings gate already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '800: the gross-earnings gate is not present exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, v_a, v_r);
  IF position(v_r in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '800 postcheck: the earnings gate patch did not take';
  END IF;
END
$p_gate$;

-- ─── 5. the merchant commission base follows the funder ──────────────────
-- The live line comes from 595 and is written against v_order; 749 does not
-- touch it. Both spellings are accepted so a rename cannot silently skip the
-- patch: whichever form appears exactly once is rewritten, and if neither does,
-- the migration stops.
DO $p_base$
DECLARE
  v_def text;
  v_ind text;
  v_a text;
  v_r text;
  v_hits integer;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800: a merchant-funded coupon means' in v_def) > 0 THEN
    RAISE NOTICE '800: _record_order_settlement commission base already patched';
    RETURN;
  END IF;

  v_hits := (length(v_def) - length(replace(v_def, 'v_gross := COALESCE(v_order.subtotal, 0);', '')))
            / length('v_gross := COALESCE(v_order.subtotal, 0);');
  IF v_hits = 1 THEN
    v_a := '        v_gross := COALESCE(v_order.subtotal, 0);';
    v_ind := '        ';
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
    v_hits := (length(v_def) - length(replace(v_def, 'v_gross := COALESCE(o.subtotal, 0);', '')))
              / length('v_gross := COALESCE(o.subtotal, 0);');
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '800: _record_order_settlement merchant base line not found exactly once (body drifted)';
    END IF;
    v_a := '      v_gross := COALESCE(o.subtotal, 0);';
    v_ind := '      ';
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

  EXECUTE replace(v_def, v_a, v_r);
END
$p_base$;

-- ─── 6. the QR-scan money moment: split the two bases, fund the coupon ───
DO $p_scan$
DECLARE v_def text;
  v_a3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric;$q$;
  v_r3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_m_base numeric;$q$;
  v_a4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_r4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  -- 800: the captain's base (p_goods_total) is what he collected. The
  -- merchant's base is that plus any coupon the platform funded, because the
  -- platform paid that money and still charges its rate on it.
  v_m_base := p_goods_total + COALESCE(public._order_platform_coupon(p_order), 0);
  v_mc := round(v_m_base * v_mr / 100, 2);$q$;
  v_a5 constant text := $q$  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);$q$;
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
  v_a6 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
  v_r6 constant text := $q$          'order', p_order, v_m_base, v_mr,
          v_mc, v_m_base - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('800: the captain''s base' in v_def) > 0 THEN
    RAISE NOTICE '800: _749_post_remittance_commissions already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '800: remittance anchor 1 (declare) not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION '800: remittance anchor 2 (merchant base) not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION '800: remittance anchor 3 (merchant debit) not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1 THEN
    RAISE EXCEPTION '800: remittance anchor 4 (commission row) not found exactly once';
  END IF;
  EXECUTE replace(replace(replace(replace(v_def, v_a3, v_r3), v_a4, v_r4), v_a5, v_r5), v_a6, v_r6);
END
$p_scan$;

-- ─── 7. the expiry code stops doubling its prefix ────────────────────────
DO $expiry$
DECLARE
  v_def text; v_sig regprocedure; v_n integer;
  v_a constant text := $q$      raise exception 'COUPON_%', upper(v_coupon->>'reason');$q$;
  v_r constant text := $q$      -- 800: redeem_coupon's reasons already start with 'coupon_'
      -- ('coupon_expired'), so this used to raise COUPON_COUPON_EXPIRED.
      raise exception '%', case when upper(v_coupon->>'reason') like 'COUPON[_]%'
                                 then upper(v_coupon->>'reason')
                                 else 'COUPON_' || upper(v_coupon->>'reason') end;$q$;
BEGIN
  -- 800: resolve create_order by name, not by a frozen argument list. The
  -- signature has gained parameters since this migration was written, and a
  -- hard-coded regprocedure then fails to resolve at all - which reads as
  -- "the function is missing" when the function is present and unchanged in
  -- the part this patch touches.
  -- The count guard below is the safety: it refuses rather than picking an
  -- overload, so this cannot resolve to the wrong function. Removing it is not
  -- a simplification.
  SELECT count(*) INTO v_n
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '800: expected exactly 1 public.create_order, found %', v_n;
  END IF;
  SELECT p.oid::regprocedure INTO v_sig
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  v_def := pg_get_functiondef(v_sig);
  IF position('COUPON[_]%' in v_def) > 0 THEN
    RAISE NOTICE '800: create_order already carries the single-prefix form';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '800: the create_order coupon raise anchor is not present exactly once (body drifted)';
  END IF;
  EXECUTE replace(v_def, v_a, v_r);
END
$expiry$;

-- ─── 8. a preview screen can call apply_coupon ───────────────────────────
-- 218 took EXECUTE away from every API role. The function is SECURITY DEFINER
-- and only ever redeems for auth.uid(), so authenticated can have it back.
-- anon stays locked out.
REVOKE ALL ON FUNCTION public.apply_coupon(text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apply_coupon(text, numeric) TO authenticated;

-- ─── 9. postchecks ───────────────────────────────────────────────────────
DO $post$
DECLARE v_n integer; v_def text;
BEGIN
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema='public' AND table_name='coupons' AND column_name='funded_by'
     AND is_nullable='NO';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '800 postcheck: coupons.funded_by is missing or nullable';
  END IF;

  SELECT count(*) INTO v_n FROM public.coupons
   WHERE (merchant_id IS NULL AND funded_by <> 'platform')
      OR (merchant_id IS NOT NULL AND funded_by <> 'merchant');
  IF v_n <> 0 THEN
    RAISE EXCEPTION '800 postcheck: % coupons still disagree with their merchant', v_n;
  END IF;

  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NULL THEN
    RAISE EXCEPTION '800 postcheck: _order_platform_coupon is missing';
  END IF;

  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('800: a coupon is money' in v_def) = 0 THEN
    RAISE EXCEPTION '800 postcheck: the captain goods base was not patched';
  END IF;
  IF position('800: a merchant-funded coupon means' in v_def) = 0 THEN
    RAISE EXCEPTION '800 postcheck: the merchant commission base was not patched';
  END IF;

  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '800 postcheck: the remittance split was not patched';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%platform_coupon%') THEN
    RAISE EXCEPTION '800 postcheck: merchant_cash_ledger does not accept a platform_coupon row';
  END IF;

  -- 800 postcheck: resolve create_order by name for the same reason the patch
  -- above does - the argument list has grown since this was written. The count
  -- guard is the safety: it refuses rather than picking an overload, and
  -- removing it is not a simplification.
  SELECT count(*) INTO v_n
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '800 postcheck: expected exactly 1 public.create_order, found %', v_n;
  END IF;
  IF position('COUPON[_]%' in (
       SELECT pg_get_functiondef(p.oid)
         FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'create_order')) = 0 THEN
    RAISE EXCEPTION '800 postcheck: create_order still doubles the coupon prefix';
  END IF;

  IF NOT has_function_privilege('authenticated', 'public.apply_coupon(text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '800 postcheck: authenticated still cannot call apply_coupon';
  END IF;
  IF has_function_privilege('anon', 'public.apply_coupon(text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '800 postcheck: anon can call apply_coupon';
  END IF;
END
$post$;
