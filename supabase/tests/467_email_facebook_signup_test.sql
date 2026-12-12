-- 467: which sign-up methods the server offers. UPDATED BY 1364, and the update is a replacement.
--
-- Cases 1a, 1b and 2c used to assert the opposite of what they assert now: that an absent or
-- malformed auth_methods map yields google:true, and that a google sign-up is admitted. Those
-- assertions were accurate about the code and wrong about the intent. They encoded the fallback
-- 1364 exists to remove, and they passed for months because they asserted what the code did rather
-- than what it should do. They are replaced rather than deleted, and the inputs are unchanged:
--   * an absent flags map   -> every method off, and the gate refuses a google event
--   * a malformed flags map -> every method off, and the gate refuses a google event
--   * a JSON string "true"   -> every method off; a string is not a boolean
--
-- 2c IS A MUTANT AND THAT IS ITS JOB. Remove the explicit google branch from
-- before_user_created_phone_guard and 2c goes red: the google event then reaches
-- _legacy_phone_signup_guard, which returns '{}' for google unconditionally, so the refusal
-- assertion fails. If 2c ever passes on a database without that branch, it has stopped testing
-- the branch it was written for.
--
-- Run after 467. Synthetic fixtures, rolled back.
BEGIN;
DO $$
DECLARE
  r jsonb;
  ev jsonb;
  u uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.platform_settings(id) VALUES ('default') ON CONFLICT (id) DO NOTHING;
  UPDATE public.platform_settings SET feature_flags = '{}'::jsonb WHERE id = 'default';
  ASSERT public.auth_methods() = '{"email":false,"facebook":false,"google":false}'::jsonb, '467 1a: an absent auth_methods map must leave every method off, and it does not: ' || public.auth_methods()::text;
  UPDATE public.platform_settings SET feature_flags = '{"auth_methods":{"email":"maybe","facebook":{"x":1},"google":"nope"}}'::jsonb WHERE id = 'default';
  ASSERT public.auth_methods() = '{"email":false,"facebook":false,"google":false}'::jsonb, '467 1b: a malformed flag must leave every method off, and it does not: ' || public.auth_methods()::text;
  -- 1c: THE TYPE CONTRACT. A JSON string that spells a boolean is not a boolean. The first draft of
  -- 1364 compared the extracted text against 'true', so these three keys read as ON. 1c is a mutant:
  -- replace jsonb_typeof(...) = 'boolean' with the text comparison and it goes red.
  UPDATE public.platform_settings SET feature_flags = '{"auth_methods":{"email":"true","facebook":"true","google":"true"}}'::jsonb WHERE id = 'default';
  ASSERT public.auth_methods() = '{"email":false,"facebook":false,"google":false}'::jsonb, '467 1c: a JSON string "true" must not read as a boolean: ' || public.auth_methods()::text;
  -- the event is built inline: `ev` is not assigned until below, and a NULL event would make this
  -- case prove nothing.
  r := public.before_user_created_phone_guard(
         '{"user":{"email":"new.user@example.com","app_metadata":{"provider":"google"}}}'::jsonb);
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_PROVIDER_NOT_ALLOWED%', '467 1c: a string "true" opened google at the gate: ' || r::text;
  UPDATE public.platform_settings SET feature_flags = '{}'::jsonb WHERE id = 'default';

  ev := jsonb_build_object('user', jsonb_build_object('email', 'new.user@example.com', 'app_metadata', jsonb_build_object('provider', 'email')));
  r := public.before_user_created_phone_guard(ev);
  ASSERT r #>> '{error,message}' LIKE 'EMAIL_SIGNUP_NOT_ALLOWED%', '467 2a: email signup open by default: ' || r::text;
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,app_metadata,provider}', '"facebook"'));
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_PROVIDER_NOT_ALLOWED%', '467 2b: facebook open by default';
  -- 2c: the mutant. Before 1364 a google event was delegated to _legacy_phone_signup_guard, which
  -- returns '{}' for google without asking auth_methods, so google signed up on a default nobody
  -- set. With the explicit branch in place the same event is refused.
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,app_metadata,provider}', '"google"'));
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_PROVIDER_NOT_ALLOWED%', '467 2c: google admitted while auth_methods says off - the explicit branch is missing: ' || r::text;
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,app_metadata,provider}', '"github"'));
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_PROVIDER_NOT_ALLOWED%', '467 2d: allow-list weakened';

  UPDATE public.platform_settings SET feature_flags = '{"auth_methods":{"email":true,"facebook":true}}'::jsonb WHERE id = 'default';
  ASSERT (public.auth_methods() ->> 'email')::boolean AND (public.auth_methods() ->> 'facebook')::boolean, '467 3a: flags not read';
  r := public.before_user_created_phone_guard(ev);
  ASSERT r = '{}'::jsonb, '467 3b: valid email refused: ' || r::text;
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,email}', '"not-an-email"'));
  ASSERT r #>> '{error,message}' LIKE 'EMAIL_INVALID%', '467 3c: bad email accepted';
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,email}', '"someone@delwaqty.app"'));
  ASSERT r #>> '{error,message}' LIKE 'EMAIL_INVALID%', '467 3d: own-domain email accepted';
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,app_metadata,provider}', '"facebook"'));
  ASSERT r = '{}'::jsonb, '467 3e: facebook refused when on';
  -- legacy phone path still behaves: unproven phone is refused
  r := public.before_user_created_phone_guard(jsonb_build_object('user', jsonb_build_object(
    'email', 'phone_201000000467@delwaqty.app', 'app_metadata', jsonb_build_object('provider', 'email'),
    'user_metadata', jsonb_build_object('phone', '+201000000467'))));
  ASSERT r #>> '{error,message}' LIKE 'PHONE_NOT_VERIFIED%', '467 3f: legacy phone guard changed: ' || r::text;

  -- breaker
  UPDATE public.platform_settings SET feature_flags = '{"auth_methods":{"email":true},"email_signup_per_hour":1}'::jsonb WHERE id = 'default';
  INSERT INTO auth.users(id, email, raw_app_meta_data, created_at) VALUES (gen_random_uuid(), 'g.467@example.com', '{"provider":"google"}'::jsonb, now());
  r := public.before_user_created_phone_guard(ev);
  ASSERT r = '{}'::jsonb, '467 4b: google users used up the email budget (476: confirmed email users DO count): ' || r::text;
  INSERT INTO auth.users(id, email, created_at) VALUES (u, 'a.b@example.com', now());
  r := public.before_user_created_phone_guard(ev);
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_BUSY%', '467 4a: breaker did not trip: ' || r::text;

  -- email login identifier: real accounts only, never the technical identifier
  ASSERT public.auth_login_resolve_email('A.B@example.com') = 'a.b@example.com', '467 5a: real email did not resolve';
  ASSERT public.auth_login_resolve_email('nobody@example.com') IS NULL, '467 5b: unknown email resolved';
  INSERT INTO auth.users(id, email) VALUES (gen_random_uuid(), 'phone_201000000999@delwaqty.app');
  ASSERT public.auth_login_resolve_email('phone_201000000999@delwaqty.app') IS NULL, '467 5c: technical identifier resolved';
  ASSERT NOT has_function_privilege('anon', 'public.auth_login_resolve_email(text)', 'EXECUTE'), '467 5d: resolve callable by anon';
  ASSERT has_function_privilege('anon', 'public.auth_methods()', 'EXECUTE'), '467 5e: auth_methods not callable by anon';
END $$;
ROLLBACK;
