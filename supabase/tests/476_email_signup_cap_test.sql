-- Run after 476. Synthetic fixtures, rolled back.
BEGIN;
DO $$
DECLARE
  r jsonb;
  ev jsonb;
  i int;
BEGIN
  INSERT INTO public.platform_settings(id) VALUES ('default') ON CONFLICT (id) DO NOTHING;
  UPDATE public.platform_settings
     SET feature_flags = '{"auth_methods":{"email":true},"email_signup_per_hour":3}'::jsonb
   WHERE id = 'default';
  ev := jsonb_build_object('user', jsonb_build_object('email', 'cap.new@example.com',
        'app_metadata', jsonb_build_object('provider', 'email')));
  r := public.before_user_created_phone_guard(ev);
  ASSERT r = '{}'::jsonb, '476 1: open signup refused under the cap: ' || r::text;
  -- three CONFIRMED email users created now (autoconfirm shape)
  FOR i IN 1..3 LOOP
    INSERT INTO auth.users(id, instance_id, aud, role, email, email_confirmed_at, created_at, updated_at,
                           raw_app_meta_data, raw_user_meta_data)
    VALUES (gen_random_uuid(), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
            'cap.fixture' || i || '@example.com', now(), now(), now(),
            '{"provider":"email"}'::jsonb, '{}'::jsonb);
  END LOOP;
  r := public.before_user_created_phone_guard(ev);
  ASSERT r #>> '{error,message}' LIKE 'SIGNUP_BUSY%', '476 2: confirmed signups do not count: ' || r::text;
  ASSERT (r #>> '{error,http_code}') = '429', '476 2b: wrong http code';
  -- Google users do not use the email budget
  r := public.before_user_created_phone_guard(jsonb_set(ev, '{user,app_metadata,provider}', '"google"'));
  ASSERT r = '{}'::jsonb, '476 3: google blocked by email cap: ' || r::text;
  -- email closed still wins
  UPDATE public.platform_settings SET feature_flags = '{"auth_methods":{"email":false}}'::jsonb WHERE id = 'default';
  r := public.before_user_created_phone_guard(ev);
  ASSERT r #>> '{error,message}' LIKE 'EMAIL_SIGNUP_NOT_ALLOWED%', '476 4: closed flag ignored: ' || r::text;
END
$$;
ROLLBACK;
