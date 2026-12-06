-- 923: an OTP request is charged to the person who made it, not to the number.
--
-- The finding, in one sentence: any anon caller who knows an Egyptian number can
-- hold that number out of registration and password reset for an hour at a time,
-- at a cost of three requests, with no record of who did it.
--
-- Why. request_whatsapp_otp refuses at 3 per hour and 10 per 24 hours counted
-- over `where phone = v_norm` - the target phone, not the caller - and then runs
-- `update ... set expires_at = now() where phone = v_norm and expires_at > now()
-- and verified = false`, which kills whatever code that number already had. An
-- attacker with a victim's number therefore both spends her hour and invalidates
-- the code she was about to send from her own WhatsApp. whatsapp_otp_verifications
-- had no requester column at all (id, phone, otp_code, purpose, verified,
-- expires_at, created_at, attempts, locked_until, verified_via, challenge,
-- consumed_at), so no query could separate her attempts from his.
--
-- The rule, as approved:
--   A requester is auth.uid() when it is not null, otherwise the caller IP from
--   public._lookup_caller_ip() - the key the per-IP bucket already uses.
--   A phone's established requester is the requester recorded on its most recent
--   row within 24 hours.
--   First request ever for a phone: no rows, so the rule evaluates to
--   "none, allow, record" and that requester becomes the established one. It
--   never refuses a genuine first registration.
--   Same requester as established: charged against the phone's budget, and may
--   supersede its own pending code.
--   Different requester while an established requester exists and a live pending
--   code exists: refused, the row is untouched and the budget is not charged.
--   Different requester with no live pending code: allowed, and that request
--   becomes the established one, because establishment is the most recent row
--   (above) and every allowed request writes one.
--
-- Known and accepted consequence: a genuine user whose IP changes between two
-- requests is refused while her own code is still live. The code she already
-- holds keeps working, and the refusal is what protects it. This is deliberate.
--
-- Second accepted consequence, narrower, written down rather than fixed: once her
-- code has expired, whoever asks for her number first is established by that
-- request, and she is refused a NEW code while that request's code is live. The
-- denial is one code at a time, ten minutes, bounded by the stranger's own 3/hour
-- and the phone's 10/day. He never receives her code, and hers keeps working. The
-- alternative - establishment that never moves - gives the number to whoever asks
-- first, which is worse than a ten-minute refusal.
--
-- The cost cap stays per phone, because the WhatsApp bill is real, but it stops
-- being the refusal a person sees: it answers OTP_BUDGET with a sentence in
-- Arabic that says what to do next, and an established requester who still holds
-- a live code gets that challenge back instead of a refusal, so nobody holding a
-- genuine code runs into it. RATE_LIMITED stays for the requester's own bucket,
-- which is the only place it is true.
--
-- Correction, and the review that caught it. The first version of this file keyed
-- both the hourly and the daily count on the requester, and did not notice that the
-- hourly one was the only limit protecting the phone: ten keys at one request each
-- exhausted the number's day inside ten minutes, where the phone-wide hourly limit
-- had made that cost three requests an hour. A cap that can be multiplied by
-- choosing more keys is not a cap. The number's hour is back beside the per-key one.
--
-- Issuance is also serialised per phone now, for the same reason one row is assumed
-- everywhere below: two requests under different keys could read "no live row" in the
-- same instant and both insert, leaving two live challenges, after which the newer
-- requester refuses the older one while that caller is holding a code, and cap
-- recovery can hand back a challenge an overlapping issuance already superseded.
--
-- The test this needs, stated so it cannot be satisfied by a passing shape: with
-- the old phone-only predicate restored, an attacker's request must (a) kill the
-- victim's pending code and (b) charge her hour, and the new assertions must fail
-- on both. A test that only checks the attacker is refused passes against the old
-- code and proves nothing.
--
-- Client: lib/features/_shared/auth/presentation/widgets/whatsapp_otp_sheet.dart
-- exists and has widget tests (test/features/auth/presentation/
-- whatsapp_otp_sheet_test.dart imports it), but nothing in lib/ or pos/ imports
-- it, so it is not wired into any production flow. That is a flow that is not in
-- the product yet, not dead code. The RPCs are deliberately anon-callable - 387
-- grants request_whatsapp_otp to anon, and 388 revoked the sibling
-- verify_whatsapp_otp - so the request path is reachable without the widget, and
-- the fix belongs on the server either way.

