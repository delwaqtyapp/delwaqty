-- 912: a refusal the customer simply did not want becomes a debt that blocks
--      his next order, and a refusal that turns out to be false can finally be
--      taken back.
--
-- WHY THIS EXISTS
--   جدارة (the customer score) is cancelled outright by the owner. What is left
--   of the customer-side rule is one sentence and one mechanism: when the
--   customer refuses the delivery for the one reason that is his choice rather
--   than the merchant's fault, and the delivery fee was never collected, the fee
--   is a debt on his account, and while that debt is open he cannot place a new
--   order until he settles it or an admin writes it off. No score, no level, no
--   hidden penalty, nothing he has to learn.
--
-- THE FOUR REASONS, AND WHICH ONE COSTS MONEY
--   The captain records why at the door: 'short', 'wrong', 'damaged' or
--   'not_wanted'. A wrong, short or damaged order is the customer's right to
--   refuse and the merchant's failure: no debt, and the loss sits with the
--   merchant. Only 'not_wanted' - the customer changed his mind - creates a
--   debt, and therefore only that reason blocks the next order. A missing
--   reason creates no debt either: the rule must never charge anyone by
--   omission, and the app collects the reason from the captain as its own
--   change (see THE APP SIDE below).
--
-- THE GUARANTEE IS NOT CONDITIONAL ON THE REASON
--   849 pays the captain the delivery fee at the door on a confirmed refusal,
--   and this file does not touch that: the fee is for the trip he made, not for
--   the customer's decision, so he is paid on all four reasons and on a refusal
--   with no reason at all. The reason decides the customer's debt, never the
--   captain's pay. If a future edit makes the pay depend on the reason, that is
--   a bug: the test asserts the payout on each of the four.
--
-- WHO BEARS THE FEE ON A MERCHANT-FAULT REFUSAL
--   The captain is paid on every refusal (above). The customer pays nothing when
--   the fault is the merchant's, so on a paid order the fee comes back to him
--   with the goods: the refund is the full total, not total minus fee, because
--   otherwise he pays for the merchant's mistake. The merchant bears the fee as
--   a named charge on the wallet he already has - merchant_commission_ledger,
--   kind 'refusal_delivery_fee', posted through 533's _mwallet_post - because
--   the wasted trip is his packing error. On 'not_wanted' none of that applies:
--   the customer keeps paying the fee, the merchant pays nothing, and the fee
--   becomes a debt only if it was never collected.
--
--   The merchant charge goes to the same ledger and stored balance his wallet
--   screen already reads, written by the same single function under the same row
--   lock, with the existing unique (order_id, kind) making it once per order.
--   It is reversible: a rejected refusal reverses it, because a refusal that was
--   not true is not the merchant's fault either.
--
--   A REFUSAL FEE DOES NOT COUNT TOWARD THE LOCK, ON PURPOSE. 533 locks a shop
--   when its wallet debt passes the grace clock or the debt cap, and the lock
--   stops it selling. A 15 EGP fee closing a shop for a day is the punishment
--   fitting the wrong crime, and it would teach merchants to fight every refusal
--   instead of packing better, which is the opposite of what the charge is for.
--   So _merchant_lock_state subtracts the unreversed refusal fees from the debt
--   it reports, and the lock keeps doing its job on commission debt, which is
--   the money the platform is actually out. Do not tidy that back in.
--
--   The two money paths are mutually exclusive by construction: 'not_wanted'
--   creates the customer debt and no merchant charge, and short/wrong/damaged
--   create the merchant charge and no customer debt. A later change that lets
--   both fire for one order would charge two people for one wasted trip.
--
-- THE APPEAL IS PART OF THE CHARGE
--   If a customer lies about damage, the merchant's only remedy is the reversal,
--   so it cannot live only on an admin screen he cannot see. The charge row is
--   reachable from his own wallet: merchant_refusal_charges() returns each
--   charge with the order, the reason, the amount and whether he has disputed
--   it, and merchant_dispute_refusal_fee() puts it in front of an admin with the
--   named permission. The reversal itself stays with the admin - a merchant
--   cannot cancel his own charge - but he can always put it in front of someone
--   who can.
--
-- WHAT 849 ALREADY DOES (so this file writes no credit)
--   The captain's wallet is SUM(driver_earnings.amount) (225), and 849's
--   'cancellation_compensation' row is the credit. A wallet_transactions row
--   would be a second ledger for the same money, in a table the captain's
--   wallet screen does not read: it would pay him twice on paper and give
--   "what refusals cost" two answers that drift. So 912 adds no credit. It adds
--   the proof (supabase/tests/912_*), the reason, the debt, the block, and the
--   way back.
--
-- THE WAY BACK IS NEW, AND IT IS THE MOST CONSEQUENTIAL THING IN THIS FILE
--   Until now there was no way to mark a refusal false anywhere in the system.
--   delivery_incidents.status was CHECK (open, resolved) and
--   resolve_delivery_incident touches no money, so a report later found to be
--   false left the captain paid and the platform out the fee, silently, with no
--   record that anyone had doubted it. admin_reject_customer_refusal is the
--   first path that says "this claim was not true": it voids the debt the refusal
--   created and returns the merchant's charge. It NEVER touches the captain.
--
-- THE CAPTAIN'S FEE IS A GUARANTEE, NOT A LOAN
--   The owner's rule: the captain is paid the delivery fee in full on every
--   confirmed refusal, whatever the reason, and it is never reversed. He drove to
--   the door and does not control whether the customer is telling the truth, so
--   he is not the one who absorbs that uncertainty. An earlier draft of this file
--   clawed the fee back on rejection; that turned the guarantee into a promise
--   that could be taken back, and it would teach captains to avoid refusing.
--   Rejection now leaves driver_earnings exactly as it was and records the fee as
--   a named line in platform_borne_refusal_costs: the cost of the guarantee,
--   visible and countable, not an error and not a silent expense.
--
--   849 pays at report time and there is no confirmation step, so "unconfirmed"
--   does not exist in this code: the guarantee is stronger than the rule needed.
--
---- A CAPTAIN WHO ALREADY WITHDREW GOES NEGATIVE, AND THAT IS THE TRUTH
--   _sync_driver_earnings_balance (609) recomputes drivers.earnings_balance as
--   the SUM of the ledger on every insert. Reversing a fee the captain already
--   withdrew therefore leaves him with a negative balance. That is what the
--   ledger says happened. Clamping at zero would hide money the platform is
--   owed, so nothing here clamps.
--
-- THE PHOTO IS EVIDENCE, NOT A GATE
--   The captain photographing the sealed order before handing it over is real
--   work and it is not built: what exists (531) is complete_delivery_no_code, a
--   door photo taken when the customer is absent or the code fails, after the
--   delivery. So the photo is not a precondition for the debt - a rule that
--   cannot fire until an app ships is not a rule, and gating it would cost the
--   captain the platform's protection for a gap in our own app. The incident
--   carries refusal_photo_path for the coming step; nothing writes it yet, and
--   an admin reads it as support in a dispute.
--
-- THE APP SIDE (not this file)
--   captain_report_customer_refused gains p_reason_code and the 2-arg form is
--   dropped, the way 788 replaced create_order rather than leaving two
--   overloads. The existing call still works (the new argument defaults to
--   null), and the captain app needs a four-way picker before any debt can
--   arise; until then every refusal records no reason and charges nobody.
--   The camera step at handover is separate app work.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO
--   * No prepay-only flag. The owner rejected it; the debt and the block are the
--     whole enforcement, and nothing below depends on a flag.
--   * No self-serve payment for the debt. There is no new money route and no new
--     destination: an admin marks the debt settled against a transfer the
--     customer already made on the published numbers, or writes it off.
--   * No touch of 393's report_delivery_refusal. That path records a refusal
--     event and suspends, pays no compensation and creates no incident of kind
--     'customer_refused', so it creates no debt either. That divergence is real
--     and is reported, not silently patched here.
--   * No reuse of refund_requests.reason_code. It answers a different question
--     asked by a different person, and two look-alike enums is how a report
--     later reads the wrong one.
--
-- ROLLBACK: supabase/rollback/912_refusal_debt_and_reversal_rollback.sql
-- ROLLBACK AND RE-APPLY: see the 're912' block after _mwallet_post below and the
-- header of the 912 rollback file; each closes the cancelling adjust row the other leaves.

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '912 A0: the 2-arg captain_report_customer_refused is missing (849)';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '912 A0: the 3-arg captain_report_customer_refused already exists';
  END IF;
  IF to_regprocedure('public._admin_scope_allows(uuid)') IS NULL THEN
    RAISE EXCEPTION '912 A0: _admin_scope_allows is missing (361)';
  END IF;
  IF to_regprocedure('public.has_financial_permission(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '912 A0: has_financial_permission is missing (561)';
  END IF;
  IF to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '912 A0: write_audit is missing (357)';
  END IF;
  IF to_regclass('public.delivery_incidents') IS NULL THEN
    RAISE EXCEPTION '912 A0: delivery_incidents is missing';
  END IF;
  IF to_regclass('public.topup_requests') IS NULL THEN
    RAISE EXCEPTION '912 A0: topup_requests is missing';
  END IF;
  -- 849's one-row-per-order and one-row-per-ride indexes are what make the
  -- captain's payment single. If either disappears, re-think, do not patch here.
  IF to_regclass('public.driver_earnings_order_uidx') IS NULL THEN
    RAISE EXCEPTION '912 A0: driver_earnings_order_uidx is missing - the single captain payment assumes it';
  END IF;
  IF to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION '912 A0: driver_earnings_ride_uidx is missing (560) - the single captain payment assumes it';
  END IF;
  IF to_regclass('public.customer_delivery_debts') IS NOT NULL THEN
    RAISE EXCEPTION '912 A0: customer_delivery_debts already exists';
  END IF;
  -- The merchant charge rides 533's wallet, not a second one.
  IF to_regclass('public.merchant_commission_ledger') IS NULL
     OR to_regclass('public.merchant_commission_accounts') IS NULL THEN
    RAISE EXCEPTION '912 A0: the merchant commission wallet is missing (533)';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '912 A0: _mwallet_post is missing (533)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND contype = 'c'
                    AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%') THEN
    RAISE EXCEPTION '912 A0: the merchant ledger kind constraint is not where this file expects it';
  END IF;
END $a0$;

-- ─────────── the merchant's fee is a named kind on his own ledger ─────────
DO $mk912$
DECLARE
  v_con text;
BEGIN
  SELECT conname INTO v_con
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_commission_ledger'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%';
  EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', v_con);
END
$mk912$;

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
-- The clock is recomputed here from the balance minus the unreversed refusal
-- fees, so the two paths - the clock and the lock state - answer the same
-- question with the same arithmetic.
DO $w912$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '912 aborted: _mwallet_post is missing (533 not applied)';
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('unlock_buffer' in v_def) = 0 OR position('grace_started_at' in v_def) = 0
     OR position('ON CONFLICT (order_id, kind)' in v_def) = 0 THEN
    RAISE EXCEPTION '912 aborted: _mwallet_post is not 533''s body; refusing to overwrite it';
  END IF;
  IF position('refusal_delivery_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '912 aborted: _mwallet_post already accounts for refusal fees';
  END IF;
END
$w912$;

CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_eligible numeric;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 912: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so it is subtracted
  -- before the clock decides whether this shop owes anything at all.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_eligible := GREATEST(GREATEST(-v_new, 0) - COALESCE(v_refusal, 0), 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_eligible > 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- ─────────── re-applying after a rollback closes the cancellation ──────────
-- The 912 rollback cannot delete from public.merchant_commission_ledger (533 makes
-- it append-only), so for each shop it posts one 'adjust' row, reason starting
-- '912 rollback:', that cancels the net of the refusal rows. If this file is then
-- applied again the refusal rows are enforced again and those fees are owed again,
-- but the cancelling row would still sit in the balance, and the lock arithmetic
-- below, which subtracts the refusal rows, would show a debt lower than the shop
-- owes. So the cancellation is reversed here, once, by an 'adjust' row with reason
-- '912 reapply:', through the 912 _mwallet_post defined just above, so the grace
-- clock treats it by 912's rule. ORDER MATTERS: this block must stay after the 912
-- _mwallet_post above. At the top of the file _mwallet_post is still 533's body,
-- which starts the grace clock whenever a balance goes negative, so the reversing
-- post there would put a fee-only shop at -15 and start a clock for money the rule
-- says must not lock it: the defect this file fixes, brought back by the fix for a
-- different one. The sweep matches by reason prefix only: public.merchant_commission_ledger
-- has no column to carry the refusal rows' identity, so a manual 'adjust' written
-- with a reason that starts '912 rollback:' or '912 reapply:' WOULD be swept in.
-- Do not write one. On a first apply there are no such rows and this
-- does nothing. A second run finds the net already zero and posts nothing. The
-- rollback file's header points back here.
DO $re912$
DECLARE
  v_merchant uuid;
  v_net numeric;
BEGIN
  FOR v_merchant, v_net IN
    SELECT l.merchant_id, SUM(l.amount)
      FROM public.merchant_commission_ledger l
     WHERE l.kind = 'adjust'
       AND (l.reason LIKE '912 rollback:%' OR l.reason LIKE '912 reapply:%')
     GROUP BY l.merchant_id
    HAVING SUM(l.amount) <> 0
  LOOP
    PERFORM public._mwallet_post(v_merchant, 'adjust', -v_net, NULL,
      '912 reapply: the 912 rollback cancelled the refusal fees, they are enforced again', NULL);
  END LOOP;
END
$re912$;

-- ─────────── the refusal fee is not debt for the lock ─────────────────────
-- 533's function, with one line of arithmetic changed and one key added. See the
-- header: this is a judgment about proportion, not an oversight.
CREATE OR REPLACE FUNCTION public._merchant_lock_state(p_merchant uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  s public.merchant_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 912: refusal fees are a penalty for a wasted trip, not commission owed to the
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
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);
  v_end := a.grace_started_at + make_interval(hours => v_grace);
  IF s.lock_enabled IS NOT TRUE OR (a.override_until IS NOT NULL AND a.override_until > now()) THEN
    v_state := 'grace';
  ELSIF v_debt <= 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says
  ELSIF now() >= v_end OR v_debt >= v_cap THEN
    v_state := 'locked';
  ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN
    v_state := 'warning';
  ELSE
    v_state := 'grace';
  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
END;
$function$;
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
  recorded_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.platform_borne_refusal_costs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.platform_borne_refusal_costs FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.platform_borne_refusal_costs TO service_role;
COMMENT ON TABLE public.platform_borne_refusal_costs IS
  '912: the delivery fee the platform carries when a refusal is rejected. The captain keeps his fee (a guarantee, never reversed); this row is its cost.';

-- ─────────── a refusal can be marked false, not only resolved ─────────────
-- The table only ever held 'open' and 'resolved', so this cannot fail on real
-- rows; the pre-check names the values instead of a bare constraint error if
-- some other lane has already widened it differently.
DO $c912$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT status, ',') INTO v_bad
    FROM public.delivery_incidents
   WHERE status NOT IN ('open', 'resolved', 'rejected');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '912 aborted: delivery_incidents.status has unexpected values: %', v_bad;
  END IF;
END
$c912$;

ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_status_check;
ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_status_check
  CHECK (status = ANY (ARRAY['open'::text, 'resolved'::text, 'rejected'::text]));

-- ─────────── the reason at the door, and the evidence beside it ───────────
-- Constrained, because a free-text reason cannot decide money. Nullable,
-- because a refusal recorded before the app asks for a reason must still be
-- recordable - and it then owes nothing.
ALTER TABLE public.delivery_incidents
  ADD COLUMN IF NOT EXISTS refusal_reason_code text,
  ADD COLUMN IF NOT EXISTS refusal_photo_path text,
  ADD COLUMN IF NOT EXISTS merchant_disputed_at timestamptz,
  ADD COLUMN IF NOT EXISTS merchant_dispute_note text;

ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_refusal_reason_check;
ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_refusal_reason_check
  CHECK (refusal_reason_code IS NULL
         OR refusal_reason_code = ANY (ARRAY['short'::text, 'wrong'::text,
                                             'damaged'::text, 'not_wanted'::text]));

-- ─────────── three named permissions, so this is not "any admin" ──────────
ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
  CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
    'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund',
    'reverse_captain_compensation','settle_customer_debt','write_off_customer_debt']));

