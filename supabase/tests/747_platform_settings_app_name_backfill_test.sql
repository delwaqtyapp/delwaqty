-- Run after migration 747. Synthetic fixtures only, everything rolled back.
-- The default platform_settings row must never hold a blank app_name (R4-11):
--   1. the live bug state (app_name = '') is repaired to 'Delwaqty' by the
--      backfill statement;
--   2. re-running the backfill is a no-op;
--   3. a custom non-blank name is never clobbered;
--   4. a whitespace-only name is repaired too;
--   5. the column default is still 'Delwaqty'.
-- The test runs as the session (owner) role, like the migration itself: even
-- a SETTINGS_EDIT holder cannot write app_name through RLS (678 C2), so no
-- authenticated role switch is used here.
BEGIN;
DO $$
DECLARE
  v_text text;
  v_default text;
BEGIN
  -- (1) simulate the live bug state, then apply the backfill statement.
  UPDATE public.platform_settings SET app_name = '' WHERE id = 'default';
  SELECT app_name INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = '', '747 1a: could not stage the blank app_name, got ' || coalesce(v_text, 'NULL');
  UPDATE public.platform_settings
     SET app_name = 'Delwaqty'
   WHERE id = 'default'
     AND btrim(app_name) = '';
  SELECT app_name INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = 'Delwaqty', '747 1b: backfill did not repair the blank name, got ' || coalesce(v_text, 'NULL');

  -- (2) re-running the backfill changes nothing.
  UPDATE public.platform_settings
     SET app_name = 'Delwaqty'
   WHERE id = 'default'
     AND btrim(app_name) = '';
  SELECT app_name INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = 'Delwaqty', '747 2: backfill re-run changed the name to ' || coalesce(v_text, 'NULL');

  -- (3) a custom name survives the backfill.
  UPDATE public.platform_settings SET app_name = '747 Custom' WHERE id = 'default';
  UPDATE public.platform_settings
     SET app_name = 'Delwaqty'
   WHERE id = 'default'
     AND btrim(app_name) = '';
  SELECT app_name INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = '747 Custom', '747 3: backfill clobbered a custom name, got ' || coalesce(v_text, 'NULL');

  -- (4) a whitespace-only name is repaired too.
  UPDATE public.platform_settings SET app_name = '   ' WHERE id = 'default';
  UPDATE public.platform_settings
     SET app_name = 'Delwaqty'
   WHERE id = 'default'
     AND btrim(app_name) = '';
  SELECT app_name INTO v_text FROM public.platform_settings WHERE id = 'default';
  ASSERT v_text = 'Delwaqty', '747 4: whitespace-only name not repaired, got ' || coalesce(v_text, 'NULL');

  -- (5) the column default is still 'Delwaqty'.
  SELECT column_default INTO v_default FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'platform_settings'
     AND column_name = 'app_name';
  ASSERT position('Delwaqty' in coalesce(v_default, '')) > 0,
    '747 5: app_name column default drifted: ' || coalesce(v_default, 'NULL');

  RAISE NOTICE '747 platform_settings app_name backfill: all assertions passed';
END $$;
ROLLBACK;
