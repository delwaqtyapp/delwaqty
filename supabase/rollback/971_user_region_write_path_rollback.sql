-- Rollback for 971_user_region_write_path.sql
--
-- Restores the pre-971 state exactly:
--   1. the six money exits go back to the bodies captured from production
--      before 971 patched them, so each calls _member_region_id (discovery)
--      again;
--   2. the direct write grant on user_region_preferences returns to
--      authenticated;
--   3. set_my_region and _member_verified_region_id are dropped, the discovery
--      helper goes back to the body captured from production, and the two
--      columns this migration added are dropped.
--
-- Restores first and drops last: the functions come back before the helper they
-- call is removed, and the discovery helper is restored before the column it
-- reads is dropped, so nothing is ever left pointing at something that no longer
-- exists. This is a rollback, not a fix - it returns the table to a state where
-- a member can write the fact that decides which admin may approve their money.

-- 1022 (2026-12-07): this file re-emits the payout exits with the
-- _is_country_admin_uid gate, so running it AFTER 1022 would reopen the hole
-- 1022 closed - a delegated country admin could approve merchant money again -
-- and the output would look like a clean run. The guard below refuses in that
-- case and names the order instead.
DO $pre_1022$
DECLARE
  v_fn text;
  v_def text;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[
    'public.admin_review_payout(uuid,boolean,text)',
    'public.admin_mark_payout_paid(uuid,text)',
    'public.admin_reverse_payout(uuid,text)',
    'public.admin_list_payout_requests(text,integer)'
  ] LOOP
    IF to_regprocedure(v_fn) IS NULL THEN
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(to_regprocedure(v_fn));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '971 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
    IF position('-- 1022: owner only' in v_def) > 0 THEN
      RAISE EXCEPTION '971 rollback refused: % carries the 1022 owner-only gate. Run supabase/rollback/1022_admin_payout_owner_only_rollback.sql first, then this file; otherwise this rollback would reopen payout approval to delegated admins.', v_fn;
    END IF;
  END LOOP;
END $pre_1022$;

DO $rollback$
DECLARE
  v_def0 constant text := $q$
