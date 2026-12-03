-- 671: the receipt header is the merchant's choice, one setting with three values:
-- delwaqty (the Delwaqty logo), own (his uploaded logo) or none (the shop name only, no
-- image). Not chosen yet (NULL) reads as auto: his own logo when the shop has one, else
-- the Delwaqty logo, so a shop that already uploaded a logo keeps it. An explicit choice
-- always wins; 'own' with nothing uploaded reads back as delwaqty; 'none' never falls
-- back. Owner only. Idempotent. No top-level BEGIN/COMMIT.
-- cashier_receipt_settings is new in 669 and is not a pinned table, so no re-pin.

ALTER TABLE public.cashier_receipt_settings
  ADD COLUMN IF NOT EXISTS logo_mode text;   -- NULL = not chosen = auto
DO $c$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cashier_receipt_settings_logo_mode') THEN
    ALTER TABLE public.cashier_receipt_settings
      ADD CONSTRAINT cashier_receipt_settings_logo_mode CHECK (logo_mode IN ('delwaqty','own','none'));
  END IF;
END
$c$;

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
  v_qr_path text; v_app_qr boolean; v_device text; v_mode text;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_sell', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);

  SELECT m.name, m.phone, m.address, m.logo_url,
         COALESCE(NULLIF(btrim(u.full_name), ''), u.username)
    INTO v_name, v_phone, v_address, v_logo, v_owner
    FROM public.merchants m
    LEFT JOIN public.users u ON u.id = m.owner_user_id
   WHERE m.id = p_merchant_id;

  SELECT instapay_qr_path, app_qr_enabled, logo_mode INTO v_qr_path, v_app_qr, v_mode
    FROM public.cashier_receipt_settings WHERE merchant_id = p_merchant_id;
  -- The receipt header (671). Not chosen = auto: own logo when the shop has one, else
  -- the Delwaqty logo. 'own' with no uploaded logo reads as delwaqty; 'none' never falls back.
  IF v_mode IS NULL THEN
    v_mode := CASE WHEN NULLIF(btrim(COALESCE(v_logo, '')), '') IS NULL THEN 'delwaqty' ELSE 'own' END;
  ELSIF v_mode = 'own' AND NULLIF(btrim(COALESCE(v_logo, '')), '') IS NULL THEN
    v_mode := 'delwaqty';
  END IF;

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
    'logo_mode', v_mode,
    'device_name', v_device,
    'seller_staff_id', a.staff_id,
    'actor_kind', a.actor_kind);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_receipt_profile(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_receipt_profile(uuid, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_receipt_logo_mode_set(
  p_merchant_id uuid, p_mode text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_mode text := lower(btrim(COALESCE(p_mode, '')));
  a public.cashier_actor_t;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  IF v_mode NOT IN ('delwaqty','own','none') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'bad_mode');
  END IF;

  INSERT INTO public.cashier_receipt_settings(merchant_id, logo_mode, updated_by, updated_at)
  VALUES (p_merchant_id, v_mode, v_uid, now())
  ON CONFLICT (merchant_id) DO UPDATE
    SET logo_mode = EXCLUDED.logo_mode,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

  BEGIN
    a := public._cashier_actor(p_merchant_id, NULL, NULL, NULL, false);
    PERFORM public._cashier_audit(a, 'receipt.logo_mode_set', 'merchant', p_merchant_id::text,
      jsonb_build_object('mode', v_mode));
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object('ok', true, 'logo_mode', v_mode);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_receipt_logo_mode_set(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_receipt_logo_mode_set(uuid, text) TO authenticated;

DO $post$
BEGIN
  IF to_regprocedure('public.cashier_receipt_logo_mode_set(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '671: the logo mode setter is missing';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_receipt_logo_mode_set(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.cashier_receipt_profile(uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '671: anon can execute a receipt function';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '671: a pinned table drifts';
  END IF;
END
$post$;
