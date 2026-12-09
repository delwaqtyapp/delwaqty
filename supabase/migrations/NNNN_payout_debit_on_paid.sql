-- NNNN: merchant payouts debit the ledger when the money moves, and the admin
--       queue shows what the day's cap has left.
--
-- NUMBER IS UNALLOCATED, ON PURPOSE. This file is named NNNN_ because the number
--   belongs to the production registry read, not to the lane: the applier orders by
--   number and refuses a file below the target's high-water, so a number chosen here
--   would either be refused forever or collide with another lane's claim. Renaming
--   the file is the only change needed, and every 'NNNN' in it is that number.
--
-- WHAT THIS FILE IS. The re-cut of lane/payout-cap-on-row (head d24df1f12,
--   1055_payout_debit_on_paid.sql) above the floor. 1055 sits below master's top
--   migration 1228 and could never run. Its bodies, its rollback and its test are
--   carried forward. What changed is the queue's projection, the pre-image guard,
--   and the four consequences of the accounting change, written down here because
--   they are what a reader has to agree with before the file lands.
--
-- 1. THE QUEUE SHOWS THE DAY'S CAP (the union of 1055 and 1233).
--   1055's projection carries the owner-only gate, the currency-scoped
--   merchant_balance, the five paid-row fields and merchant_cap / enforced_cap /
--   request_limit / daily_remaining. The admin lane's 1233 carried used_today,
--   daily_limit, remaining_today and per_request_limit and is not landing. This file
--   carries both, and the two day figures are not the same number:
--     used_today      everything committed today INCLUDING the listed request:
--                     pending rows by created_at, approved rows by reviewed_at, and
--                     paid rows by paid_at (the third arm this file adds to
--                     _payout_daily_used, because a paid row leaves 'approved' at the
--                     moment the money moves and would otherwise drop out of the day
--                     it left on).
--     remaining_today the day's ceiling minus used_today: what is left once this
--                     request is counted. 1233's figure.
--     daily_remaining the day's ceiling minus everything committed today EXCEPT this
--                     request. This is the figure the approval door computes from:
--                     admin_review_payout compares
--                     `_payout_daily_used(merchant, id) + amount` against the limit,
--                     so the queue and the refusal cannot disagree.
--   The two differ by exactly this request's amount when the request is in today's
--   sum, and are equal when it is not (a request created yesterday and still pending
--   is in neither of the day's arms). Both are wanted: one answers "how much of the
--   day is gone", the other "how much is left for this one". The test asserts the
--   difference, not just the presence.
--   request_limit and per_request_limit are the same value from
--   _payout_request_limit() under both names, so neither the panel nor 1233's callers
--   has to change to read it.
--
-- 2. THE GUARD PINS THE BODY IT REPLACES.
--   1055 checked for markers: 1023's cap calls in merchant_request_payout, and 1022's
--   comment in each door. A marker check passes for the wrong reason, and it says
--   nothing about the one body whose content nobody re-reads afterwards, the queue.
--   This file pins md5 of the whitespace-normalised source of
--   admin_list_payout_requests, which is 610's body with 1022's gate line, and
--   refuses by name with both hashes if it is anything else. The other three doors
--   keep their marker checks because sections J and K read their new bodies back and
--   refuse if 971's, 1022's or 1023's work is missing.
--
-- 3. THE ACCOUNTING CHANGE, STATED WHERE IT LANDS. Four things change for the owner
--   and none of them is a refactor:
--   (a) THE HOLD MOVES FROM THE LEDGER TO THE ROW. Between approval and payment the
--       amount is in no ledger. What holds it is the request row: merchant_request_payout
--       refuses while any row is 'pending' OR 'approved' (section E), backed by
--       merchant_payout_requests_one_live_uidx. On master the debit itself held the
--       money, so a deleted row could not release it. Here a privileged delete of an
--       approved row releases the hold while the balance still counts the amount.
--   (b) THE AVAILABLE FIGURE DOES NOT NET OUT AN APPROVED PAYOUT. _merchant_payout_cap
--       reads 851's account_wallet_balances, falling back to the raw ledger sum, and
--       neither knows about an approved-but-unpaid row. So the wallet screen shows
--       money that is already promised, and the door refuses with PENDING_EXISTS while
--       the figure does not move. On master the figure dropped at approval.
--   (c) ONE LIVE REQUEST PER MERCHANT, pending or approved. On master a merchant could
--       request again once the previous request was approved, bounded by the debited
--       balance. That second request is now refused.
--   (d) MARK-PAID REQUIRES A TRANSFER REFERENCE. admin_mark_payout_paid returns
--       REFERENCE_REQUIRED without one, and merchant_payout_requests_paid_reference_check
--       enforces it on every new paid row.
--
-- 4. WHAT THE APP HAS TO CHANGE, AND IS NOT IN THIS FILE. (d) breaks the admin panel's
--   mark-paid button until the client sends a reference:
--     lib/features/provider/merchant/data/merchant_payouts_api.dart:190-201 sends only
--     p_request_id and p_note; lib/features/admin/financial/presentation/pages/
--     admin_payout_requests_page.dart:277 is the button, and the page has no field for
--     a transfer reference. UI needs a mockup and the owner's approval, so the app
--     change is a separate, deliberate piece of work and this migration is not landed
--     ahead of it.
--
-- THE BRANCH'S OWN HEADER FOLLOWS, KEPT BECAUSE ITS REASONING IS THE REASON THE FILE
-- IS SHAPED THIS WAY. It says 1055; 1055 is this file's origin, not its number.
--
-- ============================================================================
--
-- NNNN: a merchant payout is debited when the money moves, the paid row carries
--       the transfer that moved it, and there is one withdrawal door per pot.
--
-- WHY THE BRANCH MOVED OFF 1013 TO 1055 (the number moved; the change did not shrink)
--   This file was written as 1013. It cannot stay there. 1022 on master requires
--   `admin_mark_payout_paid` and `admin_reverse_payout` to still contain
--   `LEDGER_NOT_RECONCILED` and `region_authority_id` - its failure branch is a
--   `position(...) = 0` - and this file removes `LEDGER_NOT_RECONCILED` entirely.
--   On a fresh chain at 1013 the order is 971 installs it, 1013 deletes it, 1022
--   raises. It cannot simply move above 1022 either: there is no integer between
--   1022 and 1023, and 1023 rebuilds `merchant_request_payout` from the 417 body, so
--   a version of this file sitting above 1022 and below 1023 would have its own
--   changes to that function overwritten.
--
--   The live defect that settles it: with this file below 1023, 1023 rebuilds
--   `merchant_request_payout` from 417 and this file's changes to that function are
--   discarded today. Whichever order they end in, one of them loses unless the later
--   one carries the earlier forward. That is the rule, and it is why the answer is a
--   renumber and a re-cut rather than a re-pin: at NNNN this file runs last, and it
--   carries both forward.
--
--   What it carries forward, and re-checks at the end (section K):
--     * 1022's owner-only gate, in all four payout doors it patched - the predicate
--       is `_is_owner_uid`, with 1022's marker comment, exactly as 1022 leaves it.
--     * 1023's caps in `merchant_request_payout`: `_payout_request_limit()` per
--       request and `_payout_daily_used()` against `_payout_daily_limit()` per Cairo
--       day, refused by name with the numbers.
--
--   HARD PRECONDITION: this file requires 1022 and 1023 to have applied, because it
--   replaces the bodies they install and pins what they leave. It cannot land before
--   the payout caps merge. A reader who finds this PR held should be able to see why
--   here: it is not waiting on a review, it is waiting on a body it must stand on.
--
--   The guard below refuses when the live bodies do not carry 1022's and 1023's
--   marks, so a target that skipped either file fails loudly instead of silently
--   losing the gate or the caps - which is the failure this renumber exists to stop.

-- DEFECT 1 - the ledger claimed a payment that had not happened.
--   `admin_review_payout` wrote the `merchant_ledger` debit at approval, so the
--   merchant's balance dropped the moment an admin clicked approve, whether or not
--   a pound ever left the platform. `admin_mark_payout_paid` then recorded the
--   transfer with a free-text note and no reference, so a `paid` row could not say
--   which transfer paid it. That is the same defect as 999's pending refund shown
--   as owed and 1003's cash handover: a state that asserts a payment that has not
--   happened, and a paid state that cannot be audited. Now approval reserves and
--   the debit lands at paid, `admin_mark_payout_paid` refuses without a reference,
--   and the row stores how much came out of each ledger.
--
-- DEFECT 2 - two doors spent one pot under two authorities.
--   `merchant_request_cash_payout` (749) paid the compensations balance
--   (`merchant_cash_ledger` kind='payout' against `merchant_cash_balances`) and
--   `merchant_request_payout` paid earnings (`merchant_ledger`). 851 sums the same
--   `merchant_cash_ledger` rows into the `compensations` figure on the wallet
--   screen, so the two doors were two claims on one merchant's money, one
--   owner-only and one permission-plus-region. This file closes the cash door to
--   new requests with a named refusal that points at the single door, and the
--   single door pays earnings first and compensations for the remainder. The cash
--   door's REVIEW path stays: requests already filed under the old rules are
--   drained, not stranded, and not deleted. Nothing in `lib/` or
--   `supabase/functions` calls the cash door; the only callers were its own
--   regression test, updated in this change to assert the refusal and to cover the
--   drain path by inserting the request rows directly.
--
-- DEFECT 3 - the one-live-request rule was enforced by a state that stops existing.
--   It was `status = 'pending'` only, and it held because the approve-time debit
--   took the funds out of reach. With the debit at paid, an approved-but-unpaid
--   request holds no ledger row, so the same money could be requested twice. The
--   rule now covers 'pending' and 'approved', the same shape as
--   `refund_requests_one_live_per_order`. If a merchant already holds two live
--   requests the migration REFUSES and names the merchant ids: choosing which of a
--   merchant's claims to honour is not a migration's decision.
--
-- THE DEBIT IS IDENTIFIED BY A COLUMN, NOT BY ITS DESCRIPTION. `merchant_ledger`
--   gains `payout_request_id`, the paid step writes it on the row it creates, and
--   the reversal reads it. Before this, the reversal recognised a debit by matching
--   `description = 'Payout request ' || id`, which is prose: any wording change turns
--   a real debit into "no debit" and a reversal then refuses to credit money that
--   left. Rows written before NNNN carry no value, so the prose match survives as a
--   fallback bounded to `payout_request_id IS NULL` - the one case it can still
--   answer for, and nothing else. The compensations side needs no match at all: the
--   same statement that debits it stores `paid_cash_part` on the request.
--
-- ARITHMETIC LIVES IN ONE PLACE (register rule). The cap reads 851's figures -
-- `available`, `owed_to_you`, `dues_known` - from `account_wallet_balances`, and
-- the one subtraction this file needs (`LEAST(owed_to_you, available)`, floored at
-- zero) lives in `_merchant_payout_cap`. The three doors call it; none of them
-- recomputes a balance. Unknown dues do NOT refuse: `reconcile_from` is set once by
-- 533 and never moved, so "dues unknown" is the permanent state of every shop that
-- has traded since 533 shipped, and refusing there would refuse every payout on the
-- platform. When dues are unknown the cap falls back to the ledger sum 417 uses
-- today - no worse than master, not correct - and says so in its `basis`.
--
-- 557, 601, 610 AND 971 KEPT. 557 gave `admin_review_payout`
-- `FINANCIAL_SETTLEMENT_APPROVE`, 610 gave it the region gate + `_region_in_scope` +
-- REGION_UNKNOWN and a region in the audit log, 601 gave it SELF_REVIEW_NOT_ALLOWED,
-- and 971 gave it the AUTHORITY region (`_member_verified_region_id`, not the
-- member's editable discovery preference) and the two columns it records:
-- `region_authority_id` and `authority_level`. All of it is kept below. This file
-- replaces three of 971's function bodies, so it re-checks them at the end (section
-- J): a replacement that dropped those two assignments would fail the approval
-- constraint for every row, and one that resolved the preference again would decide
-- authority from a value the member can edit. The change to `admin_review_payout` is
-- the debit leaving it; the change to `admin_mark_payout_paid` is the debit arriving
-- there, once, and the region read from what the approval recorded.
--
-- DEPENDS ON: 417 (this signature of merchant_request_payout), 557/601/610 (the
--   review, mark-paid and reverse doors), 749 (merchant_cash_ledger,
--   merchant_cash_balances, _merchant_cash_credit), 851 (account_wallet_balances),
--   971 (the authority region and the two columns it records), 1022 (the owner-only
--   gate on all four doors) and 1023 (the request and daily caps). 1022 and 1023 are
--   not optional: this file replaces the bodies they install, so their work has to be
--   in the body it starts from.
-- ROLLBACK: supabase/rollback/NNNN_payout_debit_on_paid_rollback.sql - it restores
--   the approve-time debit, and therefore REFUSES on a database that holds an
--   approved or paid request with no ledger row behind it. Approval stops writing
--   that row here, so rolling back over one would overstate that merchant's balance
--   by exactly the requests that were approved while this file was live. The refusal
--   is `_payout_rollback_refusal()` (section C2), which the rollback calls and the
--   pgTAP test runs directly: no job applies a rollback, and a guard that only lives
--   inside one is a refusal nobody has ever seen fire. It counts the two populations
--   apart. An APPROVED row is money that has not moved, and its message carries the
--   statement that would write the debit. A PAID row is money that has gone with no
--   record of which ledger it left from: the repair does not touch it, and the
--   message says where to look (`merchant_cash_ledger` kind 'payout', or a manual
--   transfer that never reached a ledger) and that the decision is a hand-made
--   compensating entry or a knowingly accepted overstatement.
-- Re-runnable: every DDL is guarded, every function is CREATE OR REPLACE (the
--   two-argument admin_mark_payout_paid is dropped once, behind a guard).

-- ── the pre-image this file stands on ────────────────────────────────────────
-- Replacing a body whole is only safe when the body being replaced is the one this
-- file was written against. The queue is the one body whose projection nothing
-- re-reads afterwards, so it is pinned by content: md5 of its source with every run
-- of whitespace collapsed to one space. That normalisation is what makes the pin a
-- statement about the body rather than about how it was formatted.
--
-- The pin is 610's body with 1022's gate line: 610 installs the queue, 1022 moves its
-- first predicate from _is_country_admin_uid to _is_owner_uid and nothing else, and
-- no later migration touches it. If a body with a different projection is installed,
-- this file stops instead of overwriting it, which is the defect 1023's header names
-- and 1022's header was written about.
--
-- The other three doors are checked by the work they must not lose: 1022's marker in
-- each, and 1023's cap calls in the request door. Their new bodies are read back in
-- sections J and K, so a re-emit that dropped that work fails there by name.
DO $pre_nnnn$
DECLARE
  v_fn    text;
  v_def   text;
  v_norm  text;
  v_pin   constant text := 'd16a7a9fe7be6f9a35e0f2dc768a50bd';
BEGIN
  FOREACH v_fn IN ARRAY ARRAY['public.merchant_request_payout(numeric,uuid,text)',
                              'public.admin_review_payout(uuid,boolean,text)',
                              -- The door that exists before this file is the two-argument
                              -- one: this file drops it and creates (uuid,text,text) with
                              -- the reference. Checking the three-argument form here
                              -- would refuse every chain, because nothing has created it
                              -- yet.
                              'public.admin_mark_payout_paid(uuid,text)',
                              'public.admin_reverse_payout(uuid,text)',
                              'public.admin_list_payout_requests(text,integer)'] LOOP
    IF to_regprocedure(v_fn) IS NULL THEN
      RAISE EXCEPTION 'NNNN: % is missing; 417, 610 and 971 create these doors', v_fn;
    END IF;
  END LOOP;

  -- The queue, pinned by content.
  SELECT btrim(regexp_replace(p.prosrc, '[[:space:]]+', ' ', 'g'))
    INTO v_norm
    FROM pg_proc p
   WHERE p.oid = 'public.admin_list_payout_requests(text,integer)'::regprocedure;
  IF md5(v_norm) IS DISTINCT FROM v_pin THEN
    RAISE EXCEPTION 'NNNN aborted: admin_list_payout_requests is not the body this file replaces. Its whitespace-normalised source hashes to %, expected %. 610 installs the queue and 1022 moves its gate; anything else means a later migration changed the projection and this file would overwrite it without a word. Re-pin, or re-derive the projection, before replacing it.', md5(v_norm), v_pin;
  END IF;

  v_def := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
  IF position('_payout_request_limit()' in v_def) = 0
     OR position('_payout_daily_used(' in v_def) = 0
     OR position('OVER_DAILY_LIMIT' in v_def) = 0 THEN
    RAISE EXCEPTION 'NNNN: merchant_request_payout does not carry 1023''s caps. This file replaces that body and would drop them; apply 1023 first.';
  END IF;

  FOREACH v_fn IN ARRAY ARRAY['public.admin_review_payout(uuid,boolean,text)',
                              'public.admin_mark_payout_paid(uuid,text)',
                              'public.admin_reverse_payout(uuid,text)',
                              'public.admin_list_payout_requests(text,integer)'] LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF position('-- 1022: owner only' in v_def) = 0 THEN
      RAISE EXCEPTION 'NNNN: % does not carry 1022''s owner-only gate. This file replaces that body and would widen the door back to delegated review; apply 1022 first.', v_fn;
    END IF;
  END LOOP;
END
$pre_nnnn$;

-- ── A: the settled state carries its reference ───────────────────────────────

ALTER TABLE public.merchant_payout_requests
  ADD COLUMN IF NOT EXISTS reference text,
  ADD COLUMN IF NOT EXISTS paid_earnings_part numeric(12,2),
  ADD COLUMN IF NOT EXISTS paid_cash_part numeric(12,2);

-- A paid row without a reference cannot answer "which transfer paid this". NOT
-- VALID: rows paid before NNNN carry no reference and are history, not defects;
-- every write from here on is checked. It can be VALIDATEd once those rows are
-- backfilled from the bank statement (the reference is knowable per row, it is
-- simply not recorded); until someone does that, VALIDATE would fail on them, and
-- that is the only thing blocking it. Do not drop it as decorative.
DO $paid_ref$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_payout_requests'::regclass
                    AND conname = 'merchant_payout_requests_paid_reference_check') THEN
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_paid_reference_check
      CHECK (status <> 'paid'
             OR (reference IS NOT NULL AND btrim(reference) <> '')) NOT VALID;
  END IF;
