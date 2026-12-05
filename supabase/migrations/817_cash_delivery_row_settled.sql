-- 817 — a cash order's delivery fee is never paid out twice.
--
-- THE DEFECT
-- _record_order_settlement (595) writes the captain's 'order_driver'
-- platform_commissions row for every order, cash or not: gross = delivery_fee,
-- net = delivery_fee - commission, status 'computed'. finalize_driver_earnings
-- (000_baseline:9129) pays every computed row whose member is a driver by
-- summing net_amount into a platform_settlements bank transfer, and it never
-- looks at the payment method. On a cash order the captain already kept the
-- delivery fee in his hand — the goods obligation deliberately excludes it
-- (595: v_goods_pre = total_amount + platform_credit_applied - delivery_fee) —
-- so the first payout run would pay every captain his delivery fee a second
-- time, and withhold the commission a second time as well, because the row's
-- net already has it deducted and 749 debits his commission account at the scan.
--
-- WHY IT WAS DORMANT
-- No cron calls finalize_driver_earnings; it is owner- or SETTLE-gated, and the
-- 533 test's non-direct control order is delivered after the payout call, so the
-- defect has never been exercised. It is a real defect with a fuse: the first
-- payout run after cash orders exist pays twice.
--
-- THE RULE
-- In a cash order the captain collects the delivery fee at the door. By the time
-- the order settles, the fee is his, and the 'order_driver' row is a record of
-- what he earned, not a payable. Non-cash orders keep status 'computed', because
-- there the platform holds the fare and must pay it. No message of the owner's
-- says this in these words: it follows from the money moving at the door. The
-- part that is his is the refusal rule cited below, and it is cited.
--
-- TWO ANCHORS, A PAIR, NOT A PRIMARY AND A SPARE
-- 1. At delivery, settle the 'order_driver' row whenever the order is cash.
-- 2. finalize_driver_earnings skips 'order_driver' rows whose order is cash,
--    both when it sums the payout and when it marks rows settled.
-- The second is what makes this safe: it does not depend on any settle having
-- fired, so even if anchor one misses, the payout cannot pay a cash fee.
--
-- THE CONDITION DEPENDS ON NOTHING BUT THE PAYMENT METHOD, and that is the whole
-- point. The first draft of this rule also required orders.cash_collected_at to
-- be stamped, so that a settle could only fire once the captain had the money.
-- That was wrong: a timestamp that may never be stamped is not a rule, it is a
-- hope. A cash order that reached settlement before the stamp kept a computed
-- row that nothing revisited — the settle function returns early on its
-- driver_earnings idempotency check — so the payout paid it after all. A
-- cancelled cash order is worse: the captain still keeps the 15 EGP fee under the
-- owner's refusal rule (2026-12-05 20:05:23, wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMwNEQ5QjVFMkEzRTU4RjkwMEM5Njc2RTU4QTg3QjgA), and a condition keyed on
-- cash_collected_at would refuse
-- to settle it while the payout was still free to pay it.
--
-- WHY "CASH" IS THE RIGHT PREDICATE (checked, not assumed)
-- 1. A cash order that also spent platform credit: the credit is netted against
--    the captain's goods remittance, never against his fee — v_goods_pre
--    subtracts the delivery fee before v_credit is applied (595:1205-1208). The
--    fee is still his in cash, so no row is owed.
-- 2. Refusal or cancellation where the platform pays the captain: his rule is
--    that a customer who does not receive the order pays only the 15 EGP
--    delivery fee, and if he does not pay it that goes to his جدارة points and
--    the platform compensates the captain (2026-12-05 20:05:23,
--    wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMwNEQ5QjVFMkEzRTU4RjkwMEM5Njc2RTU4QTg3QjgA). No code path pays a captain a
--    cash order's delivery fee as compensation.
-- 3. Cash rides are a different mechanism: the driver-side commission becomes a
--    driver_obligations 'commission' row (395:1080-1092), not a computed
--    platform_commissions row.
-- 4. A future platform-paid compensation must be a new row (driver_earnings
--    'bonus' or 'adjustment', or an insurance guarantee payout), never this one:
--    settling is irreversible and finalize excludes settled rows.
--
-- KNOWN GAP THIS FILE DOES NOT CLOSE (recorded here, not assumed closed)
-- 817 settles the cash delivery row and stops the payout paying a cash fee. It
-- does nothing for the merchant side. A NON-CASH order's merchant 'order' row is
-- still written with status 'computed' at delivery and nothing ever settles it:
-- no function marks a merchant row settled, and finalize_driver_earnings only
-- pays rows whose member is a driver, so a merchant commission on a non-cash
-- order is reported pending after it has been charged. Acceptable today only
-- because non-cash charging is not live. Closing it is its own migration: settle
-- the merchant row at the moment the money actually moves on the non-cash path.
--
-- NAMED TODO, not this file's job: get_member_profile's financials block (361)
-- selects platform_commissions rows with status and does not select
-- settled_via, so an admin screen built on that payload still sees 'settled'
-- with no way to tell a cash row from a transfer. No Flutter code reads
-- platform_commissions today (lib/ has zero references), so nothing lies yet.
-- The next person in 361 adds 'settled_via', c.settled_via to that jsonb.
--
-- A NOTE, NOT A CONDITION: if anyone ever adds a path that edits
-- orders.payment_method after delivery from cash to card, the row will already be
-- settled and the platform will never pay the captain for it. Nothing edits
-- payment_method after delivery today. That is what such a path would break.
--
-- ANCHOR PROOF
-- Anchor one is the whole 'order_driver' INSERT statement, which occurs exactly
-- once in the live body of _record_order_settlement and once in 595's source.
-- 749's five anchor replaces touch the goods-obligation region and the commission
-- block further down, and 800 rewrites v_gross in the merchant block; neither
-- touches this statement. Anchor two's two statements (the payout WHERE and the
-- settle UPDATE) each occur exactly once in finalize_driver_earnings, and no
-- migration after 000_baseline re-emits that function. Every anchor is counted,
-- the result is re-read after EXECUTE, and the postchecks fail loudly.
--
-- No top-level BEGIN/COMMIT.

