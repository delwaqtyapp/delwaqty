-- Run after 1084. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- The claim is the moment a PC's queue becomes the platform's money, so these checks are
-- about what it must NOT do: mint a second device or merchant on a retry, extend a
-- credential, or let a caller tell "wrong secret" from "no such row".
--
-- What it deliberately does not check: what type the shop ends up with. That belongs to
-- cashier_create_shop, and on a database whose body predates 1082 an unknown type is
-- rewritten to 'general' rather than refused - a difference between two databases, not
-- something this file can assert from inside one.
BEGIN;

CREATE TEMP TABLE t1084 (claimant uuid, stranger uuid) ON COMMIT DROP;
INSERT INTO t1084 VALUES (gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT claimant, 'z1084.claimant@example.invalid' FROM t1084
  UNION ALL SELECT stranger, 'z1084.stranger@example.invalid' FROM t1084;

UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT claimant FROM t1084 UNION SELECT stranger FROM t1084);

SELECT set_config('z1084.claimant', claimant::text, true),
       set_config('z1084.stranger', stranger::text, true)
  FROM t1084;

-- 1: enrol a credential for a shop that exists only on the PC
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.claimant'), true);
  r := public.cashier_enrol_pending_device('local-claim1', 'كاشير المحل');
  ASSERT (r->>'ok')::boolean, '1084 a: enrolment refused: ' || r::text;
  PERFORM set_config('z1084.pending', r->>'pending_device_id', true);
  PERFORM set_config('z1084.secret', r->>'device_secret', true);
END $$;
RESET ROLE;

-- 2-3: the claim creates the shop and a device for it, and records both on the row
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.claimant'), true);
  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       current_setting('z1084.secret'), 'بقالة النور', 'grocery');
  ASSERT (r->>'ok')::boolean, '1084 b: the claim was refused: ' || r::text;
  ASSERT (r->>'already_claimed')::boolean = false, '1084 c: a fresh claim answered as a replay: ' || r::text;
  ASSERT r->>'merchant_id' IS NOT NULL AND r->>'device_id' IS NOT NULL, '1084 d: no ids: ' || r::text;
  PERFORM set_config('z1084.merchant', r->>'merchant_id', true);
  PERFORM set_config('z1084.device', r->>'device_id', true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_row public.cashier_pending_devices;
  v_merchant uuid;
  v_devices integer;
BEGIN
  SELECT * INTO v_row FROM public.cashier_pending_devices
   WHERE id = current_setting('z1084.pending')::uuid;
  ASSERT v_row.claimed_at IS NOT NULL, '1084 e: the row was not marked claimed';
  ASSERT v_row.claimed_merchant_id::text = current_setting('z1084.merchant'),
    '1084 f: the row did not record the merchant it was claimed for';
  ASSERT v_row.claimed_device_id::text = current_setting('z1084.device'),
    '1084 g: the row did not record the device it created';

  SELECT merchant_id INTO v_merchant FROM public.cashier_devices
   WHERE id = current_setting('z1084.device')::uuid;
  ASSERT v_merchant::text = current_setting('z1084.merchant'),
    '1084 h: the device was registered for a different merchant';

  SELECT count(*) INTO v_devices FROM public.cashier_devices
   WHERE merchant_id = current_setting('z1084.merchant')::uuid;
  ASSERT v_devices = 1, '1084 i: expected one device for the merchant, found ' || v_devices;
END $$;

-- 4-5: the replay answers with what the row recorded, and creates nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.claimant'), true);
  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       current_setting('z1084.secret'), 'بقالة النور', 'grocery');
  ASSERT (r->>'ok')::boolean, '1084 j: the replay was refused: ' || r::text;
  ASSERT (r->>'already_claimed')::boolean, '1084 k: the replay was not marked: ' || r::text;
  ASSERT r->>'merchant_id' = current_setting('z1084.merchant'), '1084 l: the replay named a different merchant: ' || r::text;
  ASSERT r->>'device_id' = current_setting('z1084.device'), '1084 m: the replay named a different device: ' || r::text;