END
$paid_ref$;

-- The split is what the reversal gives back, so it must add up to the amount. NOT
-- VALID for the same rows: pre-NNNN paid rows carry no split. This one is never
-- validatable - the split of a payout nobody recorded a split for is not knowable
-- from the data, and reconstructing it would be a guess written into a money
-- table. It is deliberately permanent: it enforces every row written from here on
-- and leaves the history alone.
DO $paid_split$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_payout_requests'::regclass
                    AND conname = 'merchant_payout_requests_paid_split_check') THEN
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_paid_split_check
      CHECK (paid_earnings_part IS NULL
             OR COALESCE(paid_earnings_part, 0) + COALESCE(paid_cash_part, 0) = amount)
      NOT VALID;
  END IF;
END
$paid_split$;

-- 16: a reference of tabs or newlines is not a reference. The check above used btrim,
-- which strips spaces only, so such a value passed the table as well as the RPC. The
-- expression is restated with a regex that requires one non-whitespace character; the
-- constraint is replaced in place, NOT VALID as before, so existing rows are untouched.
-- "Is the regex version already here" is asked with position(), not LIKE. In LIKE the
-- backslash is the ESCAPE character, so the pattern '%\S%' means "contains the letter S",
-- and the btrim definition this block exists to replace contains an S in IS NOT NULL. The
-- test therefore matched the OLD constraint, the block concluded the new one was already
-- installed, and the regex constraint was never created - on a fresh database included,
-- because the block above had just made the btrim version. position('\S' in ...) > 0 asks
-- for those two characters literally and cannot be satisfied by the definition it rejects.
DO $ref_ws$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_payout_requests'::regclass
       AND conname = 'merchant_payout_requests_paid_reference_check'
       AND position('\S' in pg_get_constraintdef(oid)) > 0
  ) THEN
    ALTER TABLE public.merchant_payout_requests
      DROP CONSTRAINT IF EXISTS merchant_payout_requests_paid_reference_check;
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_paid_reference_check
      CHECK (status <> 'paid' OR (reference IS NOT NULL AND reference ~ '\S')) NOT VALID;
  END IF;
