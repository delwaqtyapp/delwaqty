-- 625: the cashier username claim. Wrapped.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
  v jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u1,u1::text||'@x.i'),(u2,u2::text||'@x.i');
  INSERT INTO public.users(id,email,role,username) VALUES
    (u1,u1::text||'@x.i','customer',NULL),
    (u2,u2::text||'@x.i','customer',NULL)
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role, username=EXCLUDED.username;

  -- 625A: only a signed-in caller can claim a username.
  PERFORM set_config('request.jwt.claim.sub','',true);
  BEGIN PERFORM public.cashier_set_username('shop_owner'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authenticated', '625A: anonymous claim: ' || v_err;

  -- 625B: format rules mirror 439.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  ASSERT (public.cashier_set_username('ab'))->>'reason' IS NOT DISTINCT FROM 'INVALID_USERNAME', '625B: too short';
  ASSERT (public.cashier_set_username('123456'))->>'reason' IS NOT DISTINCT FROM 'INVALID_USERNAME', '625B: phone-shaped';
  ASSERT (public.cashier_set_username('bad name'))->>'reason' IS NOT DISTINCT FROM 'INVALID_USERNAME', '625B: space';
  ASSERT (public.cashier_set_username('bad@name'))->>'reason' IS NOT DISTINCT FROM 'INVALID_USERNAME', '625B: at sign';
  ASSERT (public.cashier_set_username(NULL))->>'reason' IS NOT DISTINCT FROM 'INVALID_USERNAME', '625B: null';

  -- 625C: a valid claim lands on my own row only.
  v := public.cashier_set_username('Shop_Owner1');
  ASSERT (v->>'ok')::boolean AND v->>'username' = 'Shop_Owner1', '625C: claim: ' || v::text;
  ASSERT (SELECT username FROM public.users WHERE id = u1) = 'Shop_Owner1', '625C: not written';
  ASSERT (SELECT username FROM public.users WHERE id = u2) IS NULL, '625C: wrote another row';

  -- 625D: repeating my own spelling (any case) is a no-op success.
  v := public.cashier_set_username('shop_owner1');
  ASSERT (v->>'ok')::boolean AND (v->>'unchanged')::boolean, '625D: idempotent: ' || v::text;
  ASSERT (SELECT count(*) FROM public.cashier_username_changes WHERE user_id = u1) = 1, '625D: quota used';

  -- 625E: another account cannot take the same spelling in any case.
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  ASSERT (public.cashier_set_username('SHOP_OWNER1'))->>'reason' IS NOT DISTINCT FROM 'USERNAME_TAKEN', '625E: case-variant taken';
  ASSERT (public.cashier_set_username('Shop_Owner1'))->>'reason' IS NOT DISTINCT FROM 'USERNAME_TAKEN', '625E: taken';

  -- 625F: at most 3 changes per 24 hours.
  ASSERT (public.cashier_set_username('second_shop'))->>'ok' IS NOT DISTINCT FROM 'true', '625F: first change';
  ASSERT (public.cashier_set_username('third_shop'))->>'ok' IS NOT DISTINCT FROM 'true', '625F: second change';
  ASSERT (public.cashier_set_username('fourth_shop'))->>'ok' IS NOT DISTINCT FROM 'true', '625F: third change';
  ASSERT (public.cashier_set_username('fifth_shop'))->>'reason' IS NOT DISTINCT FROM 'TOO_MANY_CHANGES', '625F: no cap';

  -- 625G: clients cannot write the change log.
  SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.cashier_username_changes(user_id,username) VALUES (u1,'x_shop'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '625G: client wrote the log';
  RESET ROLE;

  -- 625H: the anon role cannot execute the RPC at all.
  SET LOCAL ROLE anon;
  BEGIN PERFORM public.cashier_set_username('via_anon'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '625H: anon reached the RPC';
  RESET ROLE;
END $$;
ROLLBACK;
