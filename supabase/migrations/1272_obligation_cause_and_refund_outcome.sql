-- 1272_obligation_cause_and_refund_outcome.sql
--
-- A refunded order that leaves a captain's carried shortfall open stops reading like an
-- ordinary unpaid debt in his reminder.
--
-- THE FINDING. 1256 carries the merchant's shortfall as an open goods obligation on the
-- captain (driver_obligations, kind = 'goods'). The row has no expiry and no reversal: the
-- refund path never touches driver_obligations at all. So a refunded order leaves the
-- captain owing cash on a sale the customer already got back, and 1237's sweep keeps
-- reminding him for it - both of its arms filter `WHERE o.status = 'open'` - while the
-- dispatch gate keeps counting it in the open-obligation sums at 000_baseline.sql:1585
-- and :3245. 1256's own header states the limitation rather than hiding it; this file is
-- the follow-up it asks for.
--
-- WHY THE REMINDER AND NOT A WAIVER. A goods obligation exists because a settlement
-- happened, and a settlement means the goods left the shop with the captain. A refund
-- after that is the customer's money coming back for a delivery the captain made, so the
-- debt is real and this file does not resolve it. What it does is stop the reminder
-- reading like an ordinary unpaid one: for a refunded order with a recorded cause it says
-- the customer was refunded, that the goods went out with the captain, and that nobody
-- paid the merchant for them.
--
-- WHY THERE IS NO CAPTAIN DEMAND ON A REFUSAL, AND NO CAUSE VALUE FOR ONE. Elsayed's
-- ruling - 849's header, 5 December, restated to us on 9 December - is that a captain is
-- never out of pocket when a customer refuses a delivery. The code keeps that promise
-- upstream of any text, and this file is written to stay out of its way:
--
--   A refused order is cancelled, never delivered. captain_report_customer_refused
--   (849:107) answers NOT_REFUSABLE for a delivered or cancelled order (:172), requires
--   'delivering' (:176), refuses outright when a verified dropoff challenge exists
--   (:180), and closes through _finalize_order_cancel(..., 'customer') (:211). Its own
--   postcheck refuses a body that writes status = 'delivered' (:277).
--
--   A goods obligation is created only on the transition to 'delivered': the trigger
--   _trg_order_settlement (000_baseline.sql:3342) calls _record_order_settlement (:2777),
--   whose goods insert (:2871) returns early unless status = 'delivered' and the order is
--   a cash order.
--
--   The two facts therefore cannot meet on one order. A refusal incident cannot be
--   attached to a delivered order, and a cancelled order never settles, so there is no
--   captain row for a refusal to waive. A 'customer_refused' cause value would be a value
--   nothing can write, and a reminder branch for it would be unreachable code in a money
--   path - which reads as handled when it is not.
--
--   The gap this file used to describe - a refund recorded before a refusal report - is
--   closed by there being no row at all. It was believed to need a sequence dependency
--   between two triggers, and it does not: there is nothing to sequence.
--
-- WHAT THIS FILE DOES NOT MODEL, AND WHERE THAT LIVES. Elsayed's ruling also makes the
-- merchant the party who refunds the customer on a sound, unopened order. Nothing in the
-- tree records that: the customer's refund is a platform-funded _wallet_credit
-- (849:216-227), the captain is paid the fee as driver_earnings
-- 'cancellation_compensation' (:243-248), and merchant_ledger is written only by
-- _record_order_settlement (:2891), which never runs for a cancelled order. Today the
-- platform absorbs it. 849 states the same absence in its own words at :200-204 ("no
-- return trip, no restock, no shop credit"). That is a separate piece of work and this
-- file does not invent it.
--
-- THE CAUSE COLUMN, AND WHY ONE VALUE IS WORTH KEEPING. Every goods obligation born from
-- now on is stamped 'delivered' by the BEFORE INSERT default: it exists because a
-- settlement happened, which is the same fact. Rows that predate this file keep NULL, and
-- NULL means "leave the obligation exactly as it is". The distinction is what the reminder
-- needs: a refunded row with a recorded cause is one this file can explain, and a
-- NULL-cause row must keep the ordinary text because the platform does not know why that
-- order was refunded and will not pretend it does. The column is also the place a
-- merchant-bearing cause will go when the merchant side is modelled.
--
-- THE REFUND TEST IS A CREDIT, NOT A STATUS. payment_status = 'refunded' is not evidence
-- that money moved: 1234's cancel sets it even when the credit was skipped (its own todo
-- carries that defect). So the reminder's flag is a wallet credit, and it counts both
-- shapes 1234's _order_refund_credited counts (1234:85-95): reference_type 'refund' with
-- the order id, and reference_type 'refund_request' with the REQUEST id, which is the
-- shape an approved refund request leaves (457:167 sets payment_status = 'refunded' with
-- it). They are not one predicate with a wider list: the second arm compares against
-- refund_requests.id, so a widened reference_type list would match nothing there and would
-- look fixed.
--
-- THE REMINDER IS PART OF THIS FILE. 1237 sends two fixed texts with only the amount and
-- currency interpolated, so a refunded order's reminder reads word for word like an
-- ordinary unpaid one and reads as the platform billing the captain twice. The overdue arm
-- now appends one sentence for a refunded obligation with a recorded cause. The ordinary
-- text is unchanged for ordinary obligations and unchanged for unknown causes.
--
-- WHAT THIS DOES NOT DO. It does not touch accounts, wallets, ledgers or the settle
-- itself. It writes one column, one sentence in one notification, and one default.
--
-- Rollback: supabase/rollback/1272_obligation_cause_and_refund_outcome_rollback.sql
-- DEPENDENCIES.txt: 1272 requires 1256 1237 (it adds a column the first creates rows for,
-- and replaces the sweep body the second installs).

