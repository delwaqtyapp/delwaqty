-- 1083: a device credential for a shop the platform has not heard of yet.
--
-- Why this exists rather than a call to cashier_register_device: that function
-- (630:31) takes a merchant id and calls _cashier_actor(p_merchant_id,
-- 'can_manage_devices'), which cannot answer for a shop that exists only on a PC.
-- A shop registered with no network (the cashier's offline registration) therefore
-- has no way to obtain the credential the rest of the offline path keys everything
-- from - the verifier MAC, the claim's proof that this device is the one that
-- collected the queue. So the credential is issued to the ACCOUNT here, bound to
-- the local shop id, and bound to the merchant later by the claim (1084).
--
-- A separate table, not a cashier_devices row with a null merchant. A device row
-- with no merchant is an absence that every existing device query has to remember
-- to exclude, and the first query that forgets accepts a credential belonging to
-- no shop. Here the absence is structural: a pending credential cannot be found by
-- a query that looks for devices, because it is not in that table.
--
-- Three limits, all about the credential outliving its purpose:
--   * a pending row expires (c_lifetime below) and the claim refuses an expired row;
--   * one live row per (account, local shop), so a retried enrolment answers
--     ALREADY_ENROLLED instead of minting a second secret;
--   * at most c_max_live live rows per account, so an account cannot mint
--     credentials without bound - and a cap makes that visible instead of silent.
-- The secret is returned once and stored as salt plus hash, the same shape and the
-- same hash function as a real device credential (630), so the claim can verify it
-- with the code that already exists.
--
-- Prerequisites are checked by name, because a bare "does not exist" sends the next
-- reader looking for a bug in this file.
-- No top-level BEGIN/COMMIT. Rollback: rollback/1083_..._rollback.sql

DO $prereq$
BEGIN
  IF to_regclass('public.users') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL
     OR to_regprocedure('public._cashier_device_secret_hash(bytea,text)') IS NULL
     OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL THEN
    RAISE EXCEPTION
      '1083: a prerequisite is absent - public.users, public.cashier_devices, '
      'public._cashier_device_secret_hash(bytea,text) (471/522) or '
      'extensions.gen_random_bytes(integer) (pgcrypto). This file issues a device '
      'credential and will not do it against a schema it cannot hash one in.';
  END IF;
END
$prereq$;

CREATE TABLE IF NOT EXISTS public.cashier_pending_devices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  local_shop_id text NOT NULL CHECK (local_shop_id LIKE 'local-%'),
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
  secret_salt bytea NOT NULL,
  secret_hash bytea NOT NULL,   -- bytea, like cashier_devices.secret_hash (471:237)
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  claimed_device_id uuid NULL,
  -- The merchant this credential was claimed for, recorded on the row so a replayed claim
  -- answers from what happened rather than recomputing it: a retry that recomputed could
  -- point at a different shop than the first answer did.
  claimed_merchant_id uuid NULL,
  claimed_at timestamptz NULL
);

-- One live (unclaimed) credential per account and local shop. An expired row is
-- removed by the function below before it inserts, so expiry does not lock a shop
-- out of enrolling again.
CREATE UNIQUE INDEX IF NOT EXISTS cashier_pending_devices_live_shop
  ON public.cashier_pending_devices (user_id, local_shop_id)
  WHERE claimed_at IS NULL;

CREATE INDEX IF NOT EXISTS cashier_pending_devices_user_live
  ON public.cashier_pending_devices (user_id)
  WHERE claimed_at IS NULL;

ALTER TABLE public.cashier_pending_devices ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_pending_devices FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_enrol_pending_device(p_local_shop_id text, p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  -- How long an unclaimed credential stays usable. Long enough for a shop to be set
  -- up on a PC and claimed over a week of intermittent connection; short enough that
  -- an abandoned one stops being a live secret. The claim refuses an expired row and
  -- does not renew it: renewing would make the expiry decorative.
  c_lifetime constant interval := interval '7 days';
  -- Live credentials per account. Two covers the real case (a shop being set up on a
  -- PC, plus a replacement till) and makes a third one a question rather than a number.
  c_max_live constant integer := 2;
  v_uid uuid := auth.uid();
  v_name text := btrim(COALESCE(p_name, ''));
  v_live integer;
  v_salt bytea;
  v_secret text;
  v_id uuid;
  v_expires timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_local_shop_id IS NULL OR p_local_shop_id !~ '^local-[A-Za-z0-9_-]+$' THEN
    -- A platform id here would enrol a credential for a shop that the claim then
    -- cannot bind; the answer names what was sent, never the format it wanted.
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_LOCAL_SHOP_ID', 'local_shop_id', p_local_shop_id);
  END IF;
  IF char_length(v_name) NOT BETWEEN 1 AND 60 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_NAME');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  -- Expired rows for this shop are cleared first: they are not live, and leaving them
  -- would make the unique index refuse the enrolment the shop is entitled to.
  DELETE FROM public.cashier_pending_devices d
   WHERE d.user_id = v_uid
     AND d.local_shop_id = p_local_shop_id
     AND d.claimed_at IS NULL
     AND d.expires_at <= now();

  SELECT count(*) INTO v_live
    FROM public.cashier_pending_devices d
   WHERE d.user_id = v_uid AND d.claimed_at IS NULL AND d.expires_at > now();
  IF v_live >= c_max_live THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_PENDING_DEVICES', 'max', c_max_live);
  END IF;

  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32), 'hex');
  v_expires := now() + c_lifetime;
  BEGIN
    INSERT INTO public.cashier_pending_devices
      (user_id, local_shop_id, name, secret_salt, secret_hash, expires_at)
    VALUES
      (v_uid, p_local_shop_id, v_name, v_salt,
       public._cashier_device_secret_hash(v_salt, v_secret), v_expires)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    -- A live credential already exists for this shop. Saying so is better than minting
    -- a second secret the caller would then have to choose between.
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ENROLLED', 'local_shop_id', p_local_shop_id);
  END;

  RETURN jsonb_build_object(
    'ok', true,
    'pending_device_id', v_id,
    'device_secret', v_secret,
    'expires_at', v_expires);
END;
$f$;

REVOKE ALL ON FUNCTION public.cashier_enrol_pending_device(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_enrol_pending_device(text, text) TO authenticated;
