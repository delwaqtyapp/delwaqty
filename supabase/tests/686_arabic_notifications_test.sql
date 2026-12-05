-- Run after 686. Fixtures rolled back.
-- Verifies (R4-CAP-13):
--   A. set_my_language('ar') stores Arabic for the caller;
--   B. set_my_language('xx') is refused with invalid_language and the
--      stored language is unchanged;
--   C. a customer cancel with reason 'changed_mind' notifies the
--      customer in Arabic with the mapped reason — never the raw code;
--   D. 'wrong_address' maps to its Arabic text;
--   E. 'other' maps to its Arabic text;
--   F. an empty reason gives the generic text (no raw text at all);
--   G. an admin cancel still gives the generic text (503 rule kept).

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(u::text, ''), true);
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '{"role":"authenticated"}'
         ELSE json_build_object('sub', u, 'role', 'authenticated')::text END, true);
  PERFORM set_config('role', 'authenticated', true);
END $f$;


DO $$
DECLARE
  cu uuid := gen_random_uuid();
  m_user uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid();
  j jsonb;
  v_body text;
  v_lang text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (cu,cu::text||'@example.invalid'),(m_user,m_user::text||'@example.invalid');
  INSERT INTO public.users(id,email,language) VALUES
    (cu,cu::text||'@example.invalid','en'),
    (m_user,m_user::text||'@example.invalid','ar')
    ON CONFLICT(id) DO UPDATE SET language = excluded.language;
  INSERT INTO public.merchants(id,name,owner_user_id,latitude,longitude)
    VALUES (m,'686 merchant',m_user,30,31);
  INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method,status,dispatch_status) VALUES
    (o1,cu,m,100,120,20,30.001,31.001,'cash','ready','OFFERED'),
    (o2,cu,m,100,120,20,30.001,31.001,'cash','ready','OFFERED'),
    (o3,cu,m,100,120,20,30.001,31.001,'cash','ready','OFFERED'),
    (o4,cu,m,100,120,20,30.001,31.001,'cash','ready','OFFERED'),
    (o5,cu,m,100,120,20,30.001,31.001,'cash','ready','OFFERED');

  -- A + B: set_my_language.
  PERFORM pg_temp.as_user(cu);
  j := public.set_my_language('ar');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '686 A: set language failed: %', j; END IF;
  SELECT language INTO v_lang FROM public.users WHERE id = cu;
  IF v_lang <> 'ar' THEN RAISE EXCEPTION '686 A: language must be ar, got %', v_lang; END IF;
  j := public.set_my_language('xx');
  IF j->>'reason' <> 'invalid_language' THEN RAISE EXCEPTION '686 B: bad language must be refused, got %', j; END IF;
  SELECT language INTO v_lang FROM public.users WHERE id = cu;
  IF v_lang <> 'ar' THEN RAISE EXCEPTION '686 B: refused change must not alter the language, got %', v_lang; END IF;

  -- C-G are trigger-level fixture updates: orders_guard_sensitive rejects
  -- cancelled_by / cancelled_reason edits from the authenticated role, so go
  -- back to the session role before them (A/B above ran as the user).
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('request.jwt.claims','',true);

  -- C: changed_mind -> Arabic reason, never the raw code.
  UPDATE public.orders SET status='cancelled', cancelled_by='customer', cancelled_reason='changed_mind' WHERE id=o1;
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'order-' || o1::text || '-cancelled';
  IF v_body IS NULL THEN RAISE EXCEPTION '686 C: no cancel notice for the customer'; END IF;
  IF v_body LIKE '%changed_mind%' THEN RAISE EXCEPTION '686 C: body must not contain the raw code, got %', v_body; END IF;
  IF v_body NOT LIKE '%غيرت رأيي%' THEN RAISE EXCEPTION '686 C: body must contain the mapped reason, got %', v_body; END IF;

  -- D: wrong_address.
  UPDATE public.orders SET status='cancelled', cancelled_by='customer', cancelled_reason='wrong_address' WHERE id=o2;
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'order-' || o2::text || '-cancelled';
  IF v_body IS NULL OR v_body LIKE '%wrong_address%' OR v_body NOT LIKE '%تم إدخال عنوان خاطئ%' THEN
    RAISE EXCEPTION '686 D: wrong_address must map to Arabic, got %', v_body;
  END IF;

  -- E: other.
  UPDATE public.orders SET status='cancelled', cancelled_by='customer', cancelled_reason='other' WHERE id=o3;
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'order-' || o3::text || '-cancelled';
  IF v_body IS NULL OR v_body LIKE '%other%' OR v_body NOT LIKE '%سبب آخر%' THEN
    RAISE EXCEPTION '686 E: other must map to Arabic, got %', v_body;
  END IF;

  -- F: empty reason -> generic text only.
  UPDATE public.orders SET status='cancelled', cancelled_by='customer', cancelled_reason='' WHERE id=o4;
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'order-' || o4::text || '-cancelled';
  IF v_body IS NULL OR v_body NOT LIKE '%آسفين، الطلب اتلغى%' OR v_body LIKE '%السبب:%' THEN
    RAISE EXCEPTION '686 F: empty reason must give the generic text, got %', v_body;
  END IF;

  -- G: admin cancel -> generic text (503 rule kept).
  UPDATE public.orders SET status='cancelled', cancelled_by='admin', cancelled_reason='changed_mind' WHERE id=o5;
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'order-' || o5::text || '-cancelled';
  IF v_body IS NULL OR v_body NOT LIKE '%آسفين، الطلب اتلغى%' OR v_body LIKE '%غيرت رأيي%' THEN
    RAISE EXCEPTION '686 G: admin cancel must give the generic text, got %', v_body;
  END IF;

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
