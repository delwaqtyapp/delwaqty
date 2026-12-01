-- 583 regression: account deletion also removes the member's
-- customer_id_verifications rows (578). Same service_role call shape as the
-- 404 helper-lockdown test.
BEGIN;
INSERT INTO auth.users(id, email)
VALUES ('58300000-0000-4000-8000-000000000001', 'zz583@x.invalid');
-- The signup trigger pre-creates public.users as customer (475).
INSERT INTO public.customer_id_verifications(user_id, id_card_path)
VALUES ('58300000-0000-4000-8000-000000000001',
        '58300000-0000-4000-8000-000000000001/verification/zz583_idcard.jpg');
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT public.delete_user_data('58300000-0000-4000-8000-000000000001', 'zz583-regression');
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.customer_id_verifications
    WHERE user_id = '58300000-0000-4000-8000-000000000001'
  ), '583: customer_id_verifications rows survived account deletion';
  ASSERT NOT EXISTS (
    SELECT 1 FROM auth.users
    WHERE id = '58300000-0000-4000-8000-000000000001'
  ), '583: auth user survived account deletion';
END $$;
SELECT 'PASS583: delete_user_data removes customer_id_verifications' result;
ROLLBACK;
