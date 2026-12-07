-- 1013: a merchant payout is debited when the money moves, the paid row carries
--       the transfer that moved it, and there is one withdrawal door per pot.
--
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
--   left. Rows written before 1013 carry no value, so the prose match survives as a
--   fallback bounded to `payout_request_id IS NULL` - the one case it can still
--   answer for, and nothing else. The compensations side needs no match at all: the
--   same statement that debits it stores `paid_cash_part` on the request.
--
-- ARITHMETIC LIVES IN ONE PLACE (register rule). The cap reads 851's figures -
-- `available`, `owed_to_you`, `dues_known` - from `account_wallet_balances`, and
-- the one subtraction this file needs (`LEAST(owed_to_you, available)`, floored at
-- zero, refused when dues are unknown) lives in `_merchant_payout_cap`. The three
-- doors call it; none of them recomputes a balance. Unknown dues refuse rather than
-- read as zero: an absent value is never the permissive branch.
--
-- NOT CHANGED HERE: `admin_review_payout`'s authority. 557 gave it
-- `FINANCIAL_SETTLEMENT_APPROVE`, 610 gave it `_member_region_id` +
-- `_region_in_scope` + REGION_UNKNOWN and a region in the audit log, and 601 gave it
-- SELF_REVIEW_NOT_ALLOWED. All three are kept verbatim below; the only change to
-- that function is the debit leaving it.
--
-- DEPENDS ON: 417 (this signature of merchant_request_payout), 557/601/610 (the
--   review, mark-paid and reverse doors), 749 (merchant_cash_ledger,
--   merchant_cash_balances, _merchant_cash_credit), 851 (account_wallet_balances).
-- ROLLBACK: supabase/rollback/1013_payout_debit_on_paid_rollback.sql - it restores
--   the approve-time debit, and therefore REFUSES on a database that holds an
--   approved or paid request with no ledger row behind it, naming the count and the
--   total. Approval stops writing that row here, so rolling back over one would
--   overstate that merchant's balance by exactly the requests that were approved
--   while this file was live. The rollback's header states what it does not
--   reconcile and the statement an operator would run if the debits should be written.
-- Re-runnable: every DDL is guarded, every function is CREATE OR REPLACE (the
--   two-argument admin_mark_payout_paid is dropped once, behind a guard).

-- ── A: the settled state carries its reference ───────────────────────────────

ALTER TABLE public.merchant_payout_requests
  ADD COLUMN IF NOT EXISTS reference text,
  ADD COLUMN IF NOT EXISTS paid_earnings_part numeric(12,2),
  ADD COLUMN IF NOT EXISTS paid_cash_part numeric(12,2);

-- A paid row without a reference cannot answer "which transfer paid this". NOT
-- VALID: rows paid before 1013 carry no reference and are history, not defects;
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
-- VALID for the same rows: pre-1013 paid rows carry no split. This one is never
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
    RAISE EXCEPTION '1013: merchants hold more than one live payout request (%); resolve these rows before the one-live rule can be added', v_ids;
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
  v_available numeric;
  v_owed numeric;
  v_dues_known boolean;
  v_found boolean;
