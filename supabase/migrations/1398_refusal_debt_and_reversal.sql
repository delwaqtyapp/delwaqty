-- 1398: a refusal the customer simply did not want becomes a debt that blocks
--      his next order, and a refusal that turns out to be false can finally be
--      taken back.
--
-- NUMBER, PROVENANCE, AND WHAT THIS IS A RE-CUT OF
--   1398-1401 were issued by the acting DB keeper on 2026-12-15 (#1933 comment
--   7735870210) for the re-cut of PR #1814's surviving delta. #1814 (head
--   e2c1773d) carried 1338/1339 plus 1344/1345/1351/1370; #1899 re-cut
--   1338/1339 on the founder's 2026-12-12 decision and superseded that part,
--   and the four numbers below it died unlanded (1344 was claimed twice,
--   1345 already names the origin of 1388's re-cut in DEPENDENCIES.txt).
--   This file is 1344's delta re-derived on today's ground - 1338/1339 as
--   #1899 left them, 1386's fee flags, 1354's grace-at-zero clock - not a
--   rebase of the old text: every pin and anchor below was re-measured on
--   the live bodies at master de235703, dual-sourced (the master chain
--   assembly and production agree byte-identically on every body spliced).
--   1399 is the customer's own payment of the debt, 1400 holds the fee when
--   nobody recorded the collection, 1401 completes the refund helper.
--
--   The authority is unchanged from the file this re-cuts, and it is the
--   owner's, in three moments on 2026-12-06 (Africa/Cairo):
--     07:18  the waiver of the refusal fee is proposed.
--     07:19  the owner accepts the wallet guarantee: "تمام نفذ الصح".
--     07:27  the owner says to carry it to Zizo: "فل الفل قول لزيزو بقا".
--   The label the captain sees is «ضمان حق التوصيل». The pair 1275/1163
--   that carried this same work stays dropped: it quotes 07:18 and stops
--   there, and a reader of it cannot tell a proposal the owner was still
--   weighing from a decision he made.
--
-- RE-APPLY: WHAT A SECOND APPLY DOES, AND WHY IT IS ALLOWED
--   The chain applies each file once, so a second apply only ever happens by
--   hand, and the rollback's header names it as the way back after a
--   rollback. Every splice below accepts its post-image as well as its
--   pre-image and skips by name; everything else is CREATE OR REPLACE, IF
--   NOT EXISTS, or a state postcheck, so a second apply writes the same
--   objects with the same text and changes no row.
--   supabase/tests/1398_refusal_debt_and_reversal_test.sql applies this
--   file a second time inside its own transaction and asserts that it
--   succeeds, that the post-image pins are in place afterwards, and that no
--   row moved.
--
-- WHY THIS EXISTS
--   جدارة (the customer score) is cancelled outright by the owner. What is
--   left of the customer-side rule is one sentence and one mechanism: when
--   the customer refuses the delivery for the one reason that is his choice
--   rather than the merchant's fault, and the delivery fee was never
--   collected, the fee is a debt on his account, and while that debt is
--   open he cannot place a new order until he settles it or an admin
--   writes it off. No score, no level, no hidden penalty, nothing he has
--   to learn.
--
-- THE FOUR REASONS, AND WHICH ONE COSTS MONEY
--   The captain records why at the door: 'short', 'wrong', 'damaged' or
--   'not_wanted'. A wrong, short or damaged order is the customer's right
--   to refuse and the merchant's failure: no debt, and the loss sits with
--   the merchant. Only 'not_wanted' - the customer changed his mind -
--   creates a debt, and therefore only that reason blocks the next order.
--   A missing reason creates no debt either: the rule must never charge
--   anyone by omission, and the app collects the reason from the captain
--   as its own change (see THE APP SIDE below).
--
-- THE GUARANTEE IS NOT CONDITIONAL ON THE REASON
--   The arrival gate is OFF by default and owner-only. Keep it off until
--   the updated app is the installed baseline on captains' phones; older
--   screens promise payment for every recorded refusal. When enabled, the
--   fee is posted for measured arrival and otherwise held for review,
--   regardless of reason. captain_compensation reports only the amount
--   actually posted.
--
-- WHO BEARS THE FEE ON A MERCHANT-FAULT REFUSAL
--   The customer pays nothing when the fault is the merchant's, so on a
--   paid order the fee comes back to him with the goods: the refund is the
--   full total, not total minus fee, because otherwise he pays for the
--   merchant's mistake. The merchant bears the fee as a named charge on
--   the wallet he already has - merchant_commission_ledger, kind
--   'refusal_delivery_fee', posted through 533's _mwallet_post - because
--   the wasted trip is his packing error. On 'not_wanted' none of that
--   applies: the customer keeps paying the fee, the merchant pays nothing,
--   and the fee becomes a debt only if it was never collected.
--
--   The merchant charge goes to the same ledger and stored balance his
--   wallet screen already reads, written by the same single function under
--   the same row lock, with the existing unique (order_id, kind) making it
--   once per order. It is reversible: a rejected refusal reverses it,
--   because a refusal that was not true is not the merchant's fault either.
--
--   A REFUSAL FEE DOES NOT COUNT TOWARD THE LOCK, ON PURPOSE. 533 locks a
--   shop when its wallet debt passes the grace clock or the debt cap, and
--   the lock stops it selling. A 15 EGP fee closing a shop for a day is
--   the punishment fitting the wrong crime, and it would teach merchants
--   to fight every refusal instead of packing better, which is the
--   opposite of what the charge is for. So the clock and the lock state
--   both read the commission-only balance. 1354 starts that clock at zero
--   and clears it only above the buffer; this file keeps 1354's semantics
--   on the commission balance, with one exception stated at the splice: a
--   commission balance of zero that is zero only because a refusal fee is
--   outstanding starts no clock and never locks, because the fee alone
--   must not close the shop. Do not tidy that back in.
--
--   The two money paths are mutually exclusive by construction:
--   'not_wanted' creates the customer debt and no merchant charge, and
--   short/wrong/damaged create the merchant charge and no customer debt. A
--   later change that lets both fire for one order would charge two
--   people for one wasted trip.
--
-- THE APPEAL IS PART OF THE CHARGE
--   If a customer lies about damage, the merchant's only remedy is the
--   reversal, so it cannot live only on an admin screen he cannot see.
--   The charge row is reachable from his own wallet:
--   merchant_refusal_charges() returns each charge with the order, the
--   reason, the amount and whether he has disputed it, and
--   merchant_dispute_refusal_fee() puts it in front of an admin with the
--   named permission. The reversal itself stays with the admin - a
--   merchant cannot cancel his own charge - but he can always put it in
--   front of someone who can.
--
-- WHAT 1338 ALREADY DOES (so this file writes no captain credit of its own)
--   #1899's 1338 owns the door money: its boolean route posts the
--   captain's earning at report ('refusal_fee' less commission when he
--   collected the cash, 1339's type; 'cancellation_compensation' in full
--   when the customer walked away), and its two-argument route posts
--   nothing and records the collection as 'unrecorded'. The captain's
--   wallet is SUM(driver_earnings.amount), so a wallet_transactions row
--   would be a second ledger for the same money. This file adds no credit
--   on the paid path. It adds the reason, the debt, the block, the way
--   back, and - for a fee held at the door - the admin release that posts
--   the same cancellation_compensation 1338 would have posted.
--
-- THE WAY BACK IS NEW, AND IT IS THE MOST CONSEQUENTIAL THING IN THIS FILE
--   Until now there was no way to mark a refusal false anywhere in the
--   system. delivery_incidents.status was CHECK (open, resolved) and
--   resolve_delivery_incident touches no money, so a report later found
--   to be false left the captain paid and the platform out the fee,
--   silently, with no record that anyone had doubted it.
--   admin_reject_customer_refusal is the first path that says "this claim
--   was not true": it voids the debt the refusal created and returns the
--   merchant's charge. It NEVER touches the captain.
--
--   REJECTED IS TERMINAL AT THE ROW, NOT ONLY IN THE STATUS. The baseline
--   resolve_delivery_incident (archive 146) closes an incident by flipping
--   its status to 'resolved' and overwriting resolution, resolved_by and
--   resolved_at; it refuses only an incident already resolved, so a
--   rejected incident can be flipped to resolved by ordinary closure and
--   every trace of the judgment that lives in those columns is washed
--   away. The judgment therefore also lives in refusal_rejected_at, a
--   marker this file owns and only the reject door writes: no baseline
--   door writes it, so no status flip can wash it. Every money door in
--   this file reads was-rejected as marker-set OR status='rejected' -
--   the reason stamp and its effects move no money on such a row, the
--   release door refuses its fee by name, and 1400's backfill never
--   re-holds it. Ordinary resolution stays what the reject door already
--   calls it: a closure that touches no refusal money, so a held fee on
--   a resolved (never rejected) incident stays payable through the
--   release door instead of stranding owed, listed and unpayable.
--
-- THE CAPTAIN'S FEE IS A GUARANTEE, NOT A LOAN
--   The owner's rule: the captain is paid the delivery fee in full on
--   every confirmed refusal, whatever the reason, and it is never
--   reversed. He drove to the door and does not control whether the
--   customer is telling the truth, so he is not the one who absorbs that
--   uncertainty. Rejection leaves driver_earnings exactly as it was and
--   records the fee as a named line in platform_borne_refusal_costs: the
--   cost of the guarantee, visible and countable, not an error and not a
--   silent expense. #1899's pending_ack design governs the merchant
--   arrival penalty, a different money path; it does not hold the
--   captain's door fee, and nothing here reintroduces an instant-credit
--   or 'outstanding' design for it.
--
-- THE ARRIVAL CHECK IS A PAYMENT GUARD, NOT AN ACCUSATION
--   The captain's fee is pay for the trip, so the trip is checked once,
--   at report time: his last location fix must be fresh and within
--   platform_settings.refusal_arrival_radius_m of the ride's dropoff
--   point. The refusal itself ALWAYS STANDS - a customer who refused must
--   never be un-refused by a GPS problem, and a captain is never turned
--   away at the door by software. What the check decides is money: at the
--   door the fee is paid as it always was; missing, stale or too far, the
--   fee is HELD on the incident for an admin to release or drop after
--   reading the trip. Nothing here tells the customer anything about the
--   hold, and nothing here accuses anyone: the only reader of
--   refusal_fee_held is an admin. A hold is visible and countable on
--   purpose - a silent non-payment would look exactly like a bug, and a
--   hold nobody can see is a fee lost quietly. An absent dropoff point on
--   the ride is the same as an absent fix: held, never paid, because an
--   absent location must never read as a pass. The distance is the
--   flat-earth approximation below rather than public.haversine_km, so
--   this file adds no dependency on a helper another migration owns; at
--   150 m its error is centimetres.
--
-- THE PHOTO IS EVIDENCE, NOT A GATE
--   The captain photographing the sealed order before handing it over is
--   real work and it is not built: what exists (531) is
--   complete_delivery_no_code, a door photo taken when the customer is
--   absent or the code fails, after the delivery. So the photo is not a
--   precondition for the debt - a rule that cannot fire until an app ships
--   is not a rule, and gating it would cost the captain the platform's
--   protection for a gap in our own app. The incident carries
--   refusal_photo_path for the coming step; nothing writes it yet, and an
--   admin reads it as support in a dispute.
--
-- THE APP SIDE (not this file)
--   The shipped two-argument call keeps its meaning: recorded, unpaid,
--   held (1386's flags say so, and 1400 marks the hold on the incident).
--   The four-argument route below is the reason-carrying call; it has no
--   defaults, so the old app's two-key request matches only the
--   two-argument route. The camera step at handover is separate app work.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO
--   * No prepay-only flag. The owner rejected it; the debt and the block
--     are the whole enforcement, and nothing below depends on a flag.
--   * No self-serve payment for the debt IN THIS FILE. An admin marks the
--     debt settled against a transfer the customer already made on the
--     published numbers, or writes it off. The customer's own payment is
--     1399, which debits his wallet through wallet_pay and stacks on this
--     file; it does not move a row of this one.
--   * No touch of 393's report_delivery_refusal. That path records a
--     refusal event and suspends, pays no compensation and creates no
--     incident of kind 'customer_refused', so it creates no debt either.
--     That divergence is real and is reported, not silently patched here.
--   * No reuse of refund_requests.reason_code. It answers a different
--     question asked by a different person, and two look-alike enums is
--     how a report later reads the wrong one.
--
-- PINNED BOTH ENDS, dual-sourced (stripped prosrc: rtrim(prosrc, E'\n')).
-- Every splice refuses a body that is neither its pre-image nor its
-- post-image, and after each splice the inverse replace must return the
-- pre-image fingerprint exactly, so the splice changed its spans and
-- nothing else.
--   _mwallet_post(uuid,text,numeric,uuid,text,uuid)
--     2617/1efecabc2a9c4bda00f9a03e1f46a742 -> 3580/c88cd040e989ced7d81183dcc744e01a
--   _merchant_lock_state(uuid)
--     1397/373651da47253357489c074eeb3a9b53 -> 2238/4a528018769eb89205156912a24dd42e
--   _order_refund_credited(uuid)
--     436/9a3a54bb13455022110507f3ce219a40 -> 682/af5c97a01966df15d9793182d3bc2a4a
--   captain_report_customer_refused(uuid,text)
--     9372/6bb2e67ee1b0c146ae5e3008d3c33d71 -> 10428/f67d8ab62a0c1a86d520b931ba199d6e
--   captain_report_customer_refused(uuid,text,boolean)
--     13733/aac24dd971a60d7588dc4170be6daacf -> 14789/7d4bb7f5fa2750aa0ff1f8be63cae6d7
--
-- ROLLBACK: supabase/rollback/1398_refusal_debt_and_reversal_rollback.sql
-- ROLLBACK AND RE-APPLY: the re-apply block after the _mwallet_post splice
-- closes the cancelling adjust row the rollback leaves; the rollback's
-- header points back at it.

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0_1398$
DECLARE
  v_missing text;
BEGIN
  IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE EXCEPTION '1398 A0: migration 1320 must already be applied (registry missing)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1320') THEN
    RAISE EXCEPTION '1398 A0: migration 1320 must already be applied (registry entry missing)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1354') THEN
    RAISE EXCEPTION '1398 A0: migration 1354 must already be applied (registry entry missing); the clock splice composes with its grace-at-zero semantics';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1386') THEN
    RAISE EXCEPTION '1398 A0: migration 1386 must already be applied (registry entry missing); the captain bodies spliced below are the ones it leaves';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: two-argument captain refusal RPC is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: boolean captain refusal RPC is missing (1338)';
  END IF;
  IF to_regprocedure('public._order_refund_credited(uuid)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: the 1234 refund cap is missing';
  END IF;
  IF to_regprocedure('public._admin_scope_allows(uuid)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: _admin_scope_allows is missing (361)';
  END IF;
  IF to_regprocedure('public.has_financial_permission(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: has_financial_permission is missing (561)';
  END IF;
  IF to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: write_audit is missing (357)';
  END IF;
  IF to_regclass('public.delivery_incidents') IS NULL THEN
    RAISE EXCEPTION '1398 A0: delivery_incidents is missing';
  END IF;
  IF to_regclass('public.topup_requests') IS NULL THEN
    RAISE EXCEPTION '1398 A0: topup_requests is missing';
  END IF;
  -- 849's one-row-per-order and one-row-per-ride indexes are what make the
  -- captain's payment single. If either disappears, re-think, do not patch here.
  IF to_regclass('public.driver_earnings_order_uidx') IS NULL THEN
    RAISE EXCEPTION '1398 A0: driver_earnings_order_uidx is missing - the single captain payment assumes it';
  END IF;
  IF to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION '1398 A0: driver_earnings_ride_uidx is missing (560) - the single captain payment assumes it';
  END IF;
  -- The 1398 rollback keeps customer_delivery_debts with its rows (a customer who
  -- owes money is a fact the rollback must not destroy), so a re-apply finds the
  -- table. It is accepted only if it is the table this file creates: every column
  -- below, with its type. Its rows are kept and the triggers that enforce it are
  -- created again further down. Anything else aborts rather than adopting a table
  -- that only shares the name.
  IF to_regclass('public.customer_delivery_debts') IS NOT NULL THEN
    SELECT string_agg(w.col, ', ' ORDER BY w.col) INTO v_missing
      FROM (VALUES ('id','uuid'),('user_id','uuid'),('order_id','uuid'),('amount','numeric'),
                   ('currency','text'),('status','text'),('reason','text'),
                   ('refusal_reason_code','text'),('created_at','timestamp with time zone'),
                   ('settled_at','timestamp with time zone'),('settled_by','uuid'),
                   ('settle_reference','text'),('settle_note','text'),
                   ('settled_topup_request_id','uuid'),
                   ('written_off_at','timestamp with time zone'),('written_off_by','uuid'),
                   ('write_off_reason','text'),('voided_at','timestamp with time zone'),
                   ('voided_by','uuid'),('void_reason','text')) AS w(col, typ)
     WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns c
                        WHERE c.table_schema = 'public' AND c.table_name = 'customer_delivery_debts'
                          AND c.column_name = w.col AND c.data_type = w.typ);
    IF v_missing IS NOT NULL THEN
      RAISE EXCEPTION '1398 A0: customer_delivery_debts exists but is not the 1398 table (missing or mistyped: %)', v_missing;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public'
                    AND tablename = 'customer_delivery_debts'
                    AND indexdef LIKE 'CREATE UNIQUE INDEX%(order_id)%') THEN
      RAISE EXCEPTION '1398 A0: the retained customer_delivery_debts has no unique index on order_id, so a debt could be charged twice';
    END IF;
    RAISE NOTICE '1398 A0: customer_delivery_debts retained from an earlier apply, rows kept, enforcement restored below';
  END IF;
  -- The merchant charge rides 533's wallet, not a second one.
  IF to_regclass('public.merchant_commission_ledger') IS NULL
     OR to_regclass('public.merchant_commission_accounts') IS NULL THEN
    RAISE EXCEPTION '1398 A0: the merchant commission wallet is missing (533)';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1398 A0: _mwallet_post is missing (533)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND contype = 'c'
                    AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%') THEN
    RAISE EXCEPTION '1398 A0: the merchant ledger kind constraint is not where this file expects it';
  END IF;
END $a0_1398$;

-- ─────────── the merchant's fee is a named kind on his own ledger ─────────
DO $mk1398$
DECLARE
  v_con text;
BEGIN
  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_commission_ledger'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%';
  -- Fail closed on a kind set this file did not measure: the live check is
  -- 533's six kinds, this file's eight on a re-apply, or the subset this
  -- file's rollback retains when refusal rows survive it (the six plus the
  -- refusal kinds that have rows). Anything else is a body of rules
  -- another lane wrote, and widening it by replacement would silently
  -- drop its kinds.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND contype = 'c'
                    AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%'
                    AND (pg_get_constraintdef(oid) NOT LIKE '%refusal%'
                         OR pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%')) THEN
    RAISE EXCEPTION '1398: the merchant ledger kind check is neither the live six kinds, this file''s eight, nor a rollback-retained subset of them; refusing to replace it';
  END IF;
  EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', v_con);
END
$mk1398$;

ALTER TABLE public.merchant_commission_ledger
  ADD CONSTRAINT merchant_commission_ledger_kind_check
  CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                           'commission_reversal'::text, 'delivery_commission_reversal'::text,
                           'adjust'::text, 'refusal_delivery_fee'::text,
                           'refusal_delivery_fee_reversal'::text]));

