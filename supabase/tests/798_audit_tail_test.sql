-- Run after migration 798. Everything is rolled back.
-- Findings 2, 4, 5, 6, 7 of the 2026-12-05 audit, tested as exploits.
--
-- 1380 note: finding 2's end state moved. 798 constrained the direct
-- INSERT policy so a client could only file a pending, unreviewed
-- request; 1380 then closed direct creation altogether (policy dropped,
-- INSERT revoked from authenticated) because a direct row still
-- bypassed create_topup_request's role refusal, proof-path ownership
-- check, receiver snapshot and owner notification. T0 and T3 below
-- assert the 1380 end state: the forgery refusals T1/T2 stand
-- verbatim, and the legitimate creation T3 used to prove through the
-- table is now proven through the RPC, the only creation door left.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- Fixtures: the audit probes ran against production, so the four ids the DO
-- block uses are the live ones; the same accounts are created here so the
-- assertions exercise real rows. auth.users INSERT fires on_auth_user_created,
-- which makes the public.users row - role and admin/driver membership are set
-- on that row, never inserted by hand.
INSERT INTO auth.users(id, email) VALUES
  ('3c3fefe2-dc29-4468-824a-32d506ed407a', '798-customer@798.invalid'),
  ('56d30ef7-2d1d-423b-86d3-beee7a737061', '798-driver@798.invalid'),
  ('0775ddc0-3544-4c6c-9044-ccea8516b096', '798-admin@798.invalid'),
  ('8a23b719-a923-4a18-bd6e-04972097fb4b', '798-owner@798.invalid');

UPDATE public.users SET role = 'driver', user_type = 'driver'
 WHERE id = '56d30ef7-2d1d-423b-86d3-beee7a737061';
UPDATE public.users SET role = 'admin', user_type = 'admin'
 WHERE id = '0775ddc0-3544-4c6c-9044-ccea8516b096';
UPDATE public.users SET role = 'owner', user_type = 'admin'
 WHERE id = '8a23b719-a923-4a18-bd6e-04972097fb4b';

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
VALUES ('0775ddc0-3544-4c6c-9044-ccea8516b096',
        '8a23b719-a923-4a18-bd6e-04972097fb4b', true);

INSERT INTO public.drivers(user_id, full_name, status, is_verified, is_active,
                           verification_status)
VALUES ('56d30ef7-2d1d-423b-86d3-beee7a737061', '798 Driver', 'offline', true,
        true, 'verified');

-- Fixture: an available provider whose owner is not verified. Created as the
-- session user so the guard and RLS do not apply, and rolled back at the end.
INSERT INTO auth.users(id, email)
VALUES ('79800000-0000-4000-8000-0000000000b1', '798-provider@798.invalid');
UPDATE public.users SET role = 'provider', user_type = 'provider'
 WHERE id = '79800000-0000-4000-8000-0000000000b1';
INSERT INTO public.service_providers(id, user_id, name, category_type, is_available)
VALUES ('79800000-0000-4000-8000-0000000000b2', '79800000-0000-4000-8000-0000000000b1',
        '798 Provider', 'plumbing', true);
-- Fixture: the same owner's second provider, not available. The view already
-- hides it from guests, and the wrapper has to hide it too, or the wrapper is a
-- way round the view for anyone holding the id.
INSERT INTO public.service_providers(id, user_id, name, category_type, is_available)
VALUES ('79800000-0000-4000-8000-0000000000b4', '79800000-0000-4000-8000-0000000000b1',
        '798 Provider Off', 'plumbing', false);

DO $$
DECLARE
  v_cust  uuid := '3c3fefe2-dc29-4468-824a-32d506ed407a';
  v_drv   uuid := '56d30ef7-2d1d-423b-86d3-beee7a737061';
  v_admin uuid := '0775ddc0-3544-4c6c-9044-ccea8516b096';
  v_owner uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_pol   text;
  v_role  text;
  v_j     jsonb;
  v_n     bigint;
  v_ts    timestamptz;
  v_view  public.service_providers_with_effective_pricing;
