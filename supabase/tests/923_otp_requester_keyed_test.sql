-- Run after 923. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- What this file is for. 923 keys the OTP request on the requester, so a stranger
-- cannot kill the code a person is about to send and cannot spend her hour. The
-- test has two halves and the second one is the point:
--
--   A-F  the installed body. A stranger against a live code is refused, the code
--        survives, and nothing of hers is charged.
--   I    the phone's own hour is back: three rows for the number inside the hour,
--        written by three different keys, refuse a fourth key that has spent nothing
--        of its own. Without it the cap is multiplied by choosing more keys.
--   H    the reuse branch decides on the row it returns: a live code written by
--        another requester is not handed back, and a capped password_reset request
--        is not answered with a registration code.
--   F    the mutation. The same two callers against the same phone, run through
--        the pre-923 body (473's, verbatim, installed under a _923_mutation_
--        name). There it must fail both ways: the victim's live code is killed
--        AND her hour is charged. A test that only asserts the stranger is
--        refused passes against the old code and proves nothing, which is why
--        the mutation runs in the same file.
--
-- The mutation body is installed under its own name rather than by overwriting
-- request_whatsapp_otp. Overwriting inside a transaction is the same proof and
-- one commit away from leaving a vulnerable RPC live; a name that nothing calls
-- cannot be left behind by mistake.
--
-- Rehearsed on staging, one transaction, rolled back: 923 and this file together
-- returned no error, so every assertion passed, and afterwards the requester
-- columns, the mutation function, the fixture rows and the per-IP buckets were
-- all absent - the rollback took. Two controls, because a run that cannot fail
-- proves nothing: the same script with ASSERT false appended aborts with P0004,
-- and this file run without 923 aborts at its pre-check.
--
-- The mutation was then run for real, not argued: with the refusal branch removed
-- and the budget and supersede back to phone-wide, this file fails in order at
-- A4 "the live code must be the one the owner received" (the stranger killed her
-- code), then at "must not charge the owner's hour, rows in it: 3" (her hour was
-- charged), then at "must record nothing for the stranger". Both symptoms, named.
--
-- Calls run in the postgres session with request.headers / request.jwt.claims
-- set per caller, because the function is SECURITY DEFINER and reads the
-- requester from those settings either way. The anon grant is exercised
-- separately at the end, as anon, so "the grant survived 923" is also asserted
-- rather than assumed.

BEGIN;

CREATE TEMP TABLE IF NOT EXISTS t923 (k text PRIMARY KEY, v text) ON COMMIT DROP;

-- Fixtures as postgres: the OTP destination override 443 requires, no leftover
-- rows for any phone this file uses, and no leftover per-IP buckets.
UPDATE public.platform_settings SET whatsapp_otp_number = '+201555550000' WHERE id = 'default';
DELETE FROM public.whatsapp_otp_verifications
 WHERE phone IN ('+201092300011','+201092300022','+201092300033','+201092300044',
                 '+201092300066','+201092300077','+201092300088','+201092300099',
                 '+201092300111','+201092300122','+201092300133');
DELETE FROM public.identifier_lookup_attempts WHERE k LIKE '%203.0.113.2%';

DO $pre$ BEGIN
  -- If 923 is not applied this file stops here, which is what makes the
  -- behavioral assertions below meaningful.
  ASSERT position('923:' in pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure)) > 0,
    'pre: request_whatsapp_otp is not the 923 body';
  ASSERT position('OTP_PENDING_ELSEWHERE' in pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure)) > 0,
    'pre: the installed body has no refusal for a foreign request against a live code';
END $pre$;

-- ── A. the attack: a stranger against a live code ────────────────────────────
DO $a1$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.201"}', true);
  r := public.request_whatsapp_otp('+201092300011', 'register');
  ASSERT (r->>'ok')::boolean, 'A1: the owner''s first request must pass: ' || r::text;
  ASSERT (r->>'otp_code') ~ '^[0-9]{6}$', 'A1: a six digit code must come back: ' || r::text;
END $a1$;

DO $a2$ BEGIN
  INSERT INTO t923(k, v)
  SELECT 'A_code', otp_code FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011' AND verified = false AND expires_at > now()
   ORDER BY created_at DESC LIMIT 1;
END $a2$;

DO $a3$
DECLARE r jsonb; i int;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.202"}', true);
  FOR i IN 1..4 LOOP
    r := public.request_whatsapp_otp('+201092300011', 'register');
    ASSERT (r->>'ok')::boolean = false, 'A3: stranger attempt ' || i || ' must not issue a code: ' || r::text;
    ASSERT r->>'code' = 'OTP_PENDING_ELSEWHERE',
      'A3: stranger attempt ' || i || ' must be refused as a foreign request against a live code, not as a rate limit: ' || r::text;
    ASSERT coalesce(btrim(r->>'message_ar'), '') <> '',
      'A3: the refusal must carry the sentence a person reads: ' || r::text;
  END LOOP;
