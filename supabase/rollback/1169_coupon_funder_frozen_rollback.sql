-- 1169_coupon_funder_frozen_rollback.sql
-- Undo 1169_coupon_funder_frozen.sql: the record of who funded each order's coupon, the
-- trigger that stamps it, the seam that reads it, and the six fragments that ask it instead
-- of asking the coupon row.
--
-- ORDER. Run this BEFORE 1168's rollback. 1169 sits above 1168 and its fragments are cut
-- from 1168's text, so 1168's inverse surgery cannot match while 1169's is still installed.
-- Both files refuse rather than guess: this one refuses if the record it is about to drop
-- still holds a funder for an order that has not finished, and 1168's refuses if this one
-- has not run.
--
-- WHAT IT REFUSES, AND WHY THAT IS THE HONEST SHAPE. Dropping the column discards the
-- record of who funded the coupon on every order that still carries one. For a closed order
-- that is history: the money has moved and the ledger rows are the record. For an open order
-- it is the only record of who is owed what, and a rollback that discards it silently turns
-- a future settlement into a guess.
--
-- Two populations block it, not one, and the population is every order that can still settle:
-- not cancelled, and either not delivered yet or delivered with its cash not yet collected
-- (708 returns early for a cash order whose cash_collected_at is NULL and replays the
-- settlement when the stamp lands, so such an order is waiting, not history).
-- The orders that carry a stamp lose the record outright.
-- The orders that carry a coupon with NO stamp are the quieter case: their funding goes back
-- to being a function of coupons.merchant_id, which an admin can edit, so an order the
-- platform funded today can settle as merchant-funded tomorrow and the shop is charged less
-- than it owes. That is the defect 1169 exists to close, and a rollback may not reopen it
-- quietly. Both counts are named, and the guard holds ACCESS EXCLUSIVE on public.orders
-- across the count and the column drop: without the lock a checkout can commit between the
-- two and lose its record with the count already printed as zero. There is no flag to force
-- any of it: a flag would be pressed at 3am.
--
-- WHAT IT CANNOT RESTORE. The six fragments are reverted by guarded inverse replacement,
-- not by installing a pinned pre-image, because a pinned body would delete whatever a later
-- file adds to the same functions. Each fragment is counted before it is removed and the
-- block refuses if it appears zero times or more than once.
--
-- No top-level BEGIN or COMMIT: scripts/run_rollback.sh applies this in one transaction with
-- ON_ERROR_STOP set, and a guard that raises must abort the whole file.