ALTER TABLE public.whatsapp_otp_verifications ADD COLUMN IF NOT EXISTS requester_ip text;
ALTER TABLE public.whatsapp_otp_verifications ADD COLUMN IF NOT EXISTS requester_uid uuid;
-- No index here. 923 first carried one, whatsapp_otp_verifications_phone_created_idx
-- on (phone, created_at DESC), and the baseline already creates an identical btree
-- at 000_baseline.sql:904 as idx_whatsapp_otp_phone_created - present on prod and
-- staging with the same definition. A second copy of the same index is built once
-- and written on every insert for nothing, so the two columns are all this adds.

DO $drift923$
DECLARE
  v_def text := pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure);
BEGIN
  IF position('923:' in v_def) > 0 THEN
    RAISE NOTICE '923: already applied; the OTP request is already requester-keyed';
    RETURN;
  END IF;
  IF position('Per destination: 3 per hour and 10 per day' in v_def) = 0 THEN
    RAISE EXCEPTION '923 drift: request_whatsapp_otp is not the body this file was written against';
  END IF;

  EXECUTE $ddl923$

CREATE OR REPLACE FUNCTION public.request_whatsapp_otp(p_phone text, p_purpose text DEFAULT 'register'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_purpose text := coalesce(nullif(btrim(p_purpose), ''), 'register');
  v_otp text;
  v_number text;
  v_hour int;
  v_day int;
  v_phone_day int;
  v_phone_hour int;                                    -- 923: the phone's own hour
  v_global int;
  v_challenge uuid := gen_random_uuid();
  v_ip text := public._lookup_caller_ip();              -- 923
  v_uid uuid := auth.uid();                             -- 923
  v_req text;                                           -- 923: this caller's key
  v_est text;                                           -- 923: the phone's established requester
  v_live public.whatsapp_otp_verifications%rowtype;     -- 923: a live pending code, whoever owns it
begin
  -- Egyptian mobile only, canonical shape: no proof can ever be requested
  -- for a non-Egyptian or malformed number. Normalized before any counting.
  if length(coalesce(p_phone, '')) > 32 or v_norm !~ '^\+201[0-9]{9}$' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  end if;

  if v_purpose not in ('register', 'password_reset', 'phone_change', 'verify_contact') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_PURPOSE');
  end if;
  -- Purposes that act on an existing account need a signed-in member.
  if v_purpose in ('phone_change', 'verify_contact') and auth.uid() is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_AUTHENTICATED');
  end if;

  -- 443: the OTP destination is ONLY the dedicated override. No fallback
  -- to support_phone: that line is the customer support contact and must
  -- never receive OTP codes.
  select nullif(btrim(coalesce(whatsapp_otp_number, '')), '')
    into v_number
    from public.platform_settings where id='default';

  -- E.164 shape. An Egyptian-only rule would reject Meta's interim +1
  -- Cloud API test number; the sender's phone above stays Egyptian-only.
  if v_number is null or v_number !~ '^\+[1-9][0-9]{7,14}$' then
    return jsonb_build_object('ok', false, 'code', 'WHATSAPP_NOT_CONFIGURED');
  end if;

  -- 923: one issuance at a time per phone. Two requests under different keys could
  -- otherwise read "no live row" in the same instant and both insert, which leaves two
  -- live challenges where everything below assumes one: the newer requester then
  -- refuses the older one, who is holding a code, and cap recovery can return a
  -- challenge that an overlapping issuance has already superseded. Transaction-scoped,
  -- on the normalized phone, taken before the first read that decides issuance.
  perform pg_advisory_xact_lock(hashtext('923_otp_issue'), hashtext(v_norm));

  -- 923: who is asking, and who this number belongs to by history. On the first
  -- request a number ever gets there are no rows, so v_est is null and the rule
  -- below allows the request and records the requester. It never refuses a
  -- genuine first registration.
  v_req := coalesce(v_uid::text, 'ip:' || coalesce(v_ip, 'unknown'));
  select coalesce(requester_uid::text, 'ip:' || coalesce(requester_ip, 'unknown'))
    into v_est
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and created_at > now() - interval '24 hours'
     and (requester_uid is not null or requester_ip is not null)
   order by created_at desc
   limit 1;

  select * into v_live
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and verified = false
     and expires_at > now()
   order by created_at desc
   limit 1;

  -- 923: someone else is asking for a number that has a live code. Refuse without
  -- touching the row and without charging the budget: this is the line that stops
  -- an attacker from killing the code its owner is about to send.
  if v_est is not null and v_est <> v_req and v_live.id is not null then
    return jsonb_build_object('ok', false, 'code', 'OTP_PENDING_ELSEWHERE',
      'message_ar', 'في كود لسه شغّال على الرقم ده. استخدمه، أو استنى لحد ما ينتهي وبعدها اطلب تاني.');
  end if;

  -- Per requester, per destination: 3 per hour and 10 per day, all purposes
  -- together. 923: counted over this caller's own rows, so nobody else's requests
  -- spend a person's hour.
  select count(*) filter (where created_at > now() - interval '1 hour'),
         count(*)
    into v_hour, v_day
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and created_at > now() - interval '24 hours'
     and coalesce(requester_uid::text, 'ip:' || coalesce(requester_ip, 'unknown')) = v_req;
  if v_hour >= 3 or v_day >= 10 then
    return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED',
      'message_ar', 'طلبت كود للرقم ده كتير. استنى شوية وبعدها جرّب تاني.');
  end if;

  -- 923: the cost cap, per destination, over everybody's rows - it protects the
  -- WhatsApp bill and is not a judgement about this caller. A caller who already
  -- holds a live code gets that code back rather than a refusal.
  select count(*) filter (where created_at > now() - interval '1 hour'),
         count(*)
    into v_phone_hour, v_phone_day
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and created_at > now() - interval '24 hours';
  -- 923: the hour is back, and it is the number's, not the caller's. The first
  -- version of this file keyed both counts on the requester and did not notice that
  -- the hourly one was the only limit standing between one phone and ten keys: a cap
  -- that can be multiplied by choosing more keys is not a cap, and ten requests in
  -- ten minutes costs an attacker less than three requests an hour did. Three rows an
  -- hour for the number, whoever asks, answered exactly like the daily cap below.
  if v_phone_hour >= 3 or v_phone_day >= 10 then
    -- 923: returning a live code is a disclosure, so it is decided on the row being
    -- returned, not on history. v_est is read from an earlier snapshot than v_live:
    -- without the two predicates below, a request that passes the history check can
    -- hand back a code another requester wrote between the two reads, and a
    -- password_reset request can be answered with a registration code that 388's
    -- consume_whatsapp_reset_challenge (purpose-filtered) can never accept. Both
    -- fall through to OTP_BUDGET: a refusal, never someone else's code and never a
    -- success the client cannot use.
    if v_live.id is not null and v_est = v_req
       and coalesce(v_live.requester_uid::text, 'ip:' || coalesce(v_live.requester_ip, 'unknown')) = v_req
       and v_live.purpose = v_purpose then
      return jsonb_build_object('ok', true, 'phone', v_norm,
        'otp_code', v_live.otp_code, 'challenge', v_live.challenge,
        'whatsapp_number', v_number,
        'expires_in_seconds', greatest(0, extract(epoch from (v_live.expires_at - now()))::int),
        'resent', true);
    end if;
    return jsonb_build_object('ok', false, 'code', 'OTP_BUDGET',
      'message_ar', 'الرسائل للرقم ده وصلت حدها النهاردة. جرّب تاني بعد شوية، أو استخدم آخر كود وصلك.');
  end if;

  -- Platform cost cap: 1000 codes per rolling 24 hours in total, with the
  -- last 300 reserved for signed-in purposes.
  select count(*) into v_global
    from public.whatsapp_otp_verifications
   where created_at > now() - interval '24 hours';
  -- Operator alert signal. It sits BEFORE the anon refusal on purpose: anon
  -- requests are refused from 700 up, so a log placed after the refusal
  -- would never be reached by them. Fires on every request at or above 700.
  if v_global >= 700 then
    raise log 'otp budget 70%% reached: % codes in the last 24 hours', v_global;
  end if;
  if v_global >= 1000
     or (v_global >= 700 and v_purpose in ('register', 'password_reset')) then
    return jsonb_build_object('ok', false, 'code', 'OTP_BUDGET',
      'message_ar', 'الرسائل وقفت مؤقتاً على مستوى المنصة. جرّب تاني بعد شوية.');
  end if;

  -- 414: per-IP hourly bucket in its own namespace: 10/h anonymous,
  -- 30/h signed in.
  if v_purpose in ('register', 'password_reset') then
    if not public._lookup_rate_allow('otp-ip-anon:' || v_ip, 10) then
      return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED',
        'message_ar', 'محاولات كتير من الشبكة دي. استنى شوية وبعدها جرّب تاني.');
    end if;
  else
    if not public._lookup_rate_allow('otp-ip:' || v_ip, 30) then
      return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED',
        'message_ar', 'محاولات كتير من الشبكة دي. استنى شوية وبعدها جرّب تاني.');
    end if;
  end if;

  -- 923: only this caller's own pending rows are superseded. Another caller's
  -- live code was refused above and is never reached here.
  update public.whatsapp_otp_verifications
     set expires_at = now()
   where phone = v_norm
     and expires_at > now()
     and verified = false
     and coalesce(requester_uid::text, 'ip:' || coalesce(requester_ip, 'unknown')) = v_req;

  v_otp := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');

  insert into public.whatsapp_otp_verifications
    (phone, otp_code, purpose, verified, expires_at, challenge, requester_ip, requester_uid)
  values (v_norm, v_otp, v_purpose, false, now() + interval '10 minutes', v_challenge, v_ip, v_uid);

  return jsonb_build_object(
    'ok', true,
    'phone', v_norm,
    'otp_code', v_otp,
    'challenge', v_challenge,
    'whatsapp_number', v_number,
    'expires_in_seconds', 600
  );
