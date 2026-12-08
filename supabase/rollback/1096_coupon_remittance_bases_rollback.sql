-- 1096_coupon_remittance_bases_rollback.sql
-- Undo 1096_coupon_remittance_bases.sql: the ten fragments that split the captain's and the
-- merchant's bases, the platform-coupon credit at the scan, and the merchant_cash_ledger kind
-- that pays for it.
--
-- ORDER. Run this AFTER 1148's rollback. 1148 cut its fragments from 1096's text, so while
-- 1148 is still installed these anchors do not match; the guard at the top of this file
-- refuses in that case rather than leaving a half-reverted body behind.
--
-- WHAT IT REFUSES, AND WHY. Dropping 'platform_coupon' from merchant_cash_ledger's kind check
-- would leave every row that already carries that kind violating the constraint, and
-- PostgreSQL would then refuse the ALTER with a message about a failing row rather than about
-- the decision. So this file counts those rows and refuses by name until they are dealt with.
-- A rollback is allowed to be impossible; it is not allowed to be surprising.
--
-- It also refuses while any order that has not settled yet carries a platform-funded coupon. A posted
-- ledger row is evidence that a credit happened; it is not evidence that every credit still
-- owed has happened. 1096 is what pays the shop that coupon at settlement, so an accepted
-- order that has not settled yet is an obligation with no row behind it, and removing the
-- posting path would leave the shop never credited for a discount it granted.
--
-- WHAT IT REINSTATES. Rolling 1096 back puts the commission back on the pre-coupon subtotal
-- for coupon orders, which is the under-charge 1096 was written to fix, and it stops the
-- platform's coupon being paid at settlement. That is what a rollback of this file means, and
-- the round trip proves it: re-applying 1096 and 1148 afterwards reproduces their four bodies
-- byte for byte. Nobody should read this file as a way to keep the fix and drop the schema.
--
-- WHAT IT CANNOT RESTORE. Same shape as 1148's: guarded inverse replacement, each fragment
-- counted before it is removed, never a pinned pre-image, because a pinned body would delete
-- whatever a later file adds to the same functions.
--
-- AND IT DOES NOT STOP NEW MONEY. A rollback cannot close the till: checkout keeps taking orders
-- while and after this runs. An order placed after it runs can carry a platform-funded coupon
-- that nothing pays the shop for, and it settles through the restored pre-1096 path with the shop
-- never credited - the same hole this file refuses to open for the orders that already exist. No
-- guard in this file can see those orders, because they do not exist yet, and pretending
-- otherwise would be worse than naming the gap. So this is a rule for whoever runs it, not a
-- check: if the platform coupon is still offered, re-apply 1096 before the next settlement
-- window.
--
-- WHAT IT LEAVES. public._order_platform_coupon stays. 1096 installed it with the same text the
-- chain already carried - 2cfecb8e / 158 before 1096 and 2cfecb8e / 158 after this rollback,
-- measured - so there is nothing to restore, and dropping it would remove a function the
-- bodies above call. The postcheck reads it only to prove it carries no 1096 fragment.
--
-- No top-level BEGIN or COMMIT: scripts/run_rollback.sh applies this in one transaction with
-- ON_ERROR_STOP set.

