-- Run after 1083. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- A pending device credential is what a shop registered with no network holds before the
-- platform knows it exists: the claim (1084) proves the device by it, and the offline
-- verifier MAC is keyed from it. So these checks are about the three limits that stop it
-- outliving its purpose, and about the secret never being stored in a readable form:
--
--   one live credential per account and shop, and a retry says ALREADY_ENROLLED;
--   a bounded number of live credentials per account;
--   an expiry, after which the shop may enrol again and the old row is gone;
--   the row keeps salt plus hash, never the secret.
--
-- The call is made as `authenticated`, because that is who makes it in the app. Rows are
-- read as postgres: authenticated holds no grant on the table by design.
BEGIN;

CREATE TEMP TABLE t1083 (active_user uuid, suspended_user uuid) ON COMMIT DROP;
INSERT INTO t1083 VALUES (gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT active_user, 'z1083.active@example.invalid' FROM t1083
  UNION ALL SELECT suspended_user, 'z1083.suspended@example.invalid' FROM t1083;

UPDATE public.users SET account_status = 'active' WHERE id = (SELECT active_user FROM t1083);
UPDATE public.users SET account_status = 'suspended' WHERE id = (SELECT suspended_user FROM t1083);

SELECT set_config('z1083.active', active_user::text, true),
       set_config('z1083.suspended', suspended_user::text, true)
  FROM t1083;

-- 0: the premise - the pending table stores the hash in the same type as the device table
--
-- A text column here would accept the bytea hash through an assignment cast and keep the
-- hex form. That passes on a plain database and dies on one with PostGIS, because the
-- implicit bytea -> geometry cast turns the later comparison into a geometry parse. CI
-- caught exactly that. Comparing the two column types is the check that fails without
-- needing PostGIS to be present.
DO $$
DECLARE
  v_pending text;
  v_device text;
BEGIN
  SELECT format_type(a.atttypid, a.atttypmod) INTO v_pending
    FROM pg_attribute a
   WHERE a.attrelid = 'public.cashier_pending_devices'::regclass AND a.attname = 'secret_hash';
  SELECT format_type(a.atttypid, a.atttypmod) INTO v_device
    FROM pg_attribute a
   WHERE a.attrelid = 'public.cashier_devices'::regclass AND a.attname = 'secret_hash';
  ASSERT v_pending = v_device,
    '1083 z1: the pending hash is ' || coalesce(v_pending, '?') || ' but the device hash is ' || coalesce(v_device, '?') || ': one secret, one type';
  ASSERT v_pending = 'bytea', '1083 z2: the pending hash is ' || coalesce(v_pending, '?') || ', not bytea';
END $$;

-- 1-4: the happy path, the retry, and the secret at rest
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_uid uuid := current_setting('z1083.active')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true);

  r := public.cashier_enrol_pending_device('local-abc123', 'كاشير المحل');
  ASSERT (r->>'ok')::boolean, '1083 a: enrolment refused: ' || r::text;
  ASSERT length(COALESCE(r->>'device_secret', '')) >= 32, '1083 b: no secret returned: ' || r::text;
  PERFORM set_config('z1083.secret', r->>'device_secret', true);
  PERFORM set_config('z1083.pending', r->>'pending_device_id', true);

  -- A retry mints nothing: the caller already holds a live credential for this shop.
  r := public.cashier_enrol_pending_device('local-abc123', 'كاشير المحل');
  ASSERT (r->>'ok')::boolean = false, '1083 c: a second credential was minted: ' || r::text;
  ASSERT r->>'reason' = 'ALREADY_ENROLLED', '1083 d: wrong reason: ' || r::text;
  ASSERT r->>'device_secret' IS NULL, '1083 e: the refusal carried a secret: ' || r::text;
END $$;
RESET ROLE;

DO $$
DECLARE
  v_salt bytea;
  v_hash bytea;
  v_secret text := current_setting('z1083.secret');
  v_rows integer;
