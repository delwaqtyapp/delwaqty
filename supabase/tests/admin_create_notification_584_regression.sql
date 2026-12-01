-- 584 regression: the admin-created member notification no longer embeds the
-- supervising admin's UUID in the member-visible body, and the 484 Arabic
-- trigger maps the new body to Arabic without the UUID (null language counts
-- as Arabic, the app default); English members keep English. The old regexp
-- branch still translates old-shape rows.
BEGIN;
INSERT INTO auth.users(id, email) VALUES
  ('58400000-0000-4000-8000-000000000001', 'zz584-owner@x.invalid'),
  ('58400000-0000-4000-8000-000000000002', 'zz584-en@x.invalid'),
  ('58400000-0000-4000-8000-000000000003', 'zz584-ar@x.invalid'),
  ('58400000-0000-4000-8000-000000000004', 'zz584-null@x.invalid');
-- The signup trigger pre-creates public.users as customer (475).
UPDATE public.users SET role = 'owner' WHERE id = '58400000-0000-4000-8000-000000000001';
UPDATE public.users SET language = 'en' WHERE id = '58400000-0000-4000-8000-000000000002';
UPDATE public.users SET language = 'ar' WHERE id = '58400000-0000-4000-8000-000000000003';
-- ...0004 keeps a null language: the app default, counts as Arabic.
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT public._admin_exec_create(
  '58400000-0000-4000-8000-000000000001',
  '58400000-0000-4000-8000-000000000002');
SELECT public._admin_exec_create(
  '58400000-0000-4000-8000-000000000001',
  '58400000-0000-4000-8000-000000000003');
SELECT public._admin_exec_create(
  '58400000-0000-4000-8000-000000000001',
  '58400000-0000-4000-8000-000000000004');
-- An old-shape row (supervisor clause) must still translate via the old branch.
INSERT INTO public.notifications (user_id, title, body, type)
VALUES ('58400000-0000-4000-8000-000000000003', 'Admin account created',
        'You now have admin access. Your supervisor is Sayed.', 'admin_management');
RESET ROLE;
DO $$
DECLARE v_bodies text[];
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM public.admin_management
    WHERE admin_id = '58400000-0000-4000-8000-000000000004'
  ), '584: admin_management row missing';
  -- en member: English, no UUID
  SELECT array_agg(body) INTO v_bodies FROM public.notifications
   WHERE user_id = '58400000-0000-4000-8000-000000000002' AND type = 'admin_management';
  ASSERT v_bodies = ARRAY['You now have admin access.']::text[],
    '584: en member bodies: ' || coalesce(v_bodies::text, '<null>');
  -- ar member: Arabic new body, plus the old-shape row translated by the old branch
  SELECT array_agg(body) INTO v_bodies FROM public.notifications
   WHERE user_id = '58400000-0000-4000-8000-000000000003' AND type = 'admin_management';
  ASSERT v_bodies @> ARRAY['بقى عندك صلاحية مسؤول.', 'بقى عندك صلاحية مسؤول. المشرف عليك: Sayed.']::text[],
    '584: ar member bodies: ' || coalesce(v_bodies::text, '<null>');
  -- null-language member: Arabic (app default), no UUID
  SELECT array_agg(body) INTO v_bodies FROM public.notifications
   WHERE user_id = '58400000-0000-4000-8000-000000000004' AND type = 'admin_management';
  ASSERT v_bodies = ARRAY['بقى عندك صلاحية مسؤول.']::text[],
    '584: null-language member bodies: ' || coalesce(v_bodies::text, '<null>');
  -- no body anywhere leaks the supervisor UUID
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.notifications
    WHERE body LIKE '%58400000-0000-4000-8000-000000000001%'
  ), '584: supervisor UUID leaked into a notification body';
END $$;
SELECT 'PASS584: no supervisor UUID; Arabic body for ar and null-language members, English for en' result;
ROLLBACK;