END
$ref_ws$;

-- 6: a NEW paid row must carry a complete split. The check above permits a NULL
-- component because paid rows written before NNNN carry no split at all and must be
-- left alone; for rows written from here on, a paid row whose split is missing a part
-- is a row the reversal cannot give back correctly. NOT VALID for the same reason, and
-- it constrains only status = 'paid', so a reversal (status 'reversed') is unaffected.
DO $split_complete$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_payout_requests'::regclass
       AND conname = 'merchant_payout_requests_paid_split_complete_check'
  ) THEN
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_paid_split_complete_check
      CHECK (status <> 'paid'
             OR (paid_earnings_part IS NOT NULL
                 AND paid_cash_part IS NOT NULL
                 AND paid_earnings_part >= 0
                 AND paid_cash_part >= 0
                 AND paid_earnings_part + paid_cash_part = amount)) NOT VALID;
  END IF;
END
$split_complete$;

-- The debit row names the payout it belongs to, so the reversal decides from data
-- rather than from the wording of a description.
ALTER TABLE public.merchant_ledger
  ADD COLUMN IF NOT EXISTS payout_request_id uuid;
CREATE INDEX IF NOT EXISTS merchant_ledger_payout_request_idx
  ON public.merchant_ledger (payout_request_id)
  WHERE payout_request_id IS NOT NULL;

-- ── B: one live request per merchant, refused by name, not reconciled ────────

DO $live$
DECLARE v_ids text;
BEGIN
  SELECT string_agg(d.merchant_id::text, ', ' ORDER BY d.merchant_id) INTO v_ids
    FROM (SELECT r.merchant_id
            FROM public.merchant_payout_requests r
           WHERE r.status IN ('pending', 'approved')
           GROUP BY r.merchant_id
          HAVING count(*) > 1) d;
  IF v_ids IS NOT NULL THEN
    RAISE EXCEPTION 'NNNN: merchants hold more than one live payout request (%); resolve these rows before the one-live rule can be added', v_ids;
  END IF;
END
$live$;

CREATE UNIQUE INDEX IF NOT EXISTS merchant_payout_requests_one_live_uidx
  ON public.merchant_payout_requests (merchant_id)
  WHERE status IN ('pending', 'approved');

-- ── C: the cap, in one place ─────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public._merchant_payout_cap(p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_available  numeric;
  v_owed       numeric;
  v_dues_known boolean;
  v_found      boolean;
  v_ledger     numeric;
BEGIN
  SELECT w.available, w.owed_to_you, w.dues_known
    INTO v_available, v_owed, v_dues_known
    FROM public.account_wallet_balances w
   WHERE w.account_type = 'merchant' AND w.account_id = p_merchant_id;
  v_found := FOUND;
  IF NOT v_found THEN
    -- No wallet row at all: this id is not a merchant, and there is nothing to
    -- fall back to. The only refusal left, and the only one that can fire.
    RETURN jsonb_build_object('ok', false, 'code', 'FIGURES_UNAVAILABLE');
  END IF;

  IF COALESCE(v_dues_known, false) THEN
    -- Dues are final. 851 keeps available = GREATEST(owed - dues, 0). The lesser
    -- of the two is the only cap that neither pays out money the headline promised
    -- elsewhere nor hands the merchant money he owes.
    RETURN jsonb_build_object('ok', true, 'code', 'OK',
      'cap', GREATEST(LEAST(COALESCE(v_owed, 0), COALESCE(v_available, 0)), 0),
      'available', COALESCE(v_available, 0),
      'owed_to_you', COALESCE(v_owed, 0),
      'dues_known', true,
      'basis', 'reconciled');
  END IF;

  -- Dues are not final: 851 returns NULL for `available` while any order created
  -- after `reconcile_from` has no `merchant_commission_ledger` row. `reconcile_from`
  -- is `DEFAULT now()` on the single settings row 533 inserts and no migration ever
  -- writes it, so that window is "everything since 533 was applied" - refusing here
  -- would refuse every payout of every shop that has traded since. So the cap falls
  -- back to the ledger sum 417 uses today.
  --
  -- That fallback is NO WORSE THAN MASTER, not correct: an unbooked commission has
  -- not yet reduced `owed_to_you`, so the fallback can over-state what the merchant
  -- is owed. It is exactly the behaviour production has now, it keeps the debit
  -- invariant of this file intact, and the day `reconcile_from` is maintained the
  -- reconciled branch above takes over on its own.
  SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
    INTO v_ledger
    FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'cap', GREATEST(COALESCE(v_ledger, 0), 0),
    'available', COALESCE(v_ledger, 0),
    'owed_to_you', COALESCE(v_owed, 0),
    'dues_known', false,
    'basis', 'ledger');
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_payout_cap(uuid) FROM PUBLIC, anon, authenticated;

