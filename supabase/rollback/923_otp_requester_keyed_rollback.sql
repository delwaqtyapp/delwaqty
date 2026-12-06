-- Rollback for 923. Restores request_whatsapp_otp to the body that was installed
-- before 923 - 473's text with the search_path 550 set on it - byte for byte,
-- then removes the index and the two columns 923 added.
--
-- Read this before running it. The body below is the vulnerable one on purpose.
-- Rolling 923 back re-opens the hole 923 closes: anyone who knows a number can
-- kill the code its owner is about to send and spend her hour doing it, and the
-- per-phone counter counts every requester again. This file restores exactly what
-- was there rather than a repaired version of it, because a rollback that quietly
-- keeps the fix is not a rollback. Do not apply it to a database that is meant to
-- stay fixed.
--
-- The restored body is pinned: md5 of pg_get_functiondef as installed on staging
-- before 923 was 118efc7ab7d34201df0c23e44e55fc01 (4125 bytes), and the postcheck
-- at the end asserts that exact value, so "restored" is a measurement and not a
-- claim. It differs from 473's migration text by one line, the search_path that
-- 550 set, which is what the installed body actually carried.
--
-- It refuses rather than half-applying. If the installed body is not 923's, the
-- guard raises and nothing is dropped: dropping requester_ip and requester_uid
-- from a database that never had them is a no-op that reads like a success, and
-- dropping them while a body still writes them breaks every OTP request. The
-- guard checks the body, not just the columns, so a database with the columns but
-- the old body - a half-applied 923 - is refused too.
--
-- Index note: 923 creates whatsapp_otp_verifications_phone_created_idx on
-- (phone, created_at DESC). The baseline already creates an identical index,
-- idx_whatsapp_otp_phone_created, so 923's is redundant; this rollback drops only
-- 923's and the postcheck asserts the baseline one is still there, so a rollback
-- cannot remove the index the table has depended on since 000_baseline.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner and not
-- statement by statement, or the column drop can commit before the postcheck.
--
-- Postcheck at the end: the restored body reads back at the pinned md5, 923's
-- index is gone, the baseline index survives, both columns are gone, and the
-- grants are unchanged.

DO $r923_guard$
DECLARE
  v_def text := pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure);
  v_has_ip boolean;
  v_has_uid boolean;
BEGIN
  IF position('923:' in v_def) = 0 OR position('OTP_PENDING_ELSEWHERE' in v_def) = 0 THEN
    RAISE EXCEPTION '923 rollback refused: the installed request_whatsapp_otp body is not 923''s. Nothing was dropped.';
  END IF;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'whatsapp_otp_verifications'
                    AND column_name = 'requester_ip'),
         EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'whatsapp_otp_verifications'
                    AND column_name = 'requester_uid')
    INTO v_has_ip, v_has_uid;
  IF NOT (v_has_ip AND v_has_uid) THEN
    RAISE EXCEPTION '923 rollback refused: the body is 923''s but requester_ip/requester_uid are missing (ip %, uid %). Nothing was dropped.', v_has_ip, v_has_uid;
  END IF;
END $r923_guard$;

-- The pre-923 body: 473's text, search_path as 550 left it.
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

-- 923's index only. idx_whatsapp_otp_phone_created is the baseline's and is not touched.
DROP INDEX IF EXISTS public.whatsapp_otp_verifications_phone_created_idx;

ALTER TABLE public.whatsapp_otp_verifications
  DROP COLUMN IF EXISTS requester_uid,
  DROP COLUMN IF EXISTS requester_ip;

DO $r923_check$
DECLARE
  v_def text := pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure);
  v_acl text := (SELECT proacl::text FROM pg_proc WHERE oid = 'public.request_whatsapp_otp(text,text)'::regprocedure);
BEGIN
  IF md5(v_def) <> '118efc7ab7d34201df0c23e44e55fc01' THEN
    RAISE EXCEPTION '923 rollback postcheck: the restored body is not the pre-923 body (md5 %).', md5(v_def);
  END IF;
  IF position('OTP_PENDING_ELSEWHERE' in v_def) > 0 OR position('923:' in v_def) > 0 THEN
    RAISE EXCEPTION '923 rollback postcheck: the restored body still carries 923';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'whatsapp_otp_verifications'
                AND column_name IN ('requester_ip','requester_uid')) THEN
    RAISE EXCEPTION '923 rollback postcheck: a requester column survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes
              WHERE schemaname = 'public' AND tablename = 'whatsapp_otp_verifications'
                AND indexname = 'whatsapp_otp_verifications_phone_created_idx') THEN
    RAISE EXCEPTION '923 rollback postcheck: 923''s index survived';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public' AND tablename = 'whatsapp_otp_verifications'
                    AND indexname = 'idx_whatsapp_otp_phone_created') THEN
    RAISE EXCEPTION '923 rollback postcheck: the baseline index idx_whatsapp_otp_phone_created is missing';
  END IF;
  IF v_acl IS NULL OR position('anon=X/' in v_acl) = 0 OR position('authenticated=X/' in v_acl) = 0
     OR position('service_role=X/' in v_acl) = 0 THEN
    RAISE EXCEPTION '923 rollback postcheck: the grants changed (%), and anon must still be able to request a code', v_acl;
  END IF;
  RAISE NOTICE '923 rollback: pre-923 body restored (md5 118efc7ab7d34201df0c23e44e55fc01), index and both columns dropped, grants unchanged';
END $r923_check$;