-- ─── 0. the refusal ──────────────────────────────────────────────────────────────────────
DO $guard$
DECLARE v_open integer; v_all integer; v_open_coupon integer; v_drift integer;
BEGIN
  IF to_regclass('public.orders') IS NULL THEN
    RAISE EXCEPTION '1169 rollback: public.orders is missing; this is not the database 1169 ran on';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'coupon_funder_merchant_id') THEN
    RAISE NOTICE '1169 rollback: orders.coupon_funder_merchant_id is already gone';
    RETURN;
  END IF;
  -- The lock is not decoration. The counts below are only true while nothing writes orders,
  -- and the DROP COLUMN that follows needs the same lock; taking it first closes the window
  -- in which a checkout could commit between the count and the drop, and lose its record.
  LOCK TABLE public.orders IN ACCESS EXCLUSIVE MODE;
  -- The coupon row is the evidence this column replaces, so it is locked with it. Without this,
  -- an admin edit to coupons.merchant_id can commit between the counts and the drop.
  LOCK TABLE public.coupons IN SHARE MODE;
  -- "Open" is the wrong population and it was the first version's bug: a delivered CASH
  -- order whose cash_collected_at stamp is still NULL has not settled - 708 returns early and
  -- the stamp replays the settlement when it lands - so it is waiting, not history. The
  -- population below is every order that can still settle: not cancelled, and either not
  -- delivered yet or delivered and uncollected on cash.
  SELECT count(*) FILTER (WHERE coupon_funder_merchant_id IS NOT NULL AND settleable),
         count(*) FILTER (WHERE coupon_funder_merchant_id IS NOT NULL),
         count(*) FILTER (WHERE coupon_id IS NOT NULL AND settleable)
    INTO v_open, v_all, v_open_coupon
    FROM (SELECT coupon_funder_merchant_id, coupon_id,
                 (status <> 'cancelled'
                  AND (status <> 'delivered'
                       OR (payment_method = 'cash' AND cash_collected_at IS NULL))) AS settleable
            FROM public.orders) o;
  -- The snapshot on the order is the only record that survives an admin edit to the coupon row.
  -- Once the column is dropped the row is the only record there is, so an order whose snapshot
  -- already disagrees with it can never be classified again: the rollback would destroy the
  -- evidence that the two ever agreed, and 1168's guard would then count the wrong population
  -- without knowing it. This is checked here because here is the last place the comparison can
  -- be made at all.
  SELECT count(*) INTO v_drift
    FROM public.orders o
    JOIN public.coupons c ON c.id = o.coupon_id
   WHERE o.status <> 'cancelled'
     AND (o.status <> 'delivered'
          OR (o.payment_method = 'cash' AND o.cash_collected_at IS NULL))
     AND o.coupon_funder_merchant_id IS DISTINCT FROM c.merchant_id;
  IF v_drift > 0 THEN
    RAISE EXCEPTION '1169 rollback: % order(s) that have not settled yet carry a funder snapshot that disagrees with coupons.merchant_id. Dropping the column leaves the coupon row as the only record, and it is the record that already moved, so after this runs nothing in the database can classify these orders. Decide them by hand, on evidence that does not come from this column. The snapshot is the frozen accounting value settlement will keep using, and it is what the system treats as the funder - but it is not proof of who funded the order when it was created: an order that already existed when 1169 was installed was stamped from the coupon''s owner at that moment, so for those it records ownership at install, not at creation, and nothing on the row says which case it is. This database keeps no history of a coupon''s ownership - the coupon row records only its current owner - so for a backfilled order the snapshot is the system''s answer and not evidence of funding at creation, and anything that decides between them has to come from outside the database. Nothing changed.', v_drift;
  END IF;
  IF v_open > 0 THEN
    RAISE EXCEPTION '1169 rollback: % order(s) that have not settled yet still carry the funder record (and % in total). Dropping the column would discard who is owed what on orders that have not finished. Settle or cancel them, or copy the record somewhere first, then run this again. Nothing changed.', v_open, v_all;
  END IF;
  IF v_open_coupon > 0 THEN
    RAISE EXCEPTION '1169 rollback: % order(s) that have not settled yet carry a coupon. The column drop does not touch them, but it puts their funding back in the hands of coupons.merchant_id, which an admin can edit: an order the platform funded today would settle as merchant-funded and the shop would be charged less than it owes. Settle or cancel those orders, then run this again - freezing the coupon rows would not clear this count, because the orders are what it counts. Nothing changed.', v_open_coupon;
  END IF;
  RAISE NOTICE '1169 rollback: no unsettled order carries a coupon; % settled order(s) will lose their funder record', v_all;
END
$guard$;
-- inverse surgery generated from 1169, 5 block(s)

DO $r1169s4$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$      -- 1169: the funder is recorded on this order at creation, not asked of the coupon row
      -- at settlement. coupons.merchant_id is admin-editable, so asking the row let one edit
      -- move the merchant's base and the platform's coupon credit with no record that
      -- either had moved.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND COALESCE(public._order_platform_coupon(o.id), 0) = 0 THEN$q$;   -- what 1169 installed
  v_old constant text := $q$      -- 1168: a merchant-funded coupon means the shop set a lower
      -- price, so the platform charges its rate on what the customer actually paid for goods.
      -- A platform-funded coupon is the platform's own money, so the base stays the full
      -- goods value.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id AND c.merchant_id IS NOT NULL) THEN$q$;   -- what 1169 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1169 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1169 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1169 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1169 text';
    ELSE
      RAISE EXCEPTION '1169 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1169 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1169 rollback: public._record_order_settlement(uuid) carries the 1169 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1169s4$;

