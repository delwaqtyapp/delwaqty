-- 669: the receipt profile the till prints from, the shop's own InstaPay QR, and
-- the app-QR toggle.
--
-- Owner decisions (2026-12-03): the receipt names the seller (title + name), shows
-- the till name, the store logo and the footer line. The shop's OWN InstaPay QR is
-- uploaded by each merchant himself, from his own InstaPay app - and by his 17:53
-- decision it is shown in the app, never printed: delivery orders travel with the
-- receipt, and a printed QR would let the customer pay the shop directly. The till
-- does not build a QR and does not guess a payload; it shows the merchant's picture
-- as it is. The app-download QR stays a prepared placeholder, OFF by default, that
-- he turns on himself later.
--
-- Storage: private bucket cashier-receipts, one folder per merchant,
-- <merchant_id>/instapay-qr.png. The owner of that shop is the only writer; the
-- shop's own cashier actors (owner or live staff) are the only readers. A customer
-- account can neither list nor read it.
--
-- The till downloads the picture once with its own user token, through the read
-- policy below, and caches it in the data root (client patch); the paper then prints
-- with no connection, which keeps the fail-open rule intact - only the clock stops a
-- sale.
--
-- Rollback note: the rollback file drops the functions, the table and the policies
-- but deliberately leaves the private bucket in place. Prod refuses DELETE on
-- storage.buckets (42501, storage.protect_delete), and re-applying this migration is
-- idempotent (ON CONFLICT DO UPDATE), so an empty bucket costs nothing.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)') IS NULL
     OR to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL
     OR to_regclass('public.cashier_audit_log') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL THEN
    RAISE EXCEPTION '669 precondition failed: 471/522 objects missing';
  END IF;
END
$a0$;

-- ─── 1. the shop's own QR picture, in a private bucket ───────────────────────
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('cashier-receipts', 'cashier-receipts', false, 1048576,
        ARRAY['image/png','image/jpeg']::text[])
ON CONFLICT (id) DO UPDATE
  SET public = false, file_size_limit = 1048576,
      allowed_mime_types = ARRAY['image/png','image/jpeg']::text[];

-- Is the caller a live staff member of this shop? Read-only, no device needed:
-- the receipt picture is not a money operation.
CREATE OR REPLACE FUNCTION public._is_cashier_staff_of(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT EXISTS (
    SELECT 1 FROM public.merchant_staff s
      JOIN public.merchants m ON m.id = s.merchant_id
     WHERE s.merchant_id = p_merchant_id
       AND s.user_id = auth.uid()
       AND s.is_active
       AND NOT s.must_change_password
       AND m.status NOT IN ('suspended', 'rejected'));
$f$;
REVOKE ALL ON FUNCTION public._is_cashier_staff_of(uuid) FROM PUBLIC, anon, authenticated;
-- The storage SELECT policy calls this helper as the caller, so authenticated must be
-- able to execute it (same convention as _is_merchant_owner_only). It answers one
-- boolean about the caller's own membership and leaks nothing else.
GRANT EXECUTE ON FUNCTION public._is_cashier_staff_of(uuid) TO authenticated;

DROP POLICY IF EXISTS cashier_receipts_write_owner ON storage.objects;
CREATE POLICY cashier_receipts_write_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'cashier-receipts'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

DROP POLICY IF EXISTS cashier_receipts_update_owner ON storage.objects;
CREATE POLICY cashier_receipts_update_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING (
    bucket_id = 'cashier-receipts'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  )
  WITH CHECK (
    bucket_id = 'cashier-receipts'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

DROP POLICY IF EXISTS cashier_receipts_delete_owner ON storage.objects;
CREATE POLICY cashier_receipts_delete_owner ON storage.objects
  AS PERMISSIVE FOR DELETE TO authenticated
  USING (
    bucket_id = 'cashier-receipts'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

-- The shop's own cashier actors read it; nobody else does.
DROP POLICY IF EXISTS cashier_receipts_read_shop ON storage.objects;
CREATE POLICY cashier_receipts_read_shop ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'cashier-receipts'
    AND (
      public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
      OR public._is_cashier_staff_of(public._storage_uuid_segment(name, 1))
    )
  );

-- ─── 2. per-shop receipt settings ────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.cashier_receipt_settings (
  merchant_id uuid PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  instapay_qr_path text CHECK (instapay_qr_path IS NULL OR char_length(instapay_qr_path) <= 200),
  app_qr_enabled boolean NOT NULL DEFAULT false,   -- owner decision: off until he turns it on
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.cashier_receipt_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_receipt_settings FROM PUBLIC, anon, authenticated;
-- No policies: read and write go through the two functions below.

-- ─── 3. what the till prints from ────────────────────────────────────────────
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

-- ─── 4. the owner's two switches ─────────────────────────────────────────────
-- The picture: the owner uploads it to cashier-receipts/<merchant_id>/instapay-qr.png
-- and records the path here. Passing NULL removes it.
CREATE OR REPLACE FUNCTION public.cashier_receipt_set_instapay_qr(
  p_merchant_id uuid, p_path text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_path text := NULLIF(btrim(COALESCE(p_path, '')), '');
  a public.cashier_actor_t;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  -- Only this shop's own folder, and only the one picture. A path with a parent
  -- segment is refused outright: the bucket policies read the first segment, so
  -- "shop/../other/file" must never reach them.
  IF v_path IS NOT NULL AND (v_path NOT LIKE p_merchant_id::text || '/%'
                             OR position('..' in v_path) > 0
                             OR length(v_path) > 200) THEN
    RAISE EXCEPTION 'path must live under this shop''s folder' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.cashier_receipt_settings(merchant_id, instapay_qr_path, updated_by, updated_at)
  VALUES (p_merchant_id, v_path, v_uid, now())
  ON CONFLICT (merchant_id) DO UPDATE
    SET instapay_qr_path = EXCLUDED.instapay_qr_path,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

  BEGIN
    a := public._cashier_actor(p_merchant_id, NULL, NULL, NULL, false);
    PERFORM public._cashier_audit(a, 'receipt.instapay_qr_set', 'merchant', p_merchant_id::text,
      jsonb_build_object('path', v_path));
  EXCEPTION WHEN OTHERS THEN
    NULL;   -- saved; a failed audit row must not undo it
  END;

  RETURN jsonb_build_object('ok', true, 'instapay_qr_path', v_path);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_receipt_set_instapay_qr(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_receipt_set_instapay_qr(uuid, text) TO authenticated;

-- The app-download QR placeholder: off by default, owner only.
CREATE OR REPLACE FUNCTION public.cashier_receipt_settings_set(
  p_merchant_id uuid, p_app_qr_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  a public.cashier_actor_t;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.cashier_receipt_settings(merchant_id, app_qr_enabled, updated_by, updated_at)
  VALUES (p_merchant_id, COALESCE(p_app_qr_enabled, false), v_uid, now())
  ON CONFLICT (merchant_id) DO UPDATE
    SET app_qr_enabled = EXCLUDED.app_qr_enabled,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

  BEGIN
    a := public._cashier_actor(p_merchant_id, NULL, NULL, NULL, false);
    PERFORM public._cashier_audit(a, 'receipt.app_qr_toggled', 'merchant', p_merchant_id::text,
      jsonb_build_object('enabled', COALESCE(p_app_qr_enabled, false)));
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object('ok', true, 'app_qr_enabled', COALESCE(p_app_qr_enabled, false));
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_receipt_settings_set(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_receipt_settings_set(uuid, boolean) TO authenticated;
