-- Run after 533/535 and 544. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
SELECT plan(1);

-- superuser fixture setup (authenticated has no table grants on financial tables)
INSERT INTO auth.users(id,email)
SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[
  'a4400000-0000-4000-8000-000000000001'::uuid, -- ow  platform owner
  'a4400000-0000-4000-8000-000000000002'::uuid, -- ow2 platform owner who also owns a shop
  'a4400000-0000-4000-8000-000000000003'::uuid, -- mo  merchant
  'a4400000-0000-4000-8000-000000000004'::uuid, -- mo2 other merchant
  'a4400000-0000-4000-8000-000000000005'::uuid  -- s   stranger
]) x;
INSERT INTO public.users(id,email,role,full_name,phone)
SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010004'||lpad((row_number() over ())::text,5,'0')
FROM unnest(ARRAY[
  'a4400000-0000-4000-8000-000000000001'::uuid,'a4400000-0000-4000-8000-000000000002'::uuid,
  'a4400000-0000-4000-8000-000000000003'::uuid,'a4400000-0000-4000-8000-000000000004'::uuid,
  'a4400000-0000-4000-8000-000000000005'::uuid
]) x ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role = 'owner' WHERE id IN (
  'a4400000-0000-4000-8000-000000000001'::uuid, 'a4400000-0000-4000-8000-000000000002'::uuid);
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude) VALUES
  ('a4400000-0000-4000-8000-000000000011', 'a4400000-0000-4000-8000-000000000003', 'Topup One', 15, 20, 'active', true,30.0444,31.2357),
  ('a4400000-0000-4000-8000-000000000012', 'a4400000-0000-4000-8000-000000000002', 'Topup Two', 15, 20, 'active', true,30.0444,31.2357),
  ('a4400000-0000-4000-8000-000000000013', 'a4400000-0000-4000-8000-000000000004', 'Topup Three', 15, 20, 'active', true,30.0444,31.2357);
INSERT INTO public.merchant_commission_topups(id, merchant_id, amount, requested_by)
VALUES ('a4400000-0000-4000-8000-000000000021', 'a4400000-0000-4000-8000-000000000012', 50,
        'a4400000-0000-4000-8000-000000000002');

-- storage fixture: the proofs bucket, an unrelated bucket with its own policy, and objects
INSERT INTO storage.buckets (id, name) VALUES ('topup-proofs','topup-proofs') ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name) VALUES ('probe-bucket-544','probe-bucket-544') ON CONFLICT (id) DO NOTHING;
CREATE POLICY probe_544_select ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
  USING (bucket_id = 'probe-bucket-544');
INSERT INTO storage.objects (bucket_id, name) VALUES
  ('topup-proofs', 'a4400000-0000-4000-8000-000000000003/proof1.jpg'),   -- merchant submitted proof (referenced below)
  ('topup-proofs', 'a4400000-0000-4000-8000-000000000003/free.jpg'),    -- merchant object never referenced
  ('topup-proofs', 'a4400000-0000-4000-8000-000000000001/reply1.jpg'),  -- owner reply (referenced below)
  ('probe-bucket-544', 'probe.txt');

