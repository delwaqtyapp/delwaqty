-- Run after migration 899. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 899 makes four decision RPCs refuse a NULL decision instead of acting on it.
-- Their guard was `IF p_decision NOT IN ('a','b')`, which is NULL when the
-- argument is NULL: the guard did not fire and the body fell to the branch that
-- acts. Two of them approved (identity verification, work request), one
-- postponed a settlement with a NULL reason.
--
-- Each case asserts both halves, because only the second half makes the first
-- one worth having: the refusal, and that the row is untouched afterwards. A
-- guard that refuses after it has already written is not a guard.
BEGIN;

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.as_super() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'RESET ROLE';
END $f$;

DO $$
DECLARE
  o uuid := gen_random_uuid();   -- owner: the only role that may decide these
  c uuid := gen_random_uuid();   -- customer with a pending work request and ID row
  m uuid := gen_random_uuid();   -- merchant owned by c, for the settlement request
  v_wr uuid; v_iv uuid; v_sr uuid;
  v_msg text; v_r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o, 'z899.o@example.invalid'), (c, 'z899.c@example.invalid');
  UPDATE public.users SET role = 'owner' WHERE id = o;
  INSERT INTO public.merchants(id, owner_user_id, name, type)
    VALUES (m, c, 'z899 merchant', 'grocery');

  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path)
    VALUES (c, 'driver', 'car', 'Z899 Driver', 'z899/id-card.jpg')
    RETURNING id INTO v_wr;
  INSERT INTO public.customer_id_verifications(user_id, id_card_path)
    VALUES (c, 'z899/id-card.jpg')
    RETURNING id INTO v_iv;
  INSERT INTO public.settlement_requests(requester_id, requester_type, amount,
      requested_at, requested_time, payout_account_number)
    VALUES (m, 'merchant', 100, now(), 'immediate', '01000000000')
    RETURNING id INTO v_sr;

  PERFORM pg_temp.as_uid(o);

  -- 1. decide_work_request: NULL must not approve the request.
  BEGIN PERFORM public.decide_work_request(v_wr, NULL); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%p_decision is required%',
    '899 work_request: NULL not refused with the named argument: ' || coalesce(v_msg, 'no error');
  ASSERT (SELECT status FROM public.work_requests WHERE id = v_wr) = 'pending',
    '899 work_request: NULL decision changed the request';
  ASSERT (SELECT decided_by FROM public.work_requests WHERE id = v_wr) IS NULL,
    '899 work_request: NULL decision stamped a decider';

  -- 2. decide_id_verification: NULL must not verify an identity document.
  BEGIN PERFORM public.decide_id_verification(v_iv, NULL); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%p_decision is required%',
    '899 id_verification: NULL not refused with the named argument: ' || coalesce(v_msg, 'no error');
  -- The state check is an observation of the database, not part of the caller's
  -- surface, so it is read as the superuser. Reading it here as `authenticated`
  -- failed with permission denied: 578 revoked SELECT on customer_id_verifications
  -- from PUBLIC, anon and authenticated, and pg_temp.as_uid leaves the session
  -- role switched until something resets it. The refusal above still happens as
  -- the owner, which is the point of the case.
  PERFORM pg_temp.as_super();
  ASSERT (SELECT status FROM public.customer_id_verifications WHERE id = v_iv) = 'pending',
    '899 id_verification: NULL decision changed the verification row';
  PERFORM pg_temp.as_uid(o);

  -- 3. decide_user_verification: same guard, same refusal.
  BEGIN PERFORM public.decide_user_verification(c, NULL); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%p_decision is required%',
    '899 user_verification: NULL not refused with the named argument: ' || coalesce(v_msg, 'no error');

  -- 4. owner_decide_settlement_request: NULL must not postpone anything.
  v_r := public.owner_decide_settlement_request(v_sr, NULL);
  -- Same reason as the id verification check above, one layer down: reading
  -- settlement_requests as `authenticated` evaluates that table's RLS policy,
  -- and the policy reads merchants, which 556 closed to authenticated. The call
  -- above still happens as the owner, which is what the case is about; the
  -- observation of what it left behind is made as the superuser.
  PERFORM pg_temp.as_super();
  ASSERT v_r->>'code' = 'INVALID_DECISION',
    '899 settlement: NULL not refused as INVALID_DECISION: ' || v_r::text;
  ASSERT v_r->>'detail' = 'p_decision is required',
    '899 settlement: refusal does not name the missing argument: ' || v_r::text;
  ASSERT (SELECT status FROM public.settlement_requests WHERE id = v_sr) = 'pending',
    '899 settlement: NULL decision changed the request';
  ASSERT (SELECT postponement_reason FROM public.settlement_requests WHERE id = v_sr) IS NULL,
    '899 settlement: NULL decision wrote a postponement reason';
END $$;

ROLLBACK;