-- ─────────── the grace clock counts commission debt, not refusal fees ──────
-- 533 starts the clock when the wallet balance goes negative, and the balance
-- includes every ledger row. A shop charged one refusal fee therefore starts a
-- clock for money the rule says must not lock it, and when real commission debt
-- arrives days later its grace is already spent: the first lock lands at once.
-- The clock is recomputed here from the commission-only balance, so the two
-- paths - the clock and the lock state - answer the same question with the
-- same arithmetic.
-- The body spliced is the one the chain leaves today: 533 wrote it, 749
-- (P-MWALLET2) patched it to snapshot the grace at episode start, 1320
-- installed the non-finite amount guard, and 1354 moved the clock to start
-- at zero and clear only above the buffer. The pre-image pin below is that
-- composed body (dual-sourced at de235703); the old 1344 pin named the
-- pre-1354 body and is not carried. The splice keeps 1354's zero semantics
-- on the commission-only balance, with the one exception the header states:
-- zero that is zero only because a refusal fee is outstanding starts no
-- clock. Three literal replace() spans, pinned both ends, removal-proved.
DO $mw1398$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398: _mwallet_post is missing (533 not applied)';
  END IF;
  IF length(v_src) = 3580 AND md5(v_src) = 'c88cd040e989ced7d81183dcc744e01a' THEN
    RAISE NOTICE '1398: _mwallet_post already reads the commission-only balance';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 2617 OR md5(v_src) IS DISTINCT FROM '1efecabc2a9c4bda00f9a03e1f46a742' THEN
    RAISE EXCEPTION '1398: _mwallet_post is % / %, neither the pinned pre-image (2617/1efecabc2a9c4bda00f9a03e1f46a742) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$o1$, ''))) <> length($o1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$o1$) THEN
    RAISE EXCEPTION '1398: _mwallet_post span 1 (declaration) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$o1$, $n1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$n1$);
  IF (length(v_new) - length(replace(v_new, $o2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$o2$, ''))) <> length($o2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$o2$) THEN
    RAISE EXCEPTION '1398: _mwallet_post span 2 (clock head) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$o2$, $n2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1398: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- 1354's zero semantics are kept on that balance - the clock starts at zero
  -- and clears only above the buffer - with one exception: a balance of zero
  -- that is zero only because a refusal fee is outstanding starts no clock,
  -- because the fee alone must never close a shop.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN now()
                            WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$n2$);
  IF (length(v_new) - length(replace(v_new, $o3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$o3$, ''))) <> length($o3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$o3$) THEN
    RAISE EXCEPTION '1398: _mwallet_post span 3 (snapshot and clears) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$o3$, $n3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$n3$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 3580 OR md5(v_src) IS DISTINCT FROM 'c88cd040e989ced7d81183dcc744e01a' THEN
    RAISE EXCEPTION '1398: _mwallet_post did not take the commission-only clock (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$n3$, $o3$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$o3$);
  v_new := replace(v_new, $n2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1398: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- 1354's zero semantics are kept on that balance - the clock starts at zero
  -- and clears only above the buffer - with one exception: a balance of zero
  -- that is zero only because a refusal fee is outstanding starts no clock,
  -- because the fee alone must never close a shop.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN now()
                            WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$n2$, $o2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$o2$);
  v_new := replace(v_new, $n1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$n1$, $o1$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$o1$);
  IF length(v_new) IS DISTINCT FROM 2617 OR md5(v_new) IS DISTINCT FROM '1efecabc2a9c4bda00f9a03e1f46a742' THEN
    RAISE EXCEPTION '1398: the _mwallet_post splices changed more than their spans - the inverse replaces do not return the pre-image';
  END IF;
END
$mw1398$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- ─────────── re-applying after a rollback closes the cancellation ──────────
-- The 1398 rollback cannot delete from public.merchant_commission_ledger (533 makes
-- it append-only), so for each shop it posts one 'adjust' row, reason starting
-- '1398 rollback:', that cancels the net of the refusal rows. If this file is then
-- applied again the refusal rows are enforced again and those fees are owed again,
-- but the cancelling row would still sit in the balance, and the lock arithmetic
-- below, which subtracts the refusal rows, would show a debt lower than the shop
-- owes. So the cancellation is reversed here, once, by an 'adjust' row with reason
-- '1398 reapply:', through the _mwallet_post body spliced just above, so the grace
-- clock treats it by 1398's rule. ORDER MATTERS: this block must stay after the 1398
-- _mwallet_post above. At the top of the file _mwallet_post is still the pre-1398 body,
-- which starts the grace clock whenever a balance goes negative, so the reversing
-- post there would put a fee-only shop at -15 and start a clock for money the rule
-- says must not lock it: the defect this file fixes, brought back by the fix for a
-- different one. The rows to reverse are the ones the rollback REGISTERED by ledger id in
-- public._1398_cancellation_rows, not rows recognised by their reason text, so a
-- manual adjustment is never swept in. On a first apply there are no such rows and this
-- does nothing. A second run finds the net already zero and posts nothing. The
-- rollback file's header points back here.
DO $re1398$
DECLARE
  v_merchant uuid;
  v_net numeric;
  v_new_id bigint;
BEGIN
  -- Only rows the rollback registered (public._1398_cancellation_rows) are
  -- reversed. A reason string proves nothing, so a manual adjustment that happens
  -- to start with '1398 rollback:' is left alone. On a first apply the table does
  -- not exist and there is nothing to do.
  IF to_regclass('public._1398_cancellation_rows') IS NULL THEN
    RETURN;
  END IF;
  FOR v_merchant, v_net IN
    SELECT l.merchant_id, SUM(l.amount)
      FROM public.merchant_commission_ledger l
     WHERE l.id IN (SELECT c.ledger_id FROM public._1398_cancellation_rows c)
     GROUP BY l.merchant_id
    HAVING SUM(l.amount) <> 0
  LOOP
    PERFORM public._mwallet_post(v_merchant, 'adjust', -v_net, NULL,
      '1398 reapply: the 1398 rollback cancelled the refusal fees, they are enforced again', NULL);
    SELECT l.id INTO v_new_id FROM public.merchant_commission_ledger l
     WHERE l.merchant_id = v_merchant ORDER BY l.id DESC LIMIT 1;
    IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                    WHERE l.id = v_new_id AND l.kind = 'adjust'
                      AND l.reason LIKE '1398 reapply:%') THEN
      RAISE EXCEPTION '1398 reapply: the reversing row for % could not be identified', v_merchant;
    END IF;
    INSERT INTO public._1398_cancellation_rows (ledger_id, merchant_id, written_by)
    VALUES (v_new_id, v_merchant, 'reapply');
  END LOOP;
END
$re1398$;

-- ─────────── the refusal fee is not debt for the lock ─────────────────────
-- 533's function, with the debt arithmetic changed and one key added. See the
-- header: this is a judgment about proportion, not an oversight. The body
-- spliced is 533's as 1354's grace-at-zero patch leaves it (dual-sourced at
-- de235703): 1354 added the `a.balance > 0` grace branch, and span 2 below
-- re-aims that branch at the commission-only balance so a fee-only zero
-- stays in grace instead of falling into the time lock.
DO $lock1398$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._merchant_lock_state(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398: _merchant_lock_state is missing (533 not applied)';
  END IF;
  IF length(v_src) = 2238 AND md5(v_src) = '4a528018769eb89205156912a24dd42e' THEN
    RAISE NOTICE '1398: _merchant_lock_state already excludes refusal fees from the lock debt';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 1397 OR md5(v_src) IS DISTINCT FROM '373651da47253357489c074eeb3a9b53' THEN
    RAISE EXCEPTION '1398: _merchant_lock_state is % / %, neither the pinned pre-image (1397/373651da47253357489c074eeb3a9b53) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);$o1$, ''))) <> length($o1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);$o1$) THEN
    RAISE EXCEPTION '1398: _merchant_lock_state span 1 (debt arithmetic) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);$o1$, $n1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1398: refusal fees are a penalty for a wasted trip, not commission owed to the
  -- platform, so they are subtracted from the debt that can lock a shop. Read
  -- before the early return, so a shop with no clock still reports the fee it owes.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal_debt
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  IF a.merchant_id IS NULL OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0,
                              'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);$n1$);
  IF (length(v_new) - length(replace(v_new, $o2$  ELSIF a.balance > 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says$o2$, ''))) <> length($o2$  ELSIF a.balance > 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says$o2$) THEN
    RAISE EXCEPTION '1398: _merchant_lock_state span 2 (zero-debt grace branch) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o2$  ELSIF a.balance > 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says$o2$, $n2$  ELSIF a.balance > 0 THEN
    v_state := 'grace';
  ELSIF a.balance + COALESCE(v_refusal_debt, 0) >= 0 AND COALESCE(v_refusal_debt, 0) > 0 THEN
    v_state := 'grace'; -- zero commission debt never locks; a refusal fee alone is not commission debt$n2$);
  IF (length(v_new) - length(replace(v_new, $o3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);$o3$, ''))) <> length($o3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);$o3$) THEN
    RAISE EXCEPTION '1398: _merchant_lock_state span 3 (answer) does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);$o3$, $n3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));$n3$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._merchant_lock_state(uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 2238 OR md5(v_src) IS DISTINCT FROM '4a528018769eb89205156912a24dd42e' THEN
    RAISE EXCEPTION '1398: _merchant_lock_state did not take the commission-only debt (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));$n3$, $o3$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);$o3$);
  v_new := replace(v_new, $n2$  ELSIF a.balance > 0 THEN
    v_state := 'grace';
  ELSIF a.balance + COALESCE(v_refusal_debt, 0) >= 0 AND COALESCE(v_refusal_debt, 0) > 0 THEN
    v_state := 'grace'; -- zero commission debt never locks; a refusal fee alone is not commission debt$n2$, $o2$  ELSIF a.balance > 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says$o2$);
  v_new := replace(v_new, $n1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1398: refusal fees are a penalty for a wasted trip, not commission owed to the
  -- platform, so they are subtracted from the debt that can lock a shop. Read
  -- before the early return, so a shop with no clock still reports the fee it owes.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal_debt
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  IF a.merchant_id IS NULL OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0,
                              'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);$n1$, $o1$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);$o1$);
  IF length(v_new) IS DISTINCT FROM 1397 OR md5(v_new) IS DISTINCT FROM '373651da47253357489c074eeb3a9b53' THEN
    RAISE EXCEPTION '1398: the _merchant_lock_state splices changed more than their spans - the inverse replaces do not return the pre-image';
  END IF;
END
$lock1398$;
REVOKE ALL ON FUNCTION public._merchant_lock_state(uuid) FROM PUBLIC, anon, authenticated;

-- ─────────── the fee the platform carries when a refusal is rejected ───────
-- The captain keeps his fee, so when the claim was false the platform is the one
-- out of pocket. A named row per order, unique, so the cost of the guarantee can
-- be read later and a second rejection cannot count it twice.
CREATE TABLE IF NOT EXISTS public.platform_borne_refusal_costs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid NOT NULL UNIQUE,
  incident_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL DEFAULT 'EGP',
  refusal_reason_code text,
  reason text NOT NULL,
  recorded_by uuid NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  -- amount is GROSS: what the captain was actually paid, and it is never
  -- reversed. customer_fee_offset is the part of that same fee the customer
  -- bore, so the platform's NET cost of one rejected refusal is
  -- amount - customer_fee_offset. A row read as amount alone overstates the
  -- loss by exactly the money that came back from the customer.
  customer_fee_treatment text NOT NULL DEFAULT 'unrecorded'
    CHECK (customer_fee_treatment = ANY (ARRAY['customer_paid'::text, 'debt_voided'::text,
                                               'debt_standing'::text, 'fee_refunded'::text,
                                               'never_collected'::text, 'unrecorded'::text])),
  customer_fee_offset numeric(12,2) NOT NULL DEFAULT 0 CHECK (customer_fee_offset >= 0)
);
ALTER TABLE public.platform_borne_refusal_costs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.platform_borne_refusal_costs FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.platform_borne_refusal_costs TO service_role;
COMMENT ON TABLE public.platform_borne_refusal_costs IS
  '1398: the delivery fee the platform carries when a refusal is rejected. The captain keeps his fee (a guarantee, never reversed); this row is its cost. amount is gross, customer_fee_offset is what the customer bore, net = amount - customer_fee_offset.';