DO $r1169s5$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$      -- 1169: the platform's coupon is paid to the shop here, at settlement, and not only
      -- at the remittance scan: a fully coupon-funded order has no goods obligation, so no
      -- token is issued for it and the scan never runs. Whether the platform funded it is
      -- read from this order's own record, not inferred from the base computed above.
      IF COALESCE(public._order_platform_coupon(o.id), 0) > 0 THEN$q$;   -- what 1169 installed
  v_old constant text := $q$      -- 1168: the platform's coupon is paid to the shop here, at settlement, and not only
      -- at the remittance scan: a fully coupon-funded order has no goods obligation, so no
      -- token is issued for it and the scan never runs.
      IF COALESCE(v_gross, 0) >= COALESCE(o.subtotal, 0) AND COALESCE(o.discount, 0) > 0 THEN$q$;   -- what 1169 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1169 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1169 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1169 rollback: public._record_order_settlement(uuid) pair 0 is already at its pre-1169 text';
    ELSE
      RAISE EXCEPTION '1169 rollback: public._record_order_settlement(uuid) pair 0 matches neither the 1169 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1169 rollback: public._record_order_settlement(uuid) carries the 1169 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1169s5$;

DO $r1169s6$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$        -- 1169: the funder is recorded on this order at creation, not asked of the coupon row
        -- at settlement, for the same reason as in _record_order_settlement.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND COALESCE(public._order_platform_coupon(v_order.id), 0) = 0 THEN$q$;   -- what 1169 installed
  v_old constant text := $q$        -- 1168: a merchant-funded coupon means the shop set a lower
        -- price; the platform charges its rate on what the customer actually paid for goods.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND EXISTS (SELECT 1 FROM public.coupons c
                        WHERE c.id = v_order.coupon_id AND c.merchant_id IS NOT NULL) THEN$q$;   -- what 1169 replaced
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1169 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1169 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1169 rollback: public._record_delivery_earnings(uuid) pair 0 is already at its pre-1169 text';
    ELSE
      RAISE EXCEPTION '1169 rollback: public._record_delivery_earnings(uuid) pair 0 matches neither the 1169 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1169 rollback: public._record_delivery_earnings(uuid) carries the 1169 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1169s6$;

DO $r1169s7$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$  -- 1169: the platform's coupon is money the platform owes the shop for goods nobody paid
  -- for, so it is paid here, above the zero-goods return. Who funded it is read from this
  -- order's own record, written when the order was created, and the amount from
  -- orders.discount. Neither moves when an admin edits coupons.merchant_id.
  SELECT COALESCE(public._order_platform_coupon(o.id), 0)
    INTO v_pc
    FROM public.orders o
   WHERE o.id = p_order;$q$;   -- what 1169 installed
  v_old constant text := $q$  -- 1168: the platform's coupon is money the platform owes the shop for goods nobody paid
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
   WHERE o.id = p_order;$q$;   -- what 1169 replaced
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1169 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1169 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 is already at its pre-1169 text';
    ELSE
      RAISE EXCEPTION '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 matches neither the 1169 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1169 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1169s7$;

