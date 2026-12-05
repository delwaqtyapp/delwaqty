-- 793: a refund has to name who bears it, and it adjusts that party.
--
-- Found by the simulation lab on prod's own bodies. admin_review_refund (601)
-- credits the customer's wallet and sets orders.payment_status='refunded' and
-- touches nothing else: no driver_earnings reversal, no driver_obligations
-- change, no merchant_ledger entry, no effect on a pending withdrawal. So after
-- an approved refund of a delivered cash order the customer is made whole with
-- platform money, the captain keeps the cash he collected and can still
-- withdraw the fare, and the platform pays twice with the loss invisible.
--
-- The rule applied here: a refund names who bears it, and it adjusts that party,
-- never nobody. The owner's own words set the split - quality complaints are on
-- the merchant and not on the captain, and disputes go to the admin for a
-- decision - so the bearer is the reviewing admin's call:
--
--   merchant - a quality or wrong-item refund. Reverse the merchant's credit for
--              the order in merchant_ledger; the captain's earning is untouched.
--   captain  - the order was not delivered, or he damaged it. Reverse his trip
--              earning for the order, and on a cash order turn the reversed
--              amount into an obligation he owes, so the money in his hand and
--              what he must remit still agree.
--   platform - a platform failure such as a coupon or a system error. No
--              reversal anywhere; the loss is recorded so it is visible instead
--              of invisible.
--
-- A refund with no bearer is refused, and the table itself refuses an approved
-- refund with no bearer (NOT VALID, so refunds approved before this migration
-- keep their history instead of blocking the constraint).
--
-- The captain's reversed amount is the fare share he kept, not the whole cash he
-- collected: the goods part is already an open obligation on the order, so
-- obliging all 105 would make him owe it twice. With 13.95 reversed and 13.95
-- owed, he holds 105 and owes 90 + 1.05 + 13.95 = 105, and the books close.
--
-- Part C closes the payout side of the same hole. 423 holds the money at request
-- time (a negative driver_earnings row), so a request that was valid when it was
-- made stops being valid the moment something eats into the ledger afterwards,
-- and a captain-borne refund is exactly that. A trigger on withdrawal_requests
-- re-reads the balance on both transitions that move money: pending -> approved
-- (the human decision; the request stays pending and the refusal is the reason
-- the admin sees) and approved -> paid (the last gate before the transfer
-- leaves).
--
-- Part D stops a new cash earning from sitting outside the cash filter at all: a
-- trip row must carry an order_id or a ride_id. NOT VALID, because two rows on
-- prod predate the rule - 05aa469d-92c3-4867-9660-bdae2d6aeaee and
-- 95ff7d43-7811-44db-b494-9bcdaa2c7d0d, both 13.95 trip rows with neither link,
-- which the ledger cannot classify as cash or as platform money. New rows are
-- checked; the two legacy rows keep their history instead of being deleted.
--
-- RELEASE COUPLING, read before deploying: dropping the 4-argument
-- admin_review_refund means the admin app must ship passing a bearer in the same
-- release as this migration. Deploy the migration alone and every refund in the
-- dashboard is refused with BEARER_REQUIRED.
--
-- Rerunnable. No top-level BEGIN/COMMIT.

-- ═══ Part B: a refund names who bears it ════════════════════════════════════

