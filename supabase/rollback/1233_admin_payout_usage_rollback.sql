-- 1233_admin_payout_usage_rollback.sql
--
-- NUMBER IS PROVISIONAL. 1233 is a local handle; this file is re-cut with the
-- migration above the registry's high-water at merge (master top 1207 on 2026-12-09).
--
-- Restores public.admin_list_payout_requests to the body 610 installed, verbatim: the
-- row projection back to {id, merchant_id, merchant_name, amount, currency, status,
-- created_at, reviewed_at, rejection_reason, merchant_balance} with no used_today,
-- daily_limit, remaining_today or per_request_limit.
--
-- 610 is the last migration on master that defines this function (458, 557, 601, 610,
-- in that order), so 610's body is what this file replaces. The body below is copied
-- from supabase/migrations/610_admin_sweep_leftovers.sql, not retyped.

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
