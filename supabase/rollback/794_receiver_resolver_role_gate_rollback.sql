-- 794 rollback: restore the baseline resolve_receiver_for_account (no role
-- gate). This re-opens the ungated read for any authenticated caller - roll
-- back only with the owner's word.
--
-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.
--
-- Pre-image: the 000_baseline body (md5 14cf0114bf8da3da83ea2e1af4f620dd).
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.resolve_receiver_for_account()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_receiver_for_account missing';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.resolve_receiver_for_account()'::regprocedure))
     <> '5b1b19b896953487debade43bcf1acdd' THEN
    RAISE EXCEPTION '794 rollback: live body is not the 794 body';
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

  RETURN jsonb_build_object('source', 'platform', 'receivers', COALESCE(v_platform, '[]'::jsonb),
    'region_id', v_region);
END;
$function$;

DO $post$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.resolve_receiver_for_account()'::regprocedure))
     <> '14cf0114bf8da3da83ea2e1af4f620dd' THEN
    RAISE EXCEPTION '794 rollback: restored body does not match the baseline pre-image';
  END IF;
  IF position('v_full' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '794 rollback: the role gate is still present';
  END IF;
END $post$;
