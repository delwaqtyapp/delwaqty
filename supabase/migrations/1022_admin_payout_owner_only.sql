-- 1022: merchant payout approval, mark-paid and reversal are owner only.
--
-- The owner decided on 2026-12-07 that merchant cash withdrawal approval is his
-- alone: not an admin, not staff, not "someone with the right permission".
--
-- Before this, all four RPCs below required
-- has_permission('FINANCIAL_SETTLEMENT_APPROVE') (557). That code is delegable
-- in exactly one direction: 554's _owner_only_permission matches 'FINANCIAL\_%',
-- so only the owner can GRANT it. Owner-only delegation is not owner-only
-- approval. Once the owner granted it, that admin could approve a payout, mark
-- it paid and reverse it, inside their region scope, and the ledger moved.
--
-- All four are closed here, not just the review. Changing admin_review_payout
-- alone would leave a non-owner able to mark paid or reverse a payout that
-- somebody else approved: the same money through a different door.
--
-- Kept on purpose:
--   * _is_country_admin_uid() stays. The owner passes it (356 defines it as
--     owner OR country admin), and it keeps the refusal identical for a caller
--     who is neither.
--   * SELF_REVIEW_NOT_ALLOWED stays. It is unreachable while approval is
--     owner-only, but it is the guard that still makes sense if the rule is
--     ever widened, and removing it would make that widening a silent one.
--   * The region-scope blocks stay for the same reason. They are unreachable
--     now because only the owner gets past the gate.
--
-- Preconditions: the bodies below are the 610 versions, and the DO block aborts
-- unless the live body still carries 610's marker, so a later fix is never
-- silently overwritten. If it aborts, re-pin from the newer body.
--
-- Apply order: none. No dependency on other open PRs.
-- Rollback: supabase/rollback/1022_admin_payout_owner_only_rollback.sql
--           (restores the 610 bodies with the 557 permission gate).

DO $g1022$
DECLARE
  v_def text;
  v_checks text[] := ARRAY[
    'admin_review_payout(uuid,boolean,text)|610 M2: region scope. Owner bypasses',
    'admin_mark_payout_paid(uuid,text)|610 M2: same region gate as the review (marking paid is the same money)',
    'admin_reverse_payout(uuid,text)|610 M2: same region gate as the review (a reversal moves money back)',
    'admin_list_payout_requests(text,integer)|610 M2: the list shows only requests the caller can review'
  ];
  v_item text;
  v_sig text;
  v_marker text;
BEGIN
  FOREACH v_item IN ARRAY v_checks LOOP
    v_sig := split_part(v_item, '|', 1);
    v_marker := split_part(v_item, '|', 2);
    v_def := pg_get_functiondef(v_sig::regprocedure);
    IF position('1022 owner-only' in v_def) > 0 THEN
      RAISE NOTICE '1022: % already carries the owner-only gate', v_sig;
      CONTINUE;
    END IF;
    IF position(v_marker in v_def) = 0 THEN
      RAISE EXCEPTION '1022 aborted: % is not the 610 body (marker missing) - re-pin from the live body before replacing it', v_sig;
    END IF;
  END LOOP;
