-- 747: the platform app name must not be blank (R4-11).
--
-- Round 4 admin testing found the settings page showing an empty app name:
-- the live platform_settings row (id='default') holds app_name = ''.
-- The column DEFAULT is 'Delwaqty' (001_initial_schema) and the settings
-- page's F46 validation already refuses an empty name on save, so the ''
-- predates that validation and no save can produce it anymore - but the
-- stored '' is still what the page hydrates and what the app reads, so it
-- must be repaired at the source.
--
-- Fix (both halves, same PR):
--   * SQL: backfill the default row to 'Delwaqty' where the name is blank
--     (empty or whitespace-only). A custom non-blank name is never touched.
--   * Dart (same PR): the settings page _hydrate treats a blank app_name
--     as missing and falls back to AppConstants.appName, so a blank can
--     never render as an empty field again even before the backfill lands.
--
-- Method: one conditional UPDATE, re-runnable no-op. A0 refuses unless the
-- table + column exist, the default row exists, and the column default is
-- still 'Delwaqty' (the backfill value must match it).
-- Rollback: supabase/rollback/747_platform_settings_app_name_backfill_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'app_name' AND data_type = 'text') THEN
    RAISE EXCEPTION '747 A0: platform_settings.app_name (text) missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION '747 A0: platform_settings default row missing';
  END IF;
  IF position('Delwaqty' in coalesce((SELECT column_default FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'app_name'), '')) = 0 THEN
    RAISE EXCEPTION '747 A0: app_name column default is not Delwaqty - reconcile drift first';
  END IF;
END $a0$;

UPDATE public.platform_settings
   SET app_name = 'Delwaqty'
 WHERE id = 'default'
   AND btrim(app_name) = '';

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.platform_settings
              WHERE id = 'default' AND btrim(app_name) = '') THEN
    RAISE EXCEPTION '747: default-row app_name is still blank after the backfill';
  END IF;
END $post$;