-- Which party a refund landed on. One row per approved refund, so a retry can
-- never make the same refund be borne twice.
CREATE TABLE IF NOT EXISTS public.refund_bearer_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  refund_request_id uuid NOT NULL REFERENCES public.refund_requests(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  bearer text NOT NULL CHECK (bearer IN ('merchant', 'captain', 'platform')),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL DEFAULT 'EGP',
  ledger_ref text NOT NULL,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS refund_bearer_adjustments_one_per_request
  ON public.refund_bearer_adjustments (refund_request_id);
CREATE INDEX IF NOT EXISTS refund_bearer_adjustments_order_idx
  ON public.refund_bearer_adjustments (order_id, bearer);

ALTER TABLE public.refund_bearer_adjustments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.refund_bearer_adjustments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.refund_bearer_adjustments TO authenticated;
DROP POLICY IF EXISTS refund_bearer_adjustments_select ON public.refund_bearer_adjustments;
CREATE POLICY refund_bearer_adjustments_select ON public.refund_bearer_adjustments
  FOR SELECT TO authenticated
  USING (public.has_financial_permission(auth.uid(), 'review_refund'));

-- The bearer is decided by the admin who reviews the refund, and it is stored
-- on the request so the decision is readable afterwards.
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS bearer text;
ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_bearer_check;
ALTER TABLE public.refund_requests ADD CONSTRAINT refund_requests_bearer_check
  CHECK (bearer IS NULL OR bearer IN ('merchant', 'captain', 'platform'));

-- The guard that stops the hole coming back: no approved refund without a
-- bearer. NOT VALID on purpose: refunds approved before this migration carry no
-- bearer, and inventing one for them would be a lie about who paid. New and
-- updated rows are checked.
ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_approved_needs_bearer;
ALTER TABLE public.refund_requests ADD CONSTRAINT refund_requests_approved_needs_bearer
  CHECK (status <> 'approved' OR bearer IS NOT NULL) NOT VALID;

-- The captain's cash-refund obligation is a new kind. 'reversal' already
-- exists but means the opposite direction (money coming back to him), so this
-- gets its own kind and its own rows in the owner's obligation list.
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_kind_check;
ALTER TABLE public.driver_obligations ADD CONSTRAINT driver_obligations_kind_check
  CHECK (kind = ANY (ARRAY['goods'::text, 'commission'::text, 'reversal'::text, 'cash_refund'::text]));

-- The 4-argument body is replaced, not overloaded: a 4-argument call now reaches
-- the 5-argument body through its default and is refused for having no bearer.
DROP FUNCTION IF EXISTS public.admin_review_refund(uuid, boolean, text, numeric);

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL,
  p_amount numeric DEFAULT NULL, p_bearer text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
  v_bearer text;
  v_cash boolean;
  v_left numeric;
  v_taken numeric;
  v_due_hours integer;
  v_ledger_ref text;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST'); END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.user_id = v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;

  -- 793: no refund without a named bearer. The refund is not recorded at all,
  -- so nothing is credited and the request stays pending for a real decision.
  --
  -- Asked after the refundability check on purpose: an order that cannot be
  -- refunded answers NOT_REFUNDABLE rather than BEARER_REQUIRED, so an admin
  -- is never sent back for a decision that would change nothing. Nothing is
  -- recorded either way.
  v_bearer := lower(btrim(COALESCE(p_bearer, '')));
  IF v_bearer IS NULL OR v_bearer NOT IN ('merchant', 'captain', 'platform') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BEARER_REQUIRED',
                              'allowed', jsonb_build_array('merchant', 'captain', 'platform'));
  END IF;
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_bearer_adjustments WHERE refund_request_id = p_request_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_ADJUSTED');
  END IF;
  v_cash := lower(coalesce(v_order.payment_method, '')) = 'cash';

  -- The bearer is adjusted before the customer is credited, so a failure here
  -- credits nothing and leaves the request pending.
  IF v_bearer = 'merchant' THEN
    IF v_order.merchant_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT_TO_BEAR');
    END IF;
    SELECT COALESCE(SUM(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
      INTO v_left
      FROM public.merchant_ledger l
     WHERE l.merchant_id = v_order.merchant_id AND l.order_id = v_order.id;
    IF v_left <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_LEFT_TO_REVERSE');
    END IF;
    v_taken := LEAST(v_amount, v_left);
    INSERT INTO public.merchant_ledger
      (merchant_id, order_id, entry_type, amount, currency, description, created_by)
    VALUES (v_order.merchant_id, v_order.id, 'reversal', v_taken, 'EGP',
            'Refund ' || p_request_id::text || ' borne by the merchant', v_uid);
    v_ledger_ref := 'merchant_ledger:reversal';

  ELSIF v_bearer = 'captain' THEN
    IF v_order.driver_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN_TO_BEAR');
    END IF;
    -- What is left of his earning on this order after earlier refunds.
    SELECT COALESCE(SUM(e.amount), 0) INTO v_left
      FROM public.driver_earnings e
     WHERE e.order_id = v_order.id AND e.type = 'trip';
    v_left := v_left - COALESCE((
      SELECT SUM(a.amount) FROM public.refund_bearer_adjustments a
       WHERE a.order_id = v_order.id AND a.bearer = 'captain'), 0);
    IF v_left <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_LEFT_TO_REVERSE');
    END IF;
    v_taken := LEAST(v_amount, v_left);
    -- order_id stays NULL: driver_earnings carries one row per order.
    INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, description)
    VALUES (v_order.driver_id, NULL, 'adjustment', -v_taken,
            'Refund ' || p_request_id::text || ' borne by the captain, order ' || v_order.id::text);
    UPDATE public.drivers
       SET earnings_balance = (SELECT COALESCE(SUM(amount), 0)
                                 FROM public.driver_earnings
                                WHERE driver_id = v_order.driver_id)
     WHERE id = v_order.driver_id;
    -- On a cash order he is holding that money, so the same amount becomes
    -- something he owes. Reversing the earning alone would leave the cash in
    -- his hand and out of the remittance.
    IF v_cash THEN
      SELECT settlement_remittance_due_hours INTO v_due_hours FROM public._settlement_settings();
      v_due_hours := COALESCE(v_due_hours, 24);
      INSERT INTO public.driver_obligations
        (driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
      VALUES (v_order.driver_id, NULL, v_order.id, v_order.merchant_id, 'cash_refund',
              v_taken, 'EGP', 'platform', now() + make_interval(hours => v_due_hours))
      ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL
      DO UPDATE SET amount = public.driver_obligations.amount + EXCLUDED.amount;
    END IF;
    v_ledger_ref := 'driver_earnings:adjustment';

  ELSE
    -- platform: no reversal anywhere. The row below is the loss record, and it
    -- is the only place a platform-borne refund is visible.
    v_taken := v_amount;
    v_ledger_ref := 'platform_loss';
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  INSERT INTO public.refund_bearer_adjustments
    (refund_request_id, order_id, bearer, amount, currency, ledger_ref, created_by)
  VALUES (p_request_id, v_order.id, v_bearer, v_taken, 'EGP', v_ledger_ref, v_uid);

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         bearer = v_bearer, reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  IF v_amount = v_order.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = v_order.id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_amount, 'requested', v_req.amount,
                       'bearer', v_bearer, 'borne_amount', v_taken, 'ledger', v_ledger_ref));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || v_amount::text || ' ج.م إلى محفظتك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'amount', v_amount, 'bearer', v_bearer, 'borne_amount', v_taken,
                            'new_balance', v_credit -> 'new_balance');