-- ─────────── the captain says why, in the same call that closes it ────────
-- 849's body, unchanged except that it now records the reason. Replaced rather
-- than overloaded: two signatures would let PostgREST pick the one without the
-- reason, which is the silent path to a debt that never appears.
DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text);

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL,
  p_reason_code text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_paid boolean := false;
  v_merchant_fault boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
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
  -- A reason that is not one of the four is refused outright: it would decide
  -- money, and 'other' is not a decision anyone can price.
  IF v_reason_code IS NOT NULL
     AND v_reason_code NOT IN ('short', 'wrong', 'damaged', 'not_wanted') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON',
                              'allowed', jsonb_build_array('short', 'wrong', 'damaged', 'not_wanted'));
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  -- It also does not rewrite the reason: the report is what it was.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  -- The customer pays nothing when the fault is the merchant's, so on a paid
  -- order the fee comes back with the goods. The merchant bears it instead (the
  -- capture trigger posts the charge). On 'not_wanted' the fee stays behind, as
  -- it did in 849.
  v_merchant_fault := v_reason_code IN ('short', 'wrong', 'damaged');
  IF v_merchant_fault THEN
    v_refund := greatest(coalesce(v_order.total_amount, 0), 0);
  ELSE
    v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  END IF;
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status,
     refusal_reason_code)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open',
          v_reason_code)
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  IF v_paid AND v_refund > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || case when v_merchant_fault
                               then ' refused (merchant fault: ' || v_reason_code || ')'
                               else ' not taken (delivery fee ' || v_fee::text || ' kept)' end,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    UPDATE public.orders
       SET payment_status = 'refunded', updated_at = now()
     WHERE id = p_order_id;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  -- Unconditional on the reason: the fee pays for the trip he made.
  IF v_fee > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'refusal_reason_code', v_reason_code,
    'fee_collected', v_paid,
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid and not v_merchant_fault then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text, text) TO authenticated;