END $a3$;

DO $a4$
DECLARE v_code text; v_live int; v_hour int; v_stranger int;
BEGIN
  SELECT v INTO v_code FROM t923 WHERE k = 'A_code';
  SELECT count(*) INTO v_live FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011' AND verified = false AND expires_at > now();
  SELECT count(*) INTO v_hour FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011' AND created_at > now() - interval '1 hour';
  SELECT count(*) INTO v_stranger FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011' AND requester_ip = '203.0.113.202';
  ASSERT v_live = 1, 'A4: the owner''s code must still be live, live rows: ' || v_live;
  ASSERT EXISTS (SELECT 1 FROM public.whatsapp_otp_verifications
                  WHERE phone = '+201092300011' AND verified = false AND expires_at > now()
                    AND otp_code = v_code),
    'A4: the live code must be the one the owner received, not a replacement';
  ASSERT v_hour = 1, 'A4: four refused requests must not charge the owner''s hour, rows in it: ' || v_hour;
  ASSERT v_stranger = 0, 'A4: a refused request must record nothing for the stranger, rows: ' || v_stranger;
END $a4$;

-- A5: the owner asks again. Her own second request is not a stranger, so it
-- passes, and it supersedes only her own code.
DO $a5$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.201"}', true);
  r := public.request_whatsapp_otp('+201092300011', 'register');
  ASSERT (r->>'ok')::boolean, 'A5: the owner''s second request must pass: ' || r::text;
  ASSERT r->>'otp_code' <> (SELECT v FROM t923 WHERE k = 'A_code'),
    'A5: a new request by the owner must issue a new code';
END $a5$;

DO $a6$
DECLARE v_live int; v_total int;
BEGIN
  SELECT count(*) INTO v_live FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011' AND verified = false AND expires_at > now();
  SELECT count(*) INTO v_total FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300011';
  ASSERT v_live = 1, 'A6: exactly one live code after the owner re-requests, live: ' || v_live;
  ASSERT v_total = 2, 'A6: only the owner''s two requests may exist, rows: ' || v_total;
END $a6$;

-- ── B. the hour belongs to the requester, not to the phone ───────────────────
DO $b1$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.211"}', true);
  r := public.request_whatsapp_otp('+201092300022', 'register');
  ASSERT (r->>'ok')::boolean, 'B1: first request: ' || r::text;
  r := public.request_whatsapp_otp('+201092300022', 'password_reset');
  ASSERT (r->>'ok')::boolean, 'B1: second request: ' || r::text;
  r := public.request_whatsapp_otp('+201092300022', 'register');
  ASSERT (r->>'ok')::boolean, 'B1: third request: ' || r::text;
  r := public.request_whatsapp_otp('+201092300022', 'register');
  ASSERT r->>'code' = 'RATE_LIMITED', 'B1: her fourth request in the hour must be limited: ' || r::text;
  ASSERT coalesce(btrim(r->>'message_ar'), '') <> '', 'B1: the limit must carry its sentence: ' || r::text;
END $b1$;

DO $b2$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.212"}', true);
  r := public.request_whatsapp_otp('+201092300022', 'register');
  ASSERT (r->>'ok')::boolean = false, 'B2: a stranger must not get a code: ' || r::text;
  ASSERT r->>'code' = 'OTP_PENDING_ELSEWHERE',
    'B2: a stranger must not be told the owner''s hour is full, and must not be able to use that fact: ' || r::text;
END $b2$;

DO $b3$
DECLARE v_hour int; v_stranger int;
BEGIN
  SELECT count(*) INTO v_hour FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300022' AND created_at > now() - interval '1 hour';
  SELECT count(*) INTO v_stranger FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300022' AND requester_ip = '203.0.113.212';
  ASSERT v_hour = 3, 'B3: the owner''s hour must still hold exactly her three requests, rows: ' || v_hour;
  ASSERT v_stranger = 0, 'B3: the stranger''s refused request must leave no row: ' || v_stranger;
END $b3$;