-- ─────────── a refusal can be marked false, not only resolved ─────────────
-- The table only ever held 'open' and 'resolved', so this cannot fail on real
-- rows; the pre-check names the values instead of a bare constraint error if
-- some other lane has already widened it differently.
DO $c1398$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT status, ',') INTO v_bad
    FROM public.delivery_incidents
   WHERE status NOT IN ('open', 'resolved', 'rejected');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1398 aborted: delivery_incidents.status has unexpected values: %', v_bad;
  END IF;
END
$c1398$;

ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_status_check;
ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_status_check
  CHECK (status = ANY (ARRAY['open'::text, 'resolved'::text, 'rejected'::text]));

-- ─────────── the reason at the door, and the evidence beside it ───────────
-- Constrained, because a free-text reason cannot decide money. Nullable,
-- because a refusal recorded before the app asks for a reason must still be
-- recordable - and it then owes nothing.
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS refusal_arrival_radius_m numeric NOT NULL DEFAULT 150,
  ADD COLUMN IF NOT EXISTS refusal_location_max_age_s integer NOT NULL DEFAULT 120;
COMMENT ON COLUMN public.platform_settings.refusal_arrival_radius_m IS
  '1398: how close the captain''s last fix must be to the ride''s dropoff point for the refusal fee to be paid at report time. A technical check, not a fee, and adjustable.';
COMMENT ON COLUMN public.platform_settings.refusal_location_max_age_s IS
  '1398: how old that fix may be, in seconds. Older, missing, or a ride with no dropoff point holds the fee for review instead of paying it.';

ALTER TABLE public.delivery_incidents
  ADD COLUMN IF NOT EXISTS refusal_reason_code text,
  ADD COLUMN IF NOT EXISTS refusal_photo_path text,
  ADD COLUMN IF NOT EXISTS merchant_disputed_at timestamptz,
  ADD COLUMN IF NOT EXISTS merchant_dispute_note text,
  ADD COLUMN IF NOT EXISTS refusal_fee_held boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS refusal_fee_held_reason text,
  ADD COLUMN IF NOT EXISTS refusal_rejected_at timestamptz;

-- The durable half of a rejection judgment. status='rejected' alone is
-- washable: resolve_delivery_incident flips any non-resolved incident to
-- 'resolved' and overwrites resolution/resolved_by/resolved_at (and the
-- note, when one is passed), so a rejected refusal closed by ordinary
-- resolution would read as never judged. This marker is written only by
-- admin_reject_customer_refusal below and read by every money door in
-- this file (and by 1400's backfill): marker set means the claim was
-- judged false, whatever the status says now. No legacy backfill is
-- owed: the reject door is new in this file and production held zero
-- customer_refused rows at the pre-apply measure, so no rejected row
-- predates the marker. The UPDATE under the comment is the belt for a
-- re-apply over a state some other path left behind: a row already
-- carrying status='rejected' could only have got it from this file's
-- reject door, which stamps resolved_at with the judgment time.
COMMENT ON COLUMN public.delivery_incidents.refusal_rejected_at IS
  '1398: when admin_reject_customer_refusal judged this refusal false. The durable rejection marker: ordinary resolution flips status to resolved and overwrites resolution/resolved_by/resolved_at, but never this column, so a rejected refusal stays terminal for every money door after any status flip.';
UPDATE public.delivery_incidents
   SET refusal_rejected_at = coalesce(resolved_at, now())
 WHERE status = 'rejected' AND refusal_rejected_at IS NULL;

ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_refusal_reason_check;
ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_refusal_reason_check
  CHECK (refusal_reason_code IS NULL
         OR refusal_reason_code = ANY (ARRAY['short'::text, 'wrong'::text,
                                             'damaged'::text, 'not_wanted'::text]));

-- ─────────── three named permissions, so this is not "any admin" ──────────
-- Fail closed on a permission set this file did not measure: the live check
-- carries seven values (measured at de235703); this file adds the three
-- named permissions below. A check carrying anything else is another
-- lane's rule and replacing it would silently drop its values.
DO $fp1398$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.financial_permissions'::regclass
                    AND conname = 'financial_permissions_permission_check'
                    AND (pg_get_constraintdef(oid) NOT LIKE '%settle_customer_debt%'
                         OR pg_get_constraintdef(oid) LIKE '%write_off_customer_debt%')) THEN
    RAISE EXCEPTION '1398: financial_permissions_permission_check is neither the live seven values nor this file''s ten; refusing to replace it';
  END IF;
END
$fp1398$;
ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
  CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
    'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund',
    'reverse_captain_compensation','settle_customer_debt','write_off_customer_debt']));

-- ─────────── was he at the door? one question, one function ───────────────
-- Split out so the answer can be asserted directly: a test moves the fix and
-- asks, without inventing an order for every case.
-- Separate private configuration so existing platform_settings write policies
-- cannot turn on fee holds. Default OFF until all captains have the new client.
CREATE TABLE IF NOT EXISTS public._1398_refusal_rollout (
  id integer PRIMARY KEY CHECK (id = 1),
  arrival_gate_enabled boolean NOT NULL DEFAULT false
);
ALTER TABLE public._1398_refusal_rollout ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public._1398_refusal_rollout FROM PUBLIC, anon, authenticated;
INSERT INTO public._1398_refusal_rollout (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.owner_set_refusal_arrival_gate(p_enabled boolean, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $toggle$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_enabled IS NULL OR char_length(btrim(coalesce(p_reason, ''))) NOT BETWEEN 3 AND 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  INSERT INTO public._1398_refusal_rollout(id, arrival_gate_enabled) VALUES (1, p_enabled)
    ON CONFLICT (id) DO UPDATE SET arrival_gate_enabled = EXCLUDED.arrival_gate_enabled;
  PERFORM public.write_audit('REFUSAL_ARRIVAL_GATE_TOGGLE', '_1398_refusal_rollout', '1',
    jsonb_build_object('enabled', p_enabled, 'reason', btrim(p_reason)));
  RETURN jsonb_build_object('ok', true, 'arrival_gate_enabled', p_enabled);
END;
$toggle$;
REVOKE ALL ON FUNCTION public.owner_set_refusal_arrival_gate(boolean,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_set_refusal_arrival_gate(boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION public._refusal_fee_at_door(p_driver uuid, p_ride uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_radius numeric := 150;
  v_max_age integer := 120;
  v_fix timestamptz;
  v_lat double precision;
  v_lon double precision;
  v_dlat double precision;
  v_dlon double precision;
  v_dist double precision;
BEGIN
  SELECT coalesce(s.refusal_arrival_radius_m, 150), coalesce(s.refusal_location_max_age_s, 120)
    INTO v_radius, v_max_age
    FROM public.platform_settings s WHERE s.id = 'default';
  v_radius := coalesce(v_radius, 150);
  v_max_age := coalesce(v_max_age, 120);

  SELECT r.dropoff_latitude::double precision, r.dropoff_longitude::double precision
    INTO v_dlat, v_dlon
    FROM public.rides r WHERE r.id = p_ride;
  IF v_dlat IS NULL OR v_dlon IS NULL THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'the trip has no dropoff point to measure against');
  END IF;

  SELECT l.updated_at, l.latitude::double precision, l.longitude::double precision
    INTO v_fix, v_lat, v_lon
    FROM public.driver_locations l WHERE l.driver_id = p_driver;
  IF v_fix IS NULL THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'no location fix on record for the captain');
  END IF;
  IF v_fix < now() - make_interval(secs => v_max_age) THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'the last fix was ' || round(extract(epoch FROM now() - v_fix))::text || ' seconds old');
  END IF;

  v_dist := 111320.0 * sqrt(
    power(v_lat - v_dlat, 2)
    + power((v_lon - v_dlon) * cos(radians(v_dlat)), 2));
  IF v_dist <= v_radius THEN
    RETURN jsonb_build_object('at_door', true, 'distance_m', round(v_dist));
  END IF;
  RETURN jsonb_build_object('at_door', false, 'distance_m', round(v_dist),
    'reason', 'the last fix was ' || round(v_dist)::text || ' m from the dropoff point (limit '
              || round(v_radius)::text || ' m)');
END;
$function$;
REVOKE ALL ON FUNCTION public._refusal_fee_at_door(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ─────────── the captain says why, in the same call that closes it ────────
-- Transform the installed 1234 body. The old key set delegates to this same implementation.
-- A partial canonical refund already owns its order UUID under 558's
-- (user_id, type, reference_id) uniqueness. Do not widen that index: other
-- money paths rely on it to stop a second credit at a reused reference. Give
-- the merchant-fault remainder one separate, immutable order-linked identity
-- instead, and include it in the same cumulative cap as every other refund.
CREATE TABLE IF NOT EXISTS public._1398_refusal_refund_remainders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE,
  user_id uuid NOT NULL
);
ALTER TABLE public._1398_refusal_refund_remainders ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public._1398_refusal_refund_remainders FROM PUBLIC, anon, authenticated, service_role;
DROP TRIGGER IF EXISTS trg_1398_refund_remainder_immutable ON public._1398_refusal_refund_remainders;
CREATE TRIGGER trg_1398_refund_remainder_immutable BEFORE UPDATE OR DELETE
  ON public._1398_refusal_refund_remainders FOR EACH ROW EXECUTE FUNCTION public._wallet_transactions_append_only();
DROP TRIGGER IF EXISTS trg_1398_refund_remainder_no_truncate ON public._1398_refusal_refund_remainders;
CREATE TRIGGER trg_1398_refund_remainder_no_truncate BEFORE TRUNCATE
  ON public._1398_refusal_refund_remainders FOR EACH STATEMENT EXECUTE FUNCTION public._wallet_transactions_append_only();

DO $refund1398$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  -- wallet_transactions.user_id is nullable. The live _wallet_credit writer
  -- carries 610's INSERT of user_id (measured at de235703), so the branch
  -- below matches the remainder's user; 1401 widens it to legacy rows whose
  -- user_id is NULL but whose wallet belongs to that user.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398: _order_refund_credited is missing (1234 not applied)';
  END IF;
  IF length(v_src) = 682 AND md5(v_src) = 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE NOTICE '1398: _order_refund_credited already counts refusal refund remainders';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 436 OR md5(v_src) IS DISTINCT FROM '9a3a54bb13455022110507f3ce219a40' THEN
    RAISE EXCEPTION '1398: _order_refund_credited is % / %, neither the pinned pre-image (436/9a3a54bb13455022110507f3ce219a40, the body 1234 installs) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._order_refund_credited(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$                                    WHERE r.order_id = p_order_id))$o1$, ''))) <> length($o1$                                    WHERE r.order_id = p_order_id))$o1$) THEN
    RAISE EXCEPTION '1398: the 1234 lifetime refund cap span does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$                                    WHERE r.order_id = p_order_id))$o1$, $n1$                                    WHERE r.order_id = p_order_id))
       OR (wt.reference_type = 'refusal_refund_remainder'
           AND wt.reference_id IN (SELECT r.id FROM public._1398_refusal_refund_remainders r
                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$n1$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 682 OR md5(v_src) IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1398: _order_refund_credited did not take the remainder branch (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n1$                                    WHERE r.order_id = p_order_id))
       OR (wt.reference_type = 'refusal_refund_remainder'
           AND wt.reference_id IN (SELECT r.id FROM public._1398_refusal_refund_remainders r
                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$n1$, $o1$                                    WHERE r.order_id = p_order_id))$o1$);
  IF length(v_new) IS DISTINCT FROM 436 OR md5(v_new) IS DISTINCT FROM '9a3a54bb13455022110507f3ce219a40' THEN
    RAISE EXCEPTION '1398: the _order_refund_credited splice changed more than its span - the inverse replace does not return the pre-image';
  END IF;
END
$refund1398$;

-- ─────────── a released fee reads as paid on the repeat tap ─────────────
-- 1386's repeat-tap flags read only the incident's refusal_fee_collection,
-- and its header names the limit: a settlement that posts an earning
-- without updating that column is invisible to the answer. This file's
-- admin_release_held_refusal_fee is exactly that settlement - it posts the
-- earning and clears the hold, and the collection record stays the truth
-- it was ('unrecorded': nobody answered at the door). So the repeat answer
-- learns to read the ledger as well: paid when the first report posted an
-- earning OR a refusal earning for the order exists now. The collection
-- record is not rewritten to make the answer come out right.
DO $cap1398_two$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text) is missing';
  END IF;
  IF length(v_src) = 10428 AND md5(v_src) = 'f67d8ab62a0c1a86d520b931ba199d6e' THEN
    RAISE NOTICE '1398: public.captain_report_customer_refused(uuid,text) already reads the ledger for a released fee';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 9372 OR md5(v_src) IS DISTINCT FROM '6bb2e67ee1b0c146ae5e3008d3c33d71' THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text) is % / %, neither the pinned pre-image (9372/6bb2e67ee1b0c146ae5e3008d3c33d71, the body 1386 leaves) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$, ''))) <> length($o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$) THEN
    RAISE EXCEPTION '1398: the repeat-tap flags (first answer) in public.captain_report_customer_refused(uuid,text) do not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$, $n1$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$);
  IF (length(v_new) - length(replace(v_new, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$, ''))) <> length($o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$) THEN
    RAISE EXCEPTION '1398: the repeat-tap flags (second answer) in public.captain_report_customer_refused(uuid,text) do not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$, $n2$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 10428 OR md5(v_src) IS DISTINCT FROM 'f67d8ab62a0c1a86d520b931ba199d6e' THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text) did not take the ledger-reading flags (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n2$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$);
  v_new := replace(v_new, $n1$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$);
  IF length(v_new) IS DISTINCT FROM 9372 OR md5(v_new) IS DISTINCT FROM '6bb2e67ee1b0c146ae5e3008d3c33d71' THEN
    RAISE EXCEPTION '1398: the public.captain_report_customer_refused(uuid,text) splices changed more than their spans - the inverse replaces do not return the pre-image';
  END IF;
END
$cap1398_two$;