BEGIN
  SELECT w.available, w.owed_to_you, w.dues_known
    INTO v_available, v_owed, v_dues_known
    FROM public.account_wallet_balances w
   WHERE w.account_type = 'merchant' AND w.account_id = p_merchant_id;
  v_found := FOUND;
  IF NOT v_found THEN
    -- No figures is not "no money": fail closed, the same way an unknown due does.
    RETURN jsonb_build_object('ok', false, 'code', 'FIGURES_UNAVAILABLE');
  END IF;
  IF NOT COALESCE(v_dues_known, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DUES_UNKNOWN',
                              'available', v_available, 'owed_to_you', v_owed);
  END IF;
  -- 851 keeps available = GREATEST(owed - dues, 0). The lesser of the two is the
  -- only cap that neither pays out money the headline promised elsewhere nor hands
  -- the merchant money he owes.
  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'cap', GREATEST(LEAST(COALESCE(v_owed, 0), COALESCE(v_available, 0)), 0),
    'available', COALESCE(v_available, 0),
    'owed_to_you', COALESCE(v_owed, 0),
    'dues_known', true);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_payout_cap(uuid) FROM PUBLIC, anon, authenticated;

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
  -- 1013: this door and merchant_request_payout spent the same compensations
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
  v_status text;
  v_owned int;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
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

  -- 1013: the cap is 851's arithmetic. Earnings plus compensations, never more
  -- than what the wallet screen calls available, and never while the dues are
  -- unknown. Same code as before so existing clients keep their message.
  v_cap := public._merchant_payout_cap(v_merchant.id);
  IF NOT COALESCE((v_cap ->> 'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', v_cap ->> 'code',
                              'available', v_cap -> 'available');
  END IF;
  v_cap_amount := (v_cap ->> 'cap')::numeric;
  -- 1013: a cap of zero names itself. A request for nothing is a row that does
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
  -- 1013: a live request is pending OR approved. An approved request holds no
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
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
  -- 610 M2: region scope. Owner bypasses; everyone else must be in scope
  -- for the merchant's region, and an unresolvable region fails closed.
  v_region := public._member_region_id(v_merchant.owner_user_id);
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
    -- Re-evaluate the cap at approve time, under the merchant lock. 1013: the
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

  -- 1013: no ledger row here. Approval reserves the amount (the one-live rule
  -- keeps it reserved); the debit lands in admin_mark_payout_paid, where the
  -- money actually moves.
  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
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
  v_ref text;
  v_earnings numeric;
  v_cash numeric;
  v_from_earnings numeric;
  v_from_cash numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1013: the paid row must say which transfer moved the money. Without this the
  -- settled state is a claim with nothing behind it.
  v_ref := btrim(COALESCE(p_reference, ''));
  IF v_ref = '' THEN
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
  -- 1013: reachable only from an APPROVED request, not merely from one that is
  -- not paid. An unapproved request marked paid would debit money nobody approved.
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (paying is the same money).
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 1013: the debit lands here, so the cap is re-read here. Between approval and
  -- payment the balance can have moved; paying past the cap would hand out money
  -- the headline promised elsewhere.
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

  -- Earnings first, compensations for the remainder: the money comes out of the
  -- ledger that gave it, and neither ledger is renamed to mean something else.
  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_earnings
    FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
  v_earnings := GREATEST(COALESCE(v_earnings, 0), 0);
  v_from_earnings := LEAST(v_req.amount, v_earnings);
  v_from_cash := v_req.amount - v_from_earnings;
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

  IF v_from_earnings > 0 THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
    VALUES
      (v_req.merchant_id, 'debit', v_from_earnings, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid(), p_request_id);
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
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
  -- 610 M2: same region gate as the review (a reversal moves money back).
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 1013: a credit only where a debit exists. The branch is decided by the ledger,
  -- not by the status, because rows approved before 1013 were debited at approval
  -- and rows approved after it were not. A credit with no debit behind it invents
  -- money; a status alone cannot tell the two apart.
  SELECT count(*), COALESCE(sum(amount), 0)
    INTO v_debit_rows, v_debited
    FROM public.merchant_ledger
   WHERE merchant_id = v_req.merchant_id
     AND entry_type = 'debit'
     AND (payout_request_id = p_request_id
          -- Rows written before 1013 carry no column value, and for those the
          -- description is the only evidence there is. Bounded to them on purpose:
          -- a row that names its request is never matched by prose.
          OR (payout_request_id IS NULL
              AND description = 'Payout request ' || p_request_id::text));

  IF v_req.status = 'paid' THEN
    IF v_debit_rows = 0 AND COALESCE(v_req.paid_cash_part, 0) = 0 THEN
      -- A paid payout with nothing debited anywhere: that is a bug worth an
      -- assertion, not a compensating entry.
      RAISE EXCEPTION '1013: payout request % is paid but no ledger row debited it', p_request_id;
    END IF;
    IF v_debit_rows > 0 THEN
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
    -- Approved before 1013: the approve-time debit exists, so reversing it credits
    -- it back. Same money back, same shape as the old behaviour.
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
    VALUES
      (v_req.merchant_id, 'credit', v_debited, v_req.currency,
       'Payout reversal ' || p_request_id::text || ': ' || v_reason, auth.uid(), p_request_id);
    v_status := 'reversed';
  ELSE
    -- Approved after 1013: nothing was debited, so nothing is credited. The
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

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
             -- 1013: what a paid row needs to be auditable, and what a reversal
             -- gives back.
             r.reference, r.paid_at, r.paid_by,
             r.paid_earnings_part, r.paid_cash_part,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review.
         AND (public._is_owner_uid(auth.uid())
              OR (public._member_region_id(m.owner_user_id) IS NOT NULL
                  AND public._region_in_scope(auth.uid(), public._member_region_id(m.owner_user_id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;
