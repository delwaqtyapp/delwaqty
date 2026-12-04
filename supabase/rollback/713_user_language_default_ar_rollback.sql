-- Rollback for 713: restore the English default for users.language.
ALTER TABLE public.users ALTER COLUMN language SET DEFAULT 'en';