BEGIN
  SELECT count(*) INTO v_rows FROM public.cashier_pending_devices
   WHERE user_id = current_setting('z1083.active')::uuid;
  ASSERT v_rows = 1, '1083 f: expected one row after the retry, found ' || v_rows;

  SELECT secret_salt, secret_hash INTO v_salt, v_hash
    FROM public.cashier_pending_devices WHERE id = current_setting('z1083.pending')::uuid;
  ASSERT v_hash <> convert_to(v_secret, 'UTF8'), '1083 g: the secret is stored in the clear';
  ASSERT v_hash = public._cashier_device_secret_hash(v_salt, v_secret),
    '1083 h: the stored hash is not the one the claim will recompute';

  ASSERT (SELECT claimed_at IS NULL FROM public.cashier_pending_devices
           WHERE id = current_setting('z1083.pending')::uuid), '1083 i: a new row is already claimed';
  ASSERT (SELECT expires_at > now() + interval '6 days' FROM public.cashier_pending_devices
           WHERE id = current_setting('z1083.pending')::uuid), '1083 j: the expiry is not the stated lifetime';
END $$;

-- 5-6: expiry frees the shop to enrol again, and the expired row is gone
UPDATE public.cashier_pending_devices SET expires_at = now() - interval '1 minute'
 WHERE id = current_setting('z1083.pending')::uuid;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_uid uuid := current_setting('z1083.active')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true);
  r := public.cashier_enrol_pending_device('local-abc123', 'كاشير المحل');
  ASSERT (r->>'ok')::boolean, '1083 k: an expired credential blocked re-enrolment: ' || r::text;
  PERFORM set_config('z1083.pending2', r->>'pending_device_id', true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_rows integer;
BEGIN
  SELECT count(*) INTO v_rows FROM public.cashier_pending_devices
   WHERE user_id = current_setting('z1083.active')::uuid;
  ASSERT v_rows = 1, '1083 l: the expired row was not cleared, ' || v_rows || ' row(s) left';
END $$;

-- 7-8: the cap, then a refusal that names the value sent and not the format it wanted
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_uid uuid := current_setting('z1083.active')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true);
  r := public.cashier_enrol_pending_device('local-second', 'كاشير تاني');
  ASSERT (r->>'ok')::boolean, '1083 m: the second shop was refused: ' || r::text;

  r := public.cashier_enrol_pending_device('local-third', 'كاشير تالت');
  ASSERT (r->>'ok')::boolean = false, '1083 n: the cap did not hold: ' || r::text;
  ASSERT r->>'reason' = 'TOO_MANY_PENDING_DEVICES', '1083 o: wrong reason at the cap: ' || r::text;

  r := public.cashier_enrol_pending_device('9f1c2f5e-1111-4000-8000-000000000000', 'كاشير');
  ASSERT (r->>'ok')::boolean = false, '1083 p: a platform id was enrolled: ' || r::text;
  ASSERT r->>'reason' = 'NOT_LOCAL_SHOP_ID', '1083 q: wrong reason for a platform id: ' || r::text;
  ASSERT r->>'local_shop_id' = '9f1c2f5e-1111-4000-8000-000000000000',
    '1083 r: the refusal did not name the value sent: ' || r::text;
END $$;
RESET ROLE;

-- 9: an account that is not active gets nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_uid uuid := current_setting('z1083.suspended')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true);
  r := public.cashier_enrol_pending_device('local-suspended', 'كاشير');
  ASSERT (r->>'ok')::boolean = false, '1083 s: a suspended account was enrolled: ' || r::text;
  ASSERT r->>'reason' = 'ACCOUNT_NOT_ACTIVE', '1083 t: wrong reason: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_pending_devices
                      WHERE user_id = current_setting('z1083.suspended')::uuid),
    '1083 u: a refused enrolment left a row behind';
END $$;

ROLLBACK;
