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
--    raising an error would make a rollback impossible on a live system.
--    The debt table and its two receipt triggers stay: confirmed receipts still
--    close existing open debts, and settled debts still refuse duplicate payment.
--    New debt creation, checkout enforcement, and the debt collector come out.
--
-- 3. IT DROPS ONLY WHAT 1344 ADDED, AND PROVES IT LEFT THE OTHER ROUTES ALONE.
--    1344 no longer writes the two-argument refusal body and no longer creates a
--    three-argument text route: 1338 owns the first, 1351 owns the second. So this
--    rollback pins both of 1338's bodies before it touches anything, drops the
--    four-argument report and its two helpers, and never restores a body it did
--    not write. The version this replaces did the opposite - it inverted spans in
--    the live three-argument body - which only worked while 1344 owned that body.
--
--    KNOWN GAP THIS ROLLBACK RETURNS TO, stated rather than hidden: after it runs,
--    a door refusal records its fee collection with no reason code, so nothing
--    decides who pays and nothing creates the customer's debt or the merchant's
--    charge. That is exactly the state 1338 leaves, which is the state this file
--    was applied to, and it is why the debt table and its receipt triggers stay.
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
-- Do not unplug the receipt triggers from the debt rows this rollback keeps.
-- The receipt table is the durable evidence; recording or updating a confirmed
-- receipt during rollback still reconciles that debt, or rejects a second payment.
DO $receipt_safety$
BEGIN
  IF to_regclass('public.customer_delivery_debts') IS NOT NULL AND (
    to_regprocedure('public._void_debt_on_direct_confirm()') IS NULL OR
    (SELECT count(*) FROM pg_trigger
      WHERE tgrelid = 'public.order_direct_payments'::regclass
        AND tgfoid = to_regprocedure('public._void_debt_on_direct_confirm()')
        AND tgname IN ('trg_void_debt_on_direct_confirm', 'trg_void_debt_on_direct_confirm_insert')
        AND tgenabled IN ('O', 'A') AND NOT tgisinternal) <> 2
  ) THEN
    RAISE EXCEPTION '1344 rollback: confirmed-receipt reconciliation or duplicate-payment protection is missing; refusing to leave retained debt rows unprotected';
  END IF;
END
$receipt_safety$;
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

-- Invert only 1344's spans and keep the two-argument OID and the 1234 refund invariant.
-- Match each executable span once. Missing or repeated anchors abort the migration.
CREATE FUNCTION public._1344_exact_splice(p_def text, p_old text, p_new text, p_name text)
RETURNS text LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $splice$
DECLARE v_count integer;
BEGIN
  v_count := (length(p_def) - length(replace(p_def, p_old, ''))) / length(p_old);
  IF v_count <> 1 THEN
    RAISE EXCEPTION '1344: % matched % times, expected once', p_name, v_count;
  END IF;
  RETURN replace(p_def, p_old, p_new);
END;
$splice$;
REVOKE ALL ON FUNCTION public._1344_exact_splice(text,text,text,text) FROM PUBLIC, anon, authenticated;

