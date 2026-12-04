-- Rollback for 748_platform_settings_app_name_backfill.sql (R4-11).
-- Restores the blank app_name the backfill repaired, but ONLY where the
-- value is still the backfilled 'Delwaqty' - a custom name an admin set
-- meanwhile is never clobbered. Re-runnable.
UPDATE public.platform_settings
   SET app_name = ''
 WHERE id = 'default'
   AND app_name = 'Delwaqty';