DO $cap1398_boo$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text,boolean) is missing';
  END IF;
  IF length(v_src) = 14789 AND md5(v_src) = '7d4bb7f5fa2750aa0ff1f8be63cae6d7' THEN
    RAISE NOTICE '1398: public.captain_report_customer_refused(uuid,text,boolean) already reads the ledger for a released fee';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 13733 OR md5(v_src) IS DISTINCT FROM 'aac24dd971a60d7588dc4170be6daacf' THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text,boolean) is % / %, neither the pinned pre-image (13733/aac24dd971a60d7588dc4170be6daacf, the body 1386 leaves) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$, ''))) <> length($o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$) THEN
    RAISE EXCEPTION '1398: the repeat-tap flags (first answer) in public.captain_report_customer_refused(uuid,text,boolean) do not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$, $n1$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$);
  IF (length(v_new) - length(replace(v_new, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$, ''))) <> length($o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$) THEN
    RAISE EXCEPTION '1398: the repeat-tap flags (second answer) in public.captain_report_customer_refused(uuid,text,boolean) do not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_new, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$, $n2$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 14789 OR md5(v_src) IS DISTINCT FROM '7d4bb7f5fa2750aa0ff1f8be63cae6d7' THEN
    RAISE EXCEPTION '1398: public.captain_report_customer_refused(uuid,text,boolean) did not take the ledger-reading flags (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n2$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, $o2$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$);
  v_new := replace(v_new, $n1$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, $o1$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$);
  IF length(v_new) IS DISTINCT FROM 13733 OR md5(v_new) IS DISTINCT FROM 'aac24dd971a60d7588dc4170be6daacf' THEN
    RAISE EXCEPTION '1398: the public.captain_report_customer_refused(uuid,text,boolean) splices changed more than their spans - the inverse replaces do not return the pre-image';
  END IF;
END
$cap1398_boo$;

-- ─────────── the captain says why, in the same call that closes it ────────
-- This file does not transform the installed refusal RPCs:
-- it pinned 1234's two-argument body by md5 and spliced six spans into it. 1338
-- replaces that body with its own before this file runs, so the pin named a
-- writer that was right when it was written and stale one writer later, and the
-- chain could never reach this file with the pin satisfied. A body that belongs
-- to 1338 cannot be spliced from here either: the money inside it is 1338's.
--
-- What this file does instead:
--   * captain_report_customer_refused(uuid, text, text, boolean) asks the door's
--     question - why, and did he collect the fee - and delegates every money
--     decision to 1338's boolean route. It stamps the reason and applies that
--     reason's effects. It computes no amount of its own.
--   * _merchant_fault_refund(uuid) owns the ceiling difference for a merchant
--     fault: the customer is made whole to total_amount, the top-up goes through
--     the one remainder identity, and the ceiling guard travels with the code.
--   * _refusal_reason_effects(uuid) is the trigger's body, lifted out so the RPC
--     and the trigger share one implementation of the customer's debt and the
--     merchant's charge. The trigger keeps its place and calls it. Both
--     helpers refuse a rejected refusal themselves - marker or status -
--     so the guard holds for the trigger, the wrapper, and any caller
--     that arrives later, not only for the path that stamps the reason.
--
-- The doors compose in one order and only one. The boolean route first, because
-- it is what cancels the order and refunds the part this path keeps the fee out
-- of; then the reason is stamped on the incident; then the merchant-fault door
-- tops the customer up to total_amount; then the effects post the merchant's
-- charge or the customer's debt. Reversed, the trigger's own guard - a merchant
-- charge may not post before the customer's refund reaches its ceiling - aborts
-- the whole transaction, which is exactly what that order avoids.

CREATE OR REPLACE FUNCTION public._refusal_reason_effects(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%rowtype;
  v_fee numeric;
  v_reason text;
  v_collection text;
  v_inc_status text;
  v_rejected_at timestamptz;
  v_debt uuid;
  v_balance numeric;
  v_owner uuid;
  v_reason_ar text;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  IF v_order.status <> 'cancelled' OR v_order.cancelled_by IS DISTINCT FROM 'customer' THEN
    RETURN;
  END IF;
  IF v_order.user_id IS NULL THEN
    RETURN;
  END IF;
  -- Only a door refusal recorded through the incident flow counts. A customer's
  -- own cancellation sets the same cancelled_by and owes nothing.
  SELECT i.refusal_reason_code, i.refusal_fee_collection, i.status, i.refusal_rejected_at
    INTO v_reason, v_collection, v_inc_status, v_rejected_at
    FROM public.delivery_incidents i
   WHERE i.order_id = v_order.id AND i.kind = 'customer_refused'
   ORDER BY i.created_at
   LIMIT 1;
  -- A refusal an admin judged false moves no money here, whatever reason
  -- the row carries and whatever status it carries now. The marker is
  -- what makes that survive ordinary resolution: resolve flips the
  -- status to 'resolved' and overwrites the judgment columns, but never
  -- refusal_rejected_at. Checking the status too covers a row rejected
  -- before the marker could be read. This guard lives in the shared
  -- effects, not only in the wrapper's stamp, so the orders trigger and
  -- any future caller are refused by the same sentence.
  IF v_rejected_at IS NOT NULL OR v_inc_status = 'rejected' THEN
    RETURN;
  END IF;
  IF v_reason IS NULL THEN
    -- No incident, or an incident with no reason. Either way the customer's
    -- word stands and nothing is owed.
    RETURN;
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);

  IF v_reason IN ('short', 'wrong', 'damaged') THEN
    -- The merchant's fault: the customer owes nothing (his refund included the
    -- fee) and the merchant bears the wasted trip, as a named charge on the
    -- wallet ledger he already has. 533's _mwallet_post is the only writer of
    -- that balance, and (order_id, kind) makes this once per order.
    IF v_order.merchant_id IS NOT NULL AND v_fee > 0 THEN
      -- Under orders_payment_status_check, paid and refunded are the two
      -- statuses that mean money was collected. Update this guard if another
      -- collected-money status is added.
      -- Merchant fault makes the RPC ceiling equal to total_amount. If they
      -- diverge, this ledger guard wins: fail the cancellation with
      -- REFUND_CREDIT_FAILED rather than charge a fee on a partial refund.
      -- The ceiling is read through the one helper every refund path reads, not
      -- summed again here by wt.user_id: a pre-existing credit whose user_id is
      -- NULL (the legacy shape 1401 counts through the wallet) reached the
      -- ceiling in the helper's sum and missed it in this one, so the charge
      -- failed closed on a customer who had in fact been made whole.
      IF v_order.payment_status IN ('paid', 'refunded') AND coalesce(v_order.total_amount,0) > 0
         AND public._order_refund_credited(v_order.id) < round(v_order.total_amount,2) THEN
        RAISE EXCEPTION 'REFUND_CREDIT_FAILED: merchant fee cannot post before the customer refund reaches its ceiling';
      END IF;
      v_balance := public._mwallet_post(
        v_order.merchant_id, 'refusal_delivery_fee', -v_fee, v_order.id,
        'delivery fee for a refused delivery (' || v_reason || ')', NULL);
      -- A matching active charge is a no-op, with no second notification.
      -- A conflicting row alone does not prove who was charged, or how much.
      IF v_balance IS NULL THEN
        IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                    WHERE l.order_id = v_order.id AND l.kind = 'refusal_delivery_fee'
                      AND l.merchant_id = v_order.merchant_id AND l.amount = -v_fee)
           AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                            WHERE l.order_id = v_order.id AND l.kind = 'refusal_delivery_fee_reversal') THEN
          RETURN;
        END IF;
        RAISE EXCEPTION 'REFUSAL_FEE_POST_FAILED: no matching unreversed merchant fee; cancellation and refund were not committed';
      END IF;
      v_reason_ar := CASE v_reason WHEN 'short' THEN 'ناقص'
                                   WHEN 'wrong' THEN 'غلط'
                                   ELSE 'تالف' END;
      SELECT m.owner_user_id INTO v_owner
        FROM public.merchants m WHERE m.id = v_order.merchant_id;
      IF v_owner IS NOT NULL THEN
        -- Named, with the order, the reason and the amount: never a dip he has
        -- to guess at, and it says where the appeal lives.
        INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
        VALUES (v_owner, 'خصم رسوم توصيل',
                format('الطلب رقم %s اترفض استلامه لأن الطلب %s، واتخصم من محفظتك رسوم التوصيل %s جنيه. لو الطلب كان سليم، اعترض على الخصم من محفظتك وهنراجعه.',
                       left(v_order.id::text, 8), v_reason_ar, v_fee),
                'merchant',
                jsonb_build_object('event', 'refusal_fee_charged',
                                   'order_id', v_order.id, 'amount', v_fee,
                                   'refusal_reason_code', v_reason),
                true);
      END IF;
    END IF;
    RETURN;
  END IF;

  IF v_reason <> 'not_wanted' THEN
    RETURN;
  END IF;
  -- When the order was paid, 849 keeps the fee and refunds the goods only: the
  -- fee was collected, so there is nothing owed. A debt exists only where
  -- nobody paid the fee at all.
  IF v_order.payment_status IN ('paid', 'refunded') THEN
    RETURN;
  END IF;
  IF v_fee <= 0 THEN
    RETURN;
  END IF;
  -- The captain said at the door that he took the fee in cash. That is the third way
  -- the fee is collected, beside a paid order and a confirmed transfer, and it is the
  -- one this helper used to miss: the mark is written on the incident by the report
  -- route (1338:849-852) before this function runs, so it is here to be read. Missing
  -- it charged a customer twice for one delivery - a debt for money already in the
  -- captain's hand, and the wallet collection on top of it.
  --
  -- Only 'collected' skips. 'unrecorded' is the shipped two-argument route, where the
  -- platform genuinely does not know; treating that as paid would let a real debt
  -- vanish, and 1400 holds the fee until a person answers.
  IF v_collection = 'collected' THEN
    RETURN;
  END IF;

  -- The customer may have paid the shop directly, in a transfer the shop
  -- CONFIRMED. Then the fee was collected and a debt would charge him twice for
  -- one delivery. 'paid_marked' is only the customer saying he paid: if the shop
  -- never confirms, the deadline sweep marks it disputed and this never runs
  -- again, so skipping on the claim would let a customer refuse goods unpaid and
  -- order again. An unconfirmed claim therefore does not skip; the debt is
  -- created, and _void_debt_on_direct_confirm voids it if the shop confirms later.
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              WHERE d.order_id = v_order.id
                AND d.state = 'confirmed') THEN
    RETURN;
  END IF;
  -- The same confirmed transfer, one cancellation later: 528's cancel trigger
  -- moves the row to 'cancelled' and keeps the previous state only in
  -- direct_payment_events, and it fires on the same order update that closes
  -- this refusal, before this function reads the row. A fee the shop confirmed
  -- and then refunds directly (528's own sentence for that state) was
  -- collected; reading only the live state created a debt for it.
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              JOIN public.direct_payment_events e
                ON e.order_id = d.order_id AND e.action = 'order_cancelled'
               AND e.meta ->> 'previous_state' = 'confirmed'
              WHERE d.order_id = v_order.id
                AND d.state = 'cancelled') THEN
    RETURN;
  END IF;

  INSERT INTO public.customer_delivery_debts (user_id, order_id, amount)
  VALUES (v_order.user_id, v_order.id, v_fee)
  ON CONFLICT (order_id) DO NOTHING
  RETURNING id INTO v_debt;

  IF v_debt IS NOT NULL THEN
    -- The sentence the customer reads at the moment it applies. No score, no
    -- warning ladder: he owes the fee, and here is what it stops.
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_order.user_id,
            'رسوم توصيل مستحقة',
            format('الطلب رقم %s اترفض استلامه، ورسوم التوصيل %s جنيه لسه متدفعتش. المبلغ ده بقى مستحق عليك، ولحد ما يتسدد أو حد من الدعم يشيله مش هتقدر تعمل طلب جديد.',
                   left(v_order.id::text, 8), v_fee),
            'account',
            jsonb_build_object('event', 'delivery_debt_created',
                               'order_id', v_order.id, 'debt_id', v_debt, 'amount', v_fee),
            true);
  END IF;
  RETURN;
END;
$function$;

REVOKE ALL ON FUNCTION public._refusal_reason_effects(uuid) FROM PUBLIC, anon, authenticated;

-- The ceiling difference a merchant fault owes the customer. 849 and 1338 keep
-- the delivery fee and refund total - fee; when the fault is the merchant's the
-- customer pays nothing, so the ceiling is the whole order. The top-up is the
-- only money this file adds, and it is bounded by the same cumulative cap as
-- every other refund on the order.
CREATE OR REPLACE FUNCTION public._merchant_fault_refund(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%rowtype;
  v_fee numeric;
  v_ceiling numeric;
  v_already numeric;
  v_refund numeric;
  v_credited numeric := 0;
  v_credit jsonb;
  v_refund_ref uuid;
  v_canonical_credit boolean;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  v_ceiling := round(coalesce(v_order.total_amount, 0), 2);

  -- A refusal judged false tops nobody up. The customer keeps the refund
  -- the cancellation already gave him (the goods, fee kept), the merchant
  -- bears no charge for a claim that was not true, and the rejection -
  -- not this door - is what already settled both sides. The marker is
  -- read because ordinary resolution can flip a rejected incident's
  -- status to 'resolved' without touching it.
  IF EXISTS (SELECT 1 FROM public.delivery_incidents i
              WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
                AND (i.refusal_rejected_at IS NOT NULL OR i.status = 'rejected')) THEN
    RETURN jsonb_build_object('ok', true, 'collected', false,
                              'ceiling', v_ceiling, 'refunded', 0,
                              'refusal_rejected', true);
  END IF;

  -- Nothing was collected, so there is nothing to give back: the merchant still
  -- bears the fee, and the customer owes nothing because he never paid.
  IF v_order.payment_status NOT IN ('paid', 'refunded') THEN
    RETURN jsonb_build_object('ok', true, 'collected', false,
                              'ceiling', v_ceiling, 'refunded', 0);
  END IF;

  -- This function holds the order lock. Read the cumulative cap over every
  -- refund identity before paying: the remainder must reach the wallet before
  -- the merchant's charge can post, because the effects guard reads it.
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(v_ceiling - v_already, 2), 0);

  IF v_refund > 0 THEN
    IF v_order.user_id IS NULL THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: merchant-fault order has no customer wallet';
    END IF;
    -- A canonical refund already owns this order's reference under 558's
    -- (user_id, type, reference_id) uniqueness, so the top-up cannot reuse it.
    -- One immutable order-linked identity carries the remainder instead.
    SELECT EXISTS (SELECT 1 FROM public.wallet_transactions wt
                    JOIN public.wallets w ON w.id = wt.wallet_id
                   WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                     AND wt.type = 'credit' AND w.user_id = v_order.user_id)
      INTO v_canonical_credit;
    IF v_canonical_credit THEN
      INSERT INTO public._1398_refusal_refund_remainders(order_id, user_id)
      VALUES (p_order_id, v_order.user_id)
      ON CONFLICT (order_id) DO NOTHING
      RETURNING id INTO v_refund_ref;
      IF v_refund_ref IS NULL THEN
        SELECT r.id INTO v_refund_ref
          FROM public._1398_refusal_refund_remainders r WHERE r.order_id = p_order_id;
      END IF;
    END IF;
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for refused order ' || p_order_id::text
                       || ' (merchant fault: the delivery fee is refunded too)',
      p_reference_type := CASE WHEN v_refund_ref IS NULL THEN 'refund' ELSE 'refusal_refund_remainder' END,
      p_reference_id := coalesce(v_refund_ref, p_order_id));
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := public._order_refund_credited(p_order_id);
  END IF;

  -- The guard travels with the code that could break it: a merchant-fault
  -- refund that stopped short of the ceiling must fail here, not charge him.
  IF v_already < v_ceiling THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: order refund ceiling was not reached';
  END IF;

  UPDATE public.orders
     SET payment_status = 'refunded', updated_at = now()
   WHERE id = p_order_id AND payment_status <> 'refunded';

  RETURN jsonb_build_object('ok', true, 'collected', true,
                            'ceiling', v_ceiling, 'refunded', v_credited,
                            'credited_total', v_already);