-- ── the column ────────────────────────────────────────────────────────────
ALTER TABLE public.driver_obligations ADD COLUMN IF NOT EXISTS cause text;

ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_cause_check;
ALTER TABLE public.driver_obligations
  ADD CONSTRAINT driver_obligations_cause_check
  CHECK (cause IS NULL OR cause = 'delivered');

COMMENT ON COLUMN public.driver_obligations.cause IS
  'Why this obligation exists. delivered = the goods left the shop with the captain, which every settlement-born goods obligation records. NULL = unknown, which is every row that predates 1272, and nothing resolves on unknown.';

-- ── the cause at creation ─────────────────────────────────────────────────
-- A goods obligation on an order is born from a settlement, and a settlement means the
-- goods left the shop with the captain. That is the whole of the fact this trigger
-- records. It decides nothing about the refund, it writes nothing when the condition does
-- not hold, so commission and reversal obligations keep a NULL cause, and it reads no
-- other table: there is no refusal case for it to look up, because a refused order never
-- settles (see the header).
CREATE OR REPLACE FUNCTION public._obligation_cause_default()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.cause IS NULL AND NEW.kind = 'goods' AND NEW.order_id IS NOT NULL THEN
    NEW.cause := 'delivered';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._obligation_cause_default() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS driver_obligations_cause_default ON public.driver_obligations;
CREATE TRIGGER driver_obligations_cause_default
  BEFORE INSERT ON public.driver_obligations
  FOR EACH ROW EXECUTE FUNCTION public._obligation_cause_default();

-- ── the reminder ──────────────────────────────────────────────────────────
-- 1237's sweep, with the overdue arm made cause-aware. Two anchors, each asserted to
-- appear exactly once, so a body that moved stops this file instead of being silently
-- replaced.
DO $m1272_reminder$
DECLARE
  v_def text; v_md5 text; v_len integer;
  v_a1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_b1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid,
           -- 1272: the flag is a credit, not payment_status. 1234's cancel sets
           -- 'refunded' even when the credit was skipped, and an approved refund request
           -- writes the other reference shape (457:167, 1234:85-95).
           EXISTS (SELECT 1 FROM public.orders od
                     JOIN public.wallet_transactions wt
                       ON wt.user_id = od.user_id
                      AND wt.type = 'credit'
                      AND ((wt.reference_type = 'refund' AND wt.reference_id = od.id)
                        OR (wt.reference_type = 'refund_request'
                            AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r
                                                     WHERE r.order_id = od.id)))
                    WHERE od.id = o.order_id) AS v_order_refunded
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_a2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',$q$;
  v_b2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.' ||
              -- 1272: only for a refund that actually paid the customer and a cause this
              -- file recorded. A NULL cause keeps the ordinary text: the platform does not
              -- know why that order was refunded and will not pretend it does.
              CASE WHEN ob.v_order_refunded AND ob.cause IS NOT NULL THEN
                ' الطلب ده اترجع فلوسه للعميل، بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.'
              ELSE '' END,$q$;