-- ── C1b: the day's sum has to count the money that actually left ──────────────
--
-- 1023's _payout_daily_used sums approved rows by reviewed_at and pending rows by
-- created_at. This file moves the debit from the approve to the mark-paid, and a paid
-- row is in neither arm: it leaves 'approved' at the moment the money moves, so the
-- payment that actually left the shop drops out of the day it left on.
--
-- That makes the 10,000-per-day cap unreachable rather than merely loose. A merchant
-- can hold one live request at a time - merchant_payout_requests_one_live_uidx covers
-- pending and approved - so the second request of a day can only be made once the first
-- is paid, and paying it removes it from the sum. The day never accumulates. A cap that
-- a completed payment removes from its own sum is not a daily cap: it bounds what is
-- outstanding, which the one-live index already bounds better, and leaves the total
-- outflow unbounded.
--
-- So the third arm: paid rows, by paid_at, the timestamp that says when the money left.
-- The sum reads the same rows the cap reads and the same table the debit posts against,
-- so the transition is continuous: an amount sits in exactly one arm before the debit
-- and in exactly one arm after it, never in both and never in neither.
--
-- The guard refuses a body that is not the 1023 shape, so a re-emit elsewhere cannot
-- silently drop the arm this file adds; and it is idempotent, because the arms it looks
-- for are still there after this file has run.
DO $c1b_guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._payout_daily_used(uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION 'NNNN C1b: _payout_daily_used(uuid,uuid) is missing; 1023 must be applied first';
  END IF;
  IF position('reviewed_at' in v_src) = 0 OR position('created_at' in v_src) = 0 THEN
    RAISE EXCEPTION 'NNNN C1b: _payout_daily_used is not the 1023 body (no reviewed_at/created_at arms); re-measure it before re-emitting';
  END IF;
END
$c1b_guard$;

CREATE OR REPLACE FUNCTION public._payout_daily_used(p_merchant_id uuid, p_exclude uuid DEFAULT NULL)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT COALESCE(sum(r.amount), 0)
    FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id
     AND (p_exclude IS NULL OR r.id <> p_exclude)
     AND (
          (r.status = 'approved' AND r.reviewed_at >= public._payout_day_start())
       OR (r.status = 'pending'  AND r.created_at  >= public._payout_day_start())
       OR (r.status = 'paid'     AND r.paid_at     >= public._payout_day_start())
     )
$$;
REVOKE ALL ON FUNCTION public._payout_daily_used(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── C2: the rollback's refusal, as a value a test can read ────────────────────

-- The rollback refuses when a request it would restore the approve-time debit over
-- was never debited, and for a paid row that refusal is the whole of what an
-- operator gets: no statement in it may write a debit for money whose origin nobody
-- knows. It lives in a function rather than inside the rollback because no job
-- applies a rollback - a guard that only exists inside one is a refusal nobody has
-- ever seen fire, and the wording is the fix. The rollback calls this and re-raises
-- its message; the pgTAP test asserts the text, so the message is pinned by
-- something that runs.
--
-- Returns '' when there is nothing to refuse, so a caller tests it without catching
-- an exception.
--
-- Two populations, counted apart on purpose. An APPROVED row with no debit is money
-- that has not moved: the restored code debits at approval, so writing that row is
-- what the old code would have done. A PAID row with no debit and no compensations
-- part is money that has gone and nothing records which ledger it left from; a debit
-- written after the fact would assert it came out of earnings and would reduce the
-- balance of a payout already made, which is a fabricated row.
CREATE OR REPLACE FUNCTION public._payout_rollback_refusal()
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_approved integer;
  v_approved_amount numeric;
  v_paid integer;
  v_paid_amount numeric;
  v_split integer;
  v_split_amount numeric;
  v_mismatch integer;
  v_mismatch_example text;
  v_message text := '';
BEGIN
  SELECT count(*) FILTER (WHERE r.status = 'approved'),
         COALESCE(sum(r.amount) FILTER (WHERE r.status = 'approved'), 0),
         count(*) FILTER (WHERE r.status = 'paid'),
         COALESCE(sum(r.amount) FILTER (WHERE r.status = 'paid'), 0)
    INTO v_approved, v_approved_amount, v_paid, v_paid_amount
    FROM public.merchant_payout_requests r
   WHERE r.status IN ('approved', 'paid')
     -- The one exemption: paid entirely from compensations, where the money left
     -- through merchant_cash_ledger and no merchant_ledger row is owed.
     -- Exempt only a row paid WHOLLY from compensations: no earnings part, and the
     -- cash part equal to the whole amount. A mixed row owes an earnings debit and is
     -- counted here; the split branch below names it for the other reason, and the two
     -- agree on why each row is refused.
     AND NOT (r.status = 'paid'
              AND COALESCE(r.paid_earnings_part, 0) = 0
              AND COALESCE(r.paid_cash_part, 0) = r.amount)
     AND NOT EXISTS (
       SELECT 1
         FROM public.merchant_ledger l
        WHERE l.merchant_id = r.merchant_id
          AND l.entry_type = 'debit'
          -- The same two-way match admin_reverse_payout makes: by column on the
          -- rows NNNN wrote, by description prose on the rows before it.
          AND (l.payout_request_id = r.id
               OR (l.payout_request_id IS NULL
                   AND l.description = 'Payout request ' || r.id::text))
          -- Reconciled means this payout's debit: its currency and its whole amount.
          -- A short debit or a foreign-currency one does not make the restored
          -- approval's assumption true, it only makes it look true, and the reversal
          -- the rollback restores then credits the full request against it. Mixed
          -- rows are owned by the split branch below and keep the looser match here,
          -- because their earnings debit is a part, not the whole.
          AND (COALESCE(r.paid_cash_part, 0) > 0
               OR (l.currency = r.currency AND l.amount = r.amount)));

  -- The rows that have a debit which is NOT this payout's: same request, wrong money.
  -- Counted apart so the message can name them, because "no debit" and "a debit that
  -- is not this one" are different situations and only one of them is true.
  SELECT count(*), min(format('%s %s', l.amount, l.currency))
    INTO v_mismatch, v_mismatch_example
    FROM public.merchant_payout_requests r
    JOIN public.merchant_ledger l
      ON l.merchant_id = r.merchant_id
     AND l.entry_type = 'debit'
     AND (l.payout_request_id = r.id
          OR (l.payout_request_id IS NULL
              AND l.description = 'Payout request ' || r.id::text))
   WHERE r.status IN ('approved', 'paid')
     AND COALESCE(r.paid_cash_part, 0) = 0
     AND NOT (r.status = 'paid'
              AND COALESCE(r.paid_earnings_part, 0) = 0
              AND COALESCE(r.paid_cash_part, 0) = r.amount)
     AND (l.currency <> r.currency OR l.amount <> r.amount);

  IF v_approved > 0 THEN
    v_message := format(
      'NNNN rollback: %s approved request(s), %s in total, carry no ledger debit. '
      'NNNN stopped writing the debit at approval, so they were never debited, and '
      'the admin_review_payout this rollback restores reads every approved request '
      'as already debited: rolling back now would overstate those merchants by that '
      'amount. Reverse those requests through the app''s payout reversal while NNNN '
      'is live: an approved request that was never debited cancels without writing a '
      'ledger row, and the row leaves this count. Do that only when the transfer was '
      'not sent, or was confirmed failed or returned: a transfer that settled and was '
      'then cancelled leaves the payout unrecorded and the same money requestable '
      'again. Then re-run this rollback. Nothing here asks anyone to run SQL against '
      'production to make this file apply.',
      v_approved, v_approved_amount);
    IF v_mismatch > 0 THEN
      v_message := v_message || format(
        ' %s of those rows do have a debit, and it is not this payout''s own: the '
        'smallest is %s where the request asks for its own currency and its whole '
        'amount. A debit of another amount or another currency is not reconciliation - '
        'the restored approval reads it as one and the restored reversal credits the '
        'full request against it. Bring each of those rows to a debit that matches '
        'before rolling back.', v_mismatch, v_mismatch_example);
    END IF;
  END IF;

  -- A row paid partly from compensations is not counted above (the exemption is
  -- deliberate: the money did leave through a ledger). It is a different hazard on
  -- the way back: this rollback drops paid_earnings_part and paid_cash_part, and the
  -- admin_reverse_payout it restores credits the WHOLE amount back to earnings, so
  -- the compensations part would never be returned to merchant_cash_balances and
  -- earnings would be credited with money they never paid. Counted apart, with its
  -- own exit.
  SELECT count(*), COALESCE(sum(r.paid_cash_part), 0)
    INTO v_split, v_split_amount
    FROM public.merchant_payout_requests r
   WHERE r.status = 'paid' AND COALESCE(r.paid_cash_part, 0) > 0;

  IF v_split > 0 THEN
    v_message := v_message || format(
      ' %s paid request(s), %s in total, were paid partly from compensations '
      '(merchant_cash_ledger kind ''payout''). This rollback drops paid_earnings_part '
      'and paid_cash_part - the only record of how those rows were split - and the '
      'admin_reverse_payout it restores credits the whole amount back to earnings, so '
      'the compensations part would never be returned and earnings would be credited '
      'with money they never paid. Reversing them now would clear this count, and it '
      'is not the exit: admin_reverse_payout credits the merchant''s balance with the '
      'amount, so when the bank has already paid them the money comes back twice, and '
      'a rollback is not a reason to hand a merchant their payout again. Reverse one '
      'of these only when the transfer genuinely failed and the money is coming back; '
      'otherwise this rollback stays refused while the split is live money, and that '
      'refusal is the correct state rather than a step to work around.',
      v_split, v_split_amount);
  END IF;

  IF v_paid > 0 THEN
    v_message := v_message || format(
      ' %s paid request(s), %s in total, carry no earnings debit. The repair above '
      'will not touch them. Their money has left the '
      'platform and nothing records which ledger it left from, so a merchant_ledger '
      'debit written now would assert it came out of earnings and would reduce the '
      'balance of a payout already made: a fabricated row, indistinguishable from a '
      'real one. Establish where each went first - merchant_cash_ledger rows of '
      'kind ''payout'' for that merchant and request, or a manual transfer that '
      'never reached any ledger. There is no supported way to write that debit by '
      'hand and this file does not describe one: a ledger row typed against '
      'production to make a rollback apply is a row nobody reviewed, and every '
      'function here words its own. The app''s payout reversal is the way back for a '
      'payout whose money is recorded - but the reversal needs the debit these rows '
      'are missing, so it refuses them too. Until someone can account for the money, '
      'this rollback stays refused, and that refusal is the correct state rather than '
      'a step to work around. The count is printed either way.',
      v_paid, v_paid_amount);
  END IF;

  RETURN v_message;
END;
$function$;
REVOKE ALL ON FUNCTION public._payout_rollback_refusal() FROM PUBLIC, anon, authenticated;

-- ── D: the cash door closes to new requests and points at the one door ───────

CREATE OR REPLACE FUNCTION public.merchant_request_cash_payout(p_amount numeric, p_account text, p_merchant_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- NNNN: this door and merchant_request_payout spent the same compensations
  -- balance under different authorities. A named refusal, not a missing function:
  -- an old client or a script must get a sentence it can act on.
  RETURN jsonb_build_object('ok', false, 'code', 'USE_MERCHANT_PAYOUT',
    'moved_to', 'merchant_request_payout',
    'message', 'Cash payouts are requested through merchant_request_payout now. It pays earnings first and compensations for the remainder, from one balance.');
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) TO authenticated;

-- ── E: the withdrawal door: cap from 851, one live request, both ledgers ─────

CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric, p_merchant_id uuid DEFAULT NULL::uuid, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_cap jsonb;
  v_cap_amount numeric;
  v_id uuid;
  v_amount numeric;
  v_used numeric; -- 1023: today's committed total, Cairo day
  v_status text;
  v_owned int;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- 7: paid_earnings_part and paid_cash_part are numeric(12,2). An amount with a third
  -- decimal cannot be stored as a split, so the split check would fail at payment time -
  -- after the bank transfer - and roll the debit back. Refuse it at the door instead,
  -- rather than rounding it silently into a figure the merchant never asked for.
  IF p_amount <> round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_PRECISION');
  END IF;
  -- 417 v2: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_IDEMPOTENCY_KEY');
  END IF;

  -- 417 v2 (NO-GO #126): explicit merchant selection with ownership check.
  -- Lock the merchants row FOR UPDATE FIRST (lock order: merchants ->
  -- merchant_payout_requests -> merchant_ledger), held for the whole
  -- check + insert.
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_merchant FROM public.merchants
     WHERE id = p_merchant_id
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- One-arg compat path. Lock FIRST, then decide.
    SELECT * INTO v_merchant FROM public.merchants
     WHERE owner_user_id = auth.uid()
     ORDER BY created_at, id
     LIMIT 1
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    SELECT count(*) INTO v_owned FROM public.merchants
     WHERE owner_user_id = auth.uid();
    IF v_owned > 1 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT',
                                'owned_merchants', v_owned);
    END IF;
  END IF;

  -- 417: idempotent retry. A client retry (timeout, app restart) with the
  -- same key and the same amount returns the original request instead of
  -- creating a second one. The same key with a different amount is a
  -- conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.merchant_payout_requests r
     WHERE r.merchant_id = v_merchant.id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT',
                                  'id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
  END IF;

  -- 1023: the owner's caps, carried forward here because this file replaces the
  -- body 1023 installs. Both refusals carry the number, because the merchant reads
  -- the limit, not "not allowed". Placed after the idempotent-retry branch on
  -- purpose: a retry of an already-created request must still come back as the
  -- duplicate it is, not as a cap refusal caused by its own row.
  IF p_amount > public._payout_request_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                              'limit', public._payout_request_limit());
  END IF;
  v_used := public._payout_daily_used(v_merchant.id);
  IF v_used + p_amount > public._payout_daily_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                              'limit', public._payout_daily_limit(),
                              'used', v_used,
                              'remaining', GREATEST(public._payout_daily_limit() - v_used, 0));
  END IF;

  -- NNNN: the cap is 851's arithmetic. Earnings plus compensations, never more
  -- than what the wallet screen calls available, and never while the dues are
  -- unknown. Same code as before so existing clients keep their message.
  v_cap := public._merchant_payout_cap(v_merchant.id);
  IF NOT COALESCE((v_cap ->> 'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', v_cap ->> 'code',
                              'available', v_cap -> 'available');
  END IF;
  v_cap_amount := (v_cap ->> 'cap')::numeric;
  -- NNNN: a cap of zero names itself. A request for nothing is a row that does
  -- nothing and an approval that approves nothing; the merchant gets a sentence
  -- instead of a zero he has to interpret.
  IF v_cap_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_AVAILABLE',
                              'available', (v_cap ->> 'available')::numeric,
                              'owed_to_you', (v_cap ->> 'owed_to_you')::numeric,
                              'message', 'Nothing is available to withdraw: the platform is holding nothing for this shop, or the commission owed is at least the whole balance.');
  END IF;
  IF p_amount > v_cap_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                              'balance', v_cap_amount,
                              'available', (v_cap ->> 'available')::numeric,
                              'owed_to_you', (v_cap ->> 'owed_to_you')::numeric);
  END IF;
  -- NNNN: a live request is pending OR approved. An approved request holds no
  -- ledger row any more, so without this the same money could be requested twice.
  IF EXISTS (
    SELECT 1 FROM public.merchant_payout_requests
     WHERE merchant_id = v_merchant.id AND status IN ('pending', 'approved')
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PENDING_EXISTS');
  END IF;
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by, idempotency_key)
  VALUES (v_merchant.id, p_amount, auth.uid(), p_idempotency_key)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