-- ─────────────────────── the debt on the customer ─────────────────────────
-- One row per order: the refusal happened once, so the fee is owed once. The
-- status is the whole lifecycle: open (blocking), settled (an admin saw the
-- transfer), written_off (an admin forgave it), void (the refusal was rejected,
-- so there was never a debt).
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
DECLARE
  v_fee numeric;
  v_reason text;
  v_debt uuid;
  v_balance numeric;
  v_owner uuid;
  v_reason_ar text;
BEGIN
  IF NEW.status <> 'cancelled' OR NEW.cancelled_by IS DISTINCT FROM 'customer' THEN
    RETURN NULL;
  END IF;
  IF OLD.status = 'cancelled' THEN
    RETURN NULL;
  END IF;
  IF NEW.user_id IS NULL THEN
    RETURN NULL;
  END IF;
  -- Only a door refusal recorded through the incident flow counts. A customer's
  -- own cancellation sets the same cancelled_by and owes nothing.
  SELECT i.refusal_reason_code INTO v_reason
    FROM public.delivery_incidents i
   WHERE i.order_id = NEW.id AND i.kind = 'customer_refused'
   ORDER BY i.created_at
   LIMIT 1;
  IF v_reason IS NULL THEN
    -- No incident, or an incident with no reason. Either way the customer's
    -- word stands and nothing is owed.
    RETURN NULL;
  END IF;

  v_fee := greatest(coalesce(NEW.delivery_fee, 0), 0);

  IF v_reason IN ('short', 'wrong', 'damaged') THEN
    -- The merchant's fault: the customer owes nothing (his refund included the
    -- fee) and the merchant bears the wasted trip, as a named charge on the
    -- wallet ledger he already has. 533's _mwallet_post is the only writer of
    -- that balance, and (order_id, kind) makes this once per order.
    IF NEW.merchant_id IS NOT NULL AND v_fee > 0 THEN
      v_balance := public._mwallet_post(
        NEW.merchant_id, 'refusal_delivery_fee', -v_fee, NEW.id,
        'delivery fee for a refused delivery (' || v_reason || ')', NULL);
      IF v_balance IS NOT NULL THEN
        v_reason_ar := CASE v_reason WHEN 'short' THEN 'ناقص'
                                     WHEN 'wrong' THEN 'غلط'
                                     ELSE 'تالف' END;
        SELECT m.owner_user_id INTO v_owner
          FROM public.merchants m WHERE m.id = NEW.merchant_id;
        IF v_owner IS NOT NULL THEN
          -- Named, with the order, the reason and the amount: never a dip he has
          -- to guess at, and it says where the appeal lives.
          INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
          VALUES (v_owner, 'خصم رسوم توصيل',
                  format('الطلب رقم %s اترفض استلامه لأن الطلب %s، واتخصم من محفظتك رسوم التوصيل %s جنيه. لو الطلب كان سليم، اعترض على الخصم من محفظتك وهنراجعه.',
                         left(NEW.id::text, 8), v_reason_ar, v_fee),
                  'merchant',
                  jsonb_build_object('event', 'refusal_fee_charged',
                                     'order_id', NEW.id, 'amount', v_fee,
                                     'refusal_reason_code', v_reason),
                  true);
        END IF;
      END IF;
    END IF;
    RETURN NULL;
  END IF;

  IF v_reason <> 'not_wanted' THEN
    RETURN NULL;
  END IF;
  -- When the order was paid, 849 keeps the fee and refunds the goods only: the
  -- fee was collected, so there is nothing owed. A debt exists only where
  -- nobody paid the fee at all.
  IF NEW.payment_status IN ('paid', 'refunded') THEN
    RETURN NULL;
  END IF;
  IF v_fee <= 0 THEN
    RETURN NULL;
  END IF;
  -- The customer may have paid the shop directly, in a transfer the shop
  -- confirmed. Then the fee was collected and a debt would charge him twice for
  -- one delivery.
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              WHERE d.order_id = NEW.id
                AND d.state IN ('paid_marked', 'confirmed')) THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.customer_delivery_debts (user_id, order_id, amount)
  VALUES (NEW.user_id, NEW.id, v_fee)
  ON CONFLICT (order_id) DO NOTHING
  RETURNING id INTO v_debt;

  IF v_debt IS NOT NULL THEN
    -- The sentence the customer reads at the moment it applies. No score, no
    -- warning ladder: he owes the fee, and here is what it stops.
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (NEW.user_id,
            'رسوم توصيل مستحقة',
            format('الطلب رقم %s اترفض استلامه، ورسوم التوصيل %s جنيه لسه متدفعتش. المبلغ ده بقى مستحق عليك، ولحد ما يتسدد أو حد من الدعم يشيله مش هتقدر تعمل طلب جديد.',
                   left(NEW.id::text, 8), v_fee),
            'account',
            jsonb_build_object('event', 'delivery_debt_created',
                               'order_id', NEW.id, 'debt_id', v_debt, 'amount', v_fee),
            true);
  END IF;
  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS trg_capture_customer_refusal_debt ON public.orders;