END $$;
RESET ROLE;

DO $$
DECLARE
  v_devices integer;
  v_merchants integer;
BEGIN
  SELECT count(*) INTO v_devices FROM public.cashier_devices
   WHERE merchant_id = current_setting('z1084.merchant')::uuid;
  ASSERT v_devices = 1, '1084 n: the replay minted a second device (' || v_devices || ')';
  SELECT count(*) INTO v_merchants FROM public.merchants
   WHERE owner_user_id = current_setting('z1084.claimant')::uuid;
  ASSERT v_merchants = 1, '1084 o: the replay minted a second merchant (' || v_merchants || ')';
END $$;

-- 6-7: a wrong secret and a stranger's row give the same refusal, and create nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.claimant'), true);
  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       'not-the-secret', 'بقالة تانية', 'grocery');
  ASSERT (r->>'ok')::boolean = false, '1084 p: a wrong secret claimed the shop: ' || r::text;
  ASSERT r->>'reason' = 'DEVICE_PROOF_INVALID', '1084 q: wrong reason for a wrong secret: ' || r::text;
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.stranger'), true);
  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       current_setting('z1084.secret'), 'محل الغريب', 'grocery');
  ASSERT (r->>'ok')::boolean = false, '1084 r: a stranger claimed another account''s shop: ' || r::text;
  ASSERT r->>'reason' = 'DEVICE_PROOF_INVALID', '1084 s: the stranger learned the difference: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = current_setting('z1084.stranger')::uuid),
    '1084 t: a refused claim created a shop for the stranger';
END $$;

-- 7b-7c: a claim with no type is refused rather than given 'general'
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.claimant'), true);
  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       current_setting('z1084.secret'), 'بقالة بلا نوع', '');
  ASSERT (r->>'ok')::boolean = false, '1084 p2: an empty type was accepted: ' || r::text;
  ASSERT r->>'reason' = 'TYPE_REQUIRED', '1084 p3: wrong reason for an empty type: ' || r::text;

  r := public.cashier_claim_local_shop('local-claim1', current_setting('z1084.pending')::uuid,
                                       current_setting('z1084.secret'), 'بقالة بلا نوع', NULL);
  ASSERT (r->>'ok')::boolean = false, '1084 p4: a null type was accepted: ' || r::text;
  ASSERT r->>'reason' = 'TYPE_REQUIRED', '1084 p5: wrong reason for a null type: ' || r::text;
END $$;
RESET ROLE;

-- 8: an expired credential is refused by name, not silently renewed
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.stranger'), true);
  r := public.cashier_enrol_pending_device('local-claim2', 'كاشير تاني');
  ASSERT (r->>'ok')::boolean, '1084 u: enrolment refused: ' || r->text;
  PERFORM set_config('z1084.pending2', r->>'pending_device_id', true);
  PERFORM set_config('z1084.secret2', r->>'device_secret', true);
END $$;
RESET ROLE;

UPDATE public.cashier_pending_devices SET expires_at = now() - interval '1 minute'
 WHERE id = current_setting('z1084.pending2')::uuid;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('z1084.stranger'), true);
  r := public.cashier_claim_local_shop('local-claim2', current_setting('z1084.pending2')::uuid,
                                       current_setting('z1084.secret2'), 'محل متأخر', 'grocery');
  ASSERT (r->>'ok')::boolean = false, '1084 v: an expired credential claimed a shop: ' || r::text;
  ASSERT r->>'reason' = 'DEVICE_ENROLMENT_EXPIRED', '1084 w: wrong reason for an expired credential: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = current_setting('z1084.stranger')::uuid),
    '1084 x: an expired credential still created a shop';
  ASSERT (SELECT claimed_at IS NULL FROM public.cashier_pending_devices
           WHERE id = current_setting('z1084.pending2')::uuid), '1084 y: the expired row was marked claimed';
END $$;

ROLLBACK;