-- ── F: approval reserves, and keeps every gate 557/601/610 gave it ──────────

CREATE OR REPLACE FUNCTION public.admin_review_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_cap jsonb;
  v_cap_amount numeric;
  v_region uuid; -- 610 M2
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: approving or rejecting a payout moves merchant money, so it needs
  -- the financial-settlement approve permission (has_permission lets the
  -- owner through; any other admin needs an explicit grant).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A NULL decision must not silently act as a rejection.
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- 601: a rejection without a reason leaves the audit row unexplained.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Resolve the merchant without a lock, then lock in the shared order:
  -- merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- Re-checked under both locks: a privileged delete between the unlocked
  -- lookup and the lock, or a review that landed in between, lands here.
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- A privileged retarget between lookup and lock must not act on the
  -- merchant we locked for a request that now belongs to another.
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: region scope, and 971b: the AUTHORITY helper, not discovery. The
  -- region that decides an approval is the one a verification recorded, never the
  -- member's own editable preference - an authority decision that reads a value the
  -- member can change is not an authority decision. The guard keeps 610's shape on
  -- purpose: the platform owner bypasses it because they have no region, and their
  -- approval is recorded as platform authority below; a regional admin with no
  -- verified region gets REGION_UNKNOWN, and outside their region REGION_FORBIDDEN.
  v_region := public._member_verified_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    -- 1023's two caps, restored here. This body replaces the one 1023 installs, and a
    -- re-emission that leaves them out is a reversion: the request door still refuses
    -- at creation, but a request created on a day with no usage and approved on a day
    -- already at the limit pays out, because creation happened on the earlier day and
    -- nothing refuses at approval. Same order and same codes as 1023, so a caller
    -- reading the code gets the same answer from either door.
    IF v_req.amount > public._payout_request_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                                'limit', public._payout_request_limit());
    END IF;
    -- Measured on the day of approval, not the day of the request. The request being
    -- approved is taken out of the sum and its amount added back, so a request carried
    -- over from an earlier day counts in full today rather than twice or not at all.
    IF public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount
         > public._payout_daily_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                                'limit', public._payout_daily_limit(),
                                'used', public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount,
                                'remaining', GREATEST(public._payout_daily_limit() - public._payout_daily_used(v_req.merchant_id, v_req.id), 0));
    END IF;
    -- Re-evaluate the cap at approve time, under the merchant lock. NNNN: the
    -- same figures the request used, so approval cannot be more generous than
    -- the door (an earnings-only check here let dues be spent by approving).
    v_cap := public._merchant_payout_cap(v_req.merchant_id);
    IF NOT COALESCE((v_cap ->> 'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'code', v_cap ->> 'code',
                                'available', v_cap -> 'available');
    END IF;
    v_cap_amount := (v_cap ->> 'cap')::numeric;
    IF v_cap_amount <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_AVAILABLE',
                                'available', (v_cap ->> 'available')::numeric,
                                'owed_to_you', (v_cap ->> 'owed_to_you')::numeric);
    END IF;
    IF v_req.amount > v_cap_amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_cap_amount,
                                'available', (v_cap ->> 'available')::numeric);
    END IF;
  END IF;

  -- NNNN: no ledger row here. Approval reserves the amount (the one-live rule
  -- keeps it reserved); the debit lands in admin_mark_payout_paid, where the
  -- money actually moves.
  -- 971b: the region that decided this approval, recorded on the row, and whose
  -- authority it was. Restated here because this file replaces 971's body: without
  -- these two assignments an approval leaves region_authority_id NULL under
  -- authority_level's 'region' default, and
  -- merchant_payout_requests_approved_region_check rejects the row - every approval
  -- fails, on rows that have nothing to do with the debit this file moves.
  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason,
         region_authority_id = CASE WHEN p_approve THEN v_region ELSE NULL END,
         authority_level = CASE WHEN p_approve AND v_region IS NULL THEN 'platform' ELSE 'region' END
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason,
                       'reserved', p_approve), p_reason,
    COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true, 'status',
    CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END);