-- ── C. a number's first request is allowed and recorded ──────────────────────
DO $c1$
DECLARE r jsonb; v_ip text; v_uid uuid;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.221"}', true);
  r := public.request_whatsapp_otp('+201092300033', 'register');
  ASSERT (r->>'ok')::boolean, 'C1: a first request for a number must pass: ' || r::text;
  SELECT requester_ip, requester_uid INTO v_ip, v_uid FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300033' AND verified = false AND expires_at > now();
  ASSERT v_ip = '203.0.113.221', 'C1: the requester must be recorded on the row, ip: ' || coalesce(v_ip, 'null');
  ASSERT v_uid IS NULL, 'C1: an anonymous request records no uid';
END $c1$;

-- ── D. the per-phone cost cap, and the established requester's way through it ─
-- Nine rows in the day: five by the owner (older than an hour), four by someone
-- else, plus the owner's live code. Her own count stays under the day limit; the
-- phone's does not.
DO $d1$ BEGIN
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  SELECT '+201092300044', '111111', 'register', false, now() - interval '3 hours', now() - interval '3 hours', '203.0.113.231'
    FROM generate_series(1,5);
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  SELECT '+201092300044', '222222', 'register', false, now() - interval '3 hours', now() - interval '3 hours', '203.0.113.239'
    FROM generate_series(1,4);
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300044', '999111', 'register', false, now() + interval '5 minutes', now(), '203.0.113.231');
END $d1$;

DO $d2$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.231"}', true);
  r := public.request_whatsapp_otp('+201092300044', 'register');
  ASSERT (r->>'ok')::boolean, 'D2: the established requester holding a live code must not be refused: ' || r::text;
  ASSERT (r->>'resent')::boolean IS TRUE, 'D2: she must be told it is the code she already has: ' || r::text;
  ASSERT r->>'otp_code' = '999111', 'D2: the code returned must be the live one: ' || r::text;
END $d2$;

-- Ten rows in the day, none live, all by one requester. A stranger is refused by
-- the cost cap, which counts everybody, and is told the number's limit, not hers.
DO $d3$ BEGIN
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  SELECT '+201092300088', '333333', 'register', false, now() - interval '2 hours', now() - interval '2 hours', '203.0.113.231'
    FROM generate_series(1,10);
END $d3$;

DO $d4$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.232"}', true);
  r := public.request_whatsapp_otp('+201092300088', 'register');
  ASSERT (r->>'ok')::boolean = false, 'D4: the cost cap must refuse: ' || r::text;
  ASSERT r->>'code' = 'OTP_BUDGET', 'D4: the refusal must be the number''s budget: ' || r::text;
  ASSERT coalesce(btrim(r->>'message_ar'), '') <> '', 'D4: the budget refusal must carry its sentence: ' || r::text;
END $d4$;

-- ── G. a signed-in caller and an anonymous caller on one IP are two requesters ─
DO $g1$
DECLARE r jsonb; v_uid uuid;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub','fb923000-0000-4000-8000-000000000001')::text, true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.261"}', true);
  r := public.request_whatsapp_otp('+201092300077', 'register');
  ASSERT (r->>'ok')::boolean, 'G1: a signed-in first request must pass: ' || r::text;
  SELECT requester_uid INTO v_uid FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300077' AND verified = false AND expires_at > now();
  ASSERT v_uid = 'fb923000-0000-4000-8000-000000000001'::uuid, 'G1: the uid must be recorded';
  PERFORM set_config('request.jwt.claims', '{}', true);
  r := public.request_whatsapp_otp('+201092300077', 'register');
  ASSERT r->>'code' = 'OTP_PENDING_ELSEWHERE',
    'G1: the same IP without the session is a different requester and must be refused: ' || r::text;
END $g1$;

-- ── H. the reuse branch decides on the row it returns, not on history ────────
-- H1: a live code written by another requester. The fixture reproduces, without
-- needing to win a race, the state the two reads can disagree in: the caller is
-- the phone's most recent attributed requester (a row newer than the live one, and
-- already verified so it is not live), while the only live row belongs to someone
-- else, and the phone is at its daily cost cap. On the body at head this call
-- returns that stranger's otp_code with resent: true; it must refuse.
DO $h0$ BEGIN
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  SELECT '+201092300111', '444444', 'register', false, now() - interval '3 hours', now() - interval '3 hours', '203.0.113.281'
    FROM generate_series(1,8);
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300111', '777777', 'register', false, now() + interval '8 minutes', now(), '203.0.113.282');
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300111', '888888', 'register', true, now() + interval '1 minute', now() + interval '1 minute', '203.0.113.281');
END $h0$;

