-- Rollback for 760: drops the platform_settings write guard trigger and
-- function, restoring the 393 + 672-only guard set (the R4-08 hole returns).
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_platform_settings_write'),
    'rollback: 760 is not applied - nothing to roll back';
END $a0$;

DROP TRIGGER IF EXISTS trg_guard_platform_settings_write ON public.platform_settings;
DROP FUNCTION IF EXISTS public.guard_platform_settings_write();

DO $do$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger
                      WHERE tgrelid = 'public.platform_settings'::regclass
                        AND tgname = 'trg_guard_platform_settings_write'),
    'rollback: the 760 trigger is still present';
  ASSERT to_regprocedure('public.guard_platform_settings_write()') IS NULL,
    'rollback: the 760 function is still present';
  ASSERT to_regprocedure('public.guard_platform_settings_owner_fields()') IS NOT NULL,
    'rollback: the 393 guard is gone';
  ASSERT to_regprocedure('public.guard_default_delivery_radius()') IS NOT NULL,
    'rollback: the 672 guard is gone';
END $do$;