END;
$function$;

-- ── G: the settled state: a reference, and the debit split across ledgers ───

DROP FUNCTION IF EXISTS public.admin_mark_payout_paid(uuid, text);

CREATE OR REPLACE FUNCTION public.admin_mark_payout_paid(p_request_id uuid, p_note text DEFAULT NULL::text, p_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_cap jsonb;
  v_cap_amount numeric;
  v_region uuid;
  v_debit_id uuid;
  v_debit_amount numeric;
  v_ambiguous_id uuid;
  v_ambiguous_desc text;
  v_matching integer;
  v_ref text;
  v_earnings numeric;
  v_cash numeric;
  v_from_earnings numeric;
  v_from_cash numeric;
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- NNNN: the paid row must say which transfer moved the money. Without this the
  -- settled state is a claim with nothing behind it.
  -- 16: btrim strips spaces only, so a reference of tabs or newlines used to pass here
  -- and pass the table's check too. Whitespace-only is not a reference at either
  -- boundary; a real reference with surrounding whitespace is still accepted, because
  -- the trimmed value is what is stored.
  v_ref := btrim(COALESCE(p_reference, ''));
  IF v_ref = '' OR v_ref !~ '\S' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- NNNN: reachable only from an APPROVED request, not merely from one that is
  -- not paid. An unapproved request marked paid would debit money nobody approved.
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (paying is the same money), and 971b:
  -- the region the APPROVAL recorded, not the member's rows now. A preference
  -- written between approval and payment must not move who may finish the payment.
  v_region := v_req.region_authority_id;
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- NNNN: what state does this row arrive in? A request approved BEFORE NNNN was
  -- already debited at approval - that is what the old admin_review_payout did - so
  -- its debit exists and is not this function's to write. Writing one anyway debits
  -- the same payout twice, and the cap does not catch it: `available` has already
  -- been reduced by the first debit, so a merchant with other money passes the check
  -- and is debited a second time. Found the two ways the reversal finds it - by
  -- column on the rows NNNN wrote, by description prose on the rows before it.
  -- How many debits claim this payout? Two can: one written with the request id and
  -- one written before NNNN with the prose. LIMIT 1 below would adopt the first and
  -- report paid, and the reversal would then see both rows and credit the sum. A
  -- second match is not a detail to sort out later, it is a state this function
  -- refuses by name.
  SELECT count(*)
    INTO v_matching
    FROM public.merchant_ledger l
   WHERE l.merchant_id = v_req.merchant_id
     AND l.entry_type = 'debit'
     AND l.currency = v_req.currency
     AND (l.payout_request_id = v_req.id
          OR (l.payout_request_id IS NULL
              AND l.description = 'Payout request ' || v_req.id::text));
  IF v_matching > 1 THEN
    -- Two situations share this code and they send an operator to different places:
    -- several candidates means decide which debit is this payout's, and a debit that
    -- matches neither key means a debit exists that is not tied to this payout at all.
    -- The code is shared, the reason is not.
    RETURN jsonb_build_object('ok', false, 'code', 'PAYOUT_DEBIT_AMBIGUOUS',
                              'reason', 'MULTIPLE_MATCHING_DEBITS',
                              'matching_debits', v_matching,
                              'amount', v_req.amount, 'currency', v_req.currency);
  END IF;

  SELECT l.id, l.amount
    INTO v_debit_id, v_debit_amount
    FROM public.merchant_ledger l
   WHERE l.merchant_id = v_req.merchant_id
     AND l.entry_type = 'debit'
     -- The currency is part of the identity of the debit. Without this, a merchant
     -- with a 100 EGP payout and a hand-made 100 USD debit took the USD row as this
     -- payout's debit, left the EGP debit unwritten, and reported paid.
     AND l.currency = v_req.currency
     AND (l.payout_request_id = v_req.id
          OR (l.payout_request_id IS NULL
              AND l.description = 'Payout request ' || v_req.id::text))
   ORDER BY l.created_at, l.id
   LIMIT 1;

  -- Those two keys are sound when the prose matches and silent when it does not: a
  -- debit written for this payout by hand and worded differently matches neither, and
  -- this file would conclude there is no debit and write a second one. Every writer
  -- of that debit in this repository writes 'Payout request ' || id - baseline, 361,
  -- 417, 557, 601, 610, and the rollbacks that restore those bodies - so the shape is
  -- not reachable from code. It is reachable from a person at a psql prompt, and the
  -- NNNN rollback's own message asks a person to write one. So when a debit of this
  -- request's amount and currency sits there with no request id and prose this file
  -- does not recognise, the state is ambiguous and this refuses by name: a guess in
  -- either direction is worse than a stop, because the wrong one debits the payout
  -- twice, which is the defect this function exists to prevent.
  IF v_debit_id IS NULL THEN
    SELECT l.id, l.description INTO v_ambiguous_id, v_ambiguous_desc
      FROM public.merchant_ledger l
     WHERE l.merchant_id = v_req.merchant_id
       AND l.entry_type = 'debit'
       AND l.payout_request_id IS NULL
       AND l.amount = v_req.amount
       AND l.currency = v_req.currency
     ORDER BY l.created_at, l.id
     LIMIT 1;
    IF v_ambiguous_id IS NOT NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'PAYOUT_DEBIT_AMBIGUOUS',
                                'reason', 'DEBIT_MATCHES_NO_KEY',
                                'debit_id', v_ambiguous_id,
                                'description', v_ambiguous_desc,
                                'amount', v_req.amount, 'currency', v_req.currency);
    END IF;
  END IF;

  -- The cap is this payment's question only when the money has not already left
  -- earnings. For a row already debited, asking it refuses a merchant whose balance
  -- is low precisely because this payout was taken out earlier; passing it is what
  -- let the second debit through.
  IF v_debit_id IS NULL THEN
  -- NNNN: the debit lands here, so the cap is re-read here. Between approval and
  -- payment the balance can have moved; paying past the cap would hand out money
  -- the headline promised elsewhere.
  -- 11: the cap is read UNDER the cash-balance lock. The legacy cash path spends
  -- compensations while holding that row FOR UPDATE (749's _merchant_cash_credit), so
  -- reading the cap first and locking later lets a cash payout commit in between: the
  -- cap then describes a balance that no longer exists, and the split below meets a
  -- shortfall the cap never saw. The lock comes first, the cap second, and the split's
  -- own lock later in this function is the same row and costs nothing.
  INSERT INTO public.merchant_cash_balances (merchant_id) VALUES (v_req.merchant_id)
    ON CONFLICT (merchant_id) DO NOTHING;
  SELECT COALESCE(balance, 0) INTO v_cash
    FROM public.merchant_cash_balances
   WHERE merchant_id = v_req.merchant_id
     FOR UPDATE;
  v_cap := public._merchant_payout_cap(v_req.merchant_id);
  IF NOT COALESCE((v_cap ->> 'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', v_cap ->> 'code',
                              'available', v_cap -> 'available');
  END IF;
  v_cap_amount := (v_cap ->> 'cap')::numeric;
  IF v_cap_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_AVAILABLE',
                              'available', (v_cap ->> 'available')::numeric,
                              'owed_to_you', (v_cap ->> 'owed_to_you')::numeric);
  END IF;
  IF v_req.amount > v_cap_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                              'balance', v_cap_amount,
                              'available', (v_cap ->> 'available')::numeric);
  END IF;
  END IF;

  IF v_debit_id IS NOT NULL THEN
    -- Already debited, so the split is what that debit says, not a fresh reading of
    -- a balance this payout has already reduced.
    IF v_debit_amount > v_req.amount THEN
      -- A debit larger than its own request is not this function's to interpret.
      RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_AMOUNT_MISMATCH',
                                'debited', v_debit_amount, 'amount', v_req.amount);
    END IF;
    IF v_debit_amount < v_req.amount THEN
      -- A legacy debit for LESS than its request: the earnings part on record does not
      -- cover the payout. Filling the difference from compensations would spend a second
      -- ledger that nobody decided to spend, and marking the row paid would record a
      -- transfer the ledger does not match. Refuse by name with both figures and leave
      -- the request approved, so a person reconciles it.
      RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_DEBIT_SHORT',
                                'debited', v_debit_amount, 'amount', v_req.amount);
    END IF;
    v_from_earnings := v_debit_amount;
    v_from_cash := 0;
  ELSE
    -- Earnings first, compensations for the remainder: the money comes out of the
    -- ledger that gave it, and neither ledger is renamed to mean something else.
    -- In the payout's currency only. A merchant holding 100 EGP and an unrelated
    -- 50 USD debit was paid 50 from earnings and 50 from compensations, when the EGP
    -- earnings covered the whole payout: the USD row was being subtracted from EGP.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_earnings
      FROM public.merchant_ledger
     WHERE merchant_id = v_req.merchant_id
       AND currency = v_req.currency;
    v_earnings := GREATEST(COALESCE(v_earnings, 0), 0);
    v_from_earnings := LEAST(v_req.amount, v_earnings);
    v_from_cash := v_req.amount - v_from_earnings;
  END IF;
  IF v_from_cash > 0 THEN
    SELECT COALESCE(balance, 0) INTO v_cash
      FROM public.merchant_cash_balances WHERE merchant_id = v_req.merchant_id FOR UPDATE;
    IF COALESCE(v_cash, 0) < v_from_cash THEN
      -- The compensations part was spent between approval and payment. That is a
      -- bug elsewhere, not a case to absorb: refuse by name, leave the row
      -- approved, and let a person look at it.
      RETURN jsonb_build_object('ok', false, 'code', 'COMPENSATIONS_SPENT',
                                'needed', v_from_cash, 'balance', COALESCE(v_cash, 0));
    END IF;
  END IF;

  -- One debit per payout: a row that arrived already debited gets no second row.
  IF v_from_earnings > 0 AND v_debit_id IS NULL THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
    VALUES
      (v_req.merchant_id, 'debit', v_from_earnings, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid(), p_request_id);
  END IF;
  IF v_debit_id IS NOT NULL THEN
    -- Stamp the column on a debit written before it existed, so from here on this
    -- payout's debit is found by data rather than by matching prose.
    UPDATE public.merchant_ledger SET payout_request_id = v_req.id
     WHERE id = v_debit_id AND payout_request_id IS NULL;
  END IF;
  IF v_from_cash > 0 THEN
    PERFORM public._merchant_cash_credit(v_req.merchant_id, -v_from_cash, NULL, 'payout',
      'Payout request ' || p_request_id::text || ' (compensations part)', auth.uid());
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now(),
         reference = v_ref, paid_earnings_part = v_from_earnings, paid_cash_part = v_from_cash
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
                       'reference', v_ref, 'from_earnings', v_from_earnings,
                       'from_compensations', v_from_cash, 'note', p_note),
    p_note, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount,
                       'status', 'paid', 'reference', v_ref), true);
  RETURN jsonb_build_object('ok', true, 'status', 'paid', 'reference', v_ref,
                            'from_earnings', v_from_earnings,
                            'from_compensations', v_from_cash);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_mark_payout_paid(uuid, text, text) FROM PUBLIC;

