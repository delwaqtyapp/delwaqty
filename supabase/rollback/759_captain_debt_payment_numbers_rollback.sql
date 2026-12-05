-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.

-- Rollback for 759: get_active_receiving_accounts goes back to the pinned
-- live pre-image (601 body), so drivers stop seeing account identifiers
-- again and only manage_receiving_accounts holders and merchants get the
-- full rows.
--
-- WARNING: after this rollback an indebted captain is back to names without
-- numbers and cannot pay his debt from the app (R4-CAP-04 returns). That is
-- the pre-759 behaviour, restored deliberately.
--
-- The signature, SECURITY DEFINER flag, search_path and grants are
-- unchanged, so CREATE OR REPLACE is enough. Both directions are pinned:
-- the body being replaced must be the 759 body, and the restored body must
-- hash back to the live pre-image md5 cce7433ae7167730db4d3d33e4bd4034
-- (length 1704). Run as the migration owner (postgres). No top-level
-- BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.get_active_receiving_accounts()'::regprocedure;
  v_src text;
  c_759_md5 constant text := 'a6eea8be7a9e1324db140a1733d7c539';
  c_pre_md5 constant text := 'cce7433ae7167730db4d3d33e4bd4034';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.get_active_receiving_accounts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_result JSONB;
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 601 (H2): full receiving-account details go only to the people who move
  -- platform money: holders of manage_receiving_accounts, and merchants
  -- (they pay the platform through these accounts, and the merchant app
  -- reads them via this RPC). Everyone else gets method/display_name only:
  -- enough to know a method exists, not enough to harvest payment
  -- identifiers. Direct table SELECT for plain authenticated users is
  -- removed with the policy below, so this RPC is the only path left to
  -- the identifiers. (Customer top-ups use resolve_topup_receivers, not
  -- this RPC, so masking here breaks no customer flow.)
  v_full := public.has_financial_permission(auth.uid(), 'manage_receiving_accounts')
         OR EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = auth.uid());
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
$body$;$fn$;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_759_md5 THEN
    RAISE EXCEPTION '759 rollback aborted: live body is not the 759 body';
  END IF;
  EXECUTE v_old;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_pre_md5 THEN
    RAISE EXCEPTION '759 rollback aborted: restored body does not match the pre-image';
  END IF;
END
$rollback$;