DO $h1$
DECLARE r jsonb; v_live text;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.281"}', true);
  r := public.request_whatsapp_otp('+201092300111', 'register');
  ASSERT r->>'code' = 'OTP_BUDGET',
    'H1: at the cap, a live row written by another requester must not be returned: ' || r::text;
  ASSERT coalesce(r->>'otp_code', '') = '',
    'H1: the refusal must not carry any code, and it carried one: ' || r::text;
  SELECT otp_code INTO v_live FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300111' AND requester_ip = '203.0.113.282' AND verified = false;
  ASSERT v_live = '777777',
    'H1: the other requester''s live row must be untouched, found: ' || coalesce(v_live, '<none>');
END $h1$;

-- H2: a capped request for one purpose answered with a live code issued for
-- another. 388's consume_whatsapp_reset_challenge filters purpose =
-- 'password_reset', so a register code returned to a reset request is a success
-- the client can never use - and a code disclosed. H2b is the control: the same
-- caller asking for the live row's own purpose still gets it back, so the
-- predicate narrows the reuse rather than removing it.
DO $h2a$ BEGIN
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  SELECT '+201092300122', '555555', 'register', false, now() - interval '3 hours', now() - interval '3 hours', '203.0.113.283'
    FROM generate_series(1,8);
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300122', '121212', 'register', false, now() - interval '2 hours', now() - interval '2 hours', '203.0.113.284');
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300122', '666666', 'register', false, now() + interval '9 minutes', now(), '203.0.113.283');
END $h2a$;

DO $h2$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.283"}', true);
  r := public.request_whatsapp_otp('+201092300122', 'password_reset');
  ASSERT r->>'code' = 'OTP_BUDGET',
    'H2: a reset request at the cap must be refused, not answered with a register code: ' || r::text;
  ASSERT coalesce(r->>'otp_code', '') = '',
    'H2: the refusal must not carry a code: ' || r::text;
  r := public.request_whatsapp_otp('+201092300122', 'register');
  ASSERT (r->>'resent')::boolean IS TRUE,
    'H2b: the same-purpose reuse must still work: ' || r::text;
  ASSERT r->>'otp_code' = '666666', 'H2b: the code returned must be the live one: ' || r::text;
END $h2$;

-- ── I. the phone's own hour ──────────────────────────────────────────────────
-- Three rows for the number inside the hour, by three different keys, none of them
-- live. A fourth key that has spent nothing of its own must be refused by the
-- number's limit. On the body at d9765ead this request is served: both counts are
-- keyed on the caller, so ten keys at one request each exhaust the number's day
-- inside ten minutes where the phone-wide hour used to make that cost three an hour.
DO $i0$ BEGIN
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at, requester_ip)
  VALUES ('+201092300133','131313','register',true,now() - interval '1 minute',now() - interval '5 minutes','203.0.113.291'),
         ('+201092300133','141414','register',true,now() - interval '1 minute',now() - interval '4 minutes','203.0.113.292'),
         ('+201092300133','151515','register',true,now() - interval '1 minute',now() - interval '3 minutes','203.0.113.293');
END $i0$;

DO $i1$
DECLARE r jsonb; v_rows int;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.294"}', true);
  r := public.request_whatsapp_otp('+201092300133', 'register');
  ASSERT r->>'code' = 'OTP_BUDGET',
    'I1: the phone''s hourly limit must refuse a fresh key, got: ' || r::text;
  ASSERT coalesce(r->>'otp_code', '') = '',
    'I1: the refusal must carry no code: ' || r::text;
  SELECT count(*) INTO v_rows FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300133' AND requester_ip = '203.0.113.294';
  ASSERT v_rows = 0, 'I1: the refused request must not write a row, rows: ' || v_rows;
END $i1$;

