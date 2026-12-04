-- 677 (R4-CAP-04): a captain who owes the platform money can finally see a
-- number to pay it on.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): after a cash
-- delivery the captain owes goods + 7% commission (51.05 EGP per 50 EGP
-- order), but get_active_receiving_accounts masked account_identifier for
-- everyone except manage_receiving_accounts holders and merchants (601 H2).
-- The captain's calls returned [{method: instapay, account_identifier:
-- ABSENT}, {method: vodafone_cash, account_identifier: ABSENT}] and
-- resolve_topup_receivers returned []. Names without numbers; the debt could
-- not be paid even by a willing captain.
--
-- Fix: the full row (identifier + instructions) is now also returned to a
-- driver who has at least one OPEN driver_obligations row. The gate stays
-- narrow on purpose: a captain with no open debt still sees method /
-- display_name only, exactly as 601 intended, so the platform's receiving
-- numbers are not harvestable by every authenticated account — only by the
-- people who currently owe money on them. Merchants and
-- manage_receiving_accounts holders are unchanged.
--
-- The identifier itself is data, not code: financial_receiving_accounts.
-- account_identifier is NOT NULL, so once this lands an indebted captain
-- sees the stored number. If a method row ever has a blank identifier the
-- app hides that row (client filter), it never shows an empty number.
--
-- Pre-image, pinned: the live 601 body was reproduced byte-for-byte from
-- supabase/migrations/601_admin_money_fixes.sql — prosrc md5
-- cce7433ae7167730db4d3d33e4bd4034, length 1704. (Pin method verified against
-- 601's own recorded pre-image: the baseline body hashes to
-- 9be976b2eaad8a78e7a9dfe02a8989a2, exactly as 601 recorded.) The gate below
-- aborts on any drift, so this file can never patch a body it was not
-- written against. Security reviewer to confirm the pin against live prod
-- before apply.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 676. Rollback:
-- supabase/rollback/677_captain_debt_payment_numbers_rollback.sql.

DO $pre677$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.get_active_receiving_accounts()'::regprocedure))
     <> 'cce7433ae7167730db4d3d33e4bd4034' THEN
    RAISE EXCEPTION '677 aborted: get_active_receiving_accounts pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre677$;

CREATE OR REPLACE FUNCTION public.get_active_receiving_accounts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_result JSONB;
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 677 (R4-CAP-04): full receiving-account details go to the people who
  -- move platform money: holders of manage_receiving_accounts, merchants
  -- (they pay the platform through these accounts), and now drivers with an
  -- open obligation (they owe the platform through these accounts and
  -- could not pay without the number). Everyone else still gets
  -- method/display_name only: enough to know a method exists, not enough
  -- to harvest payment identifiers. Direct table SELECT for plain
  -- authenticated users stays removed (601), so this RPC is the only path
  -- left to the identifiers.
  v_full := public.has_financial_permission(auth.uid(), 'manage_receiving_accounts')
         OR EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = auth.uid())
         OR EXISTS (
           SELECT 1 FROM public.driver_obligations o
           JOIN public.drivers d ON d.id = o.driver_id
           WHERE d.user_id = auth.uid() AND o.status = 'open'
         );
  IF v_full THEN
    SELECT jsonb_agg(jsonb_build_object(
      'method', method,
      'display_name', display_name,
      'account_identifier', account_identifier,
      'instructions', instructions,
      'display_order', display_order
    ) ORDER BY display_order) INTO v_result
    FROM public.financial_receiving_accounts
    WHERE is_active = true;
  ELSE
    SELECT jsonb_agg(jsonb_build_object(
      'method', method,
      'display_name', display_name,
      'display_order', display_order
    ) ORDER BY display_order) INTO v_result
    FROM public.financial_receiving_accounts
    WHERE is_active = true;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'accounts', COALESCE(v_result, '[]'::jsonb)
  );
END;
$function$;

-- Grants unchanged (601): EXECUTE to authenticated, postgres, service_role;
-- revoked from PUBLIC. CREATE OR REPLACE keeps them.
