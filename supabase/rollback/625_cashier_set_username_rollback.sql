-- Rollback of 625 (additive). Usernames already claimed stay on the accounts
-- (they are ordinary users.username values).
DROP FUNCTION IF EXISTS public.cashier_set_username(text);
DROP TABLE IF EXISTS public.cashier_username_changes;
