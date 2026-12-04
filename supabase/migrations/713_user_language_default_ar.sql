-- 713: new users default to Arabic notifications (R4-02).
-- Why: users.language DEFAULT 'en' while the app is Arabic-first, so every user
-- created without an explicit language got English order notifications (and
-- English push) even though the app runs in Arabic. _notify_user (489) already
-- falls back to Arabic when language is NULL; the column default was the leak.
-- Existing rows are untouched: a user who genuinely chose English keeps it.
-- Re-runnable.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'users'
         AND column_name = 'language'
         AND column_default = '''en''::text') THEN
    RAISE EXCEPTION '713: users.language default drifted from the pinned pre-image ''en''';
  END IF;
END $$;

ALTER TABLE public.users ALTER COLUMN language SET DEFAULT 'ar';

DO $$
BEGIN
  ASSERT (SELECT column_default FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'users'
         AND column_name = 'language') = '''ar''::text',
    '713: users.language default is not ''ar'' after the change';
END $$;
