-- 626: the owner panel resolves an identifier to an account before activating. Wrapped.
BEGIN;
DO $$
DECLARE
  uo uuid := gen_random_uuid(); uc uuid := gen_random_uuid(); up uuid := gen_random_uuid();
  amb1 uuid := gen_random_uuid(); amb2 uuid := gen_random_uuid();
  mshop uuid := gen_random_uuid();
  v jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (uo,uo::text||'@x.i'),(uc,uc::text||'@x.i'),(up,up::text||'@x.i'),
    (amb1,'amb626@x.i'),(amb2,'AMB626@x.i');
  INSERT INTO public.users(id,email,role,username,phone,full_name) VALUES
    (uo,uo::text||'@x.i','owner',NULL,NULL,'Owner 626'),
    (uc,uc::text||'@x.i','customer','resolve626',NULL,'أحمد محمود'),
    (up,up::text||'@x.i','customer','phone626','01022223333','محمود عبد الله'),
    (amb1,'amb626@x.i','customer',NULL,NULL,NULL),
    (amb2,'AMB626@x.i','customer',NULL,NULL,NULL)
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username,
      phone=EXCLUDED.phone, full_name=EXCLUDED.full_name;

  -- 626A: owner only, and a signed-in customer cannot look anyone up.
  BEGIN PERFORM public.cashier_owner_resolve('resolve626'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authenticated', '626A: anonymous: ' || v_err;
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  BEGIN PERFORM public.cashier_owner_resolve('resolve626'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'OWNER_ONLY', '626A: customer resolved an account: ' || v_err;

  -- 626B: by username, by e-mail, by phone - and it says who it is.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_resolve('RESOLVE626');
  ASSERT (v->>'ok')::boolean, '626B: ok flag: ' || v::text;
  ASSERT v->>'user_id' IS NOT DISTINCT FROM uc::text, '626B: username lookup: ' || v::text;
  ASSERT v->>'full_name' IS NOT DISTINCT FROM 'أحمد محمود', '626B: name: ' || v::text;
  ASSERT v->>'email' IS NOT DISTINCT FROM uc::text||'@x.i', '626B: email: ' || v::text;
  v := public.cashier_owner_resolve(uc::text||'@x.i');
  ASSERT v->>'user_id' IS NOT DISTINCT FROM uc::text, '626B: e-mail lookup';
  v := public.cashier_owner_resolve('0102 222 3333');
  ASSERT v->>'user_id' IS NOT DISTINCT FROM up::text, '626B: phone lookup: ' || v::text;
  ASSERT v->>'full_name' IS NOT DISTINCT FROM 'محمود عبد الله', '626B: phone name';

  -- 626C: looking at an account grants nothing.
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  ASSERT public.cashier_my_subscription()->>'status' IS NOT DISTINCT FROM 'none',
    '626C: resolving granted a subscription';

  -- 626D: unknown, ambiguous and empty are refused, never guessed.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  BEGIN PERFORM public.cashier_owner_resolve('nobody-626'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'USER_NOT_FOUND', '626D: unknown: ' || v_err;
  BEGIN PERFORM public.cashier_owner_resolve('amb626@x.i'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'AMBIGUOUS_IDENTIFIER', '626D: ambiguous: ' || v_err;
  BEGIN PERFORM public.cashier_owner_resolve('   '); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'IDENTIFIER_REQUIRED', '626D: empty: ' || v_err;

  -- 626E: an existing subscription and the shops they own are shown.
  PERFORM public.cashier_owner_activate('resolve626', 2);
  INSERT INTO public.merchants(id,owner_user_id,name,type,latitude,longitude) VALUES (mshop, uc, '626 shop', 'grocery',30.0444,31.2357);
  v := public.cashier_owner_resolve('resolve626');
  ASSERT v->>'plan' IS NOT DISTINCT FROM 'core_bimonthly', '626E: plan: ' || v::text;
  ASSERT (v->>'expires_at') IS NOT NULL, '626E: expiry missing: ' || v::text;
  ASSERT NOT (v->>'lifetime')::boolean, '626E: lifetime wrong';
  ASSERT jsonb_array_length(v->'shops') = 1
     AND v->'shops'->0->>'name' IS NOT DISTINCT FROM '626 shop', '626E: shops: ' || v::text;

  -- 626F: lifetime shows as lifetime.
  PERFORM public.cashier_owner_activate('phone626', NULL);
  v := public.cashier_owner_resolve('phone626');
  ASSERT (v->>'lifetime')::boolean, '626F: lifetime flag: ' || v::text;

  -- 626G: a signed-in customer hitting it directly gets OWNER_ONLY, not data.
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.cashier_owner_resolve('resolve626'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  RESET ROLE;
  ASSERT v_err = 'OWNER_ONLY', '626G: authenticated reached past the gate: ' || v_err;

  -- 626H: anon cannot execute it at all.
  SET LOCAL ROLE anon;
  BEGIN PERFORM public.cashier_owner_resolve('resolve626'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  RESET ROLE;
  ASSERT v_err = 'DENIED', '626H: anon reached the resolver';

  -- 626I: the shared resolver is internal - neither role can call it directly,
  -- only the two owner functions that carry their own gate.
  ASSERT NOT has_function_privilege('anon', 'public._cashier_resolve_user(text)', 'EXECUTE'),
    '626I: anon can execute the shared resolver';
  ASSERT NOT has_function_privilege('authenticated', 'public._cashier_resolve_user(text)', 'EXECUTE'),
    '626I: authenticated can execute the shared resolver';

  -- 626J: confirmation and grant cannot drift - the same loosely written phone
  -- resolves to the account the activation then granted.
  DECLARE
    uj uuid := gen_random_uuid();
  BEGIN
    INSERT INTO auth.users(id,email) VALUES (uj, uj::text||'@x.i');
    INSERT INTO public.users(id,email,role,username,phone)
      VALUES (uj, uj::text||'@x.i','customer','same626','01099998888')
      ON CONFLICT (id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username,
        phone=EXCLUDED.phone;
    PERFORM set_config('request.jwt.claim.sub', uo::text, true);
    v := public.cashier_owner_resolve('0109 999 8888');
    ASSERT v->>'user_id' IS NOT DISTINCT FROM uj::text, '626J: resolve phone: ' || v::text;
    PERFORM public.cashier_owner_activate('0109 999 8888', 1);
    v := public.cashier_owner_resolve('SAME626');
    ASSERT v->>'user_id' IS NOT DISTINCT FROM uj::text, '626J: the grant went elsewhere: ' || v::text;
    ASSERT v->>'plan' IS NOT DISTINCT FROM 'core_monthly', '626J: plan: ' || v::text;
  END;

  -- 626K: an account that is gone is refused, never reported as ok with empty
  -- fields (the resolver runs first, and the row read is re-checked).
  DECLARE
    ud uuid := gen_random_uuid();
  BEGIN
    INSERT INTO auth.users(id,email) VALUES (ud, ud::text||'@x.i');
    INSERT INTO public.users(id,email,role,username) VALUES (ud, ud::text||'@x.i','customer','gone626')
      ON CONFLICT (id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username;
    PERFORM set_config('request.jwt.claim.sub', uo::text, true);
    v := public.cashier_owner_resolve('gone626');
    ASSERT (v->>'ok')::boolean, '626K: setup: ' || v::text;
    DELETE FROM public.users WHERE id = ud;
    BEGIN PERFORM public.cashier_owner_resolve('gone626'); v_err := 'NO_ERROR';
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    ASSERT v_err = 'USER_NOT_FOUND', '626K: a deleted account came back as ok: ' || v_err;
  END;
END $$;
ROLLBACK;