SELECT lives_ok($test$
DO $fixture$
DECLARE
  ow  uuid := 'a4400000-0000-4000-8000-000000000001';
  ow2 uuid := 'a4400000-0000-4000-8000-000000000002';
  mo  uuid := 'a4400000-0000-4000-8000-000000000003';
  mo2 uuid := 'a4400000-0000-4000-8000-000000000004';
  s   uuid := 'a4400000-0000-4000-8000-000000000005';
  m1  uuid := 'a4400000-0000-4000-8000-000000000011';
  id1 uuid; id2 uuid; id3 uuid; id5 uuid;
  id4 uuid := 'a4400000-0000-4000-8000-000000000021';
  v jsonb; n int;
BEGIN
  -- merchant files two requests, the first with its transfer proof object
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  id1 := (public.merchant_request_commission_topup(100, 'r1', mo::text || '/proof1.jpg', NULL, 'key-544-0001')->>'id')::uuid;
  id2 := (public.merchant_request_commission_topup(100, 'r2', NULL, NULL, 'key-544-0002')->>'id')::uuid;
  id3 := (public.merchant_request_commission_topup(100, 'r3', NULL, NULL, 'key-544-0003')->>'id')::uuid;

  -- submitted proof is frozen immediately: no update, delete or upsert overwrite
  UPDATE storage.objects SET metadata = '{"x":1}' WHERE name = mo::text || '/proof1.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced proof updated'; END IF;
  -- Let storage.protect_delete step aside so row security is what is tested.
  PERFORM set_config('storage.allow_delete_query', 'true', true);
  DELETE FROM storage.objects WHERE name = mo::text || '/proof1.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced proof deleted'; END IF;
  -- upsert shape without ON CONFLICT: the CI storage.objects has no
  -- (bucket_id, name) unique constraint (42P10). Insert-if-absent then
  -- update; both must no-op on the frozen referenced proof.
  INSERT INTO storage.objects (bucket_id, name)
  SELECT 'topup-proofs', mo::text || '/proof1.jpg'
  WHERE NOT EXISTS (SELECT 1 FROM storage.objects
                    WHERE bucket_id = 'topup-proofs' AND name = mo::text || '/proof1.jpg');
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced proof overwritten by insert'; END IF;
  UPDATE storage.objects SET metadata = '{"y":1}'
  WHERE bucket_id = 'topup-proofs' AND name = mo::text || '/proof1.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced proof overwritten by update'; END IF;
  IF (SELECT metadata FROM storage.objects WHERE name = mo::text || '/proof1.jpg') IS NOT NULL
     AND (SELECT metadata->>'x' FROM storage.objects WHERE name = mo::text || '/proof1.jpg') = '1' THEN
    RAISE EXCEPTION 'referenced proof metadata changed'; END IF;
  -- an unreferenced own object is still fully writable
  UPDATE storage.objects SET metadata = '{"ok":1}' WHERE name = mo::text || '/free.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 1 THEN RAISE EXCEPTION 'unreferenced own object not writable: %', n; END IF;

  -- owner approves a LOWER actually-received amount with a short reason and a reply screenshot
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.admin_review_commission_topup(id1, true, 'received less', 80, ow::text || '/reply1.jpg');
  IF NOT (v->>'ok')::boolean OR (v->>'approved_amount')::numeric <> 80 THEN RAISE EXCEPTION 'lower approve %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT status FROM public.merchant_commission_topups WHERE id = id1) <> 'approved'
     OR (SELECT approved_amount FROM public.merchant_commission_topups WHERE id = id1) <> 80
     OR (SELECT review_proof_path FROM public.merchant_commission_topups WHERE id = id1) <> ow::text || '/reply1.jpg'
  THEN RAISE EXCEPTION 'state after approve'; END IF;
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 80 THEN RAISE EXCEPTION 'balance after lower approve'; END IF;
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE merchant_id = m1 AND kind = 'topup' AND order_id = id1 AND amount = 80) <> 1 THEN RAISE EXCEPTION 'ledger row'; END IF;

  -- the owner list shows credited-versus-requested and the review trail
  PERFORM set_config('role','authenticated',true);
  v := public.owner_list_commission_topups('approved', 10);
  IF (v->'topups'->0->>'approved_amount')::numeric <> 80 OR (v->'topups'->0->>'amount')::numeric <> 100
     OR v->'topups'->0->>'review_reason' <> 'received less' THEN RAISE EXCEPTION 'list trail %', v; END IF;

  -- referenced owner reply is frozen for the owner too
  UPDATE storage.objects SET metadata = '{"z":1}' WHERE name = ow::text || '/reply1.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced reply updated by owner'; END IF;
  PERFORM set_config('storage.allow_delete_query', 'true', true);
  DELETE FROM storage.objects WHERE name = ow::text || '/reply1.jpg';
  GET DIAGNOSTICS n = ROW_COUNT; IF n <> 0 THEN RAISE EXCEPTION 'referenced reply deleted by owner'; END IF;
  PERFORM set_config('role','none',true);

  -- storage reads with the real querying role: own proof and own reply visible to the merchant,
  -- another merchant sees neither, a stranger sees only the unrelated bucket, and no query errors
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM storage.objects WHERE name = mo::text || '/proof1.jpg';
  IF n <> 1 THEN RAISE EXCEPTION 'merchant cannot read own proof: %', n; END IF;
  SELECT count(*) INTO n FROM storage.objects WHERE name = ow::text || '/reply1.jpg';
  IF n <> 1 THEN RAISE EXCEPTION 'merchant cannot read own reply: %', n; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'topup-proofs';
  IF n <> 0 THEN RAISE EXCEPTION 'other merchant sees proofs: %', n; END IF;
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  SELECT count(*) INTO n FROM storage.objects;
  IF n <> 1 THEN RAISE EXCEPTION 'stranger storage visibility: %', n; END IF; -- probe.txt only, no error
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'probe-bucket-544';
  IF n <> 1 THEN RAISE EXCEPTION 'unrelated bucket read broken: %', n; END IF;

  -- the merchant reads their own outcome: credited amount and review trail
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_list_commission_topups(NULL, 10);
  IF NOT (v->>'ok')::boolean OR jsonb_array_length(v->'topups') <> 3
     OR (SELECT count(*) FROM jsonb_array_elements(v->'topups') e
         WHERE e->>'id' = id1::text AND (e->>'approved_amount')::numeric = 80
           AND e->>'review_reason' = 'received less' AND e->>'status' = 'approved'
           AND e->>'review_proof_path' = ow::text || '/reply1.jpg') <> 1 THEN RAISE EXCEPTION 'merchant list %', v; END IF;
  -- a member with no shop cannot read anything
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  IF (public.merchant_list_commission_topups(NULL, 10)->>'ok')::boolean THEN RAISE EXCEPTION 'stranger list'; END IF;

  -- repeat call returns the stored result, never a second credit
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  v := public.admin_review_commission_topup(id1, true, 'received less', 80, ow::text || '/reply1.jpg');
  IF NOT (v->>'duplicate')::boolean OR (v->>'approved_amount')::numeric <> 80 THEN RAISE EXCEPTION 'repeat %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE merchant_id = m1 AND kind = 'topup') <> 1 THEN RAISE EXCEPTION 'double credit'; END IF;
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 80 THEN RAISE EXCEPTION 'balance moved'; END IF;
  -- even a direct ledger post with the same key is refused by the unique index
  IF public._mwallet_post(m1, 'topup', 80, id1, 'dup', ow) IS NOT NULL THEN RAISE EXCEPTION 'unique key bypassed'; END IF;
  PERFORM set_config('role','authenticated',true);

  -- two pending claims can share the SAME reference text: no blocking and no
  -- override, but the owner list surfaces the prior reviewed claims as context
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  id5 := (public.merchant_request_commission_topup(50, 'r1', NULL, NULL, 'key-544-0005')->>'id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.owner_list_commission_topups('pending', 10);
  IF (SELECT count(*) FROM jsonb_array_elements(v->'topups') e
      WHERE e->>'id' = id5::text AND jsonb_array_length(e->'prior_claims') = 1
        AND e->'prior_claims'->0->>'id' = id1::text) <> 1 THEN RAISE EXCEPTION 'list prior claims %', v; END IF;
  v := public.admin_review_commission_topup(id5, true, 'verified against receipt', 50);
  IF NOT (v->>'ok')::boolean OR (v->>'approved_amount')::numeric <> 50 THEN RAISE EXCEPTION 'plain approve with shared reference %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 130 THEN RAISE EXCEPTION 'balance after second claim'; END IF;
  PERFORM set_config('role','authenticated',true);

  -- validation of the review inputs
  IF public.admin_review_commission_topup(id2, true, NULL, 150)->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'over requested'; END IF;
  IF public.admin_review_commission_topup(id2, true)->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'missing amount'; END IF;
  IF public.admin_review_commission_topup(id2, true, NULL, 90)->>'code' <> 'REASON_REQUIRED' THEN RAISE EXCEPTION 'partial without reason'; END IF;
  IF public.admin_review_commission_topup(id2, false)->>'code' <> 'REASON_REQUIRED' THEN RAISE EXCEPTION 'reject without reason'; END IF;
  IF public.admin_review_commission_topup(id2, true, NULL, 90.001)->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'scale'; END IF;
  v := public.admin_review_commission_topup(id2, false, 'no matching transfer');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'reject %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT status FROM public.merchant_commission_topups WHERE id = id2) <> 'rejected'
     OR (SELECT approved_amount FROM public.merchant_commission_topups WHERE id = id2) IS NOT NULL THEN RAISE EXCEPTION 'reject state'; END IF;

  -- request fields immutable; reviewed rows immutable
  BEGIN UPDATE public.merchant_commission_topups SET amount = 999 WHERE id = id3; RAISE EXCEPTION 'amount changed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'IMMUTABLE_REQUEST' THEN RAISE; END IF; END;
  BEGIN UPDATE public.merchant_commission_topups SET review_reason = 'changed' WHERE id = id2; RAISE EXCEPTION 'reviewed changed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'INVALID_STATE' THEN RAISE; END IF; END;

  -- a reply screenshot must be an existing object under the reviewer's own prefix
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  IF public.admin_review_commission_topup(id3, true, NULL, 100, ow::text || '/missing.jpg')->>'code' <> 'INVALID_PROOF' THEN RAISE EXCEPTION 'missing reply object'; END IF;
  IF public.admin_review_commission_topup(id3, true, NULL, 100, mo::text || '/other.jpg')->>'code' <> 'INVALID_PROOF' THEN RAISE EXCEPTION 'foreign reply prefix'; END IF;

  -- the platform owner who also owns the shop cannot review its request
  PERFORM set_config('request.jwt.claim.sub', ow2::text, true);
  BEGIN PERFORM public.admin_review_commission_topup(id4, true, NULL, 50); RAISE EXCEPTION 'same-owner review';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  -- a stranger cannot review
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  BEGIN PERFORM public.admin_review_commission_topup(id3, true, NULL, 100); RAISE EXCEPTION 'stranger review';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  -- anon is denied by the ACL
  PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('role','anon',true);
  BEGIN PERFORM public.admin_review_commission_topup(id3, true, NULL, 100); RAISE EXCEPTION 'anon review';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- anon cannot call the storage helpers either
  BEGIN PERFORM public._can_read_topup_reply('x/y.jpg'); RAISE EXCEPTION 'anon helper read';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public._topup_proof_locked('x/y.jpg'); RAISE EXCEPTION 'anon helper lock';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- anonymous storage calls fail closed with a clean RLS denial: no helper
  -- permission errors (the 411 regression class) and no cross-bucket leakage
  SELECT count(*) INTO n FROM storage.objects; -- must not raise
  BEGIN
    INSERT INTO storage.objects (bucket_id, name) VALUES ('topup-proofs', 'a4400000-0000-4000-8000-000000000003/anon.jpg');
    RAISE EXCEPTION 'anon proof write allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM ILIKE '%_is_owner_uid%' OR SQLERRM ILIKE '%_can_read_topup_reply%' OR SQLERRM ILIKE '%_topup_proof_locked%' THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO storage.objects (bucket_id, name) VALUES ('probe-bucket-544', 'anon.txt');
    RAISE EXCEPTION 'anon unrelated write allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM ILIKE '%_is_owner_uid%' OR SQLERRM ILIKE '%_can_read_topup_reply%' OR SQLERRM ILIKE '%_topup_proof_locked%' THEN RAISE; END IF;
  END;
  -- a malformed object name is a clean denial, never a uuid cast error
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN
    INSERT INTO storage.objects (bucket_id, name) VALUES ('topup-proofs', 'not-a-uuid/x.jpg');
    RAISE EXCEPTION 'malformed prefix write allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'manual top-up review: explicit approved amount, once-only credit, immutable rows and proof objects, owner-only');
SELECT * FROM finish();
ROLLBACK;