DO $captain$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  -- Pre-images first: the two routes as they stand where 1344 sits. If either has
  -- moved, this rollback is running around a body 1344 never owned, and it stops.
  -- The boolean route is pinned to the body 1339 leaves, not the body 1338
  -- installs: 1339 patches 1338's body in place (its trip booking becomes a
  -- refusal_fee booking, +7 chars), and 1339 runs before 1344, so 1339's body is
  -- the one live here. 1339's own rollback pins the same pair (d0edc8b1 / 11938)
  -- from the other side. Pinning 1338's install here made this rollback refuse a
  -- body it had always been given.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1344 rollback: the two-argument refusal route is md5 % length %, not the body 1338 installs (5ce33defba6b7e229cd0595197799c09 / 7978); refusing to roll back around a body this file never wrote', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'd0edc8b16c2cff786969d7f6535ea3fc' OR v_len IS DISTINCT FROM 11938 THEN
    RAISE EXCEPTION '1344 rollback: the boolean refusal route is md5 % length %, not the body 1339 leaves (d0edc8b16c2cff786969d7f6535ea3fc / 11938); refusing to roll back around a body this file never wrote', v_md5, v_len;
  END IF;

  -- Post-images: the three bodies this file wrote, matched before they are
  -- dropped, so a route another migration has since replaced is not dropped
  -- under the wrong name.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '2cd4f0a7ad3c30795cc5fef78dad9545' OR v_len IS DISTINCT FROM 4408 THEN
    RAISE EXCEPTION '1344 rollback: the four-argument report is md5 % length %, not the body 1344 wrote; refusing to drop it', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._merchant_fault_refund(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '231d52e217aab95c340d63a6cb18f8ea' OR v_len IS DISTINCT FROM 3758 THEN
    RAISE EXCEPTION '1344 rollback: the merchant-fault door is md5 % length %, not the body 1344 wrote; refusing to drop it', v_md5, v_len;
  END IF;
  -- Re-derived from 1344's own text, and this one has no later writer to name: 1344 is
  -- the only file in the tree that defines _refusal_reason_effects, so the pin had simply
  -- outlived an earlier revision of that file (6975 bytes). It was read off a failure the
  -- first time only to locate it; the number below is the hash of the body 1344 installs.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '86c7a5022d33272e571d282dcc7940eb' OR v_len IS DISTINCT FROM 7821 THEN
    RAISE EXCEPTION '1344 rollback: the shared reason effects are md5 % length %, not the body 1344 wrote; refusing to drop them', v_md5, v_len;
  END IF;

  DROP FUNCTION public.captain_report_customer_refused(uuid, text, text, boolean);
DROP FUNCTION IF EXISTS public.admin_list_reason_less_refusals(integer);
  DROP FUNCTION public._merchant_fault_refund(uuid);
  DROP FUNCTION public._refusal_reason_effects(uuid);

  -- What is left must still be 1338's, which is the whole point of the re-cut.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1344 rollback: the two-argument route changed while this rollback ran';
  END IF;
END;
$captain$;
DROP FUNCTION IF EXISTS public.owner_set_refusal_arrival_gate(boolean,text);
-- No live rollback RPC reads this setting. Retain the private owner decision so
-- reapply cannot silently turn a gate that was enabled back off.

-- _mwallet_post back to the single pre-image with 1320 already applied.
-- The body pins cover prosrc, not owner, security mode, search_path or ACL.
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
  IF v_md5 = '896f0e21cc62314a4926da489d1f2915' THEN
    RAISE NOTICE '1344 rollback: public._mwallet_post is already a pre-1344 body (md5 %)', v_md5;
    RETURN;
  END IF;
  IF v_md5 <> 'c011b1c94b2e00a476087010de070238' THEN
    RAISE EXCEPTION '1344 rollback: public._mwallet_post md5 is %, expected this file''s post-image c011b1c94b2e00a476087010de070238 or the 1320 pre-image 896f0e21cc62314a4926da489d1f2915; nothing has been changed by this attempt', v_md5;
  END IF;
  v_out := public._1344_exact_splice(v_def, v_decl_old, v_decl_new, '_mwallet_post declaration');
  v_out := public._1344_exact_splice(v_out, v_ref_old, '', '_mwallet_post refusal block');
  v_out := replace(v_out, 'v_cbal', 'v_new');
  IF md5(v_out) IS DISTINCT FROM '896f0e21cc62314a4926da489d1f2915' THEN
    RAISE EXCEPTION '1344 rollback: the reverted body hashes to %, not the 1320 pre-image; nothing has been changed by this attempt', md5(v_out);
  END IF;
  EXECUTE public._1344_exact_splice(
    pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure),
    v_def, v_out, '_mwallet_post live body');
  RAISE NOTICE '1344 rollback: public._mwallet_post restored to the pre-1344 body, md5 %', md5(v_out);
END
$rb_mw$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- Invert only the lock-state spans against the pinned installed body.
DO $lock_state$
DECLARE v_def text; v_now text := md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure));
  v_old_1 constant text := $span$  s public.merchant_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1344: refusal fees are a penalty for a wasted trip, not commission owed to the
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
$span$;
  v_new_1 constant text := $span$  s public.merchant_wallet_settings%ROWTYPE;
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
$span$;
  v_old_2 constant text := $span$  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
END;
$span$;
  v_new_2 constant text := $span$  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);
END;
$span$;
BEGIN
  IF v_now = '0ee2ae418cf9cb168986c8114d7737ad' THEN RETURN; END IF;
  IF v_now IS DISTINCT FROM 'eef7a9cac724c13d6260c7f2125197ac' THEN
    RAISE EXCEPTION '1344: _merchant_lock_state has an unexpected body (%)', v_now;
  END IF;
  v_def := pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure);
  v_def := public._1344_exact_splice(v_def, v_old_1, v_new_1, '_merchant_lock_state span 1');
  v_def := public._1344_exact_splice(v_def, v_old_2, v_new_2, '_merchant_lock_state span 2');
  EXECUTE v_def;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) IS DISTINCT FROM '0ee2ae418cf9cb168986c8114d7737ad' THEN
    RAISE EXCEPTION '1344: _merchant_lock_state splice did not yield its intended body';
  END IF;
END;
$lock_state$;
-- Refund credits are append-only. Keep their immutable reference mapping and
-- the cumulative cap's reader so that rollback cannot reopen refunded money.
DROP FUNCTION public._1344_exact_splice(text,text,text,text);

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
  -- restored pre-1344 _mwallet_post (533 + 749 + 1320), which recomputes the clock and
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
