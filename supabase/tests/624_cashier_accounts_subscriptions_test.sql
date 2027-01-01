-- 624: cashier accounts, user subscriptions, owner activation, catalog. Wrapped.
BEGIN;
DO $$
DECLARE
  uo uuid := gen_random_uuid(); uc uuid := gen_random_uuid(); ua uuid := gen_random_uuid();
  um uuid := gen_random_uuid(); ud uuid := gen_random_uuid();
  up uuid := gen_random_uuid(); us uuid := gen_random_uuid(); uq uuid := gen_random_uuid();
  amb1 uuid := gen_random_uuid(); amb2 uuid := gen_random_uuid();
  un uuid := gen_random_uuid();
  mshop uuid := gen_random_uuid(); mshop2 uuid := gen_random_uuid();
  v jsonb; v_err text; v_n integer; v_code text;
  v_from timestamptz; v_lifetime boolean; v_expected timestamptz; v_days integer;
  v_start timestamptz; v_expires timestamptz; v_want timestamptz; v_month timestamptz;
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

  INSERT INTO auth.users(id,email) VALUES
    (up,up::text||'@x.i'),(us,us::text||'@x.i'),(uq,uq::text||'@x.i'),
    (amb1,'amb624@x.i'),(amb2,'AMB624@x.i');
  INSERT INTO public.users(id,email,role,username,phone) VALUES
    (up,up::text||'@x.i','customer','cashier624phone','01011112222'),
    (us,us::text||'@x.i','customer','cashier624susp',NULL),
    (uq,uq::text||'@x.i','customer','cashier624shoponly',NULL),
    (amb1,'amb624@x.i','customer',NULL,NULL),
    (amb2,'AMB624@x.i','customer',NULL,NULL)
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username, phone=EXCLUDED.phone;

  -- 624A: public catalog: every sellable plan carries a server price. 638 put
  -- the 6- and 12-month plans on sale at the owner's prices, and 1293 set the
  -- year to the 840 he decided on 5 Dec (638 had carried his 3 Dec number,
  -- 960). This file asserts the state after every migration, so it carries the
  -- decided number; the catalog is six plans and none of them is NULL.
  v := public.cashier_plan_catalog();
  ASSERT jsonb_array_length(v->'plans') = 6, '624A: plan count';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_monthly') = 100, '624A: monthly price';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_semiannual') = 480, '624A: 6 month price';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_annual') = 840, '624A: 12 month price';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'plans') p
                      WHERE (p->>'price_egp') IS NULL),
    '624A: an unpriced plan must not be offered';
  ASSERT v->'config'->>'support_whatsapp' = '01555570885', '624A: support number';
  ASSERT v->'config'->>'sync_every_days' = '3' AND v->'config'->>'offline_hard_stop_days' = '5', '624A: sync policy';
  ASSERT v->'config'->>'renew_banner_days' = '7', '624A: renew banner days';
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
  -- The bound is DERIVED from the arithmetic _cashier_grant applies, not a window:
  --   v_expires := GREATEST(now(), COALESCE(v_cur, now())) + (months || ' months')::interval
  -- and days_left is ceil((expires - now())/86400). A hardcoded 58..62 is right only while the
  -- grant is a SINGLE month step; a composed grant clamps, and clamping is not addition:
  -- 31 Dec + 2 months = 28 Feb, then + 1 month = 28 Mar, which is 87 days where a direct
  -- 3-month step gives 89. 624F is the composed case and is derived for exactly that reason.
  SELECT max(expires_at) INTO v_from
    FROM public.cashier_user_licenses WHERE user_id = uc AND status = 'active';
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_activate('CASHIER624CUST', 2);
  ASSERT (v->>'ok')::boolean AND v->>'plan' = 'core_bimonthly', '624E: plan';
  v_expected := GREATEST(now(), COALESCE(v_from, now())) + interval '2 months';
  v_days := GREATEST(0, ceil(extract(epoch FROM (v_expected - now())) / 86400.0)::int);
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);
  v := public.cashier_my_subscription();
  ASSERT v->>'status' = 'active' AND (v->>'days_left')::int BETWEEN v_days - 1 AND v_days,
    format('624E: days left %s, but the same month arithmetic gives %s days (expires %s, from %s)',
           v->>'days_left', v_days, v_expected, v_from);

  -- 624F: extension stacks from the current expiry. The base is captured HERE, BEFORE the stacking
  -- call: _cashier_grant INSERTs a new license row rather than updating one, so a max(expires_at)
  -- read after the call returns the row the call just wrote, and the derivation would measure itself.
  -- The query below is the one _cashier_grant uses for v_cur, active rows only, with the same
  -- lifetime check: a lifetime row makes the grant return already_lifetime and stack nothing.
  SELECT max(expires_at), bool_or(expires_at IS NULL) INTO v_from, v_lifetime
    FROM public.cashier_user_licenses
   WHERE user_id = uc AND status = 'active';
  ASSERT NOT COALESCE(v_lifetime, false),
    '624F: the fixture user must not hold a lifetime row, or the stacking call returns already_lifetime and stacks nothing';
  ASSERT v_from > now(),
    '624F: the 2-month license 624E created must expire in the future, or GREATEST() would stack from now() and not from it';

  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  PERFORM public.cashier_owner_activate(uc::text||'@x.i', 1);
  PERFORM set_config('request.jwt.claim.sub', uc::text, true);

  -- The bound is DERIVED from the same month arithmetic _cashier_grant applies to the base above:
  --   expires := GREATEST(now(), COALESCE(v_cur, now())) + (months || ' months')::interval
  -- and days_left is GREATEST(0, ceil((expires - now())/86400)). A hardcoded window encodes the
  -- calendar the test was written in: 88..93 was green on 2026-12-30 and red on 2026-12-31, because
  -- from the 31st the two-month step clamps to 28 Feb and the month after it lands on 28 Mar - 87
  -- days, one fewer than from the 30th. A window wide enough to cover both would only move the
  -- failure to the next month that clamps.
  v_expected := GREATEST(now(), v_from) + interval '1 month';
  v_days := GREATEST(0, ceil(extract(epoch FROM (v_expected - now())) / 86400.0)::int);
  -- now() is the transaction timestamp, so the two calls see the same instant and the numbers agree
  -- exactly; the one-day slack below is for a reference clock that ticks between the grant and the
  -- read, not for the month arithmetic, which is computed rather than assumed.
  ASSERT (public.cashier_my_subscription()->>'days_left')::int BETWEEN v_days - 1 AND v_days,
    format('624F: stacking: days_left %s, but the same month arithmetic gives %s days (expires %s, stacked from %s)',
           public.cashier_my_subscription()->>'days_left', v_days, v_expected, v_from);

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
  -- Derived for the same reason as 624E: a quarterly code is a single 3-month step here, and a
  -- window of 88..93 would stop being true the moment the grant composes with an existing licence.
  SELECT max(expires_at) INTO v_from
    FROM public.cashier_user_licenses WHERE user_id = ud AND status = 'active';
  v := public.cashier_redeem_code(substr(v_code,1,4)||'-'||substr(v_code,5,4)||'-'||substr(v_code,9,4));
  ASSERT (v->>'ok')::boolean AND v->>'plan' = 'core_quarterly', '624L: redeem: ' || v::text;
  v_expected := GREATEST(now(), COALESCE(v_from, now())) + interval '3 months';
  v_days := GREATEST(0, ceil(extract(epoch FROM (v_expected - now())) / 86400.0)::int);
  ASSERT (public.cashier_my_subscription()->>'days_left')::int BETWEEN v_days - 1 AND v_days,
    format('624L: days after redeem %s, but the same month arithmetic gives %s days (expires %s, from %s)',
           public.cashier_my_subscription()->>'days_left', v_days, v_expected, v_from);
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

  -- 624M: the owner can activate by phone, in the shapes he will actually type.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_activate('0101 111 2222', 1);
  ASSERT (v->>'ok')::boolean, '624M: phone with spaces: ' || v::text;
  PERFORM set_config('request.jwt.claim.sub', up::text, true);
  ASSERT public.cashier_my_subscription()->>'status' IS NOT DISTINCT FROM 'active',
    '624M: phone activation not seen';
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  v := public.cashier_owner_activate('+20 101 111 2222', 1);
  ASSERT (v->>'ok')::boolean, '624M: +20 form: ' || v::text;
  BEGIN PERFORM public.cashier_owner_activate('01099998888', 1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'USER_NOT_FOUND', '624M: unknown phone: ' || v_err;

  -- 624N: an identifier matching two accounts is refused, never guessed.
  BEGIN PERFORM public.cashier_owner_activate('amb624@x.i', 1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'AMBIGUOUS_IDENTIFIER', '624N: ambiguity: ' || v_err;

  -- 624O: a revoked code is refused.
  v := public.cashier_owner_create_code(1);
  UPDATE public.cashier_activation_codes SET revoked_at = now()
   WHERE code_hash = encode(sha256(convert_to(v->>'code','utf8')),'hex');
  PERFORM set_config('request.jwt.claim.sub', ud::text, true);
  ASSERT public.cashier_redeem_code(v->>'code')->>'reason' IS NOT DISTINCT FROM 'CODE_REVOKED',
    '624O: revoked code';

  -- 624P: a suspended license is not an active subscription.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  PERFORM public.cashier_owner_activate('cashier624susp', 1);
  UPDATE public.cashier_user_licenses SET status = 'suspended' WHERE user_id = us;
  PERFORM set_config('request.jwt.claim.sub', us::text, true);
  ASSERT public.cashier_my_subscription()->>'status' IS NOT DISTINCT FROM 'none',
    '624P: suspended license counted as active';

  -- 624Q: a license living only on the shop row still entitles its owner.
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (mshop2, uq, '624 shop only', 'grocery');
  INSERT INTO public.cashier_licenses(merchant_id,license_key,short_code,plan,pro,status,activated_at,expires_at)
  VALUES (mshop2,'624000000001','624000000001','core_quarterly',false,'active',now(),now()+interval '20 days');
  -- 624Q derived, not windowed. This grant is a fixed 20-day offset, so there is no month
  -- arithmetic to clamp; the equivalent of deriving it is that the expectation comes from the
  -- expires_at the test itself wrote rather than from a window around it.
  SELECT max(expires_at) INTO v_expires FROM public.cashier_licenses WHERE merchant_id = mshop2;
  v_days := GREATEST(0, ceil(extract(epoch FROM (v_expires - now())) / 86400.0)::int);
  PERFORM set_config('request.jwt.claim.sub', uq::text, true);
  v := public.cashier_my_subscription();
  ASSERT v->>'status' IS NOT DISTINCT FROM 'active' AND (v->>'days_left')::int = v_days,
    format('624Q: shop-only license: days left %s, but the expires_at it was written with gives %s',
           v->>'days_left', v_days);

  -- 624R: registering before the profile row exists is refused cleanly.
  PERFORM set_config('request.jwt.claim.sub', un::text, true);
  BEGIN PERFORM public.cashier_register_account(); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'PROFILE_NOT_READY', '624R: no profile: ' || v_err;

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

  -- 624S and 624T: the month arithmetic PROVEN at both boundaries, not only on the day the suite
  -- runs. Everything above derives its expectation from now(); a derivation that is never
  -- exercised at a boundary has the same weakness as a hardcoded window, one level up. Both cases
  -- below CONTROL the start instead of reading it, and assert the exact expiry - a case that
  -- asserted a range on a 31st start would prove nothing the derivation had not already assumed.

  -- 624S: a start early in a month. The 1st, two months out, at noon; a two-month grant from it
  -- lands on the 1st again, so nothing clamps and the expiry is exact.
  v_start := date_trunc('month', now()) + interval '2 months' + interval '12 hours';
  UPDATE public.cashier_user_licenses SET expires_at = v_start
   WHERE user_id = uc AND status = 'active';
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  PERFORM public.cashier_owner_activate('cashier624cust', 2);
  SELECT max(expires_at) INTO v_expires FROM public.cashier_user_licenses
   WHERE user_id = uc AND status = 'active';
  v_want := v_start + interval '2 months';
  ASSERT v_expires = v_want,
    format('624S: a 2-month grant from the 1st (%s) must expire %s, got %s', v_start, v_want, v_expires);
  ASSERT extract(day FROM v_expires) = 1,
    format('624S: a start on the 1st must not clamp, and the expiry is the %sth', extract(day FROM v_expires));

  -- 624T: a start on a 31st, where the clamp BITES. The month is chosen by the test rather than
  -- assumed, so the case does not rot: the next month that actually has a 31st, at noon, then a
  -- one-month grant, which must land on the last day of a shorter month.
  SELECT min(m) INTO v_month
    FROM generate_series(date_trunc('month', now()) + interval '1 month',
                         date_trunc('month', now()) + interval '18 months',
                         interval '1 month') m
   WHERE extract(day FROM (m + interval '1 month - 1 day')) = 31;
  ASSERT v_month IS NOT NULL, '624T: no 31-day month in the next 18, so the clamp cannot be proven';
  v_start := v_month + interval '30 days' + interval '12 hours';
  UPDATE public.cashier_user_licenses SET expires_at = v_start
   WHERE user_id = uc AND status = 'active';
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  PERFORM public.cashier_owner_activate('cashier624cust', 1);
  SELECT max(expires_at) INTO v_expires FROM public.cashier_user_licenses
   WHERE user_id = uc AND status = 'active';
  v_want := v_start + interval '1 month';
  ASSERT v_expires = v_want,
    format('624T: a 1-month grant from the 31st (%s) must expire %s, got %s', v_start, v_want, v_expires);
  ASSERT extract(day FROM v_expires) < 31,
    format('624T: the clamp must bite - a grant from the 31st landed on the %sth, which means the month had 31 days and nothing was proven',
           extract(day FROM v_expires));
END $$;
ROLLBACK;