CREATE OR REPLACE FUNCTION public._member_region_id(p_member_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT region_id FROM public.user_region_preferences
  WHERE user_id = p_member_id
  ORDER BY updated_at DESC
  LIMIT 1;
$function$;
$q$;
  -- The removal handler 971 replaced, restored to the body 603 defines. The
  -- downgrade it gained is part of 971, so a rollback that left it in place
  -- would be a rollback that kept a fix.
  v_def_rm constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_remove_region_assignment(p_admin_id uuid, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_deleted int;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope' USING ERRCODE = '42501';
  END IF;
  IF NOT (public._is_owner_uid(v_actor) OR public.is_supervisor_of(v_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
  END IF;
  IF NOT public._is_owner_uid(v_actor)
     AND NOT public._region_in_scope(v_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.admin_region_assignments
   WHERE admin_id = p_admin_id AND region_id = p_region_id;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  IF v_deleted = 0 THEN
    RAISE EXCEPTION 'No such assignment' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit(
    'ADMIN_REGION_REMOVED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'region_id', p_region_id));
END;
$function$;
$q$;
  v_def1 constant text := $q$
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
  v_balance numeric;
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
  -- (The admin UI already requires a reason on reject; this makes the
  -- server enforce it for direct RPC callers too, like admin_review_refund.)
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
  -- A privileged retarget between lookup and lock must not debit the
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
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.
    -- Balance = credits - debits; pending requests hold no ledger rows, so
    -- this reflects only committed entries.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
    IF v_req.amount > v_balance THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_balance);
    END IF;
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
   WHERE id = p_request_id;
  IF p_approve THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by)
    VALUES
      (v_req.merchant_id, 'debit', v_req.amount, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid());
  END IF;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason,
    COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true);
END;
$function$
$q$;
  v_def2 constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_mark_payout_paid(p_request_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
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
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (marking paid is the same money).
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$
$q$;
  v_def3 constant text := $q$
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
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal without a reason is unauditable money movement.
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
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

  -- 601 (M3): the approve-time debit is undone here. The compensating row
  -- is entry_type 'credit', NOT 'reversal': every balance consumer in the
  -- repo computes credits - debits with CASE WHEN entry_type = 'credit'
  -- THEN amount ELSE -amount END, so a 'reversal' row would debit the
  -- merchant a second time. 'reversal' stays unused until its sign
  -- convention is defined in one place and every consumer updated.
  INSERT INTO public.merchant_ledger
    (merchant_id, entry_type, amount, currency, description, created_by)
  VALUES
    (v_req.merchant_id, 'credit', v_req.amount, v_req.currency,
     'Payout reversal ' || p_request_id::text || ': ' || btrim(p_reason), auth.uid());
  UPDATE public.merchant_payout_requests
     SET status = 'reversed', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = 'REVERSAL: ' || btrim(p_reason)
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_REVERSED', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
      'previous_status', v_req.status),
    p_reason, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$
$q$;
  v_def4 constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_direct_topup(p_account_type text, p_account_id uuid, p_amount numeric, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller    uuid := auth.uid();
  v_wallet_id uuid;
  v_before    numeric;
  v_after     numeric;
  v_target    record;
  v_txn_id    uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_caller IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region (the prior owner-only gate removed a
  -- TOPUP_APPROVE gate that let any region admin credit any wallet
  -- without a request + approval). The code gate runs first, so a
  -- non-holder still gets FORBIDDEN_OWNER_ONLY; a holder may never
  -- top up their own wallet (SELF_ADJUST).
  IF NOT public._is_owner_uid(v_caller) THEN
    IF NOT public.has_permission('FINANCIAL_WALLET_MANAGE',
          public._ops_scope_region(public._member_region_id(p_account_id))) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
    END IF;
    IF p_account_id = v_caller THEN
      RETURN jsonb_build_object('ok', false, 'code', 'SELF_ADJUST');
    END IF;
  END IF;

  SELECT id INTO v_target FROM public.users WHERE id = p_account_id;
  IF v_target.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NOT_FOUND');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;

  v_wallet_id := public._ensure_wallet(p_account_id);
  SELECT balance INTO v_before FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_after := COALESCE(v_before, 0) + p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now()
   WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', p_amount, 'admin_topup', v_caller,
     'Admin direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)
  RETURNING id INTO v_txn_id;

  PERFORM public.write_audit('ADMIN_DIRECT_TOPUP', 'wallets', v_wallet_id::text,
    jsonb_build_object('actor', v_caller, 'actor_role',
      CASE WHEN public._is_owner_uid(v_caller) THEN 'owner' ELSE 'admin' END,
      'account_id', p_account_id, 'account_type', p_account_type,
      'amount', p_amount, 'balance_before', v_before, 'balance_after', v_after,
      'transaction_id', v_txn_id, 'note', p_note));

  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES (p_account_id, 'Account funded',
    'Your wallet was credited with ' || p_amount::text, 'admin_topup',
    jsonb_build_object('account_id', p_account_id, 'account_type', p_account_type,
      'amount', p_amount, 'transaction_id', v_txn_id));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id,
    'transaction_id', v_txn_id, 'balance_before', v_before, 'balance_after', v_after,
    'amount', p_amount);
END;
$function$
$q$;
  v_def5 constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_create_settlement_code(p_obligation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
  v_code text;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_admin() OR EXISTS (
      SELECT 1 FROM public.admin_region_assignments WHERE admin_id = auth.uid())
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.status <> 'open' OR v_ob.owed_to <> 'platform' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region((
    SELECT public._member_region_id(d.user_id)
      FROM public.drivers d WHERE d.id = v_ob.driver_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_code := lpad(floor(random() * 10000)::int::text, 4, '0');
  UPDATE public.driver_obligations
     SET settlement_code = v_code, settlement_attempts = 0, settlement_locked_until = NULL, updated_at = now() /* 570 */
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true, 'code', v_code);
END;
$function$
$q$;
  v_def6 constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_set_grace(p_user_id uuid, p_new_limit integer, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
  v_before integer;
  v_row    public.grace_accounts;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_new_limit IS NULL OR p_new_limit < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMIT');
  END IF;
  v_region := public._member_region_id(p_user_id);
  IF NOT public._admin_write_scope(v_region)
     OR NOT public.has_permission('FINANCIAL_WALLET_MANAGE', public._ops_scope_region(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.users WHERE id=p_user_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER');
  END IF;

  -- This path has its own financial permission gate. Do not call a helper
  -- whose MEMBER_MODERATE permission could deny then silently continue.
  INSERT INTO public.grace_accounts(user_id) VALUES(p_user_id)
    ON CONFLICT(user_id) DO NOTHING;
  SELECT * INTO STRICT v_row FROM public.grace_accounts
    WHERE user_id=p_user_id FOR UPDATE;
  v_before := v_row.grace_limit;
  UPDATE public.grace_accounts SET grace_limit = p_new_limit, updated_at = now()
   WHERE user_id = p_user_id;

  INSERT INTO public.grace_audit_log
    (account_id, before, after, actor, reason, created_at)
  VALUES
    (p_user_id, v_before, p_new_limit, auth.uid(),
     COALESCE(p_reason, 'admin_adjustment'), now());

  PERFORM public.write_audit('GRACE_LIMIT_CHANGED', 'grace_accounts', p_user_id::text,
    jsonb_build_object('old', v_before, 'new', p_new_limit,
      'actor', auth.uid(), 'region', v_region, 'reason', p_reason));

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'grace_limit', p_new_limit);
END;
$function$
$q$;

  v_targets regprocedure[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ];
  v_fn regprocedure;
  v_def text;
BEGIN
  -- Preflight: the helper this rollback removes must be the one 971 added. If
  -- it is absent, 971 is not applied here and this file refuses rather than
  -- restoring bodies over a state it did not create.
  IF to_regprocedure('public._member_verified_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '971 rollback aborted: _member_verified_region_id is absent, so 971 is not applied here';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='user_region_preferences'
                    AND column_name='member_choice_region_id') THEN
    RAISE EXCEPTION '971 rollback aborted: member_choice_region_id is absent, so 971 is not applied here';
  END IF;

  EXECUTE v_def0;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.admin_remove_region_assignment(uuid,uuid)'::regprocedure) = '3a97768754e0cb3a89082f89d67b2c51' THEN
    RAISE EXCEPTION '971 rollback: the removal handler is already the pre-971 body';
  END IF;
  EXECUTE v_def_rm;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.admin_remove_region_assignment(uuid,uuid)'::regprocedure) <> '3a97768754e0cb3a89082f89d67b2c51' THEN
    RAISE EXCEPTION '971 rollback: the restored removal handler is not the body 603 defines';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._member_region_id(uuid)'::regprocedure) <> 'c90e20e242e6df18bd5fb661f4e4a237' THEN
    RAISE EXCEPTION '971 rollback: the restored discovery helper is not the body captured from production';
  END IF;

  EXECUTE v_def1;
  EXECUTE v_def2;
  EXECUTE v_def3;
  EXECUTE v_def4;
  EXECUTE v_def5;
  EXECUTE v_def6;

  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('_member_verified_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '971 rollback: % still calls the authority helper', v_fn;
    END IF;
    IF position('_member_region_id(' in v_def) = 0 THEN
      RAISE EXCEPTION '971 rollback: % does not call the discovery helper again', v_fn;
    END IF;
  END LOOP;

  EXECUTE 'DROP FUNCTION IF EXISTS public._member_verified_region_id(uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.set_my_region(uuid, text)';
  -- The two columns, after the bodies that named them are back to their
  -- production text. The check constraint goes with its column.
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             DROP CONSTRAINT IF EXISTS merchant_payout_requests_approved_region_check';
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             DROP CONSTRAINT IF EXISTS merchant_payout_requests_authority_level_check';
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             DROP COLUMN IF EXISTS authority_level';
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             DROP COLUMN IF EXISTS region_authority_id';
  EXECUTE 'ALTER TABLE public.user_region_preferences
             DROP COLUMN IF EXISTS member_choice_region_id';
  EXECUTE 'GRANT INSERT, UPDATE, DELETE ON public.user_region_preferences TO authenticated';

  IF has_function_privilege('authenticated', 'public.set_my_region(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '971 rollback: set_my_region survived';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.user_region_preferences', 'INSERT') THEN
    RAISE EXCEPTION '971 rollback: the direct write grant did not come back';
  END IF;
END
$rollback$;