-- ── H: reversal credits back exactly what was debited ───────────────────────

CREATE OR REPLACE FUNCTION public.admin_reverse_payout(p_request_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid;
  v_reason text;
  v_debit_rows int;
  v_debited numeric;
  v_cash_back numeric;
  v_status text;
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal without a reason is unauditable money movement.
  v_reason := btrim(COALESCE(p_reason, ''));
  IF v_reason = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status NOT IN ('approved', 'paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (a reversal moves money back), and
  -- 971b: the region the approval recorded.
  v_region := v_req.region_authority_id;
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- NNNN: a credit only where a debit exists. The branch is decided by the ledger,
  -- not by the status, because rows approved before NNNN were debited at approval
  -- and rows approved after it were not. A credit with no debit behind it invents
  -- money; a status alone cannot tell the two apart.
  SELECT count(*), COALESCE(sum(amount), 0)
    INTO v_debit_rows, v_debited
    FROM public.merchant_ledger
   WHERE merchant_id = v_req.merchant_id
     AND entry_type = 'debit'
     -- Same reason as the paid path: a debit in another currency is not this
     -- payout's debit. Crediting v_req.currency against a USD debit would mint the
     -- EGP back and leave the USD spent.
     AND currency = v_req.currency
     AND (payout_request_id = p_request_id
          -- Rows written before NNNN carry no column value, and for those the
          -- description is the only evidence there is. Bounded to them on purpose:
          -- a row that names its request is never matched by prose.
          OR (payout_request_id IS NULL
              AND description = 'Payout request ' || p_request_id::text));

  IF v_req.status = 'paid' THEN
    IF v_debit_rows = 0 AND COALESCE(v_req.paid_cash_part, 0) = 0 THEN
      -- A paid payout with nothing debited anywhere: that is a bug worth an
      -- assertion, not a compensating entry. The message names the currency it looked
      -- for and the currencies it did find, because a wrong-currency row and a missing
      -- row are the same silence here and very different repairs.
      RAISE EXCEPTION 'NNNN: payout request % is paid but no % debit row debited it (debit rows for this request in other currencies: %)',
        p_request_id, v_req.currency,
        COALESCE((SELECT string_agg(DISTINCT l.currency, ', ' ORDER BY l.currency)
                    FROM public.merchant_ledger l
                   WHERE l.merchant_id = v_req.merchant_id
                     AND l.entry_type = 'debit'
                     AND l.currency <> v_req.currency
                     AND (l.payout_request_id = p_request_id
                          OR (l.payout_request_id IS NULL
                              AND l.description = 'Payout request ' || p_request_id::text))), 'none');
    END IF;
    IF v_debit_rows > 0 THEN
      -- Minted in the request's currency, not in the currency of whatever row the
      -- lookup found: they are equal by construction, and the request's currency is
      -- the payout's currency. Making the credit follow the ledger row instead would
      -- let a bad debit decide what the reversal mints.
      INSERT INTO public.merchant_ledger
        (merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
      VALUES
        (v_req.merchant_id, 'credit', v_debited, v_req.currency,
         'Payout reversal ' || p_request_id::text || ': ' || v_reason, auth.uid(), p_request_id);
    END IF;
    v_cash_back := COALESCE(v_req.paid_cash_part, 0);
    IF v_cash_back > 0 THEN
      -- 'adjust', not 'payout': the wallet screen's payouts figure sums -amount of
      -- kind='payout', and a positive payout row would understate what was paid out.
      PERFORM public._merchant_cash_credit(v_req.merchant_id, v_cash_back, NULL, 'adjust',
        'Payout reversal ' || p_request_id::text || ' (compensations part): ' || v_reason,
        auth.uid());
    END IF;
    v_status := 'reversed';
  ELSIF v_debit_rows > 0 THEN
    -- Approved before NNNN: the approve-time debit exists, so reversing it credits
    -- it back. Same money back, same shape as the old behaviour.
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
    VALUES
      (v_req.merchant_id, 'credit', v_debited, v_req.currency,
       'Payout reversal ' || p_request_id::text || ': ' || v_reason, auth.uid(), p_request_id);
    v_status := 'reversed';
  ELSE
    -- Approved after NNNN: nothing was debited, so nothing is credited. The
    -- approval is withdrawn and the request leaves the live set with its reason.
    v_status := 'rejected';
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = v_status, reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = 'REVERSAL: ' || v_reason
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_REVERSED', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
                       'previous_status', v_req.status, 'new_status', v_status,
                       'credited_earnings', CASE WHEN v_status = 'reversed' THEN v_debited ELSE 0 END,
                       'credited_compensations', COALESCE(v_cash_back, 0)),
    v_reason, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed', v_reason, 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount,
                       'status', v_status), true);
  RETURN jsonb_build_object('ok', true, 'status', v_status);
