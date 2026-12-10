-- Rollback for 1344: the refusal reason, the customer debt, the order block, the
-- merchant charge, the reversal and the grace-clock change all come out.
--
-- This is the rollback of the re-cut of 1159 (number 1344, allocated by the keeper
-- on 2026-12-10 at 17:45 EET); the content came from sha a5c8d4037, the head of the
-- closed PR #828, and every pre-image it restores was re-derived at master
-- df6c4a83c. The pair 1275/1163 is dropped, not re-cut: it quotes the 2026-12-06
-- 07:18 proposal and omits the 07:19 acceptance ("تمام نفذ الصح") and the 07:27
-- instruction ("فل الفل قول لزيزو بقا").
--
-- THREE THINGS THIS FILE DELIBERATELY DOES, because the first version did not
-- and a review found all three.
--
-- 1. IT CANCELS THE REFUSAL CHARGE IN THE MONEY, NOT ONLY IN THE RULE.
--    Leaving the charge in the balance would leave it negative for fees that no
--    longer mean anything, and the restored 533 lock state, which knows nothing
--    about them, would lock a shop over a charge nobody can dispute any more.
--    The wallet ledger is append-only (533), so the rows are not deleted. Each
--    affected merchant gets one 'adjust' row that cancels the net of the refusal
--    rows, posted through the restored pre-1344 _mwallet_post, which recomputes the
--    grace clock from the new balance. The first version of this file deleted
--    the rows; the append-only trigger would have stopped it at the first one.
--
--    ORDER: the DO block that posts the cancelling rows runs AFTER this file has
--    restored 533's bodies of _mwallet_post and _merchant_lock_state (both are
--    restored above it), so the post lands on 533's version, not 1344's.
--    IDEMPOTENT: the amount still to cancel is the net of the refusal rows in
--    public.merchant_commission_ledger plus the cancelling rows an earlier run
--    already posted (kind 'adjust', reason starting '1344 rollback:'). A second run
--    finds zero and posts nothing.
--    RE-APPLY: the 1344 migration reverses these cancelling rows itself (its 're912'
--    block, reason '1344 reapply:'), so a rollback followed by a re-apply leaves the
--    ledger arithmetic as it was before the rollback.
--    CONSEQUENCE THAT OUTLIVES THE ROLLBACK: after it runs, the kind check on
--    public.merchant_commission_ledger still accepts the refusal kinds that have
--    rows, which nothing can create any more, and re-applying 1344 does not narrow
--    it. Rows cannot be deleted, so the check cannot be narrowed below what is stored.
--
-- 2. IT DOES NOT REFUSE TO RUN BECAUSE A CUSTOMER OWES MONEY.
--    customer_delivery_debts rows are real facts: a customer who owes the
--    platform the delivery fee. Dropping the table would destroy them, and
--    raising an error would make a rollback impossible on a live system, which
--    is the worst of both. The table and its rows stay; the triggers, the block
--    and the admin functions go, so the debt stops being enforced until 1344 is
--    re-applied. The NOTICE at the end says so out loud.
--
-- 3. IT RESTORES 849'S TWO-ARGUMENT CAPTAIN RPC.
--    Leaving the three-argument body in place blocked a straightforward
--    reapply, because 1344's own drop of the two-argument function had nothing to
--    drop the second time. 849's body is restored here byte for byte and the
--    three-argument one is dropped, so the pair is a true inverse.
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

-- 4. IT REFUSES TO RUN WHILE 1345 IS STILL INSTALLED.
--    1344's block is what makes a debt mean something, but 1345's
--    pay_my_delivery_debt is what COLLECTS it. Rolling 1344 back with 1345 live
--    would leave a customer able to pay a fee that no longer blocks anything and
--    that nobody is reconciling, so the collector goes first and this file stops
--    if it is still there. The debt table is deliberately left in place (the
--    notice at the end counts the open rows); that is why the order matters.
DO $rb970$
BEGIN
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1344 rollback: pay_my_delivery_debt (1345) still exists. Roll 1345 back first, then 1344; a live collector on a removed block debits customers for a fee nobody is tracking.';
  END IF;
END
$rb970$;


DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;
DROP TRIGGER IF EXISTS trg_capture_customer_refusal_debt ON public.orders;
DROP TRIGGER IF EXISTS trg_void_debt_on_direct_confirm ON public.order_direct_payments;
-- the same function, armed on the INSERT path as well; without this the
-- function below is still referenced and the drop fails
DROP TRIGGER IF EXISTS trg_void_debt_on_direct_confirm_insert ON public.order_direct_payments;
DROP FUNCTION IF EXISTS public._void_debt_on_direct_confirm();
DROP FUNCTION IF EXISTS public._refusal_fee_at_door(uuid, uuid);
DROP FUNCTION IF EXISTS public.admin_release_held_refusal_fee(uuid);

DROP FUNCTION IF EXISTS public.get_my_order_block();
DROP FUNCTION IF EXISTS public.admin_settle_customer_debt(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public.admin_write_off_customer_debt(uuid, text);
DROP FUNCTION IF EXISTS public.admin_reject_customer_refusal(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_refusal_charges(integer);
DROP FUNCTION IF EXISTS public.merchant_dispute_refusal_fee(uuid, text);
DROP FUNCTION IF EXISTS public.admin_list_disputed_refusal_fees(integer);
DROP FUNCTION IF EXISTS public._orders_refuse_while_indebted();
DROP FUNCTION IF EXISTS public._capture_customer_refusal_debt();

-- 849's function, back as it was.
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL)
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
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_paid boolean := false;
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
  v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open')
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
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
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
    'fee_collected', v_paid,
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;

$function$;
REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text) TO authenticated;
DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, text);

-- _mwallet_post back as it was before 1344, without deciding for the database which
-- of the two pre-1344 bodies it holds. 533 wrote the body, 749 patched it to snapshot
-- the grace, and 1320_money_funnels_reject_nan spliced a non-finite-amount guard into
-- it; 1320 sits above production's 1290, so at the moment 1344 is applied the body is
-- either the 749 text (10b0362e, 1791 bytes) or the 749+1320 text (896f0e21, 2560
-- bytes). Writing one fixed text here would delete 1320's guard on every database that
-- has it, and rolling back this file is not rolling back 1320. So this block reverts
-- 1344's own delta from the live body - the DECLARE reformat, the refusal SELECT and
-- v_cbal - and nothing else. The result must hash to one of the two known pre-images
-- or the block aborts having changed nothing. Both branches are proven offline: the
-- c011b1c9 body reverts to 896f0e21 at 2560 bytes, and the body this file carried
-- before 1320's guard was ported into it (32497c2f) reverts to 10b0362e at 1791.
DO $rb_mw$
DECLARE
  v_def text; v_out text; v_md5 text;
  v_decl_old constant text := $q$DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$q$;
  v_decl_new constant text := $q$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$q$;
  v_ref_old constant text := $q$  -- 1344: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- It starts when that is negative and ends when it reaches the unlock buffer,
  -- so a shop at -15 raw after a 15 fee, 10 commission and its reversal is clear.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
$q$;
BEGIN
  SELECT prosrc INTO v_def FROM pg_proc
   WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1344 rollback: public._mwallet_post is missing; 533 must be present';
  END IF;
  v_md5 := md5(v_def);
  IF v_md5 IN ('10b0362e3b21f2fbb7da423532599b4f', '896f0e21cc62314a4926da489d1f2915') THEN
    RAISE NOTICE '1344 rollback: public._mwallet_post is already a pre-1344 body (md5 %)', v_md5;
    RETURN;
  END IF;
  IF v_md5 <> 'c011b1c94b2e00a476087010de070238' THEN
    RAISE EXCEPTION '1344 rollback: public._mwallet_post md5 is %, expected this file''s post-image c011b1c94b2e00a476087010de070238 or a pre-image 10b0362e3b21f2fbb7da423532599b4f / 896f0e21cc62314a4926da489d1f2915; nothing has been changed by this attempt', v_md5;
  END IF;
  v_out := replace(v_def, v_decl_old, v_decl_new);
  IF position(v_ref_old in v_out) <> 1 THEN
    RAISE EXCEPTION '1344 rollback: the refusal block is not where this rollback expects it in public._mwallet_post; nothing has been changed by this attempt';
  END IF;
  v_out := replace(v_out, v_ref_old, '');
  v_out := replace(v_out, 'v_cbal', 'v_new');
  IF md5(v_out) NOT IN ('10b0362e3b21f2fbb7da423532599b4f', '896f0e21cc62314a4926da489d1f2915') THEN
    RAISE EXCEPTION '1344 rollback: the reverted body hashes to %, which is neither pre-image; nothing has been changed by this attempt', md5(v_out);
  END IF;
  EXECUTE 'CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''public'',''pg_temp'' AS $f$' || v_out || '$f$;';
  RAISE NOTICE '1344 rollback: public._mwallet_post restored to the pre-1344 body, md5 %', md5(v_out);
