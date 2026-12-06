-- 454: short numeric cashier license keys. Wrapped, rolled back.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); m uuid := gen_random_uuid();
  other uuid := gen_random_uuid(); prober uuid := gen_random_uuid();
  v_r jsonb; v_err text; v_key text; v_code text; v_i int;
  -- A long key of the retired DLWQ1 shape, built so it is obviously a fixture and
  -- not a credential: the secret scanner reads a realistic-looking key here as a
  -- leaked one. Nothing parses this string's internals any more - 455 retired the
  -- long-key path, so any long value answers UNKNOWN_KEY - which is exactly what
  -- this case asserts.
  v_legacy text := 'retired-legacy-long-key-fixture-not-a-credential';
  v_legacy_code text := '999900001111';
  v_lid uuid; v_n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@x.i'),(other,other::text||'@x.i'),(prober,prober::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES (u,u::text||'@x.i','merchant'),(other,other::text||'@x.i','merchant'),(prober,prober::text||'@x.i','customer')
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m,u,'454 shop','grocery');

  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u)::text, true);

  -- A. issue: 12 digit grouped key, stored canonical, trial only for owners
  v_r := public.cashier_license_issue(m, 'trial');
  v_key := v_r->>'license_key'; v_code := v_r->>'short_code';
  ASSERT v_key ~ '^[0-9]{4}-[0-9]{4}-[0-9]{4}$', '454 A1: key shape ' || v_key;
  ASSERT v_code ~ '^[0-9]{12}$' AND replace(v_key,'-','') = v_code, '454 A2: code/key mismatch';
  ASSERT (v_r->>'ok')::boolean AND v_r->>'plan' = 'trial', '454 A3: ' || v_r::text;
  BEGIN PERFORM public.cashier_license_issue(m, 'trial'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'TRIAL_ALREADY_USED', '454 A4: second trial: ' || v_err;
  -- core_annual carries no price and is inactive until 638 sets it; a paid plan that is
  -- actually on sale is what this block is about, so use core_monthly (active, priced).
  BEGIN PERFORM public.cashier_license_issue(m, 'core_monthly'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'PAID_PLANS_REQUIRE_ADMIN', '454 A5: paid plan: ' || v_err;

  -- B. lookup normalization: dashed, spaced, Arabic-Indic, Persian digits
  v_r := public.cashier_license_validate(v_key, 'dev-1');
  ASSERT (v_r->>'ok')::boolean, '454 B1: dashed: ' || v_r::text;
  v_r := public.cashier_license_validate('  ' || substr(v_code,1,4) || ' ' || substr(v_code,5,4) || '  ' || substr(v_code,9,4), 'dev-1');
  ASSERT (v_r->>'ok')::boolean, '454 B2: spaced: ' || v_r::text;
  v_r := public.cashier_license_validate(
    translate(v_key, '0123456789', U&'\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669'), 'dev-1');
  ASSERT (v_r->>'ok')::boolean, '454 B3: arabic-indic: ' || v_r::text;
  v_r := public.cashier_license_validate(
    translate(v_code, '0123456789', U&'\06F0\06F1\06F2\06F3\06F4\06F5\06F6\06F7\06F8\06F9'), 'dev-1');
  ASSERT (v_r->>'ok')::boolean, '454 B4: persian: ' || v_r::text;
  v_r := public.cashier_license_validate(v_key, 'dev-2');
  ASSERT v_r->>'reason' = 'BOUND_TO_OTHER_DEVICE', '454 B5: ' || v_r::text;

  -- C. device_link works with the short key
  v_r := public.cashier_device_link(v_key, 'dev-1');
  ASSERT (v_r->>'ok')::boolean AND v_r->'merchant'->>'name' = '454 shop', '454 C1: ' || v_r::text;

  -- D. the legacy long key is RETIRED. 455_cashier_retire_long_keys rewrote every
  -- license_key to equal short_code and keeps it that way, so a DLWQ1 long key no
  -- longer matches anything and answers UNKNOWN_KEY like any wrong key. The owner
  -- retired the long-key path on purpose (2026-11-26); nothing is launched, so no
  -- shop holds a key that this breaks. Do not "fix" this back to accepting it.
  PERFORM set_config('role','none',true);
  INSERT INTO public.cashier_licenses(merchant_id,license_key,short_code,plan,status,pro)
    VALUES (m, v_legacy, v_legacy_code, 'core_monthly', 'issued', false) RETURNING id INTO v_lid;
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_license_validate(v_legacy, 'dev-L');
  ASSERT coalesce((v_r->>'ok')::boolean, false) IS FALSE AND v_r->>'reason' = 'UNKNOWN_KEY',
    '454 D1: a retired legacy long key validated - 455 retired it on purpose: ' || v_r::text;
  v_r := public.cashier_license_validate(v_legacy_code, 'dev-L');
  ASSERT (v_r->>'ok')::boolean, '454 D2: legacy via short code: ' || v_r::text;
  -- a 12 digit run inside a legacy-looking string is NOT treated as a short code
  v_r := public.cashier_license_validate('DLWQ1.x' || v_legacy_code || 'y.z', 'dev-L');
  ASSERT v_r->>'reason' = 'UNKNOWN_KEY', '454 D3: embedded digits matched: ' || v_r::text;
  PERFORM set_config('role','none',true);
  DELETE FROM public._cashier_key_failures;
  PERFORM set_config('role','authenticated',true);

  -- E. another merchant owner cannot use the key
  PERFORM set_config('request.jwt.claims', json_build_object('sub', other)::text, true);
  v_r := public.cashier_license_validate(v_key, 'dev-9');
  ASSERT v_r->>'reason' = 'NOT_AUTHORIZED', '454 E1: ' || v_r::text;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT count(*) FROM public._cashier_key_failures WHERE user_id = other) = 1, '454 E2: failure not logged';
  PERFORM set_config('role','authenticated',true);

  -- F. throttle: 10 failures per user per hour, then even a right key is refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub', prober)::text, true);
  FOR v_i IN 1..10 LOOP
    v_r := public.cashier_license_validate('00000000' || lpad(v_i::text, 4, '0'), 'dev-p');
    ASSERT v_r->>'reason' = 'UNKNOWN_KEY', '454 F1: attempt ' || v_i || ' ' || v_r::text;
  END LOOP;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO v_n FROM public._cashier_key_failures WHERE user_id = prober;
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_license_validate('000000000099', 'dev-p');
  ASSERT v_r->>'reason' = 'TOO_MANY_ATTEMPTS', '454 F2: not throttled: ' || v_r::text;
  -- someone else's real key while throttled: refused, nothing new recorded
  v_r := public.cashier_license_validate(v_key, 'dev-p');
  ASSERT v_r->>'reason' = 'TOO_MANY_ATTEMPTS', '454 F3: other key not refused while throttled: ' || v_r::text;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT count(*) FROM public._cashier_key_failures WHERE user_id = prober) = v_n,
    '454 F3b: throttled attempts keep adding rows';
  PERFORM set_config('role','authenticated',true);
  -- #297: a THROTTLED OWNER still validates and device-links the own bound key
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  PERFORM set_config('role','none',true);
  INSERT INTO public._cashier_key_failures(user_id) SELECT u FROM generate_series(1, 25);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_license_validate(v_key, 'dev-1');
  ASSERT (v_r->>'ok')::boolean, '454 F4: throttled owner locked out: ' || v_r::text;
  v_r := public.cashier_device_link(v_key, 'dev-1');
  ASSERT (v_r->>'ok')::boolean AND v_r->'merchant'->>'name' = '454 shop', '454 F4b: throttled owner device_link: ' || v_r::text;
  v_r := public.cashier_license_validate(v_legacy_code, 'dev-L');
  ASSERT (v_r->>'ok')::boolean, '454 F4c: throttled owner locked out of his own licence: ' || v_r::text;
  -- but the same throttled owner still cannot guess
  v_r := public.cashier_license_validate('000000000098', 'dev-1');
  ASSERT v_r->>'reason' = 'TOO_MANY_ATTEMPTS', '454 F4d: throttled owner can guess: ' || v_r::text;
  -- failures older than an hour stop counting
  PERFORM set_config('role','none',true);
  UPDATE public._cashier_key_failures SET at = now() - interval '2 hours' WHERE user_id = prober;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', prober)::text, true);
  v_r := public.cashier_license_validate('000000000099', 'dev-p');
  ASSERT v_r->>'reason' = 'UNKNOWN_KEY', '454 F5: old failures still counted: ' || v_r::text;

  -- G. ACL: helpers and the failure log are not reachable by clients
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  BEGIN PERFORM public._cashier_key_fail(u); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G1: key_fail callable: ' || v_err;
  BEGIN PERFORM public._cashier_key_throttled(u); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G2: throttled callable: ' || v_err;
  BEGIN PERFORM public._cashier_normalize_key('1'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G3: normalize callable: ' || v_err;
  BEGIN PERFORM count(*) FROM public._cashier_key_failures; v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G4: failure log readable: ' || v_err;
  PERFORM set_config('role','anon',true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  BEGIN PERFORM public.cashier_license_validate(v_key, 'x'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G5: anon can execute validate: ' || v_err;
  BEGIN PERFORM public.cashier_device_link(v_key, 'x'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G6: anon can execute device_link: ' || v_err;
  BEGIN PERFORM public.cashier_license_issue(m, 'trial'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%permission denied%', '454 G7: anon can execute issue: ' || v_err;
  PERFORM set_config('role','none',true);

  -- H. schema: format check + unique + NOT NULL
  BEGIN INSERT INTO public.cashier_licenses(merchant_id,license_key,short_code,plan) VALUES (m,'k1','12345','core_monthly'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%short_code_format%', '454 H1: ' || v_err;
  -- H2: a repeated short code is refused. 455 mirrors short_code into
  -- license_key and keeps it that way, so a duplicate code is a duplicate on
  -- both key columns and either constraint can fire first - the failure that
  -- brought this case here was cashier_licenses_license_key_key, not
  -- short_code_key. Pinning one constraint's name tests constraint check order,
  -- not behaviour, so this pins the SQLSTATE instead: the write is refused as a
  -- duplicate key on one of the two, and that is the rule.
  BEGIN INSERT INTO public.cashier_licenses(merchant_id,license_key,short_code,plan) VALUES (m,'k2',v_legacy_code,'core_monthly'); v_err := 'NO_ERROR';
  EXCEPTION WHEN unique_violation THEN v_err := SQLERRM; END;
  ASSERT v_err ILIKE '%cashier_licenses_license_key_key%' OR v_err ILIKE '%cashier_licenses_short_code_key%',
    '454 H2: duplicate short code not refused as a duplicate key: ' || v_err;
  -- an insert that omits the short code gets one (existing writers keep working)
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan) VALUES (m,'k3','core_monthly') RETURNING short_code INTO v_code;
  ASSERT v_code ~ '^[0-9]{12}$', '454 H3: no auto short code: ' || coalesce(v_code, 'NULL');
END $$;
SELECT '454 cashier short license keys passed' AS result;
ROLLBACK;
