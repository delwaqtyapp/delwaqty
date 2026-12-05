-- 794: resolve_receiver_for_account joins the 610 role gate (receiving-number
-- anti-harvesting, the resolver half of the R4-02 review).
--
-- The live baseline resolver returns full receiving numbers to ANY
-- authenticated caller: the matching regional admin's wallet number today,
-- and full platform_receiving_accounts numbers once the owner adds rows
-- (owner decision #13). 610 already gates resolve_topup_receivers; this
-- migration wraps the whole of resolve_receiver_for_account in the same
-- gate:
--   * wallet-holding app roles (customer, merchant, driver, provider,
--     delivery) see full identifiers - they are the payers the numbers
--     exist for;
--   * every other authenticated caller (admins, owner) gets numbers masked
--     to the last 4 and reads full numbers through
--     get_active_receiving_accounts when authorised (601).
-- The platform and regional-admin branches otherwise keep their existing
-- behaviour: same precedence, same shapes, same ordering.
--
-- Method: CREATE OR REPLACE (same signature, grants and owner preserved).
-- A0 md5-pins the baseline pre-image; if 761 (#558) lands first, the live
-- body is the 761 body and the pin must be re-computed from it (761 already
-- gates its own fallback branch the same way).
-- Rollback:
-- supabase/rollback/794_receiver_resolver_role_gate_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.resolve_receiver_for_account()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_receiver_for_account missing';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.resolve_receiver_for_account()'::regprocedure))
     = '5b1b19b896953487debade43bcf1acdd' THEN
    RAISE EXCEPTION '794: already applied';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.resolve_receiver_for_account()'::regprocedure))
     <> '14cf0114bf8da3da83ea2e1af4f620dd' THEN
    RAISE EXCEPTION 'A0: resolve_receiver_for_account pre-image is not the baseline body - if 761 landed first, re-pin from the 761 body (md5 6ed4c0ae0f54c5503ab9229c44012543)';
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
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 794: the 610 gate now covers this resolver too - it was the last
  -- ungated path to full receiving numbers. Wallet-holding app roles
  -- (the payers the numbers exist for) see full identifiers; every
  -- other authenticated caller (admins, owner) gets numbers masked
  -- to the last 4 and reads full numbers through
  -- get_active_receiving_accounts when authorised (601).
  SELECT (u.role IN ('customer','merchant','driver','provider','delivery'))
    INTO v_full
    FROM public.users u WHERE u.id = auth.uid();
  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = auth.uid() LIMIT 1;

  IF COALESCE(v_full, false) THEN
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
  ELSE
    SELECT jsonb_build_object(
      'admin_id', w.admin_id, 'region_id', w.region_id,
      'method_type', w.method_type,
      'wallet_number', CASE WHEN w.wallet_number IS NULL THEN NULL
                            ELSE '****' || right(w.wallet_number, 4) END,
      'account_name', w.account_name, 'provider', w.provider
    ) INTO v_wallet
    FROM public.admin_receiving_wallets w
    WHERE w.is_active
      AND (v_region IS NULL OR w.region_id = v_region)
    ORDER BY w.region_id NULLS LAST
    LIMIT 1;
  END IF;

  IF v_wallet IS NOT NULL THEN
    RETURN jsonb_build_object('source', 'regional_admin', 'receiver', v_wallet,
      'region_id', v_region);
  END IF;

  IF COALESCE(v_full, false) THEN
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id, 'method_type', a.method_type, 'display_name', a.display_name,
      'account_name', a.account_name, 'account_number', a.account_number,
      'wallet_number', a.wallet_number, 'instructions', a.instructions
    )) INTO v_platform
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  ELSE
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id, 'method_type', a.method_type, 'display_name', a.display_name,
      'account_name', a.account_name,
      'account_number', CASE WHEN a.account_number IS NULL THEN NULL
                             ELSE '****' || right(a.account_number, 4) END,
      'wallet_number', CASE WHEN a.wallet_number IS NULL THEN NULL
                            ELSE '****' || right(a.wallet_number, 4) END,
      'instructions', a.instructions
    )) INTO v_platform
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  END IF;

  RETURN jsonb_build_object('source', 'platform', 'receivers', COALESCE(v_platform, '[]'::jsonb),
    'region_id', v_region);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.resolve_receiver_for_account() TO authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_receiver_for_account() TO postgres;
GRANT EXECUTE ON FUNCTION public.resolve_receiver_for_account() TO service_role;
REVOKE ALL ON FUNCTION public.resolve_receiver_for_account() FROM PUBLIC;

DO $post$
BEGIN
  IF position('v_full' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '794: resolver lost the role gate';
  END IF;
  IF position('platform_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0
     OR position('admin_receiving_wallets' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '794: resolver lost a source table';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.resolve_receiver_for_account()'::regprocedure))
     <> '5b1b19b896953487debade43bcf1acdd' THEN
    RAISE EXCEPTION '794: installed body does not match the migration';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.resolve_receiver_for_account()', 'EXECUTE') THEN
    RAISE EXCEPTION '794: authenticated lost EXECUTE';
  END IF;
  IF has_function_privilege('anon', 'public.resolve_receiver_for_account()', 'EXECUTE') THEN
    RAISE EXCEPTION '794: anon can call the resolver';
  END IF;
END $post$;