END
$rb_mw$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- 533's lock state, restored exactly.
CREATE OR REPLACE FUNCTION public._merchant_lock_state(p_merchant uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  s public.merchant_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);
  v_end := a.grace_started_at + make_interval(hours => v_grace);
  IF s.lock_enabled IS NOT TRUE OR (a.override_until IS NOT NULL AND a.override_until > now()) THEN
    v_state := 'grace';
  ELSIF v_debt <= 0 THEN
    v_state := 'grace';
  ELSIF now() >= v_end OR v_debt >= v_cap THEN
    v_state := 'locked';
  ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN
    v_state := 'warning';
  ELSE
    v_state := 'grace';
  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_lock_state(uuid) FROM PUBLIC, anon, authenticated;

-- ─── the money: refusal charges out, balances rebuilt from what remains ────
DO $rb912$
DECLARE
  v_merchant uuid;
  v_balance numeric;
  v_refusal numeric;
  v_eligible numeric;
  v_buf numeric;
  v_rows bigint := 0;
  v_new_id bigint;
  v_kinds text;
  v_debts bigint := 0;
BEGIN
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;

  -- merchant_commission_ledger is append-only (533: mcl_append_only raises on
  -- UPDATE and DELETE), so the refusal rows cannot be removed and are not. Each
  -- affected merchant gets one 'adjust' row that cancels their net, through the
  -- restored pre-1344 _mwallet_post (533 + 749), which recomputes the clock and
  -- its grace snapshot from the new balance by 749's own rule. This file never
  -- writes grace_started_at itself. History stays whole.
  -- The account rows are locked FIRST, in merchant order, and the net is summed
  -- after that: _mwallet_post takes the same row lock, so no refusal post can
  -- land between the sum and the cancelling row.
  PERFORM 1 FROM public.merchant_commission_accounts a
   WHERE a.merchant_id IN (SELECT l.merchant_id FROM public.merchant_commission_ledger l
                            WHERE l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal'))
   ORDER BY a.merchant_id
     FOR UPDATE;
  -- A reason string is a description, not provenance: a manual adjustment may
  -- start with any words, including these. So the rows this file (and the
  -- re-apply block in 1344) write are REGISTERED by ledger id in a small table
  -- that is kept, and only registered rows are netted. A manual adjustment is
  -- never touched, whatever its reason says.
  CREATE TABLE IF NOT EXISTS public._912_cancellation_rows (
    ledger_id bigint PRIMARY KEY,
    merchant_id uuid NOT NULL,
    written_by text NOT NULL CHECK (written_by IN ('rollback', 'reapply')),
    written_at timestamptz NOT NULL DEFAULT now());
  ALTER TABLE public._912_cancellation_rows ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON public._912_cancellation_rows FROM PUBLIC, anon, authenticated;
  FOR v_merchant, v_refusal IN
    -- Net still uncancelled: the refusal rows plus the registered cancelling rows
    -- an earlier run of this file posted and the registered reversing rows a
    -- re-apply posted, so a second run finds zero and posts nothing, and a
    -- rollback after a re-apply cancels again.
    SELECT l.merchant_id, SUM(l.amount)
      FROM public.merchant_commission_ledger l
     WHERE l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')
        OR l.id IN (SELECT c.ledger_id FROM public._912_cancellation_rows c)
     GROUP BY l.merchant_id
    HAVING SUM(l.amount) <> 0
       AND bool_or(l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal'))
  LOOP
    PERFORM public._mwallet_post(v_merchant, 'adjust', -v_refusal, NULL,
      '1344 rollback: refusal fees no longer enforced, net charge cancelled', NULL);
    -- The account row is still locked by that post, and every write to this
    -- ledger goes through it, so the newest row for the merchant is the one just written.
    SELECT l.id INTO v_new_id FROM public.merchant_commission_ledger l
     WHERE l.merchant_id = v_merchant ORDER BY l.id DESC LIMIT 1;
    IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                    WHERE l.id = v_new_id AND l.kind = 'adjust'
                      AND l.reason = '1344 rollback: refusal fees no longer enforced, net charge cancelled') THEN
      RAISE EXCEPTION '1344 rollback: the cancelling row for % could not be identified', v_merchant;
    END IF;
    INSERT INTO public._912_cancellation_rows (ledger_id, merchant_id, written_by)
    VALUES (v_new_id, v_merchant, 'rollback');
    v_rows := v_rows + 1;
  END LOOP;

  -- The refusal kinds stay in public.merchant_commission_ledger, so its kind check
  -- cannot return to 533's six values. It is narrowed to 533's six plus ONLY the
  -- refusal kinds that have rows, not left as 1344's catch-all.
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
              WHERE kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')) THEN
    SELECT string_agg(quote_literal(k), ', ' ORDER BY k) INTO v_kinds
      FROM (SELECT DISTINCT kind AS k FROM public.merchant_commission_ledger
             WHERE kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')) q;
    ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_kind_check;
    EXECUTE 'ALTER TABLE public.merchant_commission_ledger ADD CONSTRAINT merchant_commission_ledger_kind_check '
         || 'CHECK (kind = ANY (ARRAY[''topup'', ''commission'', ''delivery_commission'', '
         || '''commission_reversal'', ''delivery_commission_reversal'', ''adjust'', ' || v_kinds || ']))';
    RAISE NOTICE '1344 rollback: refusal rows stay in the append-only merchant_commission_ledger, so its kind check still accepts: %; % merchant(s) got a cancelling adjust row', v_kinds, v_rows;
  ELSE
    ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_kind_check;
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_kind_check
      CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                               'commission_reversal'::text, 'delivery_commission_reversal'::text,
                               'adjust'::text]));
  END IF;

  -- The platform-borne cost rows are a record of what the guarantee cost, so
  -- they are never dropped with rows in them.
  IF to_regclass('public.platform_borne_refusal_costs') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.platform_borne_refusal_costs) THEN
      RAISE NOTICE '1344 rollback: platform_borne_refusal_costs holds rows and is left in place';
    ELSE
      DROP TABLE public.platform_borne_refusal_costs;
    END IF;
  END IF;

  -- The debt table stays with its rows. Nothing enforces it any more.
  SELECT count(*) INTO v_debts FROM public.customer_delivery_debts WHERE status = 'open';

  IF EXISTS (SELECT 1 FROM public.delivery_incidents WHERE status = 'rejected') THEN
    RAISE NOTICE '1344 rollback: rejected refusals exist, delivery_incidents_status_check left widened';
  ELSE
    ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_status_check;
    ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_status_check
      CHECK (status = ANY (ARRAY['open'::text, 'resolved'::text]));
  END IF;

  IF EXISTS (SELECT 1 FROM public.financial_permissions
              WHERE permission IN ('reverse_captain_compensation',
                                   'settle_customer_debt',
                                   'write_off_customer_debt')) THEN
    RAISE NOTICE '1344 rollback: the new permissions are granted to someone, financial_permissions_permission_check left widened';
  ELSE
    ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
    ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
      CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
        'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund']));
  END IF;

  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1344 rollback: 849''s two-argument captain refusal path was not restored';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1344 rollback: the three-argument captain refusal path is still there';
  END IF;
  IF to_regprocedure('public.admin_reject_customer_refusal(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.get_my_order_block()') IS NOT NULL
     OR to_regprocedure('public.merchant_refusal_charges(integer)') IS NOT NULL THEN
    RAISE EXCEPTION '1344 rollback: a debt, charge or reversal function still exists';
  END IF;
  IF to_regclass('public.driver_earnings_order_uidx') IS NULL
     OR to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION '1344 rollback: a driver_earnings unique index disappeared';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1344 rollback: the lock still mentions refusal fees';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1344 rollback: the grace clock still excludes refusal fees';
  END IF;
  RAISE NOTICE '1344 rollback: % merchant balance(s) rebuilt after removing refusal charges; % open customer debt(s) left in place and no longer enforced', v_rows, v_debts;
END
$rb912$;

-- And it says so on the way out too, not only on the way in: if 1345 came back
-- while this ran, the collector is live again on a table nothing enforces.
DO $rb970post$
BEGIN
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1344 rollback: pay_my_delivery_debt (1345) is present again; it must be rolled back before 1344';
  END IF;
END
$rb970post$;
