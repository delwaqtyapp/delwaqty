-- Run after 473. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE v jsonb; i int; v_saved text;
BEGIN
  SELECT whatsapp_otp_number INTO v_saved FROM public.platform_settings WHERE id = 'default';
  UPDATE public.platform_settings SET whatsapp_otp_number = '+201555550000' WHERE id = 'default';
  DELETE FROM public.whatsapp_otp_verifications WHERE phone LIKE '+20109473%';

  v := public.request_whatsapp_otp('0109473001', 'register');
  ASSERT (v->>'ok')::boolean = false AND v->>'code' = 'INVALID_PHONE', '473 a: short number: ' || v::text;
  v := public.request_whatsapp_otp('01094730011', 'evil');
  ASSERT v->>'code' = 'INVALID_PURPOSE', '473 b: unknown purpose: ' || v::text;
  v := public.request_whatsapp_otp('01094730011', 'phone_change');
  ASSERT v->>'code' = 'NOT_AUTHENTICATED', '473 c: phone_change needs a session: ' || v::text;
  v := public.request_whatsapp_otp('01094730011', 'verify_contact');
  ASSERT v->>'code' = 'NOT_AUTHENTICATED', '473 c2: verify_contact needs a session: ' || v::text;

  -- 3 per hour per destination, spelling variants share one counter
  v := public.request_whatsapp_otp('01094730011', 'register');
  ASSERT (v->>'ok')::boolean, '473 d1: ' || v::text;
  v := public.request_whatsapp_otp('+20 109 473 0011', 'password_reset');
  ASSERT (v->>'ok')::boolean, '473 d2: ' || v::text;
  v := public.request_whatsapp_otp('1094730011', 'register');
  ASSERT (v->>'ok')::boolean, '473 d3: ' || v::text;
  v := public.request_whatsapp_otp('002010947300 11', 'register');
  ASSERT v->>'code' = 'RATE_LIMITED', '473 d4: 4th in an hour must be limited: ' || v::text;

  -- 10 per day per destination
  FOR i IN 1..8 LOOP
    INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at)
    VALUES ('+201094730022', '123456', 'register', false, now() - interval '1 hour', now() - interval '2 hours' - (i || ' minutes')::interval);
  END LOOP;
  v := public.request_whatsapp_otp('01094730022', 'register');
  ASSERT (v->>'ok')::boolean, '473 e1 (9th of the day): ' || v::text;
  v := public.request_whatsapp_otp('01094730022', 'register');
  ASSERT (v->>'ok')::boolean, '473 e2 (10th of the day): ' || v::text;
  v := public.request_whatsapp_otp('01094730022', 'register');
  ASSERT v->>'code' = 'RATE_LIMITED', '473 e3: 11th in a day must be limited: ' || v::text;

  -- reserved budget: at 700 codes in 24h anonymous purposes are refused
  DELETE FROM public.whatsapp_otp_verifications WHERE created_at > now() - interval '24 hours' AND phone LIKE '+20109473%';
  FOR i IN 1..700 LOOP
    INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, expires_at, created_at)
    VALUES ('+2010947' || lpad((3000 + i)::text, 4, '0'), '123456', 'register', false, now() - interval '1 hour', now() - interval '30 minutes');
  END LOOP;
  SELECT count(*) INTO i FROM public.whatsapp_otp_verifications WHERE created_at > now() - interval '24 hours';
  IF i >= 700 THEN
    v := public.request_whatsapp_otp('01094739999', 'register');
    ASSERT v->>'code' = 'RATE_LIMITED', '473 f: anonymous purpose must be refused at the reserve line: ' || v::text;
  END IF;
  UPDATE public.platform_settings SET whatsapp_otp_number = v_saved WHERE id = 'default';
END $$;
ROLLBACK;
