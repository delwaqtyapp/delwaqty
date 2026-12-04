-- Run after migration 713. Synthetic fixtures only, everything rolled back.
-- A user created without a language must default to Arabic, _notify_user must
-- store the Arabic text for them, and an explicit English choice must still
-- be honoured.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid();
  v_lang text;
  v_title text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, u::text || '@example.invalid');
  INSERT INTO public.users(id, email, role)
    VALUES (u, u::text || '@example.invalid', 'customer')
  ON CONFLICT (id) DO NOTHING;

  -- (1) the column default is Arabic now
  SELECT language INTO v_lang FROM public.users WHERE id = u;
  ASSERT v_lang = 'ar', '713 1: new-user language ' || COALESCE(v_lang, 'NULL');

  -- (2) _notify_user stores the Arabic text for such a user
  PERFORM public._notify_user(u, U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705', U&'\0627\0644\0645\062A\062C\0631 \0623\0643\062F \0637\0644\0628\0643',
    'Your order is confirmed', 'The store confirmed your order',
    'order', 'order', gen_random_uuid(), 'confirmed', '/orders/x/tracking', 'r4c02-' || u::text);
  SELECT title INTO v_title FROM public.notifications
   WHERE user_id = u AND idempotency_key = 'r4c02-' || u::text;
  ASSERT v_title = U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705', '713 2: stored title ' || COALESCE(v_title, 'NULL');

  -- (3) an explicit English choice is still honoured
  UPDATE public.users SET language = 'en' WHERE id = u;
  PERFORM public._notify_user(u, U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705', U&'\0627\0644\0645\062A\062C\0631 \0623\0643\062F \0637\0644\0628\0643',
    'Your order is confirmed', 'The store confirmed your order',
    'order', 'order', gen_random_uuid(), 'confirmed', '/orders/x/tracking', 'r4c02-en-' || u::text);
  SELECT title INTO v_title FROM public.notifications
   WHERE user_id = u AND idempotency_key = 'r4c02-en-' || u::text;
  ASSERT v_title = 'Your order is confirmed', '713 3: stored title ' || COALESCE(v_title, 'NULL');

  RAISE NOTICE '713 Arabic-by-default notifications: all assertions passed';
END $$;
ROLLBACK;