END;
$function$;

-- ── I: the queue shows the reference, so the paid row can be audited ────────

-- ── I: the queue shows the reference, and what the day has left ──────────────

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: same permission as admin_review_payout, so the list and the action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid','reversed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             -- What a paid row needs to be auditable, and what a reversal gives back.
             r.reference, r.paid_at, r.paid_by,
             r.paid_earnings_part, r.paid_cash_part,
             -- The merchant's own ceiling, computed by the function the door calls, so
             -- the row and the door cannot disagree about it.
             mc.cap AS merchant_cap,
             public._payout_request_limit() AS request_limit,
             -- The same number under 1233's name, so a caller that reads either keeps
             -- working. Both are _payout_request_limit(); neither is copied here.
             public._payout_request_limit() AS per_request_limit,
             public._payout_daily_limit() AS daily_limit,
             -- Committed today INCLUDING this row: pending by created_at, approved by
             -- reviewed_at, paid by paid_at. Read once per row so the two figures below
             -- and the cap describe the same evaluation.
             public._payout_daily_used(r.merchant_id) AS used_today,
             -- The ceiling minus everything today EXCEPT this row. This is the figure
             -- the approval door compares against (`_payout_daily_used(merchant, id) +
             -- amount` against the limit), so an approver reading the queue sees the
             -- same headroom the refusal is computed from.
             GREATEST(public._payout_daily_limit()
                      - public._payout_daily_used(r.merchant_id, r.id), 0) AS daily_remaining,
             -- The ceiling minus used_today: what is left once this row is counted.
             -- It differs from daily_remaining by exactly this row's amount when the
             -- row is in today's sum, and equals it when the row is not.
             GREATEST(public._payout_daily_limit()
                      - public._payout_daily_used(r.merchant_id), 0) AS remaining_today,
             -- Absent, not zero, when the cap cannot be read: a 0 here would read as
             -- "this merchant has nothing available", which is a claim about them, when
             -- the truth is that we cannot say, which is a fact about us. A screen that
             -- turns our ignorance into a number about them is the defect this row was
             -- built to end, one layer down.
             --
             -- This branch is unreachable through this list today: account_wallet_balances
             -- is built FROM merchants with LEFT JOINs, so every merchant has figures,
             -- and the cap's only refusal is an id that is not a merchant, which cannot
             -- appear here because this list JOINs merchants. It stays because it is a
             -- defence against a future, not a description of the present: if the cap
             -- ever grows a second refusal, the row cannot print a 0 for it. Do not
             -- delete it as dead code; the test asserts the refusal so it cannot be
             -- deleted quietly either.
             CASE WHEN COALESCE((mc.cap ->> 'ok')::boolean, false) THEN
               LEAST(public._payout_request_limit(),
                     GREATEST(public._payout_daily_limit()
                              - public._payout_daily_used(r.merchant_id, r.id), 0),
                     GREATEST(COALESCE((mc.cap ->> 'cap')::numeric, 0), 0))
             END AS enforced_cap,
             -- Scoped to the request's currency, like every other ledger read in this
             -- file: an unscoped sum adds a merchant's EGP rows to an unrelated USD row
             -- and returns one number that is not money in either. Display only, but a
             -- figure an admin reads beside an amount has to be the same currency.
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l
               WHERE l.merchant_id = r.merchant_id AND l.currency = r.currency) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
        -- Read once per row, so the cap and the enforced number beside it describe the
        -- same evaluation rather than two reads a moment apart.
        CROSS JOIN LATERAL (SELECT public._merchant_payout_cap(r.merchant_id) AS cap) mc
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review, and it reads
         -- the same region the action reads: the region the approval recorded, and the
         -- verified region only where no approval has been recorded yet. An approved
         -- row carries its record; falling back to verified would move it out of the
         -- queue of the region that approved it the moment the merchant changed
         -- region, and into the queue of a region that cannot pay it.
         AND (public._is_owner_uid(auth.uid())
              OR (CASE WHEN r.status IN ('approved', 'paid', 'reversed')
                       THEN r.region_authority_id IS NOT NULL
                            AND public._region_in_scope(auth.uid(), r.region_authority_id)
                       ELSE public._member_verified_region_id(m.owner_user_id) IS NOT NULL
                            AND public._region_in_scope(auth.uid(), public._member_verified_region_id(m.owner_user_id))
                  END))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

-- ── J: this file replaces three of 971's functions, so it re-checks them ─────
-- 971 records the region that decided an approval, reads it back at payment and at
-- reversal, and asserted all three when it applied. A CREATE OR REPLACE later is a
-- new body and nothing re-runs 971's check: an approval body that forgets the two
-- assignments makes every approval violate the region check, on rows that have
-- nothing to do with the debit this file moves, and a payment body that resolves the
-- member's preference again decides authority from a value the member can edit.
DO $check971$
BEGIN
  IF position('region_authority_id = CASE WHEN p_approve' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_review_payout no longer records the approval region (971)';
  END IF;
  IF position('_member_verified_region_id(' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_review_payout resolves the discovery region, not the authority one (971)';
  END IF;
  IF position('v_region := v_req.region_authority_id;' in
       pg_get_functiondef('public.admin_mark_payout_paid(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_mark_payout_paid resolves the region now instead of reading the approval (971)';
  END IF;
  IF position('v_region := v_req.region_authority_id;' in
       pg_get_functiondef('public.admin_reverse_payout(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_reverse_payout resolves the region now instead of reading the approval (971)';
  END IF;
END
$check971$;

-- ── K: this file replaces 1022's and 1023's bodies, so it re-checks them ─────
-- The same argument as J, for the two files this one now runs after. 1022's gate is
-- one line in four doors, and a re-emit that lost it would hand payout approval back
-- to any admin with the permission - silently, because nothing else asserts it. 1023's
-- caps are two refusals in the request door, and losing them would let a merchant
-- request an amount no one can approve.
DO $check1022_1023$
DECLARE
  v_def text;
  v_tok text;
BEGIN
  IF position('-- 1022: owner only' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0
     OR position('NOT public._is_owner_uid(auth.uid()) THEN' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_review_payout lost 1022''s owner-only gate';
  END IF;
  IF position('-- 1022: owner only' in
       pg_get_functiondef('public.admin_mark_payout_paid(uuid,text,text)'::regprocedure)) = 0
     OR position('-- 1022: owner only' in
       pg_get_functiondef('public.admin_reverse_payout(uuid,text)'::regprocedure)) = 0
     OR position('-- 1022: owner only' in
       pg_get_functiondef('public.admin_list_payout_requests(text,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: a payout door lost 1022''s owner-only gate';
  END IF;
  IF position('OVER_REQUEST_LIMIT' in
       pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure)) = 0
     OR position('OVER_DAILY_LIMIT' in
       pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure)) = 0
     OR position('_payout_daily_used(' in
       pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: merchant_request_payout lost 1023''s caps';
  END IF;
  -- The same question asked of the approval door, which this file also replaces. It
  -- went unasked until a fixture approved a carried-over request on a day already at
  -- the limit and the approval returned ok: true. A cap that lives in a body a later
  -- migration replaces exists only until someone re-emits it, and the approval door is
  -- the only place the day total is knowable at the moment it matters.
  IF position('_payout_daily_used(' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0
     OR position('OVER_DAILY_LIMIT' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0
     OR position('OVER_REQUEST_LIMIT' in
       pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'NNNN: admin_review_payout lost 1023''s caps';
  END IF;
  -- The queue is the body whose projection nothing else re-reads: assert the union
  -- landed, field by field, so a later re-emit that drops one fails here rather than
  -- in the panel. Both day figures are named because they are different numbers and a
  -- body carrying only one of them is the confusion this file exists to end.
  v_def := pg_get_functiondef('public.admin_list_payout_requests(text,integer)'::regprocedure);
  FOREACH v_tok IN ARRAY ARRAY['used_today','daily_remaining','remaining_today','daily_limit',
                               'per_request_limit','request_limit','merchant_cap','enforced_cap',
                               'paid_earnings_part','paid_cash_part','r.reference'] LOOP
    IF position(v_tok in v_def) = 0 THEN
      RAISE EXCEPTION 'NNNN: admin_list_payout_requests lost %', v_tok;
    END IF;
  END LOOP;

END
$check1022_1023$;