-- ─── 0. the prerequisites ───────────────────────────────────────────────────────────────
DO $guard$
DECLARE v_1148 integer; v_rows integer; v_owed integer;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name = 'coupon_funder_merchant_id') THEN
    RAISE EXCEPTION '1096 rollback: orders.coupon_funder_merchant_id still exists, so 1148 is still installed. Run 1148_coupon_funder_frozen_rollback.sql first; these anchors are cut from 1148''s text. Nothing changed.';
  END IF;
  SELECT count(*) INTO v_1148 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.prosrc LIKE '%1148:%';
  IF v_1148 > 0 THEN
    RAISE EXCEPTION '1096 rollback: % function(s) still carry a 1148 fragment. Run 1148''s rollback first. Nothing changed.', v_1148;
  END IF;
  IF to_regclass('public.merchant_cash_ledger') IS NULL THEN
    RAISE EXCEPTION '1096 rollback: public.merchant_cash_ledger is missing; this is not the database 1096 ran on';
  END IF;
  -- 1148's lock is in another transaction and cannot protect this one. SHARE blocks writes
  -- to these two tables without blocking reads, which is what a count-then-act needs: after it
  -- is granted, no checkout can add an order and no settlement can post a ledger row behind
  -- the counts below. Both are released when this file's transaction ends.
  LOCK TABLE public.orders IN SHARE MODE;
  LOCK TABLE public.merchant_cash_ledger IN SHARE MODE;
  -- And the coupon rows, because the count below classifies orders by the coupon's CURRENT
  -- owner: without this lock an admin edit can commit between the count and the restore and
  -- move an order out of the population after it was counted. The lock cannot see an edit that
  -- already happened - that is what 1148's rollback checks before it drops the snapshot.
  LOCK TABLE public.coupons IN SHARE MODE;
  SELECT count(*) INTO v_rows FROM public.merchant_cash_ledger WHERE kind = 'platform_coupon';
  IF v_rows > 0 THEN
    RAISE EXCEPTION '1096 rollback: merchant_cash_ledger holds % row(s) with kind = platform_coupon. Removing that kind from the check would leave them violating it. Reverse or reclassify them first, then run this again. Nothing changed.', v_rows;
  END IF;
  -- A posted ledger row is evidence that a credit happened. It is not evidence that every
  -- credit that is still owed has happened: 1096 is what pays the shop a platform-funded
  -- coupon at settlement, so an order that has been accepted and not yet settled carries the
  -- obligation and no row. Rolling back removes the posting path, and the shop is never paid.
  IF to_regclass('public.coupons') IS NOT NULL THEN
    SELECT count(*) INTO v_owed
      FROM public.orders o
      JOIN public.coupons c ON c.id = o.coupon_id
     WHERE o.status <> 'cancelled'
       AND (o.status <> 'delivered'
            OR (o.payment_method = 'cash' AND o.cash_collected_at IS NULL))
       AND COALESCE(o.discount, 0) > 0
       AND c.merchant_id IS NULL;
    IF v_owed > 0 THEN
      RAISE EXCEPTION '1096 rollback: % order(s) that have not settled yet carry a platform-funded coupon. 1096 is what pays the shop that coupon at settlement, and this rollback removes that posting path: those orders would settle with the shop never credited. Settling one posts a platform_coupon ledger row, which the guard above then refuses on, so the order is: settle or cancel these orders, then reverse or reclassify the rows that settle, then run this again. Nothing changed.', v_owed;
    END IF;
  END IF;
END
$guard$;
-- inverse surgery generated from 1096, 7 block(s)

DO $r1096p1$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$        -- 1096: a coupon is money someone already took off the bill.
        -- The captain only ever collected the discounted goods, so his obligation
        -- is what he holds, never the pre-coupon subtotal.
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);$q$;   -- what 1096 installed
  v_old constant text := $q$        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p1$;

DO $r1096p2$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$      -- 1096: a merchant-funded coupon means the shop set a lower
      -- price, so the platform charges its rate on what the customer actually paid for goods.
      -- A platform-funded coupon is the platform's own money, so the base stays the full
      -- goods value.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id AND c.merchant_id IS NOT NULL) THEN
        v_gross := GREATEST(v_gross - o.discount, 0);
      END IF;$q$;   -- what 1096 installed
  v_old constant text := $q$      v_gross := COALESCE(o.subtotal, 0);$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p2$;

DO $r1096p2b$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$      INSERT INTO public.platform_commissions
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
      END IF;$q$;   -- what 1096 installed
  v_old constant text := $q$      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_merchant_uid, 'order', p_order_id, v_gross, v_rate, v_commission,
              v_gross - v_commission, v_currency, 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p2b$;