end;
$function$;
$ddl923$;
END $drift923$;

REVOKE ALL ON FUNCTION public.request_whatsapp_otp(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_whatsapp_otp(text, text) TO postgres, anon, authenticated, service_role;

DO $check923$
DECLARE
  v_def text := pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure);
BEGIN
  IF position('923:' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the installed body carries no 923 marker';
  END IF;
  IF position('OTP_PENDING_ELSEWHERE' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the body does not refuse a foreign request against a live code';
  END IF;
  IF position('requester_ip, requester_uid' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the body does not record the requester on the row';
  END IF;
  IF position('and coalesce(requester_uid::text, ''ip:'' || coalesce(requester_ip, ''unknown'')) = v_req;' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the supersede statement is not scoped to this caller';
  END IF;
  IF position('OTP_BUDGET' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the cost cap does not answer with its own code';
  END IF;
  IF position('v_live.purpose = v_purpose' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the reuse branch can return a code issued for another purpose';
  END IF;
  IF position('923_otp_issue' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: issuance is not serialised per phone';
  END IF;
  IF position('v_phone_hour' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the phone-wide hourly limit is missing';
  END IF;
  IF position('coalesce(v_live.requester_uid::text' in v_def) = 0 THEN
    RAISE EXCEPTION '923 postcheck: the reuse branch does not check the live row''s own requester';
  END IF;
END $check923$;