END $$;

REVOKE ALL ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric, text) TO authenticated;

-- ═══ Part C: a payout cannot outrun the balance it was approved against ═══

CREATE OR REPLACE FUNCTION public._793_withdrawal_balance_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_balance numeric;
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;
  IF NEW.status NOT IN ('approved', 'paid') THEN
    RETURN NEW;
  END IF;
  -- 749's rule (cash a captain already holds is not withdrawable) is the right
  -- balance once it is in the tree; until then the ledger sum is the only one
  -- available. Either way the question is the same: is the money this request
  -- set aside still there? Dynamic on purpose: a direct reference would make
  -- this migration refuse to apply before 749.
  IF to_regprocedure('public._driver_withdrawable_balance(uuid)') IS NOT NULL THEN
    EXECUTE 'SELECT public._driver_withdrawable_balance($1)' INTO v_balance USING NEW.driver_id;
  ELSE
    SELECT COALESCE(SUM(amount), 0) INTO v_balance
      FROM public.driver_earnings WHERE driver_id = NEW.driver_id;
  END IF;
  IF v_balance < 0 THEN
    -- The number the admin needs is what the captain could withdraw right now
    -- (his balance plus the hold this request already took), next to what the
    -- request asks for. The dashboard renders both into one sentence.
    RAISE EXCEPTION 'WITHDRAWAL_BALANCE_SHORTFALL: withdrawal request % for % cannot become %: available now %',
      NEW.id, NEW.amount, NEW.status, round(v_balance + NEW.amount, 2)
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._793_withdrawal_balance_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_793_withdrawal_balance_guard ON public.withdrawal_requests;
CREATE TRIGGER trg_793_withdrawal_balance_guard
  BEFORE UPDATE OF status ON public.withdrawal_requests
  FOR EACH ROW EXECUTE FUNCTION public._793_withdrawal_balance_guard();

-- ═══ Part D: a trip earning must say where it came from ═════════════════════
-- Without a link the cash filter cannot see the row, so a cash fare could sit
-- outside it and stay withdrawable. The two legacy prod rows named in the header
-- are why this is NOT VALID: they keep their history, nothing new slips in.
ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_trip_has_source;
ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_trip_has_source
  CHECK (type <> 'trip' OR order_id IS NOT NULL OR ride_id IS NOT NULL) NOT VALID;

-- Postchecks: the migration leaves the money surface in the intended state, or
-- the whole apply rolls back.
DO $zz$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_review_refund(uuid,boolean,text,numeric,text)'::regprocedure);
  IF position('BEARER_REQUIRED' IN v_def) = 0 THEN
    RAISE EXCEPTION '793 postcheck: admin_review_refund does not require a bearer';
  END IF;
  IF to_regprocedure('public.admin_review_refund(uuid,boolean,text,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '793 postcheck: the 4-argument admin_review_refund still exists';
  END IF;
  IF position('cash_refund' IN (SELECT pg_get_constraintdef(oid) FROM pg_constraint
                                 WHERE conname = 'driver_obligations_kind_check')) = 0 THEN
    RAISE EXCEPTION '793 postcheck: driver_obligations does not accept cash_refund';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_793_withdrawal_balance_guard'
                  AND tgrelid = 'public.withdrawal_requests'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '793 postcheck: the withdrawal balance guard is not on withdrawal_requests';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_earnings_trip_has_source'
                  AND conrelid = 'public.driver_earnings'::regclass) THEN
    RAISE EXCEPTION '793 postcheck: driver_earnings has no trip-source check';
  END IF;
END $zz$;
