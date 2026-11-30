-- Run after 533/535 and 544. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
  ow uuid := gen_random_uuid(); ow2 uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); s uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  id1 uuid; id2 uuid; id3 uuid; id4 uuid; v jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,ow2,mo,s]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010004'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,ow2,mo,s]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id IN (ow, ow2);
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, mo, 'Topup One', 15, 20, 'active', true), (m2, ow2, 'Topup Two', 15, 20, 'active', true);
  -- direct fixture insert while still superuser (authenticated has no table grants)
  INSERT INTO public.merchant_commission_topups(id, merchant_id, amount, requested_by) VALUES (gen_random_uuid(), m2, 50, ow2)
    RETURNING id INTO id4;

  -- merchant files two requests
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  id1 := (public.merchant_request_commission_topup(100, 'r1', NULL, NULL, 'key-544-0001')->>'id')::uuid;
  id2 := (public.merchant_request_commission_topup(100, 'r2', NULL, NULL, 'key-544-0002')->>'id')::uuid;
  id3 := (public.merchant_request_commission_topup(100, 'r3', NULL, NULL, 'key-544-0003')->>'id')::uuid;

  -- owner approves a LOWER actually-received amount with a short reason
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.admin_review_commission_topup(id1, true, 'received less', 80);
  IF NOT (v->>'ok')::boolean OR (v->>'approved_amount')::numeric <> 80 THEN RAISE EXCEPTION 'lower approve %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT status FROM public.merchant_commission_topups WHERE id = id1) <> 'approved'
     OR (SELECT approved_amount FROM public.merchant_commission_topups WHERE id = id1) <> 80 THEN RAISE EXCEPTION 'state after approve'; END IF;
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 80 THEN RAISE EXCEPTION 'balance after lower approve'; END IF;
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE merchant_id = m1 AND kind = 'topup' AND order_id = id1 AND amount = 80) <> 1 THEN RAISE EXCEPTION 'ledger row'; END IF;
  -- the owner list shows credited-versus-requested and the review trail
  PERFORM set_config('role','authenticated',true);
  v := public.owner_list_commission_topups('approved', 10);
  IF (v->'topups'->0->>'approved_amount')::numeric <> 80 OR (v->'topups'->0->>'amount')::numeric <> 100
     OR v->'topups'->0->>'review_reason' <> 'received less' THEN RAISE EXCEPTION 'list trail %', v; END IF;
  PERFORM set_config('role','none',true);

  -- the merchant reads their own outcome: credited amount and review trail
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  v := public.merchant_list_commission_topups(NULL, 10);
  IF NOT (v->>'ok')::boolean OR jsonb_array_length(v->'topups') <> 3
     OR (SELECT count(*) FROM jsonb_array_elements(v->'topups') e
         WHERE e->>'id' = id1::text AND (e->>'approved_amount')::numeric = 80
           AND e->>'review_reason' = 'received less' AND e->>'status' = 'approved') <> 1 THEN RAISE EXCEPTION 'merchant list %', v; END IF;
  -- a member with no shop cannot read anything
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  IF (public.merchant_list_commission_topups(NULL, 10)->>'ok')::boolean THEN RAISE EXCEPTION 'stranger list'; END IF;

  -- repeat call returns the stored result, never a second credit
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  v := public.admin_review_commission_topup(id1, true, 'received less', 80);
  IF NOT (v->>'duplicate')::boolean OR (v->>'approved_amount')::numeric <> 80 THEN RAISE EXCEPTION 'repeat %', v; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE merchant_id = m1 AND kind = 'topup') <> 1 THEN RAISE EXCEPTION 'double credit'; END IF;
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 80 THEN RAISE EXCEPTION 'balance moved'; END IF;
  -- even a direct ledger post with the same key is refused by the unique index
  IF public._mwallet_post(m1, 'topup', 80, id1, 'dup', ow) IS NOT NULL THEN RAISE EXCEPTION 'unique key bypassed'; END IF;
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
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF public.admin_review_commission_topup(id3, true, NULL, 100, ow::text || '/missing.jpg')->>'code' <> 'INVALID_PROOF' THEN RAISE EXCEPTION 'missing reply object'; END IF;
  IF public.admin_review_commission_topup(id3, true, NULL, 100, mo::text || '/other.jpg')->>'code' <> 'INVALID_PROOF' THEN RAISE EXCEPTION 'foreign reply prefix'; END IF;

  -- the platform owner who also owns the shop cannot review its request
  PERFORM set_config('request.jwt.claim.sub', ow2::text, true); PERFORM set_config('role','authenticated',true);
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
  PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'manual top-up review: explicit approved amount, once-only credit, immutable evidence, owner-only');
SELECT * FROM finish();
ROLLBACK;
