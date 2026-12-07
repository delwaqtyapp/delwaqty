-- 1096 — a coupon is money already taken off the bill, everywhere the money is computed.
--
-- create_order (221:137-148) prices the coupon into orders.discount and sets
-- orders.total_amount = subtotal + delivery_fee - discount, so the customer handed the
-- captain the discounted goods money. Nothing downstream read the discount, and the same
-- wrong base was written in four places:
--
--   * _record_order_settlement  goods obligation  = subtotal          (captain owed list price)
--   * _record_delivery_earnings goods obligation  = subtotal          (same, cash path)
--   * _record_order_settlement  merchant base     = subtotal          (commission on money the
--   * _record_delivery_earnings merchant base     = subtotal           shop never received)
--   * _749_post_remittance_commissions            = p_goods_total      (the debit and the row)
--
-- On a 90 goods bill with a 9 coupon the captain was obliged to remit 90 while holding 81, and
-- a shop that funded its own coupon paid 3% on 90 instead of on 81.
--
-- The rule, per funder (coupons.merchant_id tells them apart; create_order sets
-- orders.discount to the coupon's own discount, one coupon per order):
--
--   merchant-funded   subtotal 90, coupon 9, customer pays 81 goods + 15 delivery
--     captain obligation      81.00   (what he actually collected)
--     merchant commission     3% of 81.00 = 2.43
--
--   platform-funded   same numbers
--     captain obligation      81.00
--     merchant commission     3% of 90.00 = 2.70   (the platform paid that 9)
--     shop goods credit       +9.00 into the shop's cash ledger as 'platform_coupon'
--
-- A coupon never changes what the captain owes: his obligation is always the goods money he
-- holds. A platform-funded coupon does change the merchant's commission base, because the
-- platform paid that money and still charges its rate on it.
--
-- Applies on top of 749 (and 595's _record_delivery_earnings). Every patch below is anchored
-- string surgery on the body the target actually has: each anchor must appear exactly once or
-- the file refuses and changes nothing. Re-running it is a NOTICE, not a second patch.
-- No top-level BEGIN/COMMIT.

-- ─── 1. who funded the coupon on this order ──────────────────────────────────────────────
-- 0 when there is no coupon or the shop funded it; the coupon value when the platform did.
CREATE OR REPLACE FUNCTION public._order_platform_coupon(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(o.discount, 0)
    FROM public.orders o
    JOIN public.coupons c ON c.id = o.coupon_id
   WHERE o.id = p_order AND c.merchant_id IS NULL;
$function$;
REVOKE ALL ON FUNCTION public._order_platform_coupon(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 2. the shop's cash ledger learns a coupon kind ──────────────────────────────────────
-- The installed CHECK also allows 'gift_cover', and the file that adds it is 851, not 395:
-- 851_wallet_accounting.sql:159-176 reads the live CHECK, appends 'gift_cover' and re-adds the
-- constraint, which is why the list is read rather than retyped here too. 395 writes kind sets on
-- the credit and apology ledgers ('grant'/'spend'/'restore', 'delay_apology_credit') and never
-- writes merchant_cash_ledger at all. The replacement carries every kind the current constraint
-- has plus 'platform_coupon': a rewrite that drops a kind silently rejects rows another file writes.
DO $ck$
DECLARE c RECORD; v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND conname = 'merchant_cash_ledger_kind_check';
  IF v_def IS NOT NULL AND position('platform_coupon' in v_def) > 0 THEN
    RAISE NOTICE '1096: merchant_cash_ledger already accepts platform_coupon';
  ELSE
    FOR c IN SELECT conname FROM pg_constraint
              WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
                AND pg_get_constraintdef(oid) LIKE '%stop_remittance_shortfall%' LOOP
      EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c.conname);
    END LOOP;
    ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
      CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                      'merchant_borne_excess', 'adjust', 'payout', 'gift_cover',
                      'platform_coupon'));
  END IF;
END
$ck$;

-- ─── 3. _record_order_settlement: the captain owes the goods he collected ────────────────
DO $p1$
DECLARE v_def text; v_new text;
  v_a constant text := $q$        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  v_r constant text := $q$        -- 1096: a coupon is money someone already took off the bill.
        -- The captain only ever collected the discounted goods, so his obligation
        -- is what he holds, never the pre-coupon subtotal.
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('1096: a coupon is money' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_order_settlement goods base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: _record_order_settlement anchor (goods base) not found exactly once - is 749 the body this target has?';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p1$;

-- ─── 4. _record_order_settlement: the merchant base follows the funder ───────────────────
DO $p2$
DECLARE v_def text; v_new text;
  v_a constant text := $q$      v_gross := COALESCE(o.subtotal, 0);$q$;
  v_r constant text := $q$      -- 1096: a merchant-funded coupon means the shop set a lower
      -- price, so the platform charges its rate on what the customer actually paid for goods.
      -- A platform-funded coupon is the platform's own money, so the base stays the full
      -- goods value.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id AND c.merchant_id IS NOT NULL) THEN
        v_gross := GREATEST(v_gross - o.discount, 0);
      END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('1096: a merchant-funded coupon means' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_order_settlement merchant base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: _record_order_settlement anchor (merchant base) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p2$;

-- ─── 4b. the platform's coupon is paid at delivery, not only at the scan ─────────────────
-- A fully coupon-funded order has no goods obligation, so 749 never issues a remittance
-- token for it (a token needs an open 'goods' obligation) and the scan never runs. The
-- credit therefore has to land where the order settles. Whether the platform funded the
-- coupon is read from the base section 4 just computed - a platform-funded base is the full
-- subtotal - and the amount from orders.discount, which no admin can edit.
-- _merchant_cash_credit is idempotent per (order, kind), so the scan's copy in section 7
-- cannot pay it a second time.
DO $p2b$
DECLARE v_def text;
  v_a constant text := $q$      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_merchant_uid, 'order', p_order_id, v_gross, v_rate, v_commission,
              v_gross - v_commission, v_currency, 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;$q$;
  v_r constant text := $q$      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_merchant_uid, 'order', p_order_id, v_gross, v_rate, v_commission,
              v_gross - v_commission, v_currency, 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;
      -- 1096: the platform's coupon is paid to the shop here, at settlement, and not only
      -- at the remittance scan: a fully coupon-funded order has no goods obligation, so no
      -- token is issued for it and the scan never runs.
      IF COALESCE(v_gross, 0) >= COALESCE(o.subtotal, 0) AND COALESCE(o.discount, 0) > 0 THEN
        PERFORM public._merchant_cash_credit(o.merchant_id, o.discount, p_order_id,
                                             'platform_coupon', 'platform-funded coupon', NULL);
      END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('1096: the platform''s coupon is paid to the shop here' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_order_settlement platform coupon credit already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: settlement merchant commission row anchor not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END IF;
END
$p2b$;

-- ─── 4c. the GROSS/NET test for the captain's delivery earnings follows the obligation ───
-- 749 writes the captain's delivery earnings GROSS only where the QR scan will carry the
-- commission debit, and the scan needs an open 'goods' obligation to exist. Its test asked
-- whether the goods money net of the platform gift was above zero, which was the whole of
-- the obligation before 1096. After 1096 the obligation is net of the coupon as well, so a
-- fully coupon-funded order - obligation zero, no token, no scan - was still written GROSS:
-- the captain kept a delivery fee with no commission charged against it anywhere, and the
-- platform paid that commission out of its own pocket.
DO $p2c$
DECLARE v_def text;
  v_a constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN$q$;
  v_r constant text := $q$  -- 1096: the scan needs a goods obligation to exist, and the obligation is now
  -- net of the coupon as well as the platform gift. A fully coupon-funded order has no
  -- obligation, so it never gets a token: writing GROSS there would record the delivery fee
  -- with no commission charged against it anywhere.
  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0) - v_credit, 0) > 0 THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('1096: the scan needs a goods obligation to exist' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_order_settlement gross/net test already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: gross/net anchor not found exactly once - 749 may have moved it';
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END IF;
END
$p2c$;

-- ─── 5. _record_delivery_earnings: the same merchant base, on the delivery-time row ───────
-- The row this writes is the one _749_post_remittance_commissions later settles, and that
-- settle only moves the status. A wrong base here is a wrong commission row forever.
DO $p3$
DECLARE v_def text; v_new text;
  v_a constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);$q$;
  v_r constant text := $q$        -- 1096: a merchant-funded coupon means the shop set a lower
        -- price; the platform charges its rate on what the customer actually paid for goods.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND EXISTS (SELECT 1 FROM public.coupons c
                        WHERE c.id = v_order.coupon_id AND c.merchant_id IS NOT NULL) THEN
          v_gross := GREATEST(v_gross - v_order.discount, 0);
        END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('1096: a merchant-funded coupon means the shop set a lower' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_delivery_earnings merchant base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: _record_delivery_earnings anchor (merchant base) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p3$;

-- ─── 6. _record_delivery_earnings: the goods obligation on the cash path ──────────────────
DO $p4$
DECLARE v_def text; v_new text;
  v_a constant text := $q$          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;
  v_r constant text := $q$          -- 1096: the captain collected the discounted goods.
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0) - COALESCE(v_order.discount, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('1096: the captain collected the discounted goods' in v_def) > 0 THEN
    RAISE NOTICE '1096: _record_delivery_earnings goods base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1096: _record_delivery_earnings anchor (goods base) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p4$;

-- ─── 7. the QR-scan money moment: split the two bases, pay the platform's coupon ─────────
-- Three things are decided here, and they are decided from frozen facts rather than from
-- whatever the coupon row says today:
--
--   * the merchant's base is read off this order's own commission row, written at delivery,
--     so an obligation written before 1096 (which stores the pre-coupon subtotal) is never
--     charged the discount twice, and an admin edit to coupons.merchant_id after delivery
--     cannot change what the shop is charged;
--   * the platform's coupon is paid above the zero-goods return, because a fully
--     coupon-funded order has no goods obligation and would otherwise never reach it;
--   * whether the platform funded the coupon is read from that frozen base (platform-funded
--     means the base is the full subtotal) and the amount from orders.discount, which no
--     admin can edit.
DO $p5$
DECLARE v_def text; v_new text;
  v_a3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric;$q$;
  v_r3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_m_base numeric; v_pc numeric;$q$;
  v_a0 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_r0 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
  -- 1096: the platform's coupon is money the platform owes the shop for goods nobody paid
  -- for, so it is paid here, above the zero-goods return. Who funded it is read from the
  -- frozen base on this order's commission row (a platform-funded base is the full
  -- subtotal) and the amount from orders.discount, because coupons.merchant_id is an
  -- admin-editable column: recomputing from it would let one edit after delivery turn a
  -- shop-funded coupon into a platform-funded one and pay the shop for its own discount.
  SELECT CASE WHEN COALESCE(pc.gross_amount, -1) >= COALESCE(o.subtotal, 0)
              THEN COALESCE(o.discount, 0) ELSE 0 END
    INTO v_pc
    FROM public.orders o
    LEFT JOIN public.platform_commissions pc
      ON pc.reference_type = 'order' AND pc.reference_id = o.id
   WHERE o.id = p_order;
  IF COALESCE(v_pc, 0) > 0 THEN
    PERFORM public._merchant_cash_credit(p_merchant, v_pc, p_order, 'platform_coupon',
                                         'platform-funded coupon', NULL);
  END IF;
  IF p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_a4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_r4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  -- 1096: the merchant's base is decided once, at delivery, and written on this order's
  -- commission row. The scan reads that base instead of recomputing it from p_goods_total
  -- plus today's coupon: an obligation written before 1096 already stores the pre-coupon
  -- subtotal, so adding the coupon to it counts the discount twice (90 + 9 = 99, a
  -- commission of 2.97 on a bill of 81), and coupons.merchant_id is editable, so
  -- recomputing here would let an edit after delivery change what the shop is charged.
  -- An order with no delivery-time row gets the base from its own pricing, which is fixed
  -- when the order is created: goods minus discount, plus the coupon when the platform
  -- funded it.
  SELECT pc.gross_amount INTO v_m_base
    FROM public.platform_commissions pc
   WHERE pc.reference_type = 'order' AND pc.reference_id = p_order;
  IF v_m_base IS NULL THEN
    SELECT GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0)
           + CASE WHEN EXISTS (SELECT 1 FROM public.coupons c
                                WHERE c.id = o.coupon_id AND c.merchant_id IS NULL)
                  THEN COALESCE(o.discount, 0) ELSE 0 END
      INTO v_m_base
      FROM public.orders o WHERE o.id = p_order;
  END IF;
  v_m_base := COALESCE(v_m_base, 0);
  v_mc := round(v_m_base * v_mr / 100, 2);$q$;
  -- 894 turned the bare PERFORM into an assignment so the merchant can be told the balance.
  -- The credit that used to sit after this line now sits above the zero-goods return, where
  -- a fully coupon-funded order can still reach it.
  v_a5 constant text := $q$  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);$q$;
  v_a6 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
  v_r6 constant text := $q$          'order', p_order, v_m_base, v_mr,
          v_mc, v_m_base - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('1096: the merchant''s base is decided once' in v_def) > 0 THEN
    RAISE NOTICE '1096: _749_post_remittance_commissions already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a0, ''))) / length(v_a0) <> 1 THEN
      RAISE EXCEPTION '1096: remittance anchor 0 (zero-goods return) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '1096: remittance anchor 1 (declare) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
      RAISE EXCEPTION '1096: remittance anchor 2 (merchant base) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
      RAISE EXCEPTION '1096: remittance anchor 3 (merchant debit) not found exactly once - 894 may have moved it again';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1 THEN
      RAISE EXCEPTION '1096: remittance anchor 4 (commission row) not found exactly once';
    END IF;
    v_new := replace(replace(replace(replace(v_def, v_a3, v_r3), v_a0, v_r0), v_a4, v_r4), v_a6, v_r6);
    EXECUTE v_new;
  END IF;