-- ─── the row says which kind of settled it is ─────────────────────────────
-- 'settled' alone is not 'paid'. A transfer-settled row carries settlement_id
-- from finalize_driver_earnings. A cash row settles in the captain's hand: there
-- is no transfer, so there is no settlement_id. Left at that, any screen that
-- reads status would tell a captain who is holding the cash that the platform
-- paid him - the one sentence he is most likely to believe and least able to
-- check. settled_via carries the distinction, and it is the only field a screen
-- may use to say "paid": 'platform_settlement' means money moved to him,
-- 'cash_in_hand' means he already had it. (Decision of 2026-12-05 22:36 by main.)
ALTER TABLE public.platform_commissions ADD COLUMN IF NOT EXISTS settled_via text;
DO $via$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'platform_commissions_settled_via_check') THEN
    ALTER TABLE public.platform_commissions
      ADD CONSTRAINT platform_commissions_settled_via_check
      CHECK (settled_via IS NULL OR settled_via IN ('cash_in_hand', 'platform_settlement'))
      -- NOT VALID on purpose: platform_commissions grows with every settled
      -- order, and a plain ADD CONSTRAINT holds ACCESS EXCLUSIVE while it scans
      -- every existing row - a write block on the money table - to validate rows
      -- that are all NULL by definition, since the column was just added.
      -- VALIDATE CONSTRAINT later, in a quiet window. Do not "clean this up"
      -- into a plain add.
      NOT VALID;
  END IF;
END
$via$;
-- Every row already settled was settled by a transfer: a cash row did not exist
-- before this migration, so there is nothing to backfill the other way.
UPDATE public.platform_commissions
   SET settled_via = 'platform_settlement'
 WHERE status = 'settled' AND settlement_id IS NOT NULL AND settled_via IS NULL;

DO $pre$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._record_order_settlement(uuid)') IS NULL THEN
    RAISE EXCEPTION '817: _record_order_settlement is missing — 595 must be applied first';
  END IF;
  IF to_regprocedure('public.finalize_driver_earnings(timestamptz)') IS NULL THEN
    RAISE EXCEPTION '817: finalize_driver_earnings is missing — the base schema is not applied';
  END IF;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) > 0 THEN
    RAISE NOTICE '817: the cash delivery row is already settled at delivery';
  END IF;
END
$pre$;