BEGIN
  -- T0 the direct-insert door is closed (1380 end state for finding 2):
  -- 798's constrained policy is gone and authenticated holds no INSERT,
  -- so no client files a top-up except through create_topup_request.
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname='public' AND tablename='topup_requests' AND policyname='topup_owner_insert';
  ASSERT v_pol IS NULL,
    format('798 FAIL: topup_owner_insert is back - 1380 dropped it: %s', v_pol);
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies
                      WHERE schemaname='public' AND tablename='topup_requests'
                        AND permissive='PERMISSIVE' AND cmd IN ('INSERT','ALL')
                        AND roles && ARRAY['authenticated','anon','public']::name[]),
    '798 FAIL: a permissive direct-insert policy is open on topup_requests';
  ASSERT NOT has_table_privilege('authenticated', 'public.topup_requests', 'INSERT'),
    '798 FAIL: authenticated holds INSERT on topup_requests again';

  -- T1 a forged approved top-up is refused (finding 2)
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, reviewed_by, reviewed_at, receiver_wallet_snapshot, payment_method)
    VALUES (v_cust, 12345, 'approved', v_cust, now(), '{"wallet":"attacker"}'::jsonb, 'instapay');
    RAISE EXCEPTION '798 FAIL: a client could still insert an approved top-up';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- T2 a pending request with a forged receiver is refused too
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, receiver_wallet_snapshot, payment_method)
    VALUES (v_cust, 50, 'pending', '{"wallet":"attacker"}'::jsonb, 'instapay');
    RAISE EXCEPTION '798 FAIL: a client could still forge receiver_wallet_snapshot';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- T3 a plain pending request can no longer be filed directly either
  -- (1380): the table takes no client rows at all. The legitimate
  -- creation 798 protected is proven through the RPC instead, by a
  -- payer role the gate still serves.
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (v_cust, 50, 'pending', 'instapay');
    RAISE EXCEPTION '798 FAIL: a client could still insert a top-up directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT count(*) FROM public.topup_requests WHERE account_id = v_cust) = 0,
    '798 FAIL: a direct insert wrote a topup_requests row';
  PERFORM pg_temp.as_user(v_drv);
  v_j := public.create_topup_request(50::numeric);
  ASSERT v_j->>'ok' = 'true',
    format('798 FAIL: the RPC refused a payer top-up: %s', v_j::text);
  ASSERT (SELECT count(*) FROM public.topup_requests
           WHERE account_id = v_drv AND status = 'pending') = 1,
    '798 FAIL: the RPC did not create exactly one pending request for the driver';

  -- T4 a driver can no longer move their own settlement marker or status
  -- (finding 4), while ordinary profile fields still update
  PERFORM pg_temp.as_user(v_drv);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    UPDATE public.drivers SET settlement_suspended_until = now() + interval '365 days'
     WHERE user_id = v_drv;
    RAISE EXCEPTION '798 FAIL: a driver could still set settlement_suspended_until';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '798 FAIL%' THEN RAISE; END IF;
  END;
  SELECT settlement_suspended_until INTO v_ts FROM public.drivers WHERE user_id = v_drv;
  ASSERT v_ts IS NULL, '798 FAIL: settlement_suspended_until was written by the driver';
  BEGIN
    UPDATE public.drivers SET status = 'active' WHERE user_id = v_drv;
    RAISE EXCEPTION '798 FAIL: a driver could still set status';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '798 FAIL%' THEN RAISE; END IF;
  END;
  UPDATE public.drivers SET full_name = full_name WHERE user_id = v_drv;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 1, format('798 FAIL: ordinary driver profile update blocked (rows %s)', v_n);
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT pg_get_functiondef(p.oid) FROM pg_proc p WHERE p.oid='public.drivers_guard_sensitive_fields()'::regprocedure)
         LIKE '%settlement_suspended_until%', '798 FAIL: guard body lacks settlement_suspended_until';

  -- T5 get_user_role is self-or-admin (finding 5)
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.get_user_role(v_owner);
    RAISE EXCEPTION '798 FAIL: a customer could read another user''s role';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '798 FAIL%' THEN RAISE; END IF;
  END;
  SELECT public.get_user_role(v_cust) INTO v_role;
  ASSERT v_role IS NOT NULL AND v_role <> 'admin', format('798 FAIL: self role lookup returned %s', v_role);
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp.as_user(v_admin);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_user_role(v_cust) INTO v_role;
  ASSERT v_role IS NOT NULL, '798 FAIL: an admin could not read another user''s role';
  EXECUTE 'RESET ROLE';

  -- T6 the badge helper is not anonymous, and the public view still works (6)
  ASSERT NOT has_function_privilege('anon', 'public._user_verified_badge(uuid)', 'EXECUTE'),
    '798 FAIL: anon still holds EXECUTE on _user_verified_badge';
  ASSERT has_function_privilege('authenticated', 'public._user_verified_badge(uuid)', 'EXECUTE'),
    '798 FAIL: authenticated lost EXECUTE on _user_verified_badge';
  PERFORM pg_temp.as_user(NULL);
  EXECUTE 'SET LOCAL ROLE anon';
  BEGIN
    PERFORM public._user_verified_badge(v_owner);
    RAISE EXCEPTION '798 FAIL: anon could still call _user_verified_badge';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '798 FAIL%' THEN RAISE; END IF;
  END;
  -- Read the whole row, not a count: count(*) can be answered without
  -- evaluating the projected columns, so it would pass even if the pricing
  -- columns raised for a guest. Selecting * into a record evaluates every one.
  SELECT * INTO v_view FROM public.service_providers_with_effective_pricing
   WHERE id = '79800000-0000-4000-8000-0000000000b2';
  ASSERT FOUND, '798 FAIL: a guest cannot see an available provider through the public view';
  ASSERT v_view.id = '79800000-0000-4000-8000-0000000000b2',
    '798 FAIL: the public view returned a different row to a guest';
  ASSERT v_view.is_verified IS FALSE,
    '798 FAIL: is_verified did not evaluate for a guest';
  -- the wrapper is the only way a guest reaches pricing, and it exposes the six
  -- pricing fields and nothing else: it must not become a way to read the row
  ASSERT (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(
            public.service_provider_public_pricing('79800000-0000-4000-8000-0000000000b2')) AS k)
         = ARRAY['currency','fixed_price_max','fixed_price_min','fixed_source','hourly_rate','hourly_source']::text[],
    '798 FAIL: the public pricing wrapper returned more than the pricing fields';
  ASSERT NOT has_function_privilege('anon', 'public.service_provider_effective_pricing(uuid)', 'EXECUTE'),
    '798 FAIL: anon can execute service_provider_effective_pricing again';
  ASSERT has_function_privilege('anon', 'public.service_provider_public_pricing(uuid)', 'EXECUTE'),
    '798 FAIL: anon cannot execute the public pricing wrapper';
  -- the wrapper carries the view's visibility rule: a guest gets nothing for a
  -- provider that is not available, and that provider's owner still does
  ASSERT public.service_provider_public_pricing('79800000-0000-4000-8000-0000000000b4') IS NULL,
    '798 FAIL: the wrapper handed a guest pricing for an unavailable provider';
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp.as_user('79800000-0000-4000-8000-0000000000b1');
  EXECUTE 'SET LOCAL ROLE authenticated';
  ASSERT public.service_provider_public_pricing('79800000-0000-4000-8000-0000000000b4') IS NOT NULL,
    '798 FAIL: the owner cannot reach his own unavailable provider pricing through the wrapper';
  EXECUTE 'RESET ROLE';
  -- the column really evaluates rather than defaulting to false
  UPDATE public.users SET verified_badge = true WHERE id = '79800000-0000-4000-8000-0000000000b1';
  EXECUTE 'SET LOCAL ROLE anon';
  ASSERT (SELECT is_verified FROM public.service_providers_with_effective_pricing
           WHERE id = '79800000-0000-4000-8000-0000000000b2') IS TRUE,
    '798 FAIL: is_verified stayed false for a verified provider';
  SELECT * INTO v_view FROM public.service_providers_with_effective_pricing
   WHERE id = '79800000-0000-4000-8000-0000000000b2';
  ASSERT FOUND AND v_view.is_verified IS TRUE,
    '798 FAIL: a guest could not select the full row from the public view';
  EXECUTE 'RESET ROLE';
  ASSERT NOT has_function_privilege('anon', 'public._sync_product_image_url()', 'EXECUTE'),
    '798 FAIL: anon still holds EXECUTE on _sync_product_image_url';
  ASSERT NOT has_function_privilege('authenticated', 'public._sync_product_image_url()', 'EXECUTE'),
    '798 FAIL: authenticated still holds EXECUTE on _sync_product_image_url';
  ASSERT (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.products'::regclass
          AND tgfoid='public._sync_product_image_url()'::regprocedure AND tgenabled <> 'D') = 1,
    '798 FAIL: the product image trigger is gone or disabled';
END $$;

ROLLBACK;