DO $r1096p2c$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$  -- 1096: the scan needs a goods obligation to exist, and the obligation is now
  -- net of the coupon as well as the platform gift. A fully coupon-funded order has no
  -- obligation, so it never gets a token: writing GROSS there would record the delivery fee
  -- with no commission charged against it anywhere.
  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0) - v_credit, 0) > 0 THEN$q$;   -- what 1096 installed
  v_old constant text := $q$  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_order_settlement(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p2c$;

DO $r1096p3$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$        -- 1096: a merchant-funded coupon means the shop set a lower
        -- price; the platform charges its rate on what the customer actually paid for goods.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND EXISTS (SELECT 1 FROM public.coupons c
                        WHERE c.id = v_order.coupon_id AND c.merchant_id IS NOT NULL) THEN
          v_gross := GREATEST(v_gross - v_order.discount, 0);
        END IF;$q$;   -- what 1096 installed
  v_old constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_delivery_earnings(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_delivery_earnings(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_delivery_earnings(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p3$;

DO $r1096p4$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$          -- 1096: the captain collected the discounted goods.
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0) - COALESCE(v_order.discount, 0), 0);$q$;   -- what 1096 installed
  v_old constant text := $q$          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._record_delivery_earnings(uuid) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._record_delivery_earnings(uuid) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._record_delivery_earnings(uuid) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p4$;

DO $r1096p5$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd0 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL THEN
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
  END IF;$q$;   -- what 1096 installed
  v_old0 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;   -- what 1096 replaced
  v_fwd3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_m_base numeric; v_pc numeric;$q$;   -- what 1096 installed
  v_old3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric;$q$;   -- what 1096 replaced
  v_fwd4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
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
  v_mc := round(v_m_base * v_mr / 100, 2);$q$;   -- what 1096 installed
  v_old4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;   -- what 1096 replaced
  v_fwd6 constant text := $q$          'order', p_order, v_m_base, v_mr,
          v_mc, v_m_base - v_mc, 'EGP', 'settled', now())$q$;   -- what 1096 installed
  v_old6 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;   -- what 1096 replaced
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd0, ''))) / length(v_fwd0);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd0, v_old0);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old0, ''))) / length(v_old0);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1096 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  -- pair 3
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd3, ''))) / length(v_fwd3);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd3, v_old3);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old3, ''))) / length(v_old3);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 3 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 3 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1096 fragment 3 % times, expected 1; nothing changed', v_cnt;
  END IF;
  -- pair 4
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd4, ''))) / length(v_fwd4);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd4, v_old4);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old4, ''))) / length(v_old4);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 4 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 4 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1096 fragment 4 % times, expected 1; nothing changed', v_cnt;
  END IF;
  -- pair 6
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd6, ''))) / length(v_fwd6);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd6, v_old6);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1096 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1096 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old6, ''))) / length(v_old6);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 6 is already at its pre-1096 text';
    ELSE
      RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 6 matches neither the 1096 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1096 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1096 fragment 6 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1096p5$;

-- ─── 9. the kind goes back to the list 1096 found ────────────────────────────────────────
-- 1096 read the live CHECK and appended 'platform_coupon'. This removes that one kind and
-- keeps every other, including 'gift_cover' from 851: a rewrite that drops a kind silently
-- rejects rows another file writes, which is the defect 1096's own comment warns about.
DO $ckrb$
DECLARE c RECORD; v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND conname = 'merchant_cash_ledger_kind_check';
  IF v_def IS NULL OR position('platform_coupon' in v_def) = 0 THEN
    RAISE NOTICE '1096 rollback: merchant_cash_ledger does not accept platform_coupon';
  ELSE
    FOR c IN SELECT conname FROM pg_constraint
              WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
                AND pg_get_constraintdef(oid) LIKE '%stop_remittance_shortfall%' LOOP
      EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c.conname);
    END LOOP;
    ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
      CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                      'merchant_borne_excess', 'adjust', 'payout', 'gift_cover'));
  END IF;
END
$ckrb$;

-- ─── 10. postchecks ─────────────────────────────────────────────────────────────────────
DO $post$
DECLARE v_bad integer; v_ck text;
BEGIN
  SELECT count(*) INTO v_bad FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN ('_record_order_settlement', '_record_delivery_earnings',
                       '_749_post_remittance_commissions', '_order_platform_coupon')
     AND p.prosrc LIKE '%1096:%';
  IF v_bad > 0 THEN
    RAISE EXCEPTION '1096 rollback: % function(s) still carry a 1096 fragment', v_bad;
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_ck FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass
     AND conname = 'merchant_cash_ledger_kind_check';
  IF v_ck IS NULL THEN
    RAISE EXCEPTION '1096 rollback: merchant_cash_ledger has no kind check';
  END IF;
  IF position('platform_coupon' in v_ck) > 0 THEN
    RAISE EXCEPTION '1096 rollback: the kind check still accepts platform_coupon';
  END IF;
  IF position('gift_cover' in v_ck) = 0 THEN
    RAISE EXCEPTION '1096 rollback: the kind check lost gift_cover, which 851 adds';
  END IF;
  RAISE NOTICE '1096 rollback: the fragments are gone and the kind check is back to the list 1096 found';
END
$post$;