END;
$function$;

REVOKE ALL ON FUNCTION public._merchant_fault_refund(uuid) FROM PUBLIC, anon, authenticated;

-- The door's four answers, and the arrival gate in front of the payment.
--
-- The gate is this file's own feature and it is evaluated before anything is
-- delegated, so the payment step is either reached or never reached: a captain
-- who claims a refusal without being at the address is not paid, and nothing is
-- paid that would then have to be taken back. The gate's switch defaults false,
-- and this file has never been applied anywhere, so this is the only shape of the
-- feature that has ever existed in the tree.
--
-- Held means 1338's two-argument route: it closes the order and records the
-- incident with the collection unrecorded, and it moves no money at all. 1400's
-- trigger then marks the fee held on that incident, and an admin releases it.
-- Paid means 1338's boolean route, which owns every amount.
--
-- The boolean argument matters: 1400 installs a text overload that refuses to
-- pay without a collection answer, so a bare literal in that position would
-- reach the wrong function.
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid, p_note text, p_reason_code text, p_fee_collected boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_reason text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_result jsonb;
  v_incident uuid;
  v_driver uuid;
  v_ride uuid;
  v_door jsonb;
  v_held boolean := false;
  v_duplicate boolean := false;
  v_stamped boolean := false;
  v_stamped_id uuid;
  v_inc_status text;
  v_inc_rejected_at timestamptz;
  v_stored_reason text;
  v_was_rejected boolean := false;
