-- Rollback for 671: restores the 669 profile function (no logo_mode), drops the setter
-- and the column.
CREATE OR REPLACE FUNCTION public.cashier_receipt_profile(
  p_merchant_id uuid, p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  a public.cashier_actor_t;
  v_name text; v_phone text; v_address text; v_logo text; v_owner text;
  v_qr_path text; v_app_qr boolean; v_device text;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_sell', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);

  SELECT m.name, m.phone, m.address, m.logo_url,
         COALESCE(NULLIF(btrim(u.full_name), ''), u.username)
    INTO v_name, v_phone, v_address, v_logo, v_owner
    FROM public.merchants m
    LEFT JOIN public.users u ON u.id = m.owner_user_id
   WHERE m.id = p_merchant_id;

  SELECT instapay_qr_path, app_qr_enabled INTO v_qr_path, v_app_qr
    FROM public.cashier_receipt_settings WHERE merchant_id = p_merchant_id;

  -- The till's own name, from the server's record of it: the receipt prints it, and
  -- the server already knows which device is calling (a.device_id is set only after
  -- the device secret verified).
  IF a.device_id IS NOT NULL THEN
    SELECT d.name INTO v_device FROM public.cashier_devices d WHERE d.id = a.device_id;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'store_name', v_name,
    'store_phone', v_phone,
    'store_address', v_address,
    'logo_url', v_logo,
    'owner_name', v_owner,
    'instapay_qr_path', v_qr_path,
    'app_qr_enabled', COALESCE(v_app_qr, false),
    'device_name', v_device,
    'seller_staff_id', a.staff_id,
    'actor_kind', a.actor_kind);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_receipt_profile(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_receipt_profile(uuid, uuid, text) TO authenticated;

DROP FUNCTION IF EXISTS public.cashier_receipt_logo_mode_set(uuid, text);
ALTER TABLE public.cashier_receipt_settings DROP CONSTRAINT IF EXISTS cashier_receipt_settings_logo_mode;
ALTER TABLE public.cashier_receipt_settings DROP COLUMN IF EXISTS logo_mode;

DO $post$
BEGIN
  IF to_regprocedure('public.cashier_receipt_logo_mode_set(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '671 rollback: the setter is still there';
  END IF;
  IF to_regprocedure('public.cashier_receipt_profile(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '671 rollback: the profile function is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '671 rollback: a pinned table drifts';
  END IF;
END
$post$;