BEGIN
  -- The body this file replaces, pinned. 1237 installed it; nothing has rewritten it
  -- since. A mismatch means it moved, and this file will not patch a body it does not
  -- recognise.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '429c234ef450ec6394ca6ffd7b6b68e3' OR v_len IS DISTINCT FROM 1820 THEN
    RAISE EXCEPTION '1272 pins the _obligation_reminder_sweep body at md5 429c234ef450ec6394ca6ffd7b6b68e3 length 1820 (1237); the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;

  v_def := pg_get_functiondef('public._obligation_reminder_sweep()'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1272: anchor 1 (the overdue arm of the reminder sweep) does not appear exactly once in the live public._obligation_reminder_sweep(), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1272: anchor 2 (the overdue reminder text) does not appear exactly once in the live public._obligation_reminder_sweep(), so this file will not guess at a body it does not recognise';
  END IF;
  v_def := replace(v_def, v_a1, v_b1);
  v_def := replace(v_def, v_a2, v_b2);
  EXECUTE v_def;
END
$m1272_reminder$;

REVOKE ALL ON FUNCTION public._obligation_reminder_sweep() FROM PUBLIC, anon, authenticated;

-- ── postchecks: each one can fail ─────────────────────────────────────────
DO $m1272_pc$
DECLARE v_src text; v_left integer; v_left_src text; v_left_len integer;
BEGIN
  -- The column and its one-value check exist.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations' AND column_name = 'cause') THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations.cause does not exist';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'driver_obligations_cause_check' AND conrelid = 'public.driver_obligations'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%delivered%'
                    AND pg_get_constraintdef(oid) NOT LIKE '%customer_refused%') THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations_cause_check does not allow exactly the one cause this file writes';
  END IF;

  -- Nothing was backfilled: a row with no cause stays without one.
  SELECT count(*)::integer INTO v_left FROM public.driver_obligations WHERE cause IS NOT NULL;
  RAISE NOTICE '1272: % obligation(s) carry a cause after this file (0 expected on a database that has not settled since)', v_left;

  -- The default stamps a settlement-born goods row and leaves every other kind alone.
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'driver_obligations_cause_default' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations_cause_default does not exist';
  END IF;
  IF position('delivered' IN pg_get_functiondef('public._obligation_cause_default()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_default does not stamp delivered';
  END IF;

  -- The refusal half is not here. A refusal produces no captain row (see the header), so
  -- a waiver trigger or a second cause value would be code that can never run. If a later
  -- edit puts one back, this file is no longer the file that was reviewed.
  IF to_regprocedure('public._obligations_on_order_refunded()') IS NOT NULL THEN
    RAISE EXCEPTION '1272 postcheck: _obligations_on_order_refunded exists, so something reinstated a waiver for a row that cannot exist';
  END IF;
  IF to_regprocedure('public._obligation_cause_customer_refused()') IS NOT NULL THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_customer_refused exists, so something reinstated a refusal cause nothing can write';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal
              AND tgname IN ('obligations_on_order_refunded','delivery_incidents_cause_customer_refused')) THEN
    RAISE EXCEPTION '1272 postcheck: a refusal or refund trigger from the removed design is installed';
  END IF;

  -- The reminder body carries the credit flag and the sentence, and the ordinary text is
  -- still there for every other row.
  v_src := pg_get_functiondef('public._obligation_reminder_sweep()'::regprocedure);
  IF position('v_order_refunded' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep has no refunded-order flag';
  END IF;
  IF position('refund_request' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep does not count a refund-request credit, so an approved request would look like no refund at all';
  END IF;
  IF position('محدش دفعها للتاجر' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep has no refunded-order sentence';
  END IF;
  IF position('سددها عشان تفضل قادر تاخد طلبات كاش' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep lost the ordinary overdue text';
  END IF;

  -- The body this file installs is the body the rollback pins. If the two disagree about
  -- what is installed, the apply goes green and the rollback is already broken.
  SELECT md5(prosrc), length(prosrc) INTO v_left_src, v_left_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_left_src IS DISTINCT FROM '47cadf64f8206f932d57bd65c5d5e617' OR v_left_len IS DISTINCT FROM 3136 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep body is md5 % length %, and the rollback pins md5 47cadf64f8206f932d57bd65c5d5e617 length 3136', v_left_src, v_left_len;
  END IF;
END
$m1272_pc$;
