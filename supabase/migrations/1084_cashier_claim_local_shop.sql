-- 1084: claim a shop that was registered on a PC, so its queue becomes real money.
--
-- The claim is the moment an unowned outbox becomes the platform's. It carries the pending
-- device credential from 1083, verifies it, creates or finds the shop through
-- cashier_create_shop (796) so the constraint decides the type rather than a list here, and
-- converts the pending credential into a real cashier_devices row for that merchant. The
-- local id is answered with the merchant id; the till keeps the mapping and the queue is
-- adopted into the shop scope on the next launch.
--
-- A RETRIED CLAIM IS NOT A SECOND CLAIM. If the row is already claimed, the claim answers
-- again - but only when the presented secret verifies against that claimed row, which is the
-- proof that this is the same device that claimed it. It then mints nothing, extends
-- nothing, and answers with the merchant and device ids recorded on the row rather than
-- recomputing them, marked already_claimed so a replayed claim is visible in a log. A rule
-- that refused the retry would turn a dropped connection into a security event and leave a
-- merchant with a shop the server knows about and a till that believes it failed.
--
-- Everything else gets ONE refusal: a row that does not exist, a row belonging to another
-- account or another local shop, and a wrong secret are indistinguishable to the caller.
-- A caller that can tell "wrong secret" from "no such row" has an oracle it should not have.
-- Expired and already-claimed are different answers, because the till can act on the
-- difference.
--
-- The pending row is locked FOR UPDATE before the secret is checked and stays locked through
-- the conversion. Without the lock two simultaneous retries both verify, both convert, and
-- one claim becomes two device rows - which is the double-claim this design exists to
-- prevent. Do not optimise the lock away as unnecessary on a "read".
--
-- TWO THINGS A READER SHOULD NOT HAVE TO DISCOVER LATER:
--   * 796 is one of the files production may never have received. If cashier_create_shop is
--     absent there, this file refuses by name at the top rather than failing obscurely.
--   * If production's body predates 1082, that body REWRITES an unknown type to 'general'
--     instead of refusing it. On such a database a claim with a type outside the old list
--     would silently become a general shop, and no test on a repo-built database can show
--     that - the repo's body is 1082's. That is a difference between two databases, not a
--     bug in this file, and it is why the till's type choice is worth verifying on
--     production after the first real claim.
--
-- p_type has NO default on purpose: see TYPE_REQUIRED in the body.
--
-- No top-level BEGIN/COMMIT. Rollback: rollback/1084_..._rollback.sql

DO $prereq$
BEGIN
  IF to_regprocedure('public.cashier_create_shop(text,text)') IS NULL THEN
    RAISE EXCEPTION
      '1084: public.cashier_create_shop(text,text) is absent, and 796 creates it. This file will not create a shop through a path that is not there.';
  END IF;
  IF to_regclass('public.cashier_pending_devices') IS NULL
     OR to_regprocedure('public.cashier_enrol_pending_device(text,text)') IS NULL THEN
    RAISE EXCEPTION
      '1084: the pending device credential store is absent, and 1083 creates it (public.cashier_pending_devices, public.cashier_enrol_pending_device). A claim cannot prove a device it has no record of.';
  END IF;
  IF to_regclass('public.cashier_devices') IS NULL
     OR to_regprocedure('public._cashier_device_secret_hash(bytea,text)') IS NULL THEN
    RAISE EXCEPTION
      '1084: public.cashier_devices or public._cashier_device_secret_hash(bytea,text) is absent (471/522). The claim converts a credential into a device row and cannot hash one without them.';
  END IF;
END
$prereq$;

CREATE OR REPLACE FUNCTION public.cashier_claim_local_shop(
  p_local_shop_id text,
  p_pending_device_id uuid,
  p_device_secret text,
  p_name text,
  p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.cashier_pending_devices;
  v_shop jsonb;
  v_merchant uuid;
  v_device uuid;
  v_created boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_local_shop_id IS NULL OR p_local_shop_id !~ '^local-[A-Za-z0-9_-]+$' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_LOCAL_SHOP_ID');
  END IF;
  IF p_pending_device_id IS NULL OR COALESCE(p_device_secret, '') = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DEVICE_PROOF_INVALID');
  END IF;
  -- The type is required, with no default. A default of 'general' would be a default that
  -- reproduces the exact symptom of the type-rewrite defect (30 of 44 types became
  -- 'general'), and when it happened again nobody could tell the two apart. A caller with
  -- no type is refused rather than given one.
  IF p_type IS NULL OR btrim(p_type) = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_REQUIRED');
  END IF;

  -- Locked before the secret is checked and held to the end: two simultaneous retries must
  -- not both convert this row.
  SELECT * INTO v_row
    FROM public.cashier_pending_devices d
   WHERE d.id = p_pending_device_id
     AND d.user_id = v_uid
     AND d.local_shop_id = p_local_shop_id
   FOR UPDATE;

  -- One refusal for "no such row", "another account's row", "another shop's row" and "wrong
  -- secret". The caller learns nothing it could use to probe.
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DEVICE_PROOF_INVALID');
  END IF;
  IF public._cashier_device_secret_hash(v_row.secret_salt, p_device_secret) IS DISTINCT FROM v_row.secret_hash THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DEVICE_PROOF_INVALID');
  END IF;

  -- The secret verified, so this is the device that claimed the row: a replay, answered from
  -- what the row recorded. Nothing is created, nothing is extended.
  IF v_row.claimed_at IS NOT NULL THEN
    RETURN jsonb_build_object(
      'ok', true,
      'already_claimed', true,
      'merchant_id', v_row.claimed_merchant_id,
      'device_id', v_row.claimed_device_id,
      'created', false);
  END IF;

  IF v_row.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DEVICE_ENROLMENT_EXPIRED', 'expires_at', v_row.expires_at);
  END IF;

  -- The shop, through the path that owns that decision (796, and 1082 where it has landed):
  -- the type is checked against merchants_type_check there, not against a list here.
  v_shop := public.cashier_create_shop(p_name, p_type);
  IF NOT COALESCE((v_shop->>'ok')::boolean, false) THEN
    -- Its own reason is the honest answer: TYPE_NOT_ALLOWED, NAME_REQUIRED, ACCOUNT_NOT_ACTIVE.
    RETURN v_shop;
  END IF;
  v_merchant := (v_shop->>'shop_id')::uuid;
  v_created := COALESCE((v_shop->>'created')::boolean, false);

  BEGIN
    INSERT INTO public.cashier_devices
      (merchant_id, name, branch_id, secret_salt, secret_hash, permissions, registered_by)
    VALUES
      (v_merchant, v_row.name, NULL, v_row.secret_salt, v_row.secret_hash, '{}'::jsonb, v_uid)
    RETURNING id INTO v_device;
  EXCEPTION WHEN unique_violation THEN
    -- A device with this name already exists for this merchant: the till picks another name
    -- (it already knows how - DeviceNameWithSuffix) rather than the claim adopting a device
    -- row it did not create and overwriting that device's secret.
    RETURN jsonb_build_object('ok', false, 'reason', 'DEVICE_NAME_TAKEN');
  END;

  UPDATE public.cashier_pending_devices
     SET claimed_device_id = v_device,
         claimed_merchant_id = v_merchant,
         claimed_at = now()
   WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'ok', true,
    'already_claimed', false,
    'merchant_id', v_merchant,
    'device_id', v_device,
    'created', v_created);
END;
$f$;

REVOKE ALL ON FUNCTION public.cashier_claim_local_shop(text, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_claim_local_shop(text, uuid, text, text, text) TO authenticated;