DO $r1169s8$
DECLARE v_def text; v_new text; v_cnt integer;
  v_fwd constant text := $q$           + COALESCE(public._order_platform_coupon(o.id), 0)$q$;   -- what 1169 installed
  v_old constant text := $q$           + CASE WHEN EXISTS (SELECT 1 FROM public.coupons c
                                WHERE c.id = o.coupon_id AND c.merchant_id IS NULL)
                  THEN COALESCE(o.discount, 0) ELSE 0 END$q$;   -- what 1169 replaced
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  -- pair 0
  v_cnt := (length(v_def) - length(replace(v_def, v_fwd, ''))) / length(v_fwd);
  IF v_cnt = 1 THEN
    v_def := replace(v_def, v_fwd, v_old);
  ELSIF v_cnt = 0 THEN
    -- the original anchor can survive inside the 1169 text as a substring, so
    -- presence of the original is only 'already reverted' when the 1169 text is absent
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt = 1 THEN
      RAISE NOTICE '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 is already at its pre-1169 text';
    ELSE
      RAISE EXCEPTION '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) pair 0 matches neither the 1169 text nor the original; nothing changed';
    END IF;
  ELSE
    RAISE EXCEPTION '1169 rollback: public._749_post_remittance_commissions(uuid,uuid,uuid,numeric) carries the 1169 fragment 0 % times, expected 1; nothing changed', v_cnt;
  END IF;
  EXECUTE v_def;
END
$r1169s8$;

-- ─── 6. the seam goes back to 1168's body ────────────────────────────────────────────────
-- 1169 made this read orders.coupon_funder_merchant_id, a column that is about to be gone.
-- 1168's body asked the coupon row instead, which is what 1169 was built to stop doing; the
-- rollback restores it because it is the text 1168 installed, and the reason it was replaced
-- is recorded in 1169's header rather than lost with the column.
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

-- ─── 7. the record, the trigger and the constraint ───────────────────────────────────────
DROP TRIGGER IF EXISTS orders_stamp_coupon_funder ON public.orders;
DROP FUNCTION IF EXISTS public.orders_stamp_coupon_funder();
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_coupon_funder_requires_coupon;
ALTER TABLE public.orders DROP COLUMN IF EXISTS coupon_funder_merchant_id;

-- ─── 8. postchecks: the catalog, not what this file believes ─────────────────────────────
DO $post$
DECLARE v_bad integer; v_seam_md5 text; v_seam_len integer;
BEGIN
  SELECT count(*) INTO v_bad FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN ('_record_order_settlement', '_record_delivery_earnings',
                       '_749_post_remittance_commissions', '_order_platform_coupon')
     AND p.prosrc LIKE '%1169:%';
  IF v_bad > 0 THEN
    RAISE EXCEPTION '1169 rollback: % function(s) still carry a 1169 fragment', v_bad;
  END IF;
  IF to_regprocedure('public.orders_stamp_coupon_funder()') IS NOT NULL THEN
    RAISE EXCEPTION '1169 rollback: orders_stamp_coupon_funder() is still installed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'orders_stamp_coupon_funder') THEN
    RAISE EXCEPTION '1169 rollback: the orders_stamp_coupon_funder trigger is still on orders';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name = 'coupon_funder_merchant_id') THEN
    RAISE EXCEPTION '1169 rollback: orders.coupon_funder_merchant_id is still there';
  END IF;
  IF position('coupon_funder_merchant_id' in
              pg_get_functiondef('public._order_platform_coupon(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1169 rollback: the seam still reads the dropped column';
  END IF;
  -- Absence of a column name is a weak check: a body can be wrong in ways that do not mention
  -- the column. This asserts the definition itself is the one 1168 installed.
  SELECT md5(prosrc), length(prosrc) INTO v_seam_md5, v_seam_len
    FROM pg_proc WHERE oid = 'public._order_platform_coupon(uuid)'::regprocedure;
  IF v_seam_md5 <> '2cfecb8e65f35d5ea526540d8ea3f41c' OR v_seam_len <> 158 THEN
    RAISE EXCEPTION '1169 rollback: the seam is not 1168''s body (live md5 %, length %; expected 2cfecb8e65f35d5ea526540d8ea3f41c / 158)', v_seam_md5, v_seam_len;
  END IF;
  RAISE NOTICE '1169 rollback: the record, the trigger, the constraint and the column are gone; the seam reads 1168''s text';
END
$post$;