END
$p5$;

-- ─── 8. postchecks: against the catalog, not against what this file believes ─────────────
DO $post$
DECLARE v_def text; v_kinds text; v_n int;
BEGIN
  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NULL THEN
    RAISE EXCEPTION '1096 postcheck: _order_platform_coupon is missing';
  END IF;

  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('1096: a coupon is money' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: _record_order_settlement goods base was not patched';
  END IF;
  IF position('1096: a merchant-funded coupon means' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: _record_order_settlement merchant base was not patched';
  END IF;
  IF position('1096: the platform''s coupon is paid to the shop here' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the settlement platform coupon credit was not patched';
  END IF;
  IF position('1096: the scan needs a goods obligation to exist' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the gross/net test still ignores the coupon';
  END IF;

  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('1096: a merchant-funded coupon means the shop set a lower' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: _record_delivery_earnings merchant base was not patched';
  END IF;
  IF position('1096: the captain collected the discounted goods' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: _record_delivery_earnings goods base was not patched';
  END IF;

  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('1096: the merchant''s base is decided once' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the remittance merchant base was not patched';
  END IF;
  IF position('v_m_base := COALESCE(v_m_base, 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the merchant base is not read from the order''s own commission row';
  END IF;
  IF position('1096: the platform''s coupon is money the platform owes the shop' in v_def) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the platform coupon credit does not sit above the zero-goods return';
  END IF;

  SELECT pg_get_constraintdef(oid) INTO v_kinds
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%platform_coupon%';
  IF v_kinds IS NULL THEN
    RAISE EXCEPTION '1096 postcheck: merchant_cash_ledger does not accept a platform_coupon row';
  END IF;
  IF position('gift_cover' in v_kinds) = 0 THEN
    RAISE EXCEPTION '1096 postcheck: the kind check lost gift_cover, which 851 adds (851_wallet_accounting.sql:159-176)';
  END IF;
  SELECT count(*) INTO v_n FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%platform_coupon%';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1096 postcheck: % constraints allow platform_coupon, expected exactly 1', v_n;
  END IF;
END
$post$;

-- ─── 9. the base the scan reads is one row per order, and that is a constraint ───────────────
-- Section 7 reads the merchant's base with SELECT ... INTO from platform_commissions by
-- (reference_type, reference_id). That is exactly one row only because a unique constraint in the
-- baseline says so: SELECT INTO takes one row and says nothing when it has several. Nothing here
-- asserted it, so the base the whole scan rests on could become whichever row the planner
-- returned, with every check above still green. Asserted by shape and not by name, because a
-- constraint with the right name and the wrong columns is the same failure as a dropped one.
-- (SELECT ... INTO STRICT is not the fix: it would also raise on zero rows, and zero rows is the
-- legitimate "no delivery-time row yet" path at section 7's fallback.)
DO $one_row$
DECLARE
  v_n int; v_found text;
BEGIN
  SELECT count(*) INTO v_n
    FROM pg_constraint c
   WHERE c.conrelid = 'public.platform_commissions'::regclass
     AND c.contype = 'u'
     AND (SELECT array_agg(a.attname::text ORDER BY a.attname)
            FROM unnest(c.conkey) AS k(attnum)
            JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum)
         = ARRAY['reference_id', 'reference_type'];
  IF v_n <> 1 THEN
    SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), ' | ') INTO v_found
      FROM pg_constraint
     WHERE conrelid = 'public.platform_commissions'::regclass AND contype = 'u';
    RAISE EXCEPTION '1096: % unique constraints on platform_commissions cover exactly (reference_type, reference_id), expected 1 - the scan reads one commission row per order only while that holds. Found: %',
      v_n, COALESCE(v_found, 'no unique constraint at all');
  END IF;
END
$one_row$;
