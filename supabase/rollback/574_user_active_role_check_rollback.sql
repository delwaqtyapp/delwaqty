-- Rollback for 574.
ALTER TABLE public.user_active_role DROP CONSTRAINT IF EXISTS user_active_role_role_check;