BEGIN
  -- A missing reason is not a reason to lose a fee, and this is the header's rule
  -- rather than a convenience: the rule must never charge anyone by omission, and the
  -- app collects the reason at the tap - so a report that arrives without one is
  -- recorded, the captain is paid, and nothing is charged to the customer or the
  -- merchant (the shared reason effects return early on a null reason). The stamp
  -- further down fills the reason in when a later tap brings it, which is the branch
  -- that used to be unreachable. What makes the pattern safe to allow is that it is
  -- countable: admin_list_reason_less_refusals shows the owner which captain keeps
  -- arriving without one. A gate here would have stopped the honest captain on a bad
  -- signal instead, which is the worse error.
  --
  -- A reason that IS present but is not one of the four is still refused outright: it
  -- would decide money, and 'other' is not a decision anyone can price.
  IF v_reason IS NOT NULL AND v_reason NOT IN ('short', 'wrong', 'damaged', 'not_wanted') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON',
                              'allowed', jsonb_build_array('short', 'wrong', 'damaged', 'not_wanted'));
  END IF;

  -- The gate, before anything is delegated. It reads the order and the ride the
  -- way 1338's route does; the route itself is still what decides whether this
  -- caller may report at all, so a read here grants nothing.
  IF coalesce((SELECT arrival_gate_enabled FROM public._1398_refusal_rollout WHERE id = 1), false) THEN
    SELECT o.driver_id INTO v_driver FROM public.orders o WHERE o.id = p_order_id;
    SELECT r.id INTO v_ride
      FROM public.rides r
     WHERE r.order_id = p_order_id
     ORDER BY r.created_at DESC
     LIMIT 1;
    IF v_driver IS NOT NULL AND v_ride IS NOT NULL THEN
      v_door := public._refusal_fee_at_door(v_driver, v_ride);
      v_held := NOT coalesce((v_door ->> 'at_door')::boolean, false);
    END IF;
  END IF;

  IF v_held THEN
    -- Held: the two-argument route. No payment is reached, so nothing is paid
    -- and nothing has to be reversed; the collection stays unrecorded and 1400
    -- marks the fee held on the incident it inserts.
    v_result := public.captain_report_customer_refused(p_order_id, p_note);
  ELSE
    -- Paid: 1338's boolean route, which owns every amount.
    v_result := public.captain_report_customer_refused(p_order_id, p_note, p_fee_collected);
  END IF;
  IF coalesce((v_result ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RETURN v_result;
  END IF;

  v_incident := nullif(v_result ->> 'incident_id', '')::uuid;
  IF v_incident IS NULL THEN
    RETURN v_result;
  END IF;

  v_duplicate := coalesce((v_result ->> 'duplicate')::boolean, false);

  -- Was this refusal already judged false? The marker answers even when
  -- ordinary resolution has since flipped the status to 'resolved': the
  -- baseline resolve door overwrites status, resolution and the resolver
  -- columns, but never refusal_rejected_at. A judged-false report is
  -- frozen - no stamp fills its reason, no collection answer is written
  -- onto it, and none of its money runs below. The read here decides the
  -- effects gate and the answer; the UPDATE guards under it decide the
  -- writes themselves, so a rejection landing between this read and a
  -- stamp still cannot be stamped over (the reject door holds the row
  -- lock, and the stamp's WHERE re-reads the row it waited for).
  SELECT i.status, i.refusal_rejected_at, i.refusal_reason_code
    INTO v_inc_status, v_inc_rejected_at, v_stored_reason
    FROM public.delivery_incidents i WHERE i.id = v_incident;
  v_was_rejected := v_inc_rejected_at IS NOT NULL OR v_inc_status = 'rejected';

  -- A second tap answers the first report and does not rewrite its reason: the
  -- report is what it was. Only a report with no reason yet is stamped. The
  -- stamp is measured, not assumed: a reason that arrives on a retry is the
  -- moment its money becomes decidable, and the effects below run for it in
  -- this same call instead of being skipped as a repeat. A rejected report
  -- is never stamped: filling its reason in would make a judged-false
  -- claim decidable again, and its money - the merchant-fault top-up, the
  -- merchant's charge, the customer's debt - would move on a claim an
  -- admin already settled, with no door left to undo it.
  UPDATE public.delivery_incidents
     SET refusal_reason_code = v_reason
   WHERE id = v_incident AND refusal_reason_code IS NULL
     AND status <> 'rejected' AND refusal_rejected_at IS NULL
  RETURNING id INTO v_stamped_id;
  v_stamped := v_stamped_id IS NOT NULL AND v_reason IS NOT NULL;

  -- The collection answer is recorded even when the earning is held. The held
  -- path delegates to the two-argument route, which can only write
  -- 'unrecorded'; dropping p_fee_collected there charged a not_wanted customer
  -- a debt for cash already in the captain's hand and left the release door
  -- unable to price the collected case. Only an 'unrecorded' row is answered:
  -- a collection answer already on the record is the first report's, and a
  -- retry does not rewrite it.
  UPDATE public.delivery_incidents
     SET refusal_fee_collection = CASE WHEN p_fee_collected THEN 'collected'
                                       ELSE 'not_collected' END
   WHERE id = v_incident AND refusal_fee_collection = 'unrecorded'
     AND status <> 'rejected' AND refusal_rejected_at IS NULL;

  -- The gate's own sentence, so the admin who releases the fee reads why it was
  -- held rather than a generic "nobody asked". A duplicate answer sets no hold:
  -- the fee it names may already be paid (a released fee, or the boolean
  -- collected path's earning), and re-flagging it held sent the release door
  -- into the earnings unique index as a raw database error.
  IF v_held AND NOT v_duplicate THEN
    UPDATE public.delivery_incidents
       SET refusal_fee_held = true,
           refusal_fee_held_reason = left(coalesce(v_door ->> 'reason', 'not at the door'), 300)
     WHERE id = v_incident
       AND status <> 'rejected' AND refusal_rejected_at IS NULL;
  END IF;

  -- A repeat tap that changed nothing above applies nothing twice; a repeat
  -- tap that stamped the reason applies that reason's money now. The effects
  -- are idempotent anyway (one debt row per order, one charge per order), and
  -- the merchant-fault door recomputes the cap rather than paying a fixed sum.
  -- A rejected refusal runs neither door: its money was settled by the
  -- rejection, and both helpers refuse it again on their own read, so this
  -- gate is the wrapper's half of a guard that does not depend on it.
  IF (NOT v_duplicate OR v_stamped) AND NOT v_was_rejected THEN
    IF v_reason IN ('short', 'wrong', 'damaged') THEN
      v_result := v_result || public._merchant_fault_refund(p_order_id);
    END IF;
    PERFORM public._refusal_reason_effects(p_order_id);
  END IF;

  -- The answer names the hold as it stands on the incident, not as the gate
  -- evaluated it: a duplicate tap that set no hold must not report one.
  SELECT i.refusal_fee_held INTO v_held FROM public.delivery_incidents i WHERE i.id = v_incident;

  -- On a rejected refusal the answer names the reason on the record
  -- (none was stamped), not the reason the retry carried in.
  RETURN v_result || jsonb_build_object('refusal_reason_code',
                                       CASE WHEN v_was_rejected THEN v_stored_reason
                                            ELSE v_reason END,
                                       'captain_fee_held', v_held,
                                       'at_door', CASE WHEN v_door IS NULL THEN NULL
                                                       ELSE coalesce((v_door ->> 'at_door')::boolean, false) END);
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text, text, boolean) TO authenticated;


-- ─────────────────────── the debt on the customer ─────────────────────────
-- One row per order: the refusal happened once, so the fee is owed once. The
-- status is the whole lifecycle: open (blocking), settled (an admin saw the
-- transfer), written_off (an admin forgave it), void (the refusal was rejected,
-- so there was never a debt).
-- ─────────── an admin reads a held fee and releases it ────────────────────
CREATE OR REPLACE FUNCTION public.admin_release_held_refusal_fee(p_incident_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_inc public.delivery_incidents%rowtype;
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_fee numeric;
  v_exists integer;
  v_region uuid;
  v_rate numeric;
  v_commission numeric;
  v_captain_uid uuid;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_inc FROM public.delivery_incidents WHERE id = p_incident_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_inc.kind <> 'customer_refused' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_REFUSAL', 'kind', v_inc.kind);
  END IF;
  -- A refusal judged false is never paid, and the judgment is read from
  -- the marker as well as the status: ordinary resolution flips a
  -- rejected incident to 'resolved' and overwrites resolution and the
  -- resolver columns, so status alone would let a washed rejection
  -- through. The refusal names the judgment ('rejected'), not the
  -- status the row happens to carry now, and it comes before NOT_HELD:
  -- the reject door clears the hold, so a rejected fee refused here
  -- reads as the judgment it is, not as a missing hold.
  IF v_inc.refusal_rejected_at IS NOT NULL OR v_inc.status = 'rejected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', 'rejected');
  END IF;
  -- 'resolved' is an ordinary incident closure that touches no refusal
  -- money - the reject door's own sentence - so a held fee it left
  -- behind is still owed and still decidable here. Refusing it stranded
  -- the fee owed, listed and unpayable, with no reopen door anywhere:
  -- 1400's backfill holds resolved incidents on purpose, and an admin
  -- closing a held incident by ordinary resolution before releasing it
  -- stranded the same way. This door pays open and resolved alike; any
  -- other status is refused by name.
  IF v_inc.status NOT IN ('open', 'resolved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_inc.status);
  END IF;
  IF NOT v_inc.refusal_fee_held THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_HELD');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_inc.order_id;
  -- The permission says he may reverse a captain's compensation; the region
  -- says for whom. Every sibling money door in this file applies the same
  -- scope on the customer's region, and the held list this door is reached
  -- from is scoped the same way: a holder scoped to one region releases his
  -- own queue, not the country's.
  SELECT u.region_id INTO v_region FROM public.users u WHERE u.id = v_order.user_id;
  IF NOT public._admin_scope_allows(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_REGION');
  END IF;
  v_driver := v_order.driver_id;
  IF v_driver IS NULL THEN
    -- the finalizer clears orders.driver_id; the incident still names who
    -- reported it, and that reporter is the captain of this trip
    SELECT d.id INTO v_driver FROM public.drivers d WHERE d.user_id = v_inc.reporter_user_id;
  END IF;
  SELECT r.id INTO v_ride FROM public.rides r WHERE r.order_id = v_inc.order_id
   ORDER BY r.created_at DESC LIMIT 1;
  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  IF v_driver IS NULL OR v_ride IS NULL OR v_fee <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_TO_PAY',
                              'driver', v_driver IS NOT NULL, 'ride', v_ride IS NOT NULL, 'fee', v_fee);
  END IF;

  -- The same ledger the report path relies on: a release after the fee was
  -- already paid is a duplicate, not a second payment. Both earning types
  -- count, as the held list counts them: the boolean collected path books
  -- 'refusal_fee', and counting only 'cancellation_compensation' sent a
  -- re-flagged collected fee into driver_earnings_order_uidx as a raw
  -- unique violation instead of this answer.
  SELECT count(*) INTO v_exists FROM public.driver_earnings e
   WHERE e.order_id = v_inc.order_id
     AND e.type IN ('cancellation_compensation', 'refusal_fee');
  IF v_exists > 0 THEN
    UPDATE public.delivery_incidents
       SET refusal_fee_held = false,
           refusal_fee_held_reason = left(coalesce(refusal_fee_held_reason, '') || ' | released: the fee was already on the ledger', 300)
     WHERE id = p_incident_id;
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_PAID', 'duplicate', true);
  END IF;

  IF v_inc.refusal_fee_collection = 'collected' THEN
    -- The captain already holds the fee in cash: releasing pays nothing twice.
    -- What the review settles is the record the boolean collected path would
    -- have written at the door - the net earning, the commission debt, and
    -- the platform's commission row - priced by the same resolver that path
    -- uses, so a held collected fee ends in exactly the state an unheld one
    -- does.
    SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_driver;
    v_rate := public._resolve_commission_rate('driver', v_driver, public._driver_region(v_driver));
    IF v_rate IS NULL THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
    END IF;
    v_commission := public.calculate_commission(v_fee, v_rate);
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, v_inc.order_id, 'refusal_fee', v_fee - v_commission, 'EGP',
            'Released after review: delivery fee ' || v_fee::text
            || ' collected at the door, less ' || v_rate::text
            || '% platform commission (order ' || left(v_inc.order_id::text, 8) || ')');
    IF v_commission > 0 THEN
      PERFORM public._dwallet_post(v_driver, 'commission', -v_commission, v_inc.order_id,
                                   'customer refused at the door: fee collected in cash, released after review', NULL);
    END IF;
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES
      (v_captain_uid, 'order_driver', v_inc.order_id, v_fee, v_rate, v_commission,
       v_fee - v_commission, 'EGP', 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  ELSE
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, v_inc.order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Released after review: the refusal stands and the trip is paid (order '
            || left(v_inc.order_id::text, 8) || ')');
  END IF;

  UPDATE public.delivery_incidents
     SET refusal_fee_held = false,
         refusal_fee_held_reason = left(coalesce(refusal_fee_held_reason, '') || ' | released by review', 300)
   WHERE id = p_incident_id;

  PERFORM public.write_audit('REFUSAL_FEE_RELEASED', 'delivery_incidents', p_incident_id::text,
    jsonb_build_object('order_id', v_inc.order_id, 'driver_id', v_driver, 'amount', v_fee));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'amount', v_fee, 'driver_id', v_driver,
                            'collection', v_inc.refusal_fee_collection,
                            'commission', coalesce(v_commission, 0));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_release_held_refusal_fee(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_release_held_refusal_fee(uuid) TO authenticated;

CREATE TABLE IF NOT EXISTS public.customer_delivery_debts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  amount numeric(10,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL DEFAULT 'EGP',
  status text NOT NULL DEFAULT 'open'
    CHECK (status = ANY (ARRAY['open'::text, 'settled'::text, 'written_off'::text, 'void'::text])),
  reason text NOT NULL DEFAULT 'the customer did not want the delivery and the fee was not collected',
  refusal_reason_code text NOT NULL DEFAULT 'not_wanted'
    CHECK (refusal_reason_code = 'not_wanted'),
  created_at timestamptz NOT NULL DEFAULT now(),
  settled_at timestamptz,
  settled_by uuid,
  settle_reference text,
  settle_note text,
  -- LEGACY: readable, never written again (the top-up path was removed before it shipped a
  -- row; the column stays so a settlement that ever pointed at a request keeps that fact).
  -- No unique index on it: nothing can write it.
  settled_topup_request_id uuid REFERENCES public.topup_requests(id) ON DELETE SET NULL,
  written_off_at timestamptz,
  written_off_by uuid,
  write_off_reason text,
  voided_at timestamptz,
  voided_by uuid,
  void_reason text,
  CONSTRAINT customer_delivery_debts_settled_shape CHECK (
    status <> 'settled' OR (settled_at IS NOT NULL AND settled_by IS NOT NULL)),
  CONSTRAINT customer_delivery_debts_written_off_shape CHECK (
    status <> 'written_off' OR (written_off_at IS NOT NULL AND written_off_by IS NOT NULL
                                AND write_off_reason IS NOT NULL)),
  CONSTRAINT customer_delivery_debts_void_shape CHECK (
    status <> 'void' OR (voided_at IS NOT NULL AND void_reason IS NOT NULL))
);

CREATE UNIQUE INDEX IF NOT EXISTS customer_delivery_debts_order_uidx
  ON public.customer_delivery_debts (order_id);
CREATE INDEX IF NOT EXISTS customer_delivery_debts_open_uidx
  ON public.customer_delivery_debts (user_id) WHERE status = 'open';

-- A debt has one origin: the customer's own choice ('not_wanted'). A rejected
-- refusal never creates one; the platform carries that fee.
ALTER TABLE public.customer_delivery_debts
  DROP CONSTRAINT IF EXISTS customer_delivery_debts_refusal_reason_code_check;
ALTER TABLE public.customer_delivery_debts
  ADD CONSTRAINT customer_delivery_debts_refusal_reason_code_check
  CHECK (refusal_reason_code = 'not_wanted');

ALTER TABLE public.customer_delivery_debts ENABLE ROW LEVEL SECURITY;
-- No policy and no grant: a client reaches its own debt through
-- get_my_order_block() and nothing else. The row carries money and an internal
-- reason, and the app has no business reading the table directly.
REVOKE ALL ON public.customer_delivery_debts FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.customer_delivery_debts TO service_role;

-- ─────────── 'not_wanted' and nothing else becomes a debt ────────────────
-- Capture point: the order row, not the reporting function. 849 writes the
-- incident and then closes the order through the shared finalizer, and the
-- finalizer is the one place every customer-refusal path ends. Reading the
-- closed row means a future path that closes an order as a customer refusal
-- still owes the fee, and it keeps this file out of the reporting body.
CREATE OR REPLACE FUNCTION public._capture_customer_refusal_debt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- The reason's effects live in one place so the RPC and this trigger cannot
  -- drift: the customer's debt for 'not_wanted', the merchant's charge for his
  -- own fault. This trigger is what catches a cancellation that did not come
  -- through the RPC - an admin path, a sweep, a replay.
  IF NEW.status <> 'cancelled' OR NEW.cancelled_by IS DISTINCT FROM 'customer' THEN
    RETURN NULL;
  END IF;
  IF OLD.status = 'cancelled' THEN
    RETURN NULL;
  END IF;
  PERFORM public._refusal_reason_effects(NEW.id);
  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS trg_capture_customer_refusal_debt ON public.orders;
CREATE TRIGGER trg_capture_customer_refusal_debt
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status = 'cancelled')
  EXECUTE FUNCTION public._capture_customer_refusal_debt();

-- The shop confirms the transfer after the refusal: the fee was collected, so the
-- debt the unconfirmed claim allowed is voided. The debt row is keyed by order, so
-- a debt that was voided here is never created a second time.
CREATE OR REPLACE FUNCTION public._void_debt_on_direct_confirm()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_debt_status text;
BEGIN
  -- Lock the retained debt before deciding. The wallet collector also locks it
  -- before a debit. A concurrent confirmation sees the committed settled state
  -- instead of reading open, waiting, then silently confirming a second payment.
  SELECT d.status INTO v_debt_status FROM public.customer_delivery_debts d
   WHERE d.order_id = NEW.order_id FOR UPDATE;
  IF v_debt_status = 'settled' THEN
    RAISE EXCEPTION 'DEBT_ALREADY_SETTLED: the delivery fee on order % was already settled, so verifying this transfer would collect it twice; refund the transfer or reverse the settlement, do not confirm it', NEW.order_id;
  END IF;
  UPDATE public.customer_delivery_debts
     SET status = 'void',
         voided_at = now(),
         void_reason = 'a direct transfer for this order was verified, so the fee was collected'
   WHERE order_id = NEW.order_id AND status = 'open';
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public._void_debt_on_direct_confirm() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_void_debt_on_direct_confirm ON public.order_direct_payments;
CREATE TRIGGER trg_void_debt_on_direct_confirm
  AFTER UPDATE OF state ON public.order_direct_payments
  FOR EACH ROW WHEN (NEW.state = 'confirmed' AND OLD.state IS DISTINCT FROM NEW.state)
  EXECUTE FUNCTION public._void_debt_on_direct_confirm();

-- A receipt recorded AFTER the fact - an admin entering a transfer he verified,
-- on an order that was already cancelled - arrives as an INSERT, never as an
-- update of a row that no longer exists. Without this the customer who had
-- really paid stays blocked with his money in the platform's account, which is
-- the worst state in this flow. The same function runs, so the same
-- already-settled refusal applies.
DROP TRIGGER IF EXISTS trg_void_debt_on_direct_confirm_insert ON public.order_direct_payments;
CREATE TRIGGER trg_void_debt_on_direct_confirm_insert
  AFTER INSERT ON public.order_direct_payments
  FOR EACH ROW WHEN (NEW.state = 'confirmed')
  EXECUTE FUNCTION public._void_debt_on_direct_confirm();

-- Catch up if an earlier rollback already removed the receipt triggers. The
-- confirmed receipt itself is the source of truth; no blind debt deletion or
-- settlement. A historic double collection requires an explicit correction.
DO $replay_confirmed_receipts$
DECLARE v_order uuid;
BEGIN
  SELECT d.order_id INTO v_order FROM public.customer_delivery_debts d
  JOIN public.order_direct_payments p ON p.order_id = d.order_id
  WHERE d.status = 'settled' AND p.state = 'confirmed'
  ORDER BY d.order_id LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '1398 reapply: settled delivery debt and confirmed receipt both exist for order %; reconcile the duplicate before reapply', v_order;
  END IF;
  UPDATE public.customer_delivery_debts d
     SET status = 'void', voided_at = now(),
         void_reason = 'a direct transfer for this order was verified, so the fee was collected'
   WHERE d.status = 'open' AND EXISTS (
     SELECT 1 FROM public.order_direct_payments p WHERE p.order_id = d.order_id AND p.state = 'confirmed');
END
$replay_confirmed_receipts$;


-- ─────────── an open debt refuses the next order, at the row ──────────────
-- A BEFORE INSERT trigger rather than a guard inside create_order: create_order
-- is rewritten by other lanes (788 rebuilt its body by anchoring on it), and a
-- rule about money must not depend on the shape of a function someone else is
-- editing. This covers every way an order is created, including an admin
-- creating one for him, which is the rule the owner gave.
CREATE OR REPLACE FUNCTION public._orders_refuse_while_indebted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_total numeric;
  v_count integer;
  v_oldest uuid;
BEGIN
  IF NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT coalesce(sum(d.amount), 0), count(*)
    INTO v_total, v_count
    FROM public.customer_delivery_debts d
   WHERE d.user_id = NEW.user_id AND d.status = 'open';
  IF v_count = 0 THEN
    RETURN NEW;
  END IF;
  SELECT d.order_id INTO v_oldest
    FROM public.customer_delivery_debts d
   WHERE d.user_id = NEW.user_id AND d.status = 'open'
   ORDER BY d.created_at
   LIMIT 1;
  RAISE EXCEPTION 'ORDER_BLOCKED_DELIVERY_DEBT: عندك رسوم توصيل مستحقة بقيمة % جنيه على % طلب (أقدم طلب: %). دي مستحقة للكابتن عن المشوار اللي عمله، مش غرامة. كلّم الدعم من التطبيق من زرار «الدعم» اللي في حسابك، وهما هيساعدوك تسددها. لحد ما تتسدد، الطلبات الجديدة عليها حجز.',
    v_total, v_count, left(v_oldest::text, 8);
END;
$function$;

DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;
CREATE TRIGGER trg_orders_refuse_while_indebted
  BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_refuse_while_indebted();

-- ─────────── the app asks before checkout instead of failing at submit ────
CREATE OR REPLACE FUNCTION public.get_my_order_block()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_debts jsonb;
  v_total numeric;
  v_count integer;
  v_transfer_pending boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- A debt that exists only because the shop has not yet confirmed the customer's
  -- own transfer says so: the transfer state and the shop's confirm deadline come
  -- with it (order_direct_payments.confirm_deadline, set when the customer marks
  -- paid). When that deadline passes the existing sweep moves the transfer to
  -- 'disputed' by itself and the owner is told, so the customer is never waiting on
  -- a shop's silence with nobody looking.
  SELECT coalesce(jsonb_agg(jsonb_build_object('order_id', d.order_id,
                                               'amount', d.amount,
                                               'created_at', d.created_at,
                                               'transfer_state', p.state,
                                               'shop_confirm_deadline', p.confirm_deadline)
                            ORDER BY d.created_at), '[]'::jsonb),
         coalesce(sum(d.amount), 0), count(*),
         coalesce(bool_or(p.state IN ('paid_marked', 'disputed')
                          OR (p.state = 'cancelled' AND EXISTS (
                                SELECT 1 FROM public.direct_payment_events e
                                 WHERE e.order_id = p.order_id
                                   AND e.action = 'order_cancelled'
                                   AND e.meta ->> 'previous_state' IN ('paid_marked', 'disputed')))), false)
    INTO v_debts, v_total, v_count, v_transfer_pending
    FROM public.customer_delivery_debts d
    LEFT JOIN public.order_direct_payments p ON p.order_id = d.order_id
   WHERE d.user_id = v_uid AND d.status = 'open';
  RETURN jsonb_build_object(
    'ok', true,
    'blocked', v_count > 0,
    'count', v_count,
    'amount_due', v_total,
    'debts', v_debts,
    'transfer_pending', v_transfer_pending,
    'message_ar', CASE WHEN v_count > 0
      THEN format('عندك رسوم توصيل مستحقة بقيمة %s جنيه على %s طلب. دي مستحقة للكابتن عن المشوار اللي عمله، مش غرامة. كلّم الدعم من التطبيق من زرار «الدعم» اللي في حسابك، وهما هيساعدوك تسددها. لحد ما تتسدد، الطلبات الجديدة عليها حجز.', v_total, v_count)
           -- A direct customer-to-merchant transfer is switched off by the
           -- owner's rule, so the block message does not describe one. If a
           -- pending direct payment is ever recorded, transfer_pending still
           -- says so in the payload for whoever reads it, and the sentence above
           -- already points the customer at support, which is the only path
           -- that can settle it.
      ELSE NULL END);
END;
$function$;

-- ─────────── an admin settles the debt against a transfer he saw ──────────
-- THE CUSTOMER IS TOLD TO ASK SUPPORT, AND THAT IS THE PATH THAT EXISTS.
--   The copy names the support button in his own profile, because that is a real
--   screen on master (profile_page.dart -> /support) and the customer wallet
--   screen is being removed from the customer app by 911. Telling him to top up
--   a wallet he cannot open would be a dead end, and a dead end reads as a broken
--   app. pay_my_delivery_debt (1399) still exists for a customer who holds a
--   refund balance and for whoever wires a screen later; it is not what the block
--   message promises.
CREATE OR REPLACE FUNCTION public.admin_settle_customer_debt(
  p_debt_id uuid,
  p_reference text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_topup_request_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_debt public.customer_delivery_debts%rowtype;
  v_region uuid;
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'settle_customer_debt') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_debt FROM public.customer_delivery_debts WHERE id = p_debt_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_debt.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_debt.status);
  END IF;
  SELECT u.region_id INTO v_region FROM public.users u WHERE u.id = v_debt.user_id;
  IF NOT public._admin_scope_allows(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_REGION');
  END IF;
  -- Settling "by a top-up request" is not a thing this function does. An approved
  -- top-up has already CREDITED the customer's wallet; marking his debt settled by
  -- it would leave that credit in the wallet and take nothing for the fee, and the
  -- same request could be used again for the next debt. A debt the wallet holds is
  -- paid by the customer with pay_my_delivery_debt(), which debits the wallet
  -- through wallet_pay and settles in the same transaction. The parameter stays so
  -- the signature, and the one client-visible function, does not change.
  IF p_topup_request_id IS NOT NULL THEN
    RAISE EXCEPTION 'SETTLE_BY_TOPUP_REMOVED: a debt the wallet holds is paid by the customer with pay_my_delivery_debt(); the top-up request id is not accepted here';
  END IF;
  -- The reference form is for money that is NOT in the wallet: an admin who saw a
  -- transfer made outside the app. Using it to settle a debt the wallet already
  -- holds is the admin making, by hand, the hole the paragraph above closes.
  --
  -- A settlement with no reference cannot be audited and cannot be reversed, so
  -- it is indistinguishable from a write-off nobody authorised. The reference is
  -- required, not defaulted and not trimmed into existence. This function does
  -- not look at the order's status, on purpose: money that arrived for a refused
  -- order still arrived after that order was cancelled, and that is the case the
  -- customer is most likely to be stuck in.
  IF v_reference IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED',
      'message', 'a settlement needs the reference of the transfer you verified; without one nobody can audit or reverse it, and it would be a write-off by another name');
  END IF;

  UPDATE public.customer_delivery_debts
     SET status = 'settled',
         settled_at = now(),
         settled_by = v_uid,
         settle_reference = v_reference,
         settle_note = nullif(btrim(coalesce(p_note, '')), '')
   WHERE id = p_debt_id;

  PERFORM public.write_audit('CUSTOMER_DEBT_SETTLED', 'customer_delivery_debts', p_debt_id::text,
    jsonb_build_object('order_id', v_debt.order_id, 'user_id', v_debt.user_id,
                       'amount', v_debt.amount, 'reference', v_reference,
                       'topup_request_id', p_topup_request_id));

  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_debt.user_id, 'تم سداد رسوم التوصيل',
          format('اتسددت رسوم التوصيل بقيمة %s جنيه على الطلب رقم %s. تقدر تعمل طلب جديد.',
                 v_debt.amount, left(v_debt.order_id::text, 8)),
          'account',
          jsonb_build_object('event', 'delivery_debt_settled', 'order_id', v_debt.order_id,
                             'debt_id', p_debt_id, 'amount', v_debt.amount),
          true);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'settled',
                            'amount', v_debt.amount);
