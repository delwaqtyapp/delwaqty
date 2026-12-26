-- 1427: a shop cannot make itself a pharmacy on the server.
--
-- Failing-first by construction: on the pre-1427 bodies section A
-- creates the pharmacy-typed shop and returns ok, section B flips the
-- shop to 'pharmacy' on a MERCHANT_EDIT approval, and section C's
-- direct conversion lands. After 1427 all three refuse by name,
-- nothing is created or flipped, and section D proves the one
-- sanctioned path still works end to end: submit proof, the owner
-- approves it through decide_pharmacy_license, and only then does
-- the type become 'pharmacy' - on a still-pending shop, which is
-- the state a cashier-created shop is in when its proof is decided.
-- Fixtures roll back.
BEGIN;
DO $$
DECLARE
  v_admin uuid := gen_random_uuid();   -- platform owner: decides licenses and type requests
  v_a uuid := gen_random_uuid();       -- fresh account at the creation door
  v_b uuid := gen_random_uuid();       -- shop owner at the conversion doors
  m_b uuid := gen_random_uuid();
  v_req uuid;
  v jsonb;
  v_err text;
  v_type text;
  v_status text;
  v_sub_at timestamptz;
  v_doc text;
  v_etag text;
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT x, x::text || '@example.invalid' FROM unnest(ARRAY[v_admin, v_a, v_b]) x;
  INSERT INTO public.users(id, email, role, full_name, phone, account_status)
    SELECT x, x::text || '@example.invalid', 'customer', 'Fixture ' || left(x::text, 4),
           '+2010006' || lpad((row_number() over ())::text, 5, '0'), 'active'
      FROM unnest(ARRAY[v_admin, v_a, v_b]) x
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_admin;

  -- ── A. the creation door refuses, creates nothing, poisons nothing ──
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.cashier_create_shop('صيدلية النور', 'pharmacy');
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'PHARMACY_LICENSE_REQUIRED',
    '1427 A: creating a pharmacy-typed shop was not refused by name: ' || v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = v_a),
    '1427 A: the refused creation still wrote a merchant row';
  PERFORM set_config('role', 'authenticated', true);
  v := public.cashier_create_shop('بقالة النور', 'grocery');
  ASSERT (v->>'ok')::boolean AND (v->>'created')::boolean,
    '1427 A: a plain type after the refusal did not create: ' || v::text;
  PERFORM set_config('role', 'none', true);

  -- ── B. the conversion door refuses; the request stays pending ───────
  INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open)
    VALUES (m_b, v_b, '1427 shop', 'general', 'pending', false);
  INSERT INTO public.shop_type_requests(user_id, merchant_id, requested_name)
    VALUES (v_b, m_b, 'صيدلية')
    RETURNING id INTO v_req;

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req, true, 'pharmacy', '1427 fixture');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    '1427 B: approving a flip into pharmacy was not refused by name: ' || coalesce(v_err, '(no error)');
  -- Creating a gated type with the shop flipped into it is the same door.
  v_err := NULL;
  BEGIN
    PERFORM public.admin_decide_shop_type_request(
      v_req, true, 'zz1427_gated', '1427 fixture', 'نوع مقيد', 'Gated type',
      NULL, NULL, NULL, NULL, NULL, NULL, 'pharmacy_license', false);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    '1427 B: creating a pharmacy_license-gated type around the license decision was not refused: '
      || coalesce(v_err, '(no error)');
  PERFORM set_config('role', 'none', true);
  SELECT type INTO v_type FROM public.merchants WHERE id = m_b;
  ASSERT v_type = 'general', '1427 B: the shop flipped anyway, type is ' || coalesce(v_type, 'null');
  SELECT status INTO v_status FROM public.shop_type_requests WHERE id = v_req;
  ASSERT v_status = 'pending', '1427 B: the refused request is not pending, it is ' || coalesce(v_status, 'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_types WHERE key = 'zz1427_gated'),
    '1427 B: the gated type was created despite the refusal';

  -- ── C. the backstop: a direct authenticated conversion refuses ──────
  -- Claims carry the shop owner's uid, as they do inside every
  -- SECURITY DEFINER door; the trigger reads the caller, not the
  -- executing role, so this is the shape update_my_storefront's admin
  -- arm and any future type-writing RPC meet.
  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  v_err := NULL;
  BEGIN
    UPDATE public.merchants SET type = 'pharmacy' WHERE id = m_b;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    '1427 C: a direct conversion to pharmacy was not refused by name: ' || coalesce(v_err, '(no error)');
  SELECT type INTO v_type FROM public.merchants WHERE id = m_b;
  ASSERT v_type = 'general', '1427 C: the direct conversion landed, type is ' || coalesce(v_type, 'null');

  -- ── D. the sanctioned path still flips the type ─────────────────────
  INSERT INTO storage.objects(bucket_id, name, metadata)
    VALUES ('pharmacy-licenses', 'pharmacy_licenses/' || m_b::text || '/proof.pdf',
            jsonb_build_object('eTag', 'etag-1427-1', 'size', 101));
  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.submit_pharmacy_license(
    m_b, 'LIC-1427-1', 'pharmacy_licenses/' || m_b::text || '/proof.pdf');
  ASSERT (v->>'ok')::boolean, '1427 D: submitting license proof failed: ' || v::text;
  PERFORM set_config('role', 'none', true);
  SELECT submitted_at, document_path, document_etag
    INTO v_sub_at, v_doc, v_etag
    FROM public.merchant_pharmacy_licenses WHERE merchant_id = m_b;
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.decide_pharmacy_license(m_b, true, NULL, NULL, v_sub_at, v_doc, v_etag);
  ASSERT (v->>'ok')::boolean AND v->>'status' = 'approved',
    '1427 D: approving the license proof failed: ' || v::text;
  PERFORM set_config('role', 'none', true);
  SELECT type, status INTO v_type, v_status FROM public.merchants WHERE id = m_b;
  ASSERT v_type = 'pharmacy',
    '1427 D: approval did not record the pharmacy type, type is ' || coalesce(v_type, 'null');
  ASSERT v_status = 'pending',
    '1427 D: fixture drift - the shop was meant to still be pending at approval, it is '
      || coalesce(v_status, 'null');

  -- An already-pharmacy shop keeps ordinary writes, same-type resend
  -- included; the guard is about converting in, not about being one.
  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  UPDATE public.merchants SET type = 'pharmacy', name = '1427 pharmacy' WHERE id = m_b;

  RAISE NOTICE '1427 test: all assertions passed';
END $$;
ROLLBACK;
