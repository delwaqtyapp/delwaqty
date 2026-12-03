-- 624: cashier accounts, user subscriptions, owner activation, catalog. Wrapped.
BEGIN;
DO $$
DECLARE
  uo uuid := gen_random_uuid(); uc uuid := gen_random_uuid(); ua uuid := gen_random_uuid();
  um uuid := gen_random_uuid(); ud uuid := gen_random_uuid();
  mshop uuid := gen_random_uuid();
  v jsonb; v_err text; v_n integer; v_code text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (uo,uo::text||'@x.i'),(uc,uc::text||'@x.i'),(ua,ua::text||'@x.i'),(um,um::text||'@x.i'),(ud,ud::text||'@x.i');
  INSERT INTO public.users(id,email,role,username) VALUES
    (uo,uo::text||'@x.i','owner',NULL),
    (uc,uc::text||'@x.i','customer','cashier624cust'),
    (ua,ua::text||'@x.i','admin',NULL),
    (um,um::text||'@x.i','customer','cashier624shop'),
    (ud,ud::text||'@x.i','customer','dup624')
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username;

  -- 624A: public catalog: server prices, unconfirmed ones are NULL, support number set.
  v := public.cashier_plan_catalog();
  ASSERT jsonb_array_length(v->'plans') = 6, '624A: plan count';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_monthly') = 100, '624A: monthly price';
  ASSERT (SELECT (p->>'price_egp') FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_semiannual') IS NULL, '624A: 6 month price must stay unset';
  ASSERT v->'config'->>'support_whatsapp' = '01555570885', '624A: support number';
  ASSERT v->'config'->>'sync_every_days' = '3' AND v->'config'->>'offline_hard_stop_days' = '5', '624A: sync policy';
  ASSERT public.cashier_server_time() IS NOT NULL, '624A: server time';

  -- 624B: register account needs a session and is idempotent.
  BEGIN PERFORM public.cashier_register_account(); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authenticated', '624B: anonymous register: ' || v_err;
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  PERFORM public.cashier_register_account();
  PERFORM public.cashier_register_account();
  ASSERT (SELECT count(*) FROM public.cashier_accounts WHERE user_id = uc) = 1, '624B: not idempotent';

  -- 624C: a customer with no subscription is 'none'.
  ASSERT public.cashier_my_subscription()->>'status' = 'none', '624C: expected none';

  -- 624D: only the platform owner can activate; admin and customer cannot.
  BEGIN PERFORM public.cashier_owner_activate('cashier624cust', 1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'OWNER_ONLY', '624D: customer activated: ' || v_err;
  PERFORM set_config('request.jwt.claim.sub', ua::text, true);
  BEGIN PERFORM public.cashier_owner_activate('cashier624cust', 1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'OWNER_ONLY', '624D: admin activated: ' || v_err;

  -- 624E: owner activates 2 months by username; customer sees it.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_activate('CASHIER624CUST', 2);
  ASSERT (v->>'ok')::boolean AND v->>'plan' = 'core_bimonthly', '624E: plan';
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  v := public.cashier_my_subscription();
  ASSERT v->>'status' = 'active' AND (v->>'days_left')::int BETWEEN 58 AND 62, '624E: days left ' || v::text;

  -- 624F: extension stacks from the current expiry.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  PERFORM public.cashier_owner_activate(uc::text||'@x.i', 1);
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  ASSERT (public.cashier_my_subscription()->>'days_left')::int BETWEEN 88 AND 93, '624F: stacking';

  -- 624G: unknown user and bad months fail clean.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  BEGIN PERFORM public.cashier_owner_activate('nobody-624', 1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'USER_NOT_FOUND', '624G: unknown user: ' || v_err;
  BEGIN PERFORM public.cashier_owner_activate('cashier624cust', 0); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'INVALID_MONTHS', '624G: months 0: ' || v_err;

  -- 624H: a user who becomes a merchant later inherits the license.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (mshop, uc, '624 later shop', 'grocery');
  ASSERT public.cashier_license_check(mshop) IS NULL, '624H: later shop did not inherit the subscription';
  ASSERT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE merchant_id = mshop AND status = 'active'),
    '624H: no shop license row written on merchant insert';

  -- 624I: activating an owner of an existing shop writes a shop license too.
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (gen_random_uuid(), um, '624 existing shop', 'grocery');
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_activate('cashier624shop', NULL);
  ASSERT (v->>'shops_covered')::int = 1, '624I: shop not covered';
  ASSERT v->>'plan' = 'core_lifetime' AND v->>'support_until' IS NOT NULL, '624I: lifetime + support';
  v := public.cashier_owner_activate('cashier624shop', 3);
  ASSERT (v->>'already_lifetime')::boolean, '624I: lifetime must not be shortened';

  -- 624J: the platform owner is exempt and never needs a code.
  ASSERT public.cashier_my_subscription()->>'status' = 'owner_exempt', '624J: owner not exempt';

  -- 624L: owner-made code: owner only, single use, hashed, redeemable by the buyer.
  PERFORM set_config('request.jwt.claim.sub', ud::text, true);
  BEGIN PERFORM public.cashier_owner_create_code(1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'OWNER_ONLY', '624L: customer made a code: ' || v_err;
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_create_code(3);
  v_code := v->>'code';
  ASSERT length(v_code) = 12 AND (v->>'ok')::boolean, '624L: code shape';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_activation_codes WHERE code_hash = v_code),
    '624L: plain code stored';
  PERFORM set_config('request.jwt.claim.sub', ud::text, true);
  v := public.cashier_redeem_code(substr(v_code,1,4)||'-'||substr(v_code,5,4)||'-'||substr(v_code,9,4));
  ASSERT (v->>'ok')::boolean AND v->>'plan' = 'core_quarterly', '624L: redeem: ' || v::text;
  ASSERT (public.cashier_my_subscription()->>'days_left')::int BETWEEN 88 AND 93, '624L: days after redeem';
  v := public.cashier_redeem_code(v_code);
  ASSERT v->>'reason' = 'CODE_USED', '624L: reuse: ' || v::text;
  v := public.cashier_redeem_code('000000000000');
  ASSERT v->>'reason' = 'UNKNOWN_CODE', '624L: unknown';
  -- expired code
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_create_code(1);
  UPDATE public.cashier_activation_codes SET expires_at = now() - interval '1 day'
   WHERE code_hash = encode(sha256(convert_to(v->>'code','utf8')),'hex');
  PERFORM set_config('request.jwt.claim.sub', ua::text, true);
  v := public.cashier_redeem_code(v->>'code');
  ASSERT v->>'reason' = 'CODE_EXPIRED', '624L: expired: ' || v::text;
  -- failure throttle: 10 bad guesses lock the guesser out, even for a good code
  FOR v_n IN 1..11 LOOP PERFORM public.cashier_redeem_code(lpad(v_n::text,12,'1')); END LOOP;
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_create_code(1);
  PERFORM set_config('request.jwt.claim.sub', ua::text, true);
  ASSERT public.cashier_redeem_code(v->>'code')->>'reason' = 'TOO_MANY_ATTEMPTS', '624L: throttle';

  -- 624K: clients cannot write licenses or read the plans table directly.
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.cashier_user_licenses(user_id,plan,source) VALUES (uc,'core_lifetime','code'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '624K: client wrote a license';
  BEGIN PERFORM 1 FROM public.cashier_plans LIMIT 1; v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '624K: client read cashier_plans directly';
  RESET ROLE;
END $$;
ROLLBACK;
