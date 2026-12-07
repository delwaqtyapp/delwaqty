-- 1095: non-owner admins can no longer rewrite platform settings (R4-08 / V1-025).
--
-- Renumbered from 760 on 2026-12-07: 760 is at or below the tree's highest
-- migration number, so no route would ever apply it - the applier refuses at or
-- below the registry high-water, the chain runner refuses it, and db push skips
-- it. The RAISE EXCEPTION messages below still say 760 on purpose; they are
-- message text, not a marker another file compares against, and the header is
-- the place a reader learns the number's history.
--
-- The hole, live: 367's UPDATE policy on platform_settings admits every
-- country admin, and the only column guards were 393's owner-only fields
-- (require_provider_documents, cancel/refusal suspension days) and 672's
-- radius gate. Every other column - maintenance_mode, the voice/media/call
-- kill-switches, support numbers, the app name, the promotions blob, ... -
-- had NO permission check at all: any country admin could PATCH it through
-- the API and get a 200, while the settings page's owner-only locks were
-- UI-only. Round 4 proved it live (R4-08): a non-owner admin PATCHed
-- platform_settings and the server accepted it.
--
-- Note on the Round 4 repro itself: the probe PATCHed the delivery radius
-- back to its current value (15.0). That one column is 672's by design - a
-- SETTINGS_EDIT holder at platform scope may change it, and the test admin
-- holds every code - so the radius 200 is the 672 gate working, not the
-- hole. The hole is every OTHER column, and this migration closes it.
--
-- The rule (mirrors the settings page's own split):
--   * the owner can change anything;
--   * the radius keeps its 672 gate (SETTINGS_EDIT at platform scope) and
--     is not judged by this guard;
--   * support_email and max_drivers_per_zone - the two fields the settings
--     page deliberately leaves editable for non-owner admins - need
--     SETTINGS_EDIT at platform scope (the 672 pair);
--   * every other column is owner-only, including columns added later
--     (fail closed by construction: the allowlists are explicit, so an
--     unnamed column defaults to owner-only).
-- Backend writes (auth.uid() IS NULL: migrations, jobs, service role) pass
-- through, as in 672. updated_at is bookkeeping and is ignored here.
-- The 393 setters (owner-only) and the 672 setter (radius) are unaffected:
-- the owner passes, and the radius setter touches only the radius column.
--
-- Method: one new guard function + BEFORE UPDATE trigger, the 672 pattern.
-- No existing function is modified. A0 refuses unless 393 and 672 are
-- applied and the operational-pair columns exist.
-- Rollback: supabase/rollback/1095_platform_settings_write_guard_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION 'A0: platform_settings missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class
                  WHERE oid = 'public.platform_settings'::regclass AND relrowsecurity) THEN
    RAISE EXCEPTION 'A0: platform_settings has no row level security - pre-image changed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION 'A0: the platform_settings singleton row is missing';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
         WHERE table_schema = 'public' AND table_name = 'platform_settings'
           AND column_name IN ('support_email', 'max_drivers_per_zone', 'maintenance_mode', 'app_name', 'default_max_delivery_radius_km')) <> 5 THEN
    RAISE EXCEPTION 'A0: an expected platform_settings column is missing';
  END IF;
  IF to_regprocedure('public.guard_platform_settings_owner_fields()') IS NULL THEN
    RAISE EXCEPTION 'A0: 393 guard missing - apply 393 first';
  END IF;
  IF to_regprocedure('public.guard_default_delivery_radius()') IS NULL THEN
    RAISE EXCEPTION 'A0: 672 guard missing - apply 672 first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_default_delivery_radius') THEN
    RAISE EXCEPTION 'A0: 672 radius trigger missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.platform_settings'::regclass
                AND tgname = 'trg_guard_platform_settings_write') THEN
    RAISE EXCEPTION '760: already applied';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.guard_platform_settings_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Server-side writes (auth.uid() IS NULL: migrations, jobs, service role)
  -- pass; a client write is judged below. Same convention as 672.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  -- The owner can change anything.
  IF public._is_owner_uid(auth.uid()) THEN
    RETURN NEW;
  END IF;
  -- 760: anything outside the two allowlists below is owner-only. The
  -- allowlists are explicit, so a column added later defaults to owner-only.
  -- Allowlist 1 is the radius (judged by its own 672 trigger, not here);
  -- updated_at is bookkeeping. Allowlist 2 is the operational pair the
  -- settings page leaves editable for non-owner admins.
  IF (to_jsonb(NEW) - 'default_max_delivery_radius_km' - 'updated_at'
        - 'support_email' - 'max_drivers_per_zone')
       IS DISTINCT FROM
     (to_jsonb(OLD) - 'default_max_delivery_radius_km' - 'updated_at'
        - 'support_email' - 'max_drivers_per_zone') THEN
    RAISE EXCEPTION 'Only the platform owner can change platform settings';
  END IF;
  IF (to_jsonb(NEW) - 'default_max_delivery_radius_km' - 'updated_at')
       IS DISTINCT FROM
     (to_jsonb(OLD) - 'default_max_delivery_radius_km' - 'updated_at') THEN
    -- Only the operational pair changed: needs SETTINGS_EDIT at platform
    -- scope (the 672 pair). A country admin without the code is refused.
    IF NOT (public.has_permission('SETTINGS_EDIT')
            AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
      RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change platform settings';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.guard_platform_settings_write() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_guard_platform_settings_write ON public.platform_settings;
CREATE TRIGGER trg_guard_platform_settings_write
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_platform_settings_write();

DO $post$
BEGIN
  IF to_regprocedure('public.guard_platform_settings_write()') IS NULL THEN
    RAISE EXCEPTION '760: the write guard function is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_platform_settings_write') THEN
    RAISE EXCEPTION '760: the write guard trigger is missing';
  END IF;
  IF has_function_privilege('authenticated', 'public.guard_platform_settings_write()', 'EXECUTE') THEN
    RAISE EXCEPTION '760: authenticated can call the guard directly';
  END IF;
  -- 393 and 672 guards still in place - 760 adds a gate, it does not move one.
  IF to_regprocedure('public.guard_platform_settings_owner_fields()') IS NULL
     OR to_regprocedure('public.guard_default_delivery_radius()') IS NULL THEN
    RAISE EXCEPTION '760: a pre-existing settings guard is gone';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_default_delivery_radius') THEN
    RAISE EXCEPTION '760: the 672 radius trigger is gone';
  END IF;
END $post$;
