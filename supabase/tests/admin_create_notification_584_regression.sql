-- 584 regression: the admin-created member notification no longer embeds the
-- supervising admin's UUID in the member-visible body.
BEGIN;
INSERT INTO auth.users(id, email) VALUES
  ('58400000-0000-4000-8000-000000000001', 'zz584-owner@x.invalid'),
  ('58400000-0000-4000-8000-000000000002', 'zz584-member@x.invalid');
-- The signup trigger pre-creates public.users as customer (475).
UPDATE public.users SET role = 'owner' WHERE id = '58400000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT public._admin_exec_create(
  '58400000-0000-4000-8000-000000000001',
  '58400000-0000-4000-8000-000000000002');
RESET ROLE;
DO $$
DECLARE v_body text;
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM public.admin_management
    WHERE admin_id = '58400000-0000-4000-8000-000000000002'
  ), '584: admin_management row missing';
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = '58400000-0000-4000-8000-000000000002'
     AND type = 'admin_management'
   ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body = 'You now have admin access.',
    '584: unexpected notification body: ' || coalesce(v_body, '<null>');
  ASSERT v_body NOT LIKE '%58400000-0000-4000-8000-000000000001%',
    '584: supervisor UUID leaked into the notification body';
END $$;
SELECT 'PASS584: admin-created notification carries no supervisor UUID' result;
ROLLBACK;