CREATE TRIGGER trg_capture_customer_refusal_debt
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status = 'cancelled')
  EXECUTE FUNCTION public._capture_customer_refusal_debt();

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
  RAISE EXCEPTION 'ORDER_BLOCKED_DELIVERY_DEBT: عندك رسوم توصيل مستحقة بقيمة % جنيه على % طلب. لازم تسددها الأول قبل ما تعمل طلب جديد (أقدم طلب: %).',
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
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('order_id', d.order_id,
                                               'amount', d.amount,
                                               'created_at', d.created_at)
                            ORDER BY d.created_at), '[]'::jsonb),
         coalesce(sum(d.amount), 0), count(*)
    INTO v_debts, v_total, v_count
    FROM public.customer_delivery_debts d
   WHERE d.user_id = v_uid AND d.status = 'open';
  RETURN jsonb_build_object(
    'ok', true,
    'blocked', v_count > 0,
    'count', v_count,
    'amount_due', v_total,
    'debts', v_debts,
    'message_ar', CASE WHEN v_count > 0
      THEN format('عندك رسوم توصيل مستحقة بقيمة %s جنيه على %s طلب. لازم تسددها الأول قبل ما تعمل طلب جديد.', v_total, v_count)
      ELSE NULL END);
END;
$function$;

-- ─────────── an admin settles the debt against a transfer he saw ──────────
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
  IF p_topup_request_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.topup_requests t WHERE t.id = p_topup_request_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOPUP_REQUEST_NOT_FOUND');
  END IF;

  UPDATE public.customer_delivery_debts
     SET status = 'settled',
         settled_at = now(),
         settled_by = v_uid,
         settle_reference = nullif(btrim(coalesce(p_reference, '')), ''),
         settle_note = nullif(btrim(coalesce(p_note, '')), ''),
         settled_topup_request_id = p_topup_request_id
   WHERE id = p_debt_id;

  PERFORM public.write_audit('CUSTOMER_DEBT_SETTLED', 'customer_delivery_debts', p_debt_id::text,
    jsonb_build_object('order_id', v_debt.order_id, 'user_id', v_debt.user_id,
                       'amount', v_debt.amount, 'reference', p_reference,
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
  IF v_inc.status <> 'open' THEN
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
    INSERT INTO public.platform_borne_refusal_costs
      (order_id, incident_id, driver_id, amount, currency, refusal_reason_code, reason, recorded_by)
    VALUES (v_inc.order_id, p_incident_id, v_comp.driver_id, v_comp.amount, v_comp.currency,
            v_inc.refusal_reason_code, v_reason, v_uid)
    ON CONFLICT (order_id) DO NOTHING;
    v_platform_borne := true;
  END IF;

  UPDATE public.delivery_incidents
     SET status = 'rejected',
         resolution = 'rejected',
         note = left(coalesce(note, '') || ' | مرفوض: ' || v_reason, 1000),
         resolved_by = v_uid,
         resolved_at = now()
   WHERE id = p_incident_id;

  INSERT INTO public.trip_events (ride_id, event_type, actor)
  VALUES (v_inc.ride_id, 'incident_rejected', 'support');

  -- The debt only existed because the refusal was believed. If it was not
  -- believed, the customer owes nothing for it.
  UPDATE public.customer_delivery_debts d
     SET status = 'void',
         voided_at = now(),
         voided_by = v_uid,
         void_reason = 'the refusal report was rejected: ' || v_reason
   WHERE d.order_id = v_inc.order_id AND d.status = 'open';
  GET DIAGNOSTICS v_debt_voided = ROW_COUNT;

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
  SELECT o.merchant_id INTO v_merchant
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

  PERFORM public.write_audit('REFUSAL_REJECTED', 'delivery_incidents', p_incident_id::text,
    jsonb_build_object('order_id', v_inc.order_id, 'reason', v_reason,
                       'refusal_reason_code', v_inc.refusal_reason_code,
                       'platform_borne', v_platform_borne,
                       'platform_borne_amount', CASE WHEN v_platform_borne THEN v_comp.amount ELSE 0 END,
                       'debt_voided', v_debt_voided > 0,
                       'merchant_reversed', v_merchant_reversed,
                       'merchant_reversed_amount',
                         CASE WHEN v_merchant_reversed THEN -v_merchant_charge ELSE 0 END,
                       'fee_debt_created', false));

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

  RETURN jsonb_build_object('ok', true, 'code', 'OK');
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

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $post$
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '912 postcheck: the 2-arg report survived the drop';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '912 postcheck: the 3-arg report was not created';
  END IF;
  IF position('refusal_reason_code' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: the report does not record the reason';
  END IF;
  IF has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '912 postcheck: anon can report a refusal';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '912 postcheck: authenticated cannot report a refusal';
  END IF;
  IF to_regprocedure('public.get_my_order_block()') IS NULL
     OR to_regprocedure('public.admin_settle_customer_debt(uuid,text,text,uuid)') IS NULL
     OR to_regprocedure('public.admin_write_off_customer_debt(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_reject_customer_refusal(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '912 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.get_my_order_block()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_settle_customer_debt(uuid,text,text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_write_off_customer_debt(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_reject_customer_refusal(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '912 postcheck: anon can execute a debt or reversal function';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.get_my_order_block()', 'EXECUTE') THEN
    RAISE EXCEPTION '912 postcheck: authenticated cannot execute get_my_order_block';
  END IF;
  IF has_table_privilege('authenticated', 'public.customer_delivery_debts', 'SELECT')
     OR has_table_privilege('anon', 'public.customer_delivery_debts', 'SELECT') THEN
    RAISE EXCEPTION '912 postcheck: a client can read customer_delivery_debts directly';
  END IF;
  IF to_regclass('public.platform_borne_refusal_costs') IS NULL THEN
    RAISE EXCEPTION '912 postcheck: the platform-borne cost line is missing';
  END IF;
  IF has_table_privilege('authenticated', 'public.platform_borne_refusal_costs', 'SELECT') THEN
    RAISE EXCEPTION '912 postcheck: a client can read the platform cost table directly';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.delivery_incidents'::regclass
                    AND conname = 'delivery_incidents_status_check'
                    AND pg_get_constraintdef(oid) LIKE '%rejected%') THEN
    RAISE EXCEPTION '912 postcheck: delivery_incidents cannot be marked rejected';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.delivery_incidents'::regclass
                    AND conname = 'delivery_incidents_refusal_reason_check'
                    AND pg_get_constraintdef(oid) LIKE '%not_wanted%') THEN
    RAISE EXCEPTION '912 postcheck: the refusal reason is not constrained';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.financial_permissions'::regclass
                    AND conname = 'financial_permissions_permission_check'
                    AND pg_get_constraintdef(oid) LIKE '%reverse_captain_compensation%') THEN
    RAISE EXCEPTION '912 postcheck: the named permissions are not grantable';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_capture_customer_refusal_debt'
                    AND tgrelid = 'public.orders'::regclass) THEN
    RAISE EXCEPTION '912 postcheck: the debt capture trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_orders_refuse_while_indebted'
                    AND tgrelid = 'public.orders'::regclass) THEN
    RAISE EXCEPTION '912 postcheck: the order block trigger is missing';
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
    RAISE EXCEPTION '912 postcheck: the rejection path writes to the captain''s earnings';
  END IF;
  IF position('platform_borne_refusal_costs' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: the rejection path does not record the platform-borne cost';
  END IF;
  IF position('not_wanted' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._capture_customer_refusal_debt()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: the debt no longer depends on the reason';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._capture_customer_refusal_debt()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: a merchant-fault refusal charges the merchant nothing';
  END IF;
  IF position('refusal_delivery_fee_reversal' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_reject_customer_refusal(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: rejecting a refusal does not reverse the merchant charge';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: the refusal fee is back in the lock debt';
  END IF;
  IF to_regprocedure('public.merchant_refusal_charges(integer)') IS NULL
     OR to_regprocedure('public.merchant_dispute_refusal_fee(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '912 postcheck: the merchant appeal surface is missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_dispute_refusal_fee(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_refusal_charges(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '912 postcheck: anon can reach the merchant appeal surface';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'merchant_disputed_at') THEN
    RAISE EXCEPTION '912 postcheck: the dispute marker is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND conname = 'merchant_commission_ledger_kind_check'
                    AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%') THEN
    RAISE EXCEPTION '912 postcheck: the merchant ledger cannot record the charge';
  END IF;
  IF position('ORDER_BLOCKED_DELIVERY_DEBT' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._orders_refuse_while_indebted()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '912 postcheck: the block no longer carries its code';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '912 postcheck: a 471 pin drifted (this file changes no policy): %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
  RAISE NOTICE '912 postcheck: only a not_wanted refusal owes the fee, an open debt blocks the next order, a rejected refusal never touches the captain, voids the debt and records the platform cost';
END $post$;


-- ─────────── postcheck: the clock, the transfer check, the rejected fee ───
DO $post912b$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('v_eligible' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the grace clock does not exclude refusal fees');
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the grace clock does not read the refusal fee rows');
  END IF;
  IF position('order_direct_payments' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._capture_customer_refusal_debt()'::regprocedure)) = 0 THEN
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
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '912 postcheck (b): %', array_to_string(v_bad, '; ');
  END IF;
END
$post912b$;
