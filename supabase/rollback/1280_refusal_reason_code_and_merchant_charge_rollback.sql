-- 1280 rollback: the refusal carries no reason again, and the merchant is charged
-- nothing for one.
--
-- It refuses to run while any incident carries a reason. Dropping the column drops
-- the only record of why a delivery was refused, and of the merchant charge that
-- followed from it; unwinding that data is a deliberate act, not a side effect of a
-- rollback. Nothing is deleted here while a row would lose its reason.
--
-- It restores grant_financial_permission's six-value whitelist, because 1280 replaced
-- that body. It does NOT touch the two-argument captain_report_customer_refused: 1280
-- never replaces it, and 849's body is two migrations stale, so recreating it here
-- would silently drop the invariant 1234 added.
--
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $g$
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE kind = 'refusal_delivery_fee') THEN
    RAISE EXCEPTION '1280 rollback refused: a merchant wallet carries a refusal_delivery_fee charge, and the six-value kind check would not hold it';
  END IF;
END
$g$;

DO $g2$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                AND column_name = 'refusal_reason_code')
     AND EXISTS (SELECT 1 FROM public.delivery_incidents WHERE refusal_reason_code IS NOT NULL) THEN
    RAISE EXCEPTION '1280 rollback refused: an incident carries a refusal_reason_code, and dropping the column would lose it';
  END IF;
END
$g2$;

DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, text);

ALTER TABLE public.delivery_incidents
  DROP CONSTRAINT IF EXISTS delivery_incidents_refusal_reason_code_check;

ALTER TABLE public.delivery_incidents
  DROP COLUMN IF EXISTS refusal_fee_held,
  DROP COLUMN IF EXISTS refusal_fee_held_reason,
  DROP COLUMN IF EXISTS refusal_reason_code;

DROP FUNCTION IF EXISTS public.admin_release_held_refusal_fee(uuid);

DROP FUNCTION IF EXISTS public._refusal_fee_at_door(uuid, uuid);

ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS refusal_arrival_radius_m,
  DROP COLUMN IF EXISTS refusal_location_max_age_s;

-- ─────────── the whitelist goes back to six ──────────────────────────────
-- Pinned to the body 1280 installed, so a rollback refuses if that body moved after
-- this file was written instead of restoring over someone else's change.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.grant_financial_permission(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bd287c905b1799e9a781180f0a4fe2de' OR v_len IS DISTINCT FROM 1430 THEN
    RAISE EXCEPTION '1280 rollback pins the grant_financial_permission body at md5 bd287c905b1799e9a781180f0a4fe2de length 1430; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.grant_financial_permission(p_user_id uuid, p_permission text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER');
  END IF;

  IF p_permission IS NULL OR p_permission NOT IN (
    'approve_wallet_funding',
    'reject_wallet_funding',
    'view_funding_requests',
    'manage_receiving_accounts',
    'view_financial_transactions',
    'adjust_wallet_balance'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PERMISSION');
  END IF;

  IF p_user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_GRANT_NOT_ALLOWED');
  END IF;

  IF public._is_owner_uid(p_user_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OWNER_ALREADY_AUTHORIZED');
  END IF;

  INSERT INTO public.financial_permissions (user_id, permission, granted_by)
  VALUES (p_user_id, p_permission, auth.uid())
  ON CONFLICT (user_id, permission) DO UPDATE SET
    revoked_at = NULL,
    revoked_by = NULL,
    granted_by = EXCLUDED.granted_by,
    granted_at = now();

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'user_id', p_user_id, 'permission', p_permission);
END;
$function$
;

-- ─────────── the ledger kind goes back to six ────────────────────────────
DO $k$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT conname FROM pg_constraint
     WHERE conrelid = 'public.merchant_commission_ledger'::regclass
       AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%'
  LOOP
    EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', v_con);
  END LOOP;
END
$k$;

ALTER TABLE public.merchant_commission_ledger
  ADD CONSTRAINT merchant_commission_ledger_kind_check
  CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                           'commission_reversal'::text, 'delivery_commission_reversal'::text,
                           'adjust'::text]));