END;
$function$;

-- ─────────── an admin forgives the debt, and says why ─────────────────────
CREATE OR REPLACE FUNCTION public.admin_write_off_customer_debt(
  p_debt_id uuid,
  p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_debt public.customer_delivery_debts%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_region uuid;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'write_off_customer_debt') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG', 'max', 300);
  END IF;
  SELECT * INTO v_debt FROM public.customer_delivery_debts WHERE id = p_debt_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_debt.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_debt.status);
  END IF;
  SELECT u.region_id INTO v_region FROM public.users u WHERE u.id = v_debt.user_id;
  IF NOT public._admin_scope_allows(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_REGION');
  END IF;

  UPDATE public.customer_delivery_debts
     SET status = 'written_off',
         written_off_at = now(),
         written_off_by = v_uid,
         write_off_reason = v_reason
   WHERE id = p_debt_id;

  PERFORM public.write_audit('CUSTOMER_DEBT_WRITTEN_OFF', 'customer_delivery_debts', p_debt_id::text,
    jsonb_build_object('order_id', v_debt.order_id, 'user_id', v_debt.user_id,
                       'amount', v_debt.amount, 'reason', v_reason));

  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_debt.user_id, 'اتلغت رسوم التوصيل',
          format('اتلغت رسوم التوصيل بقيمة %s جنيه اللي كانت على الطلب رقم %s. تقدر تعمل طلب جديد.',
                 v_debt.amount, left(v_debt.order_id::text, 8)),
          'account',
          jsonb_build_object('event', 'delivery_debt_written_off', 'order_id', v_debt.order_id,
                             'debt_id', p_debt_id, 'amount', v_debt.amount),
          true);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'written_off',
                            'amount', v_debt.amount);
END;
$function$;

-- ─────────── the first way to say "that refusal was not true" ────────────
CREATE OR REPLACE FUNCTION public.admin_reject_customer_refusal(
  p_incident_id uuid,
  p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_inc public.delivery_incidents%rowtype;
  v_region uuid;
  v_customer uuid;
  v_comp public.driver_earnings%rowtype;
  v_platform_borne boolean := false;
  v_debt_voided integer := 0;
  v_merchant uuid;
  v_merchant_charge numeric;
  v_merchant_reversed boolean := false;
  v_balance numeric;
  v_paid text;
  v_fee numeric := 0;
  v_debt_settled integer := 0;
  v_order_payment text;
  v_fee_treatment text := 'unrecorded';
  v_fee_offset numeric := 0;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_inc FROM public.delivery_incidents WHERE id = p_incident_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_inc.kind <> 'customer_refused' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_REFUSAL', 'kind', v_inc.kind);
  END IF;
  -- 'rejected' is terminal, at the row and not only in the status: the
  -- marker this door writes survives the status flip ordinary resolution
  -- performs, so a rejected incident closed as 'resolved' is still
  -- decided and cannot be decided again here. 'resolved' is an ordinary
  -- incident closure that touches no refusal money, so a merchant
  -- dispute still active on a resolved incident keeps its review path
  -- here: the dispute, the charge and the absence of a reversal are
  -- what make the fee still decidable. A resolved incident with no
  -- active dispute was decided by its closure.
  IF v_inc.refusal_rejected_at IS NOT NULL
     OR v_inc.status = 'rejected'
     OR (v_inc.status = 'resolved' AND NOT (
           v_inc.merchant_disputed_at IS NOT NULL
           AND EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                        WHERE l.order_id = v_inc.order_id AND l.kind = 'refusal_delivery_fee')
           AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger r
                            WHERE r.order_id = v_inc.order_id
                              AND r.kind = 'refusal_delivery_fee_reversal')))
     OR v_inc.status NOT IN ('open', 'resolved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_inc.status);
  END IF;
  SELECT u.region_id, o.user_id INTO v_region, v_customer
    FROM public.orders o JOIN public.users u ON u.id = o.user_id
   WHERE o.id = v_inc.order_id;
  IF NOT public._admin_scope_allows(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_REGION');
  END IF;

  -- The captain's compensation is not touched, ever. What the platform carries
  -- is recorded as its own named line.
  SELECT * INTO v_comp FROM public.driver_earnings
   WHERE order_id = v_inc.order_id AND type = 'cancellation_compensation'
   LIMIT 1;
  IF v_comp.id IS NOT NULL THEN
    -- Written further down, after the customer's side of the same fee is known.
    v_platform_borne := true;
  END IF;

  -- The hold clears with the judgment: a rejected refusal's fee is not owed,
  -- so it leaves the held list here and the release door has nothing left to
  -- pay. The release door's own guard refuses any hold written before
  -- this clearing existed, reading the marker this UPDATE writes - the
  -- one trace of the judgment ordinary resolution cannot wash away.
  UPDATE public.delivery_incidents
     SET status = 'rejected',
         resolution = 'rejected',
         refusal_rejected_at = now(),
         refusal_fee_held = false,
         refusal_fee_held_reason = CASE WHEN refusal_fee_held
           THEN left(coalesce(refusal_fee_held_reason, '') || ' | hold cleared: the refusal was rejected', 300)
           ELSE refusal_fee_held_reason END,
         note = left(coalesce(note, '') || ' | مرفوض: ' || v_reason, 1000),
         resolved_by = v_uid,
         resolved_at = now()
   WHERE id = p_incident_id;

  INSERT INTO public.trip_events (ride_id, event_type, actor)
  VALUES (v_inc.ride_id, 'incident_rejected', 'support');

  -- Whether the customer had already paid this fee another way, before the
  -- rejection touches anything: the cost row has to say so.
  SELECT count(*) INTO v_debt_settled
    FROM public.customer_delivery_debts d
   WHERE d.order_id = v_inc.order_id AND d.status = 'settled';

  -- The debt only existed because the refusal was believed. If it was not
  -- believed, the customer owes nothing for it. The count is the UPDATE's own
  -- RETURNING rows, so the number the cost row reports and the rows it reports
  -- about are one statement, not a count read afterwards.
  WITH voided AS (
    UPDATE public.customer_delivery_debts d
       SET status = 'void',
           voided_at = now(),
           voided_by = v_uid,
           void_reason = 'the refusal report was rejected: ' || v_reason
     WHERE d.order_id = v_inc.order_id AND d.status = 'open'
    RETURNING 1)
  SELECT count(*) INTO v_debt_voided FROM voided;

  IF v_debt_voided > 0 THEN
    -- The customer, not the captain: the reporter of the incident is the person
    -- whose claim was just rejected.
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_customer, 'مراجعة بلاغ رفض الاستلام',
            format('بلاغ رفض الاستلام على الطلب رقم %s اتراجع، ورسوم التوصيل اللي كانت مستحقة عليك اتلغت.',
                   left(v_inc.order_id::text, 8)),
            'account',
            jsonb_build_object('event', 'refusal_rejected', 'order_id', v_inc.order_id,
                               'incident_id', p_incident_id),
            true);
  END IF;

  -- The merchant was charged the fee because the refusal was believed to be his
  -- fault. It was not, so the charge goes back, as its own ledger row on the same
  -- ledger and the same unique (order, kind).
  SELECT o.merchant_id, o.payment_status INTO v_merchant, v_order_payment
    FROM public.orders o WHERE o.id = v_inc.order_id;
  IF v_merchant IS NOT NULL THEN
    SELECT l.amount INTO v_merchant_charge
      FROM public.merchant_commission_ledger l
     WHERE l.order_id = v_inc.order_id AND l.kind = 'refusal_delivery_fee'
     LIMIT 1;
    IF v_merchant_charge IS NOT NULL THEN
      v_balance := public._mwallet_post(
        v_merchant, 'refusal_delivery_fee_reversal', -v_merchant_charge,
        v_inc.order_id, 'the refusal report was rejected: ' || v_reason, v_uid);
      v_merchant_reversed := v_balance IS NOT NULL;
      IF v_merchant_reversed THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
        SELECT m.owner_user_id, 'اتلغى خصم رسوم التوصيل',
               format('خصم رسوم التوصيل على الطلب رقم %s اتلغى بعد مراجعة بلاغ رفض الاستلام، والمبلغ رجع لمحفظتك.',
                      left(v_inc.order_id::text, 8)),
               'merchant',
               jsonb_build_object('event', 'refusal_fee_reversed',
                                  'order_id', v_inc.order_id, 'amount', -v_merchant_charge),
               true
          FROM public.merchants m
         WHERE m.id = v_merchant AND m.owner_user_id IS NOT NULL;
      END IF;
    END IF;
  END IF;

  -- A rejected refusal creates NO debt on the customer, for any reason code.
  -- The owner's rule is that the customer owes a debt only for not_wanted, and a
  -- rejection is an admin's judgment on a disputed claim, not the customer's
  -- choice. If one judgment cannot take money from the captain it cannot put
  -- money on a household either. The platform carries the fee, on the named line
  -- above. This is a deliberate choice, not an omission.

  -- The cost row last, so it can name what happened to the customer's side of
  -- the same fee instead of reading as the platform's whole loss.
  IF v_platform_borne THEN
    IF v_debt_voided > 0 THEN
      v_fee_treatment := 'debt_voided';
    ELSIF v_debt_settled > 0 THEN
      v_fee_treatment := 'customer_paid';
      v_fee_offset := v_comp.amount;
    ELSIF v_order_payment = 'refunded' THEN
      v_fee_treatment := 'fee_refunded';
    ELSE
      v_fee_treatment := 'never_collected';
    END IF;
    INSERT INTO public.platform_borne_refusal_costs
      (order_id, incident_id, driver_id, amount, currency, refusal_reason_code, reason,
       recorded_by, customer_fee_treatment, customer_fee_offset)
    VALUES (v_inc.order_id, p_incident_id, v_comp.driver_id, v_comp.amount, v_comp.currency,
            v_inc.refusal_reason_code, v_reason, v_uid, v_fee_treatment, v_fee_offset)
    ON CONFLICT (order_id) DO UPDATE
      SET customer_fee_treatment = EXCLUDED.customer_fee_treatment,
          customer_fee_offset = EXCLUDED.customer_fee_offset;
  END IF;

  PERFORM public.write_audit('REFUSAL_REJECTED', 'delivery_incidents', p_incident_id::text,
    jsonb_build_object('order_id', v_inc.order_id, 'reason', v_reason,
                       'refusal_reason_code', v_inc.refusal_reason_code,
                       'platform_borne', v_platform_borne,
                       'platform_borne_amount', CASE WHEN v_platform_borne THEN v_comp.amount ELSE 0 END,
                       'debt_voided', v_debt_voided > 0,
                       'merchant_reversed', v_merchant_reversed,
                       'merchant_reversed_amount',
                         CASE WHEN v_merchant_reversed THEN -v_merchant_charge ELSE 0 END,
                       'fee_debt_created', false,
                       'customer_fee_treatment', v_fee_treatment,
                       'customer_fee_offset', v_fee_offset));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected',
                            'platform_borne', v_platform_borne,
                            'platform_borne_amount', CASE WHEN v_platform_borne THEN v_comp.amount ELSE 0 END,
                            'debt_voided', v_debt_voided > 0,
                            'merchant_reversed', v_merchant_reversed,
                            'merchant_reversed_amount',
                              CASE WHEN v_merchant_reversed THEN -v_merchant_charge ELSE 0 END,
                            'fee_debt_created', false);
END;
$function$;

-- ─────────── the merchant sees the charge and can put it in front of us ───
CREATE OR REPLACE FUNCTION public.merchant_refusal_charges(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  RETURN jsonb_build_object('ok', true, 'charges', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'merchant_id', l.merchant_id,
             'order_id', l.order_id,
             'order_ref', left(l.order_id::text, 8),
             'amount', -l.amount,
             'currency', 'EGP',
             'refusal_reason_code', i.refusal_reason_code,
             'charged_at', l.created_at,
             'disputed_at', i.merchant_disputed_at,
             'reversed', EXISTS (SELECT 1 FROM public.merchant_commission_ledger r
                                  WHERE r.order_id = l.order_id
                                    AND r.kind = 'refusal_delivery_fee_reversal'),
             'can_dispute', i.merchant_disputed_at IS NULL
               AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger r
                                WHERE r.order_id = l.order_id
                                  AND r.kind = 'refusal_delivery_fee_reversal'))
           ORDER BY l.created_at DESC)
      FROM (SELECT * FROM public.merchant_commission_ledger
             WHERE kind = 'refusal_delivery_fee'
               AND merchant_id IN (SELECT m.id FROM public.merchants m
                                    WHERE m.owner_user_id = v_uid)
             ORDER BY created_at DESC
             LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100)) l
      LEFT JOIN public.delivery_incidents i
        ON i.order_id = l.order_id AND i.kind = 'customer_refused'), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_dispute_refusal_fee(
  p_order_id uuid,
  p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_inc public.delivery_incidents%rowtype;
  v_merchant uuid;
  v_region uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;
  SELECT o.merchant_id INTO v_merchant FROM public.orders o WHERE o.id = p_order_id;
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = v_merchant AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                  WHERE l.order_id = p_order_id AND l.kind = 'refusal_delivery_fee') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CHARGE');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
              WHERE l.order_id = p_order_id AND l.kind = 'refusal_delivery_fee_reversal') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REVERSED');
  END IF;
  SELECT * INTO v_inc FROM public.delivery_incidents
   WHERE order_id = p_order_id AND kind = 'customer_refused'
   ORDER BY created_at
   LIMIT 1;
  IF v_inc.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_INCIDENT');
  END IF;
  IF v_inc.merchant_disputed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_DISPUTED',
                              'disputed_at', v_inc.merchant_disputed_at);
  END IF;

  UPDATE public.delivery_incidents
     SET merchant_disputed_at = now(),
         merchant_dispute_note = v_note
   WHERE id = v_inc.id;

  PERFORM public.write_audit('REFUSAL_FEE_DISPUTED', 'delivery_incidents', v_inc.id::text,
    jsonb_build_object('order_id', p_order_id, 'merchant_id', v_merchant, 'note', v_note));

  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_uid, 'اعتراضك وصل',
          'اعتراضك على خصم رسوم التوصيل وصل للدعم، وهيراجعه حد من الفريق. مش محتاج تعمل حاجة تانية.',
          'merchant',
          jsonb_build_object('event', 'refusal_fee_disputed', 'order_id', p_order_id),
          true);

  -- The dispute has to reach somebody who can act on it, and only them. Who can:
  -- the owner, and a holder of the permission admin_reject_customer_refusal checks
  -- who is an active admin whose region assignment covers the customer's region,
  -- the same test _admin_scope_allows applies when he opens the list. A holder
  -- outside that region would be told of an order he can neither read nor act on.
  -- The notice carries only the order reference.
  SELECT u.region_id INTO v_region
    FROM public.orders o JOIN public.users u ON u.id = o.user_id
   WHERE o.id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  SELECT r.uid, 'اعتراض تاجر على رسوم توصيل',
         'التاجر اعترض على خصم رسوم توصيل الطلب ' || left(p_order_id::text, 8)
           || '. راجعه من قائمة اعتراضات الرسوم.',
         'refusal_fee_dispute',
         jsonb_build_object('order_id', p_order_id, 'incident_id', v_inc.id), true
    FROM (SELECT u.id AS uid FROM public.users u WHERE u.role = 'owner'
          UNION
          SELECT fp.user_id
            FROM public.financial_permissions fp
           WHERE fp.permission = 'reverse_captain_compensation'
             AND fp.revoked_at IS NULL
             AND public._is_active_admin_uid(fp.user_id)
             AND v_region IS NOT NULL
             AND EXISTS (SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = fp.user_id)
             AND public._admin_covers_region(fp.user_id, v_region)) r
   WHERE r.uid IS NOT NULL AND r.uid <> v_uid;

  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$;

