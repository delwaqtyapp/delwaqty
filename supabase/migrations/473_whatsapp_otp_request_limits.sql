-- 473: request_whatsapp_otp abuse limits (security items 7 and 8).
--
-- Before: per destination 3 per 10 minutes, per caller IP 30 per hour. No
-- daily cap per number, no platform cost cap, no purpose allow-list, and the
-- purposes that act on an existing account were callable by anon.
--
-- After (in this order, cheapest refusal first, all answered RATE_LIMITED or
-- INVALID_* with no detail about the number's account):
--   * Destination is normalized server-side BEFORE any counting (unchanged
--     _normalize_egypt_phone + the +201XXXXXXXXX shape check).
--   * Purpose allow-list: register, password_reset, phone_change,
--     verify_contact. Anything else is INVALID_PURPOSE (it used to be stored
--     as typed). phone_change and verify_contact require a signed-in member
--     (auth.uid()), register and password_reset stay open to anon because
--     the member has no session yet.
--   * Per destination: at most 3 codes per hour and 10 per day, across all
--     purposes (the old 3 per 10 minutes is implied by the hourly cap).
--   * Per caller IP: 10 per hour for anonymous callers (register,
--     password_reset), 30 per hour for signed-in members (separate buckets).
--   * Platform cost cap: at most 1000 codes per rolling 24 hours in total,
--     so a distributed spray cannot run up the WhatsApp bill. Anonymous
--     purposes may use at most 700 of those 1000; the last 300 are reserved
--     for signed-in purposes (phone_change, verify_contact), so an anonymous
--     spray cannot lock members out of verifying. At 700 or more in 24 hours every request
--     writes a LOG line ('otp budget 70%') as the operator alert signal.
-- Attempt cap per code is already enforced by verify_whatsapp_otp (5 wrong
-- tries lock the destination for 15 minutes) and is unchanged.
-- Pre-image pin (prod, 2026-11-28): request_whatsapp_otp md5
--    dd60b951889a58446e5dc88be226353c. Grants unchanged (anon, authenticated,
--    service_role keep EXECUTE; the function itself now gates by purpose).
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $$
DECLARE d text;
BEGIN
  IF to_regprocedure('public.request_whatsapp_otp(text,text)') IS NULL THEN
    RAISE EXCEPTION '473 pre: request_whatsapp_otp missing';
  END IF;
  d := pg_get_functiondef(to_regprocedure('public.request_whatsapp_otp(text,text)'));
  IF md5(d) <> 'dd60b951889a58446e5dc88be226353c' AND position('INVALID_PURPOSE' IN d) = 0 THEN
    RAISE EXCEPTION '473 pre: request_whatsapp_otp drifted from the pinned prod version';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.request_whatsapp_otp(p_phone text, p_purpose text DEFAULT 'register'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  -- Per destination: 3 per hour and 10 per day, all purposes together.
  select count(*) filter (where created_at > now() - interval '1 hour'),
         count(*)
    into v_hour, v_day
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and created_at > now() - interval '24 hours';
  if v_hour >= 3 or v_day >= 10 then
    return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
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
    return jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  end if;

  -- 414: per-IP hourly bucket in its own namespace: 10/h anonymous,
  -- 30/h signed in.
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
$function$;
