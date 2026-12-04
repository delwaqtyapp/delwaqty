-- Run after 709. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u_m uuid := gen_random_uuid(); -- merchant owner
  u_c1 uuid := gen_random_uuid(); -- paid order, merchant reject
  u_c2 uuid := gen_random_uuid(); -- self-cancel, Arabic reason code
  u_c3 uuid := gen_random_uuid(); -- coupon order, merchant reject with custom reason
  u_c4 uuid := gen_random_uuid(); -- English-language customer, self-cancel
  u_s uuid := gen_random_uuid(); -- stranger
  u_new uuid := gen_random_uuid(); -- fresh account, language default check
  m1 uuid;
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid();
  res jsonb;
  v_body text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u_m, 'z709.m@example.invalid'),
    (u_c1, 'z709.c1@example.invalid'),
    (u_c2, 'z709.c2@example.invalid'),
    (u_c3, 'z709.c3@example.invalid'),
    (u_c4, 'z709.c4@example.invalid'),
    (u_s, 'z709.s@example.invalid'),
    (u_new, 'z709.new@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u_m;
  UPDATE public.users SET language = 'en' WHERE id = u_c4;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open)
    VALUES (u_m, 'z709 shop', 'z709.m@example.invalid', 'restaurant', 'active', true)
    RETURNING id INTO m1;

  -- Orders are inserted directly (status pending). The INSERT trigger sends
  -- the merchant one new-order notice per order; the asserts below count
  -- only cancel notices.
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method, subtotal, total_amount)
    VALUES
    (o1, u_c1, m1, 'pending', 'paid', 'cash', 50, 50),
    (o2, u_c2, m1, 'pending', 'pending', 'cash', 50, 50),
    (o3, u_c3, m1, 'pending', 'pending', 'cash', 50, 50),
    (o4, u_c4, m1, 'pending', 'pending', 'cash', 50, 50),
    (o5, u_c1, m1, 'pending', 'pending', 'cash', 50, 50);
  UPDATE public.orders SET coupon_id = gen_random_uuid() WHERE id = o3;

  -- The column default itself is now Arabic (the migration's ALTER COLUMN).
  ASSERT (SELECT column_default FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'users'
             AND column_name = 'language') = '''ar''::text',
    '709 a: users.language default must be ar';
  -- And a fresh account created through the signup trigger gets Arabic.
  ASSERT (SELECT language FROM public.users WHERE id = u_new) = 'ar',
    '709 a: new accounts must default to Arabic';

  PERFORM set_config('request.jwt.claim.sub', u_m::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '709 fixture: merchant must not be admin';

  -- A: merchant rejects a PAID order with no reason -> exactly ONE customer
  -- notice, with the default reason + the refund sentence, no generic
  -- Arabic duplicate, no coupon sentence.
  res := public.merchant_reject_order(o1, NULL);
  ASSERT (res->>'ok')::boolean, '709 b: merchant reject must succeed';
  -- 709: notifications RLS ("Users read own notifications") hides other
  -- users' rows from role authenticated, so the counts below run as
  -- postgres; the RPC calls stay as the merchant.
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = u_c1) = 1,
    '709 b: one cancel notice, not two (was: RPC + trigger)';
  SELECT body INTO v_body FROM public.notifications WHERE user_id = u_c1 ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body LIKE '%رفض المتجر الطلب%', '709 b: notice must keep the reason';
  ASSERT v_body LIKE '%رجّعنا فلوسك كاملة في محفظتك.%', '709 b: notice must keep the refund sentence';
  ASSERT v_body NOT LIKE '%المتجر اعتذر عن تنفيذ%', '709 b: the old generic duplicate must be gone';
  ASSERT v_body NOT LIKE '%والكوبون%', '709 b: no coupon sentence without a coupon';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = u_m AND (title LIKE '%إلغاء%' OR body LIKE '%إلغاء%')) = 0,
    '709 b: the merchant gets no cancel notice for his own rejection';
  PERFORM set_config('role', 'authenticated', true);

  -- C: merchant rejects an UNPAID order with a coupon and a custom reason.
  res := public.merchant_reject_order(o3, 'مغلق اليوم');
  ASSERT (res->>'ok')::boolean, '709 c: merchant reject with reason must succeed';
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = u_c3) = 1,
    '709 c: one cancel notice, not two';
  SELECT body INTO v_body FROM public.notifications WHERE user_id = u_c3 ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body LIKE '%مغلق اليوم%', '709 c: notice must keep the custom reason';
  ASSERT v_body LIKE '%والكوبون اللي استخدمته رجعلك تاني.%', '709 c: notice must keep the coupon sentence';
  ASSERT v_body NOT LIKE '%رجّعنا فلوسك%', '709 c: no refund sentence for an unpaid order';
  PERFORM set_config('role', 'authenticated', true);

  -- Guards: a stranger cannot reject, and the failed calls notify nobody.
  PERFORM set_config('request.jwt.claim.sub', u_s::text, true);
  res := public.merchant_reject_order(o5, NULL);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'FORBIDDEN', '709 d: stranger must get FORBIDDEN';
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = u_c1) = 1,
    '709 d: a refused reject must notify nobody';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'postgres', true);
  res := public.merchant_reject_order(o5, NULL);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED', '709 d: unauthenticated must get UNAUTHENTICATED';

  -- B: customer self-cancel stores the raw code; the push must carry the
  -- localized reason, not 'changed_mind'. (Direct UPDATE: same final row
  -- state as cancel_order, which the trigger then notifies about. The
  -- refund/coupon release inside cancel_order is not part of this test.)
  UPDATE public.orders SET status = 'cancelled', cancelled_by = 'customer', cancelled_reason = 'changed_mind' WHERE id = o2;
  SELECT body INTO v_body FROM public.notifications WHERE user_id = u_c2 ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body = 'غيرت رأيي', '709 e: Arabic customer must get the localized reason, not the raw code';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = u_m AND idempotency_key = 'order-' || o2::text || '-cancelled-m') = 1,
    '709 e: the merchant must get exactly one cancel notice for a customer cancel';
  ASSERT (SELECT body FROM public.notifications WHERE user_id = u_m AND idempotency_key = 'order-' || o2::text || '-cancelled-m') LIKE '%العميل ألغى%',
    '709 e: merchant cancel notice must say the customer cancelled';

  -- D: the same reason code in English for an English-language customer.
  UPDATE public.orders SET status = 'cancelled', cancelled_by = 'customer', cancelled_reason = 'wrong_address' WHERE id = o4;
  SELECT body INTO v_body FROM public.notifications WHERE user_id = u_c4 ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body = 'Wrong address entered', '709 f: English customer must get the localized English reason';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
