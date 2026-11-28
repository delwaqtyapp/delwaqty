-- Run after 472. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  g uuid := gen_random_uuid(); p1 uuid := gen_random_uuid();
  d uuid := gen_random_uuid(); e uuid := gen_random_uuid(); ch uuid := gen_random_uuid();
  v_msg text; v_r jsonb; v_x text; v_n int;
BEGIN
  -- email sign-up with contact_phone: stored as CONTACT, users.phone stays null
  INSERT INTO auth.users(id, email, raw_user_meta_data) VALUES
    (a, 'z472.a@example.invalid', '{"contact_phone":"01012345678"}'),
    (b, 'z472.b@example.invalid', '{"contact_phone":"01012345678"}'),
    (g, 'z472.g@example.invalid', '{"phone":"01099998888","contact_phone":"garbage"}');
  ASSERT (SELECT contact_phone FROM public.users WHERE id = a) = '+201012345678', '472 a: contact stored normalized';
  ASSERT (SELECT phone IS NULL AND phone_verified_at IS NULL FROM public.users WHERE id = a), '472 b: users.phone empty, unverified';
  -- two accounts may share the same unverified contact number
  ASSERT (SELECT contact_phone FROM public.users WHERE id = b) = '+201012345678', '472 c: duplicate contact allowed';
  -- metadata phone without the proven phone path never reaches users.phone (Google/email abuse)
  ASSERT (SELECT phone IS NULL AND contact_phone IS NULL FROM public.users WHERE id = g), '472 d: untrusted metadata phone ignored, bad contact dropped';
  -- unverified numbers never resolve
  UPDATE public.users SET contact_phone = '+201012345678' WHERE id = a;
  ASSERT public.auth_login_resolve_email('01012345678') IS NULL, '472 e: contact phone resolved';

  -- verified phone resolves by exact normalized value
  INSERT INTO auth.users(id, email, raw_user_meta_data) VALUES (p1, 'phone_201055550999@delwaqty.app', '{"phone":"+201055550999"}');
  ASSERT (SELECT phone_verified_at IS NOT NULL FROM public.users WHERE id = p1), '472 f: phone path stamps verification';
  ASSERT public.auth_login_resolve_email('01055550999') = 'phone_201055550999@delwaqty.app', '472 g: verified phone resolves';
  ASSERT public.auth_login_resolve_email('1055550999') = 'phone_201055550999@delwaqty.app', '472 g2: normalized forms resolve';
  ASSERT public.auth_login_resolve_email('055550999') IS NULL, '472 h: partial/last-digits no longer match';
  ASSERT public.auth_login_resolve_email('01055550998') IS NULL, '472 i: wrong number';

  -- clients cannot move verification or phone or contact_phone directly
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN UPDATE public.users SET phone_verified_at = now() WHERE id = a; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Phone verification is managed%', '472 j: client set phone_verified_at: ' || coalesce(v_msg,'ok');
  BEGIN UPDATE public.users SET phone = '+201012345678' WHERE id = a; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Phone number is managed%', '472 k: client set phone: ' || coalesce(v_msg,'ok');
  BEGIN UPDATE public.users SET contact_phone = '+201000000000' WHERE id = a; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%set_contact_phone%', '472 l: client set contact_phone: ' || coalesce(v_msg,'ok');
  -- RPC path works and validates
  v_r := public.set_contact_phone('010 2222 3333');
  ASSERT (v_r->>'ok')::boolean AND v_r->>'contact_phone' = '+201022223333', '472 m: rpc normalizes';
  v_r := public.set_contact_phone('12345');
  ASSERT NOT (v_r->>'ok')::boolean, '472 n: rpc rejects bad number';
  ASSERT (SELECT phone IS NULL AND phone_verified_at IS NULL FROM public.users WHERE id = a), '472 o: rpc never touches users.phone';
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- ambiguity returns NULL: force two verified rows with the same normalized phone is blocked by the
  -- unique index, so a second account cannot hold the same verified number
  BEGIN
    INSERT INTO auth.users(id, email, raw_user_meta_data) VALUES (c, 'phone_201055550999@delwaqty.app', '{"phone":"+201055550999"}');
    v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NOT NULL, '472 p: second holder of the same verified number refused';
  -- resolver stays closed to client roles
  ASSERT NOT has_function_privilege('authenticated', 'public.auth_login_resolve_email(text)', 'EXECUTE'), '472 q: resolver client-callable';
  ASSERT NOT has_function_privilege('anon', 'public.auth_login_resolve_email(text)', 'EXECUTE'), '472 q2: resolver anon-callable';
  ASSERT has_function_privilege('service_role', 'public.auth_login_resolve_email(text)', 'EXECUTE'), '472 q3: resolver not service-callable';
  ASSERT NOT has_function_privilege('anon', 'public.set_contact_phone(text)', 'EXECUTE'), '472 r: set_contact_phone anon-callable';

  -- R1: a non-stamping definer write to users.phone (what admin_update_member_profile does)
  -- leaves the number UNVERIFIED and unresolvable
  INSERT INTO auth.users(id, email) VALUES (d, 'z472.d@example.invalid');
  UPDATE public.users SET phone = '+201077770001' WHERE id = d;
  ASSERT (SELECT phone_verified_at IS NULL FROM public.users WHERE id = d), '472 t: admin-style phone write stamped verification';
  ASSERT public.auth_login_resolve_email('01077770001') IS NULL, '472 u: admin-set phone resolved';
  -- even when the writer tries to stamp together with a client-style move, clearing the phone clears the stamp
  UPDATE public.users SET phone = NULL WHERE id = p1;
  ASSERT (SELECT phone_verified_at IS NULL FROM public.users WHERE id = p1), '472 v: cleared phone keeps stamp';
  UPDATE public.users SET phone = '+201055550999' WHERE id = p1;
  ASSERT (SELECT phone_verified_at IS NULL FROM public.users WHERE id = p1), '472 w: re-set phone without stamp became verified';
  -- claim_phone_change (verified path) stamps in the same statement
  INSERT INTO auth.users(id, email) VALUES (e, 'z472.e@example.invalid');
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, verified_via, expires_at, challenge)
    VALUES ('+201077770002', '654321', 'phone_change', true, 'webhook', now() + interval '10 minutes', ch);
  PERFORM set_config('request.jwt.claim.sub', e::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_r := public.claim_phone_change('01077770002', ch);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT (v_r->>'ok')::boolean, '472 x: claim_phone_change: ' || v_r::text;
  ASSERT (SELECT phone_verified_at IS NOT NULL FROM public.users WHERE id = e), '472 y: claim did not stamp';
  ASSERT public.auth_login_resolve_email('01077770002') = 'z472.e@example.invalid', '472 z: claimed phone does not resolve';
  -- a client cannot clear or move the stamp either
  PERFORM set_config('request.jwt.claim.sub', e::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN UPDATE public.users SET phone_verified_at = NULL WHERE id = e; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT v_msg LIKE '%Phone verification is managed%', '472 aa: client cleared stamp: ' || coalesce(v_msg,'ok');
  -- backfill rule: auth-confirmed phone counts only when it equals users.phone
  -- (covered by the prod dry-run: 12 with phone, 8 verified, the 8 synthetic phone accounts)
  -- hook: email path with a bad contact_phone is refused, a good one passes
  v_r := public.before_user_created_phone_guard('{"user":{"email":"zz@example.com","user_metadata":{"contact_phone":"123"},"app_metadata":{"provider":"email"}}}'::jsonb);
  IF public.auth_methods()->>'email' = 'true' THEN
    ASSERT v_r ? 'error' AND (v_r->'error'->>'message') LIKE 'PHONE_INVALID%', '472 s: hook accepted bad contact phone';
  END IF;
END $$;
ROLLBACK;