END
$g1022$;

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
  -- 1022 owner-only: the owner's decision of 2026-12-07. Approving, marking
  -- paid and reversing a merchant payout are owner only. FINANCIAL_SETTLEMENT_
  -- APPROVE stays a real code, but it is no longer sufficient: 554 lets the
  -- owner grant it, so the code alone let a delegated admin move merchant
  -- money through all four of these RPCs.
  IF NOT public._is_owner_uid(auth.uid()) THEN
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
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1022 owner-only: the owner's decision of 2026-12-07. Approving, marking
  -- paid and reversing a merchant payout are owner only. FINANCIAL_SETTLEMENT_
  -- APPROVE stays a real code, but it is no longer sufficient: 554 lets the
  -- owner grant it, so the code alone let a delegated admin move merchant
  -- money through all four of these RPCs.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid','reversed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review.
         -- The owner sees everything; anyone else sees only merchants in
         -- their region scope (an unresolvable merchant region is hidden
         -- from non-owners, matching the REGION_UNKNOWN review gate).
         AND (public._is_owner_uid(auth.uid())
              OR (public._member_region_id(m.owner_user_id) IS NOT NULL
                  AND public._region_in_scope(auth.uid(), public._member_region_id(m.owner_user_id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

-- ----------------- Part 2 M4/M7: _wallet_credit carries user_id ------
-- Anchor patch of the 601 body: the ledger INSERT now writes user_id, so
-- the 558 partial unique index (user_id, type, reference_id) covers
-- _wallet_credit rows. The live callers use distinct reference_id
-- domains (see header), so no live row collides under that index.
DO $m610_wallet_credit$
DECLARE
  v_oid oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  v_def text;
  v_anchor text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M4: _wallet_credit(uuid,numeric,text,text,uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M4' in v_def) > 0 THEN
    RAISE NOTICE '610 M4: already applied';
    RETURN;
  END IF;
  v_anchor := E'  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)\n  values (v_wallet_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M4: ledger-insert anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4\n  values (v_wallet_id, p_user_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)');
  EXECUTE v_def;
  IF position('-- 610 M4' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M4: patch did not land';
  END IF;
END
$m610_wallet_credit$;

-- No backfill of historical ledger rows: wallet_transactions is
-- append-only (trigger 410 aborts any update of an existing row, which
-- would include rows with a NULL user_id). New rows carry user_id from
-- here on and are covered by the 558 partial unique index; historical
-- rows stay as written.

-- ----------------- Part 2: resolve_topup_receivers role gate --------
-- Full redefinition of the live body (md5-pinned).
--
-- APPLY PRE-CHECK (read-only, M2 payout region scope; no behaviour change):
--   SELECT count(*) FROM public.merchants m
--    WHERE EXISTS (SELECT 1 FROM public.merchant_payout_requests r WHERE r.merchant_id = m.id)
--      AND public._member_region_id(m.owner_user_id) IS NULL;
-- Those merchants' payouts are visible/reviewable to the owner only
-- (REGION_UNKNOWN) until the owner has a region preference.
DO $g610_receivers_fp$
BEGIN
  -- pinned to the live body (md5 of prosrc, checked read-only on prod)
  IF (SELECT md5(p.prosrc) FROM pg_proc p
       WHERE p.oid = 'public.resolve_topup_receivers()'::regprocedure)
     <> '821033b331e0b4a3e1f29f8b84f360e6' THEN
    RAISE EXCEPTION '610 aborted: resolve_topup_receivers body is not the baseline version - re-pin';
  END IF;
END
$g610_receivers_fp$;

CREATE OR REPLACE FUNCTION public.resolve_topup_receivers()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_receivers jsonb;
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 610: the customer top-up page displays and copies the full number, so
  -- wallet-holding app roles keep it. Every other authenticated caller
  -- (admins, owner) gets the numbers masked to the last 4 -- they read
  -- full numbers through get_active_receiving_accounts when authorised.
  SELECT (u.role IN ('customer','merchant','driver','provider','delivery'))
    INTO v_full
    FROM public.users u WHERE u.id = auth.uid();
  IF COALESCE(v_full, false) THEN
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'method_type', a.method_type,
      'display_name', a.display_name,
      'account_name', a.account_name,
      'account_number', a.account_number,
      'wallet_number', a.wallet_number,
      'instructions', a.instructions
    ) ORDER BY a.method_type, a.display_name)
    INTO v_receivers
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  ELSE
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'method_type', a.method_type,
      'display_name', a.display_name,
      'account_name', a.account_name,
      'account_number', CASE WHEN a.account_number IS NULL THEN NULL
                             ELSE '****' || right(a.account_number, 4) END,
      'wallet_number', CASE WHEN a.wallet_number IS NULL THEN NULL
                            ELSE '****' || right(a.wallet_number, 4) END,
      'instructions', a.instructions
    ) ORDER BY a.method_type, a.display_name)
    INTO v_receivers
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  END IF;

  RETURN jsonb_build_object('receivers', COALESCE(v_receivers, '[]'::jsonb));
END;
$function$;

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
  -- 1022 owner-only: the owner's decision of 2026-12-07. Approving, marking
  -- paid and reversing a merchant payout are owner only. FINANCIAL_SETTLEMENT_
  -- APPROVE stays a real code, but it is no longer sufficient: 554 lets the
  -- owner grant it, so the code alone let a delegated admin move merchant
  -- money through all four of these RPCs.
  IF NOT public._is_owner_uid(auth.uid()) THEN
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
$function$;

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
  -- 1022 owner-only: the owner's decision of 2026-12-07. Approving, marking
  -- paid and reversing a merchant payout are owner only. FINANCIAL_SETTLEMENT_
  -- APPROVE stays a real code, but it is no longer sufficient: 554 lets the
  -- owner grant it, so the code alone let a delegated admin move merchant
  -- money through all four of these RPCs.
  IF NOT public._is_owner_uid(auth.uid()) THEN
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
$function$;

-- Grants are unchanged: the four functions keep their existing EXECUTE grants.
-- A caller who could reach them before still reaches them and now gets
-- {ok:false, code:'FORBIDDEN'} unless they are the owner.