-- ─────────── a reviewer reads the merchants' disputes ─────────────────────
-- merchant_dispute_refusal_fee marks, audits and notifies, but until now nothing
-- read the mark. This is the read path: the same permission that lets a reviewer
-- reject the refusal (and so reverse the merchant's charge) lets him list what
-- is waiting, and each row is passed through the region scope that action uses.
-- A refusal already rejected, or a charge already reversed, has been decided
-- and is not listed. An incident closed by ordinary resolution is listed
-- while its fee dispute is still active: resolution touches no refusal
-- money, so the charge it leaves behind keeps the review path it had.
CREATE OR REPLACE FUNCTION public.admin_list_disputed_refusal_fees(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'disputes', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'incident_id', q.incident_id,
             'order_id', q.order_id,
             'order_ref', left(q.order_id::text, 8),
             'merchant_id', q.merchant_id,
             'amount', q.amount,
             'currency', 'EGP',
             'refusal_reason_code', q.refusal_reason_code,
             'incident_status', q.incident_status,
             'charged_at', q.charged_at,
             'disputed_at', q.disputed_at,
             'merchant_note', q.merchant_note)
           ORDER BY q.disputed_at)
      FROM (SELECT i.id AS incident_id, i.order_id, l.merchant_id, -l.amount AS amount,
                   i.refusal_reason_code, i.status AS incident_status, l.created_at AS charged_at,
                   i.merchant_disputed_at AS disputed_at,
                   i.merchant_dispute_note AS merchant_note
              FROM public.delivery_incidents i
              JOIN public.merchant_commission_ledger l
                ON l.order_id = i.order_id AND l.kind = 'refusal_delivery_fee'
              JOIN public.orders o ON o.id = i.order_id
              JOIN public.users cu ON cu.id = o.user_id
             WHERE i.kind = 'customer_refused'
               AND i.status IN ('open', 'resolved')
               AND i.merchant_disputed_at IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger r
                                WHERE r.order_id = i.order_id
                                  AND r.kind = 'refusal_delivery_fee_reversal')
               AND public._admin_scope_allows(cu.region_id)
             ORDER BY i.merchant_disputed_at
             LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100)) q), '[]'::jsonb));
END;
$function$;

-- ───────── reason-less refusals: a count the owner can see, not a gate ─────────
-- A report without a reason is recorded and paid (see the four-argument route above).
-- That is exactly why the pattern has to be visible: a captain who could report
-- refusals with no reason could farm fees, and the answer to that is a number the owner
-- reads, not a gate that stops an honest captain's payment on a bad signal. Same
-- permission and same shape as its sibling admin_list_disputed_refusal_fees, because it
-- is the same list family: refusals an admin has to look at.
--
-- Region-scoped like its sibling, on purpose: two lists that answer the same kind of
-- question with opposite scoping rules is how a permission model rots, and the next
-- reader cannot tell which one is the deliberate exception. The cross-region habit still
-- has a reader - _admin_scope_allows lets an owner-level admin with no region
-- assignments see everything, and that is the person who can act on a captain working
-- three regions.
CREATE OR REPLACE FUNCTION public.admin_list_reason_less_refusals(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'captains', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'captain_id', q.captain_id,
             'refusals', q.refusals,
             'orders', q.orders,
             'oldest', q.oldest,
             'newest', q.newest))
      FROM (
        SELECT i.reporter_user_id AS captain_id,
               count(*) AS refusals,
               count(DISTINCT i.order_id) AS orders,
               min(i.created_at) AS oldest,
               max(i.created_at) AS newest
          FROM public.delivery_incidents i
          LEFT JOIN public.users cu ON cu.id = i.reporter_user_id
         WHERE i.kind = 'customer_refused'
           AND i.refusal_reason_code IS NULL
           AND public._admin_scope_allows(cu.region_id)
         GROUP BY i.reporter_user_id
         ORDER BY count(*) DESC, min(i.created_at)
         LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100)) q), '[]'::jsonb));
END;
$function$;

-- ───────────────────────────── grants ────────────────────────────────────
REVOKE ALL ON FUNCTION public._capture_customer_refusal_debt() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._orders_refuse_while_indebted() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_my_order_block() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_order_block() TO authenticated;

REVOKE ALL ON FUNCTION public.admin_settle_customer_debt(uuid,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_customer_debt(uuid,text,text,uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_write_off_customer_debt(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_write_off_customer_debt(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_reject_customer_refusal(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reject_customer_refusal(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION public.merchant_refusal_charges(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_refusal_charges(integer) TO authenticated;

REVOKE ALL ON FUNCTION public.merchant_dispute_refusal_fee(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_dispute_refusal_fee(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_list_disputed_refusal_fees(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_disputed_refusal_fees(integer) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_list_reason_less_refusals(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_reason_less_refusals(integer) TO authenticated;

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $post$
BEGIN
  -- This file no longer writes the two-argument body; it must still be there,
  -- and it must be the one 1338 installs rather than a copy pinned here.
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the two-argument refusal route is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the four-argument report was not created';
  END IF;
  IF position('refusal_reason_code' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the report does not record the reason';
  END IF;
  IF position('_merchant_fault_refund' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: a merchant fault no longer reaches the ceiling door';
  END IF;
  IF position('arrival_gate_enabled' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the report stopped asking whether he was at the door';
  END IF;
  -- The wrapper delegates the money. If it ever grows an amount of its own, the
  -- equality test in supabase/tests would keep passing on one branch while the
  -- second copy drifted, which is the defect this file was re-cut to remove.
  IF position('INSERT INTO public.driver_earnings' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1398 postcheck: the four-argument report writes the captain''s earnings itself';
  END IF;
  IF to_regprocedure('public._merchant_fault_refund(uuid)') IS NULL
     OR to_regprocedure('public._refusal_reason_effects(uuid)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the merchant-fault door or the reason effects are missing';
  END IF;
  IF position('_refusal_reason_effects' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._capture_customer_refusal_debt()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the trigger no longer calls the shared reason effects';
  END IF;
  IF has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text,text,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: anon can report a refusal';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text,text,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: authenticated cannot report a refusal';
  END IF;
  IF to_regprocedure('public.admin_list_reason_less_refusals(integer)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the reason-less refusal list is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_list_reason_less_refusals(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: anon can read the reason-less refusal list';
  END IF;
  IF to_regprocedure('public.get_my_order_block()') IS NULL
     OR to_regprocedure('public.admin_settle_customer_debt(uuid,text,text,uuid)') IS NULL
     OR to_regprocedure('public.admin_write_off_customer_debt(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_reject_customer_refusal(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.get_my_order_block()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_settle_customer_debt(uuid,text,text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_write_off_customer_debt(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_reject_customer_refusal(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: anon can execute a debt or reversal function';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.get_my_order_block()', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: authenticated cannot execute get_my_order_block';
  END IF;
  IF has_table_privilege('authenticated', 'public.customer_delivery_debts', 'SELECT')
     OR has_table_privilege('anon', 'public.customer_delivery_debts', 'SELECT') THEN
    RAISE EXCEPTION '1398 postcheck: a client can read customer_delivery_debts directly';
  END IF;
  IF to_regclass('public.platform_borne_refusal_costs') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the platform-borne cost line is missing';
  END IF;
  IF has_table_privilege('authenticated', 'public.platform_borne_refusal_costs', 'SELECT') THEN
    RAISE EXCEPTION '1398 postcheck: a client can read the platform cost table directly';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.delivery_incidents'::regclass
                    AND conname = 'delivery_incidents_status_check'
                    AND pg_get_constraintdef(oid) LIKE '%rejected%') THEN
    RAISE EXCEPTION '1398 postcheck: delivery_incidents cannot be marked rejected';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.delivery_incidents'::regclass
                    AND conname = 'delivery_incidents_refusal_reason_check'
                    AND pg_get_constraintdef(oid) LIKE '%not_wanted%') THEN
    RAISE EXCEPTION '1398 postcheck: the refusal reason is not constrained';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.financial_permissions'::regclass
                    AND conname = 'financial_permissions_permission_check'
                    AND pg_get_constraintdef(oid) LIKE '%reverse_captain_compensation%') THEN
    RAISE EXCEPTION '1398 postcheck: the named permissions are not grantable';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_capture_customer_refusal_debt'
                    AND tgrelid = 'public.orders'::regclass) THEN
    RAISE EXCEPTION '1398 postcheck: the debt capture trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_orders_refuse_while_indebted'
                    AND tgrelid = 'public.orders'::regclass) THEN
    RAISE EXCEPTION '1398 postcheck: the order block trigger is missing';
  END IF;
  -- The guarantee, asserted in both directions: the rejection path must not
  -- write driver_earnings at all, and must record the platform's cost instead.
  IF position('INSERT INTO public.driver_earnings' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) > 0
     OR position('UPDATE public.driver_earnings' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) > 0
     OR position('DELETE FROM public.driver_earnings' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1398 postcheck: the rejection path writes to the captain''s earnings';
  END IF;
  IF position('platform_borne_refusal_costs' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the rejection path does not record the platform-borne cost';
  END IF;
  IF position('not_wanted' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the debt no longer depends on the reason';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: a merchant-fault refusal charges the merchant nothing';
  END IF;
  IF position('refusal_delivery_fee_reversal' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: rejecting a refusal does not reverse the merchant charge';
  END IF;
  -- The release door carries the same two halves as its sibling money doors:
  -- the region scope, and a guard that keeps a rejected refusal's fee
  -- unpayable while an ordinarily-resolved one's stays payable. And the
  -- rejection clears the hold it judges and marks the row it judged.
  IF position('_admin_scope_allows' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_release_held_refusal_fee(uuid)'::regprocedure)) = 0
     OR position('FORBIDDEN_REGION' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_release_held_refusal_fee(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the release door lost its region scope';
  END IF;
  IF position('INVALID_STATUS' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_release_held_refusal_fee(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the release door no longer refuses a rejected refusal by name';
  END IF;
  IF position('refusal_rejected_at' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_release_held_refusal_fee(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the release door reads the status alone, so a rejected refusal washed to resolved could be paid';
  END IF;
  IF position('''resolved''' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_release_held_refusal_fee(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: a held fee on an ordinarily-resolved incident is owed, listed and unpayable again';
  END IF;
  IF position('refusal_rejected_at = now()' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: rejecting a refusal does not mark the row, so ordinary resolution can wash the judgment away';
  END IF;
  IF position('refusal_rejected_at' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) = 0
     OR position('refusal_rejected_at' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_fault_refund(uuid)'::regprocedure)) = 0
     OR position('refusal_rejected_at' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: a rejected refusal can still move money through the stamp, the top-up or the reason effects';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_rejected_at') THEN
    RAISE EXCEPTION '1398 postcheck: the durable rejection marker is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.delivery_incidents
              WHERE status = 'rejected' AND refusal_rejected_at IS NULL) THEN
    RAISE EXCEPTION '1398 postcheck: a rejected refusal carries no terminality marker';
  END IF;
  IF position('refusal_fee_held = false' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: rejecting a refusal no longer clears its held fee';
  END IF;
  IF position('''resolved''' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_list_disputed_refusal_fees(integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: a dispute on a resolved incident lost its review list';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the refusal fee is back in the lock debt';
  END IF;
  IF to_regprocedure('public.merchant_refusal_charges(integer)') IS NULL
     OR to_regprocedure('public.merchant_dispute_refusal_fee(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_list_disputed_refusal_fees(integer)') IS NULL THEN
    RAISE EXCEPTION '1398 postcheck: the merchant appeal surface is missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_dispute_refusal_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_refusal_charges(integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_disputed_refusal_fees(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1398 postcheck: anon can reach the merchant appeal surface';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'merchant_disputed_at') THEN
    RAISE EXCEPTION '1398 postcheck: the dispute marker is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND conname = 'merchant_commission_ledger_kind_check'
                    AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%') THEN
    RAISE EXCEPTION '1398 postcheck: the merchant ledger cannot record the charge';
  END IF;
  IF position('ORDER_BLOCKED_DELIVERY_DEBT' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._orders_refuse_while_indebted()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the block no longer carries its code';
  END IF;
  -- The spliced bodies are at their post-images, and the captain repeat
  -- answers read the ledger (a released fee reads as paid).
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)
       IS DISTINCT FROM 'c88cd040e989ced7d81183dcc744e01a' THEN
    RAISE EXCEPTION '1398 postcheck: _mwallet_post is not at its post-image';
  END IF;
  IF position('v_cbal = 0 AND COALESCE(v_refusal, 0) = 0' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the clock lost the fee-only zero exception (1354 zero semantics must stay on the commission balance)';
  END IF;
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public._merchant_lock_state(uuid)'::regprocedure)
       IS DISTINCT FROM '4a528018769eb89205156912a24dd42e' THEN
    RAISE EXCEPTION '1398 postcheck: _merchant_lock_state is not at its post-image';
  END IF;
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure)
       IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1398 postcheck: _order_refund_credited is not at its post-image (1401 widens it from here)';
  END IF;
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)
       IS DISTINCT FROM 'f67d8ab62a0c1a86d520b931ba199d6e'
     OR (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure)
       IS DISTINCT FROM '7d4bb7f5fa2750aa0ff1f8be63cae6d7' THEN
    RAISE EXCEPTION '1398 postcheck: a captain refusal body is not at its post-image';
  END IF;
  IF position('EXISTS (SELECT 1 FROM public.driver_earnings e' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1398 postcheck: the repeat-tap answer no longer reads the ledger, so a released fee reads as held again';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '1398 postcheck: a 471 pin drifted (this file changes no policy): %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
  RAISE NOTICE '1398 postcheck: only a not_wanted refusal owes the fee, an open debt blocks the next order, a rejected refusal never touches the captain, voids the debt and records the platform cost';
END $post$;


-- ─────────── postcheck: the clock, the transfer check, the rejected fee ───
DO $post1398b$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('v_cbal' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the grace clock does not exclude refusal fees');
  END IF;
  IF position('grace_hours_at_start' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '749''s grace snapshot was dropped from _mwallet_post');
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the grace clock does not read the refusal fee rows');
  END IF;
  IF position('order_direct_payments' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the debt path does not check a confirmed direct transfer');
  END IF;
  IF position('customer_delivery_debts' in
              regexp_replace((SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure),
                '--[^\n]*', '', 'g')) > 0
     AND position('INSERT INTO public.customer_delivery_debts' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'rejecting a refusal creates a customer debt');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_void_debt_on_direct_confirm'
                    AND tgrelid = 'public.order_direct_payments'::regclass) THEN
    v_bad := array_append(v_bad, 'a later direct-transfer confirmation does not void the debt');
  END IF;
  IF position('''paid_marked''' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) > 0
     AND position('d.state = ''confirmed''' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the debt path skips on an unconfirmed paid_marked claim');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '1398 postcheck (b): %', array_to_string(v_bad, '; ');
  END IF;
END
$post1398b$;
