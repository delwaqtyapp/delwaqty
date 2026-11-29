-- 476: make the email-signup flood lock (#375) work with autoconfirm on.
-- Before: before_user_created_phone_guard counted only signups with
-- email_confirmed_at IS NULL. Autoconfirm confirms users at creation, so the
-- hourly cap (default 60, feature_flags.email_signup_per_hour) never tripped.
-- After: it counts all real email-provider signups of the last hour. Nothing
-- else in the function changes. NO top-level BEGIN/COMMIT.

-- Pre-image pin (prod, 2026-11-29): md5(pg_get_functiondef) 8e69d398dc02c120e80e8c03f18ce5d6.
DO $pin$
BEGIN
  IF md5(pg_get_functiondef('public.before_user_created_phone_guard(jsonb)'::regprocedure))
     <> '8e69d398dc02c120e80e8c03f18ce5d6' THEN
    RAISE EXCEPTION '476: before_user_created_phone_guard pre-image drifted';
  END IF;
END
$pin$;

CREATE OR REPLACE FUNCTION public.before_user_created_phone_guard(event jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_provider text := nullif(event #>> '{user,app_metadata,provider}', '');
  v_email text := lower(coalesce(event #>> '{user,email}', ''));
  v_meta_phone text := nullif(event #>> '{user,user_metadata,phone}', '');
  v_user_phone text := nullif(event #>> '{user,phone}', '');
  v_contact text := nullif(event #>> '{user,user_metadata,contact_phone}', '');
  v_methods jsonb := public.auth_methods();
  v_recent int;
BEGIN
  IF v_provider = 'facebook' THEN
    IF (v_methods ->> 'facebook')::boolean THEN
      RETURN '{}'::jsonb;
    END IF;
    RETURN jsonb_build_object('error', jsonb_build_object(
      'message', 'SIGNUP_PROVIDER_NOT_ALLOWED: this sign-in method is not available.', 'http_code', 400));
  END IF;

  IF (v_provider IS NULL OR v_provider = 'email')
     AND v_meta_phone IS NULL AND v_user_phone IS NULL
     AND v_email !~ '^phone_[0-9]+@delwaqty\.app$' THEN
    IF NOT (v_methods ->> 'email')::boolean THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'EMAIL_SIGNUP_NOT_ALLOWED: email signup is not open yet.', 'http_code', 400));
    END IF;
    IF v_email !~ '^[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,190}\.[a-z]{2,24}$'
       OR v_email LIKE '%@delwaqty.app' OR v_email LIKE '%@anonymized.invalid' THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'EMAIL_INVALID: enter a valid email address.', 'http_code', 400));
    END IF;
    IF v_contact IS NOT NULL
       AND (length(v_contact) > 32
            OR public._normalize_egypt_phone(v_contact) !~ '^\+201[0-9]{9}$') THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'PHONE_INVALID: enter a valid Egyptian mobile number.', 'http_code', 400));
    END IF;
    -- #375 (476): count every real email signup of the last hour, confirmed
    -- or not. With autoconfirm on, new users are confirmed at creation, so
    -- the old "unconfirmed only" count never moved and the cap never tripped.
    -- Google/Facebook users and the synthetic phone_<digits> accounts still
    -- never use up the email budget.
    -- (GoTrue's own per-IP sign-up rate limit covers a single noisy IP.)
    SELECT count(*) INTO v_recent FROM auth.users
     WHERE created_at > now() - interval '1 hour'
       AND COALESCE(raw_app_meta_data ->> 'provider', 'email') = 'email'
       AND lower(coalesce(email, '')) !~ '^phone_[0-9]+@delwaqty\.app$';
    IF v_recent >= public._email_signup_hourly_cap() THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'SIGNUP_BUSY: too many signups right now, try again later.', 'http_code', 429));
    END IF;
    RETURN '{}'::jsonb;
  END IF;

  RETURN public._legacy_phone_signup_guard(event);
END;
$function$;
