-- 1292 rollback: the refusal carries no reason again, and the merchant is charged
-- nothing for one.
--
-- It refuses to run while any incident carries a reason. Dropping the column drops
-- the only record of why a delivery was refused, and of the merchant charge that
-- followed from it; unwinding that data is a deliberate act, not a side effect of a
-- rollback. Nothing is deleted here while a row would lose its reason.
--
-- It restores grant_financial_permission's whitelist, because 1292 replaced that body,
-- and it restores financial_permissions_permission_check to 457's exact seven-value
-- list, because 1292 widened it to admit 'reverse_captain_compensation'. Both gates
-- opened together, so both close together: leaving the constraint widened would keep
-- a permission value grantable that no code in the tree reads. It does NOT touch the two-argument captain_report_customer_refused: 1292
-- never replaces it, and 849's body is two migrations stale, so recreating it here
-- would silently drop the invariant 1234 added.
--
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $g$
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE kind = 'refusal_delivery_fee') THEN
    RAISE EXCEPTION '1292 rollback refused: a merchant wallet carries a refusal_delivery_fee charge, and the six-value kind check would not hold it';
  END IF;
END
$g$;

DO $g2$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                AND column_name = 'refusal_reason_code')
     AND EXISTS (SELECT 1 FROM public.delivery_incidents WHERE refusal_reason_code IS NOT NULL) THEN
    RAISE EXCEPTION '1292 rollback refused: an incident carries a refusal_reason_code, and dropping the column would lose it';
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
-- Pinned to the body 1292 installed, so a rollback refuses if that body moved after
-- this file was written instead of restoring over someone else's change.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.grant_financial_permission(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bd287c905b1799e9a781180f0a4fe2de' OR v_len IS DISTINCT FROM 1430 THEN
    RAISE EXCEPTION '1292 rollback pins the grant_financial_permission body at md5 bd287c905b1799e9a781180f0a4fe2de length 1430; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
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

-- ─────────── the permission check goes back to 457's seven ───────────────
-- 457:18 installed this exact list. 1292 added 'reverse_captain_compensation' to it.
-- Restoring it here means a rolled-back database cannot hold a permission value that
-- nothing in the tree grants or reads.
ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
  CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
    'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund']));

DO $pc_rb$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.financial_permissions'::regclass
                AND conname = 'financial_permissions_permission_check'
                AND pg_get_constraintdef(oid) LIKE '%reverse_captain_compensation%') THEN
    RAISE EXCEPTION '1292 rollback postcheck: the permission check still allows reverse_captain_compensation';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.financial_permissions'::regclass
                    AND conname = 'financial_permissions_permission_check'
                    AND pg_get_constraintdef(oid) LIKE '%review_refund%') THEN
    RAISE EXCEPTION '1292 rollback postcheck: the restored check is not 457''s list';
  END IF;
END $pc_rb$;

-- ─────────── the ledger kind goes back to six ────────────────────────────
DO $k$
DECLARE v_con text; v_dropped integer := 0; v_present boolean;
BEGIN
  FOR v_con IN
    SELECT conname FROM pg_constraint
     WHERE conrelid = 'public.merchant_commission_ledger'::regclass
       AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%'
  LOOP
    EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', v_con);
    v_dropped := v_dropped + 1;
  END LOOP;
  -- The next statement re-adds merchant_commission_ledger_kind_check by name. If the
  -- loop dropped nothing while that name is already there, the ADD would fail with a
  -- bare duplicate-object error that says nothing about the cause. The cause is that
  -- this rollback is being run against a database that never took 1292: 1292 is what
  -- creates that named constraint, so a database without 1292's kind check should not
  -- have the name either. Report that, and do not guess further.
  SELECT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND conname = 'merchant_commission_ledger_kind_check') INTO v_present;
  IF v_dropped = 0 AND v_present THEN
    RAISE EXCEPTION '1292 rollback: merchant_commission_ledger_kind_check is present but no refusal-fee kind check was found to drop. That is the signature of a rollback run against a database that never took 1292. Check the migration ledger before changing this constraint by hand.';
  END IF;
END
$k$;

ALTER TABLE public.merchant_commission_ledger
  ADD CONSTRAINT merchant_commission_ledger_kind_check
  CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                           'commission_reversal'::text, 'delivery_commission_reversal'::text,
                           'adjust'::text]));

-- ─────────── the lock clock counts every fee again ────────────────────────
-- Pinned to the body 1292 installed, so a rollback refuses if that body moved.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'fe71111f00e1850203d5a3dbed7cca08' OR v_len IS DISTINCT FROM 2522 THEN
    RAISE EXCEPTION '1292 rollback pins the _mwallet_post body at md5 fe71111f00e1850203d5a3dbed7cca08 length 2522; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- 749: snapshot the grace at episode start (§4f2, LESSON-033 — the
    -- resolver value NOW); clear it when the episode clears; keep it
    -- while it runs.
    grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;

REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;