-- ─── anchor 1: settle the cash row where it is written ────────────────────
DO $p_cash$
DECLARE
  v_def text; v_hits integer;
  v_a constant text := $q$  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'order_driver', p_order_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;$q$;
  v_r constant text := $q$  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'order_driver', p_order_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  -- 817: a cash order keeps the fee in hand. The captain collected the delivery
  -- fee from the customer, so finalize_driver_earnings must never pay this row
  -- again. Settle it here, the way 616 N4 settles the direct-order rows. The row
  -- is still written above, for accounting and for the statement the captain
  -- reads. Non-cash orders stay 'computed': there the platform holds the fare.
  -- The condition is the payment method and nothing else — not cash_collected_at,
  -- which may never be stamped (see the header).
  IF v_is_cash THEN
    UPDATE public.platform_commissions
       SET status = 'settled',
           settled_via = 'cash_in_hand',
           fulfilled_at = COALESCE(fulfilled_at, now()),
           updated_at = now()
     WHERE reference_type = 'order_driver'
       AND reference_id = p_order_id
       AND member_id = v_driver_uid
       AND status = 'computed';
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) > 0 THEN
    RAISE NOTICE '817: _record_order_settlement already carries the cash settle';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817: the order_driver insert anchor was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_a, v_r);
  EXECUTE v_def;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) = 0 THEN
    RAISE EXCEPTION '817: the cash settle block did not land';
  END IF;
  IF position('''order_driver''' in v_def) = 0 THEN
    RAISE EXCEPTION '817: the order_driver row is gone — refusing';
  END IF;
END
$p_cash$;

-- ─── anchor 2: the payout never pays a cash delivery fee ──────────────────
DO $p_fin$
DECLARE
  v_def text; v_hits integer;
  v_a1 constant text := $q$     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id$q$;
  v_r1 constant text := $q$     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
       -- 817: a cash order's delivery fee is already in the captain's hand, so
       -- its 'order_driver' row is a record, not a payable. This is the backstop
       -- that holds even if the settle at delivery never fired.
       AND NOT (pc.reference_type = 'order_driver' AND EXISTS (
             SELECT 1 FROM public.orders o
              WHERE o.id = pc.reference_id
                AND lower(COALESCE(o.payment_method, '')) = 'cash'))
     GROUP BY pc.member_id, d.id, d.user_id$q$;
  v_a2 constant text := $q$    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end;$q$;
  v_r2 constant text := $q$    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           settled_via = 'platform_settlement',
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end
       -- 817: same exclusion as the payout sum above; a cash delivery fee must
       -- never be marked paid by a transfer that did not include it.
       AND NOT (reference_type = 'order_driver' AND EXISTS (
             SELECT 1 FROM public.orders o
              WHERE o.id = reference_id
                AND lower(COALESCE(o.payment_method, '')) = 'cash'));$q$;
BEGIN
  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('817: a cash order''s delivery fee is already in the captain''s hand' in v_def) > 0 THEN
    RAISE NOTICE '817: finalize_driver_earnings already excludes cash delivery rows';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817: the payout WHERE anchor was found % times, expected 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817: the settle UPDATE anchor was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_def;
  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('817: a cash order''s delivery fee is already in the captain''s hand' in v_def) = 0 THEN
    RAISE EXCEPTION '817: the payout exclusion did not land';
  END IF;
  IF position('817: same exclusion as the payout sum above' in v_def) = 0 THEN
    RAISE EXCEPTION '817: the settle exclusion did not land';
  END IF;
END
$p_fin$;

-- ─── postchecks ───────────────────────────────────────────────────────────
DO $post$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the cash settle is missing from _record_order_settlement';
  END IF;
  IF position('IF v_is_cash THEN' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the cash condition is missing';
  END IF;
  IF position('cash_collected_at' in v_def) > 0
     AND position('817: a cash order keeps the fee in hand' in v_def) > 0 THEN
    RAISE NOTICE '817: note — _record_order_settlement still mentions cash_collected_at elsewhere; the settle does not depend on it';
  END IF;

  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('817: a cash order''s delivery fee is already in the captain''s hand' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the payout sum still includes cash delivery rows';
  END IF;
  IF position('817: same exclusion as the payout sum above' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the settle UPDATE still sweeps cash delivery rows';
  END IF;
END
$post$;

-- ─── postcheck: the row says which kind of settled it is ──────────────────
DO $post_via$
DECLARE v_def text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_commissions'
                    AND column_name = 'settled_via') THEN
    RAISE EXCEPTION '817 postcheck: platform_commissions.settled_via is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_settled_via_check') THEN
    RAISE EXCEPTION '817 postcheck: the settled_via check constraint is missing';
  END IF;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('settled_via = ''cash_in_hand''' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the cash settle does not mark settled_via';
  END IF;
  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('settled_via = ''platform_settlement''' in v_def) = 0 THEN
    RAISE EXCEPTION '817 postcheck: the payout settle does not mark settled_via';
  END IF;
END
$post_via$;