-- ── F. the mutation: the pre-923 body on the same data ───────────────────────
-- 473's body, verbatim apart from the name: phone-only budget, phone-only
-- supersede, no requester recorded. It is what ships today, and the assertions
-- after it are the two symptoms 923 exists to remove.
CREATE OR REPLACE FUNCTION public._923_mutation_old_request_whatsapp_otp(p_phone text, p_purpose text DEFAULT 'register'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $mutation$
declare
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_purpose text := coalesce(nullif(btrim(p_purpose), ''), 'register');
  v_otp text;
  v_number text;
  v_hour int;
  v_day int;
  v_global int;
  v_challenge uuid := gen_random_uuid();
begin
  if length(coalesce(p_phone, '')) > 32 or v_norm !~ '^\+201[0-9]{9}$' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  end if;

  if v_purpose not in ('register', 'password_reset', 'phone_change', 'verify_contact') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_PURPOSE');
  end if;
  if v_purpose in ('phone_change', 'verify_contact') and auth.uid() is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_AUTHENTICATED');
  end if;

  select nullif(btrim(coalesce(whatsapp_otp_number, '')), '')
    into v_number
    from public.platform_settings where id='default';

  if v_number is null or v_number !~ '^\+[1-9][0-9]{7,14}$' then
    return jsonb_build_object('ok', false, 'code', 'WHATSAPP_NOT_CONFIGURED');
  end if;

  select count(*) filter (where created_at > now() - interval '1 hour'),
         count(*)
    into v_hour, v_day
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and created_at > now() - interval '24 hours';
  if v_hour >= 3 or v_day >= 10 then
    return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  end if;

  select count(*) into v_global
    from public.whatsapp_otp_verifications
   where created_at > now() - interval '24 hours';
  if v_global >= 700 then
    raise log 'otp budget 70%% reached: % codes in the last 24 hours', v_global;
  end if;
  if v_global >= 1000
     or (v_global >= 700 and v_purpose in ('register', 'password_reset')) then
    return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  end if;

  if v_purpose in ('register', 'password_reset') then
    if not public._lookup_rate_allow('otp-ip-anon:' || public._lookup_caller_ip(), 10) then
      return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
    end if;
  else
    if not public._lookup_rate_allow('otp-ip:' || public._lookup_caller_ip(), 30) then
      return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
    end if;
  end if;

  update public.whatsapp_otp_verifications
     set expires_at = now()
   where phone = v_norm
     and expires_at > now()
     and verified = false;

  v_otp := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');

  insert into public.whatsapp_otp_verifications (phone, otp_code, purpose, verified, expires_at, challenge)
  values (v_norm, v_otp, v_purpose, false, now() + interval '10 minutes', v_challenge);

  return jsonb_build_object(
    'ok', true,
    'phone', v_norm,
    'otp_code', v_otp,
    'challenge', v_challenge,
    'whatsapp_number', v_number,
    'expires_in_seconds', 600
  );
end;
$mutation$;
REVOKE ALL ON FUNCTION public._923_mutation_old_request_whatsapp_otp(text, text) FROM PUBLIC;

-- F1: the owner requests. F2: the stranger, through the installed body, is
-- refused and her code survives. F3: the same stranger, through the old body,
-- is served.
DO $f1$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.251"}', true);
  r := public.request_whatsapp_otp('+201092300066', 'register');
  ASSERT (r->>'ok')::boolean, 'F1: the owner''s request must pass: ' || r::text;
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.252"}', true);
  r := public.request_whatsapp_otp('+201092300066', 'register');
  ASSERT r->>'code' = 'OTP_PENDING_ELSEWHERE', 'F2: the installed body must refuse the stranger: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM public.whatsapp_otp_verifications
                  WHERE phone = '+201092300066' AND verified = false AND expires_at > now()),
    'F2: the installed body must leave the owner''s code live';
  r := public._923_mutation_old_request_whatsapp_otp('+201092300066', 'register');
  ASSERT (r->>'ok')::boolean,
    'F3: the pre-923 body must serve the stranger - if it does not, this mutation is not the old code and proves nothing: ' || r::text;
END $f1$;

DO $f2$
DECLARE v_live int; v_hour int; v_unattributed int;
BEGIN
  SELECT count(*) INTO v_live FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300066' AND verified = false AND expires_at > now();
  SELECT count(*) INTO v_hour FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300066' AND created_at > now() - interval '1 hour';
  SELECT count(*) INTO v_unattributed FROM public.whatsapp_otp_verifications
   WHERE phone = '+201092300066' AND requester_ip IS NULL AND requester_uid IS NULL;
  ASSERT v_live = 1, 'F2a: after the stranger''s request the only live code is the stranger''s own: ' || v_live;
  ASSERT v_hour = 2,
    'F2b: the pre-923 body must charge the owner''s hour with the stranger''s request, rows in it: ' || v_hour;
  ASSERT v_unattributed = 1,
    'F2c: the pre-923 body must leave the stranger''s row unattributed, rows: ' || v_unattributed;
END $f2$;

-- ── E. the grant: anon can still call it, and an anon stranger is still refused ─
SET LOCAL ROLE anon;
DO $e1$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.271"}', true);
  r := public.request_whatsapp_otp('+201092300099', 'register');
  ASSERT (r->>'ok')::boolean, 'E1: anon must still be able to request a code: ' || r::text;
  PERFORM set_config('request.headers', '{"x-forwarded-for":"203.0.113.272"}', true);
  r := public.request_whatsapp_otp('+201092300099', 'register');
  ASSERT r->>'code' = 'OTP_PENDING_ELSEWHERE', 'E1: an anon stranger must be refused the same way: ' || r::text;
END $e1$;
RESET ROLE;

ROLLBACK;
