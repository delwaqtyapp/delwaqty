-- 761: the top-up pages show the account number to send the money to (R4-02).
--
-- The Round 4 admin test found the top-up page showing payment methods with
-- no account number under them, so a top-up cannot be paid in practice.
-- Three different tables are involved, and the wiring was wrong in two
-- places:
--   * the numbers live in financial_receiving_accounts (2 active rows live,
--     read by get_active_receiving_accounts), but the resolvers the top-up
--     pages actually call - resolve_receiver_for_account (merchant/captain)
--     and resolve_topup_receivers (customer wallet) - read ONLY
--     platform_receiving_accounts, which is EMPTY (0 rows live). So the
--     resolvers returned no receivers at all.
--   * the merchant page read the receiver's numbers off the top level of
--     resolve_receiver_for_account's result, where they never are (they sit
--     under `receiver` / `receivers`), so its card stayed hidden even if a
--     receiver had been returned. The captain's page never showed a
--     receiving account at all.
--
-- This migration fixes the server half: both resolvers fall back to the
-- active financial_receiving_accounts rows, mapped to the platform shape,
-- whenever platform_receiving_accounts has no active row. Platform rows
-- keep precedence - the moment the owner adds platform accounts through
-- the admin panel (owner decision #13), those are what the pages show.
-- The Dart half (same PR) unwraps the nested shape into a shared
-- ReceivingAccountCard and shows it on the merchant and captain pages.
--
-- Method: CREATE OR REPLACE on both functions (same signatures, so grants
-- and owners are preserved). A0 refuses unless both functions are the
-- platform-only shape. Rollback:
-- supabase/rollback/761_topup_receivers_financial_fallback_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.resolve_receiver_for_account()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_receiver_for_account missing';
  END IF;
  IF to_regprocedure('public.resolve_topup_receivers()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_topup_receivers missing';
  END IF;
  IF position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) > 0
     OR position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '761: already applied';
  END IF;
  IF position('platform_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0
     OR position('platform_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: a resolver lost its platform table - pre-image changed';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
         WHERE table_schema = 'public' AND table_name = 'financial_receiving_accounts'
           AND column_name IN ('method', 'display_name', 'account_identifier', 'instructions', 'display_order', 'is_active')) <> 6 THEN
    RAISE EXCEPTION 'A0: a financial_receiving_accounts column is missing';
  END IF;
  IF to_regclass('public.platform_receiving_accounts') IS NULL THEN
    RAISE EXCEPTION 'A0: platform_receiving_accounts missing';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.resolve_receiver_for_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
  v_wallet jsonb;
  v_platform jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = auth.uid() LIMIT 1;

  SELECT jsonb_build_object(
    'admin_id', w.admin_id, 'region_id', w.region_id,
    'method_type', w.method_type, 'wallet_number', w.wallet_number,
    'account_name', w.account_name, 'provider', w.provider
  ) INTO v_wallet
  FROM public.admin_receiving_wallets w
  WHERE w.is_active
    AND (v_region IS NULL OR w.region_id = v_region)
  ORDER BY w.region_id NULLS LAST
  LIMIT 1;

  IF v_wallet IS NOT NULL THEN
    RETURN jsonb_build_object('source', 'regional_admin', 'receiver', v_wallet,
      'region_id', v_region);
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'id', a.id, 'method_type', a.method_type, 'display_name', a.display_name,
    'account_name', a.account_name, 'account_number', a.account_number,
    'wallet_number', a.wallet_number, 'instructions', a.instructions
  )) INTO v_platform
  FROM public.platform_receiving_accounts a
  WHERE a.is_active;

  -- 761: the platform table is empty today (0 rows live), so the resolvers
  -- returned no receivers and the top-up pages showed methods with no
  -- account to send the money to. Until the owner adds platform rows
  -- (admin panel, owner decision #13), fall back to the live financial
  -- receiving accounts, mapped to the same shape. Platform rows keep
  -- precedence: this branch only runs when v_platform is empty.
  IF v_platform IS NULL THEN
    SELECT jsonb_agg(jsonb_build_object(
      'id', f.id, 'method_type', f.method, 'display_name', f.display_name,
      'account_name', f.display_name, 'account_number', f.account_identifier,
      'wallet_number', f.account_identifier, 'instructions', f.instructions
    ) ORDER BY f.display_order, f.display_name) INTO v_platform
    FROM public.financial_receiving_accounts f
    WHERE f.is_active;
  END IF;

  RETURN jsonb_build_object('source', 'platform', 'receivers', COALESCE(v_platform, '[]'::jsonb),
    'region_id', v_region);
END;
$function$;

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
    -- 761: the platform table is empty today, so fall back to the active
    -- financial_receiving_accounts rows, mapped to the platform shape.
    -- Platform rows keep precedence.
    IF v_receivers IS NULL THEN
      SELECT jsonb_agg(jsonb_build_object(
        'id', f.id,
        'method_type', f.method,
        'display_name', f.display_name,
        'account_name', f.display_name,
        'account_number', f.account_identifier,
        'wallet_number', f.account_identifier,
        'instructions', f.instructions
      ) ORDER BY f.display_order, f.display_name)
      INTO v_receivers
      FROM public.financial_receiving_accounts f
      WHERE f.is_active;
    END IF;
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
    -- 761: same fallback, but the caller is not a wallet-holding app role, so
    -- the identifiers stay masked to the last 4 (610's rule).
    IF v_receivers IS NULL THEN
      SELECT jsonb_agg(jsonb_build_object(
        'id', f.id,
        'method_type', f.method,
        'display_name', f.display_name,
        'account_name', f.display_name,
        'account_number', CASE WHEN f.account_identifier IS NULL THEN NULL
                               ELSE '****' || right(f.account_identifier, 4) END,
        'wallet_number', CASE WHEN f.account_identifier IS NULL THEN NULL
                              ELSE '****' || right(f.account_identifier, 4) END,
        'instructions', f.instructions
      ) ORDER BY f.display_order, f.display_name)
      INTO v_receivers
      FROM public.financial_receiving_accounts f
      WHERE f.is_active;
    END IF;
  END IF;

  RETURN jsonb_build_object('receivers', COALESCE(v_receivers, '[]'::jsonb));
END;
$function$;

DO $post$
BEGIN
  IF position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '761: resolve_receiver_for_account lost the fallback';
  END IF;
  IF position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '761: resolve_topup_receivers lost the fallback';
  END IF;
  IF position('platform_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0
     OR position('platform_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '761: a resolver lost its platform table';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.resolve_receiver_for_account()', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.resolve_topup_receivers()', 'EXECUTE') THEN
    RAISE EXCEPTION '761: authenticated lost EXECUTE on a resolver';
  END IF;
  IF has_function_privilege('anon', 'public.resolve_receiver_for_account()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.resolve_topup_receivers()', 'EXECUTE') THEN
    RAISE EXCEPTION '761: anon can call a resolver';
  END IF;
END $post$;
