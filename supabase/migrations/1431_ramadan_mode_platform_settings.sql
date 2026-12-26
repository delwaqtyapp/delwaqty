-- 1431: Ramadan mode settings on platform_settings (default off).
--
-- The decision-free foundation of the Ramadan plan: the owner can switch
-- Ramadan mode on and enter the Ramadan window and the daily iftar and
-- suhoor times by hand from the admin settings page. No astronomical
-- calculation and no prayer-times API; the dates and times are whatever
-- the owner types, and they can be corrected at any moment.
--
-- Nothing reads these columns yet. Behaviour that depends on the pending
-- Ramadan decisions (pre-order cutoff, merchant capacity per period,
-- captain iftar pause, cash-settlement extension around maghrib) is not
-- in this change and lands separately, reading these settings when it
-- does. Until then, and with the switch off by default, platform
-- behaviour is exactly as before this migration.
--
-- The columns follow the launch-switch pattern (1377/1378): plain
-- columns on the single platform_settings row, owner-only through
-- guard_platform_settings_owner_fields(), re-issued here from 1378
-- verbatim with one block added. The admin page sends the Ramadan keys
-- only for the owner, so a non-owner admin saving other settings never
-- trips the guard.
--
-- Rollback: supabase/rollback/1431_ramadan_mode_platform_settings_rollback.sql
-- restores the 1378 guard body verbatim and drops the columns.
--
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS ramadan_mode_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS ramadan_start_date date,
  ADD COLUMN IF NOT EXISTS ramadan_end_date date,
  ADD COLUMN IF NOT EXISTS ramadan_iftar_time time,
  ADD COLUMN IF NOT EXISTS ramadan_suhoor_time time;

DO $c1431$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_settings_ramadan_dates_order'
                    AND conrelid = 'public.platform_settings'::regclass) THEN
    ALTER TABLE public.platform_settings
      ADD CONSTRAINT platform_settings_ramadan_dates_order
      CHECK (ramadan_start_date IS NULL OR ramadan_end_date IS NULL
             OR ramadan_end_date >= ramadan_start_date);
  END IF;
END
$c1431$;

COMMENT ON COLUMN public.platform_settings.ramadan_mode_enabled IS
  '1431: Ramadan mode switch, owner-entered from the admin settings page. Default false; nothing reads it yet.';
COMMENT ON COLUMN public.platform_settings.ramadan_start_date IS
  '1431: first day of Ramadan as entered by the owner. NULL = not set.';
COMMENT ON COLUMN public.platform_settings.ramadan_end_date IS
  '1431: last day of Ramadan as entered by the owner. NULL = not set.';
COMMENT ON COLUMN public.platform_settings.ramadan_iftar_time IS
  '1431: daily iftar (maghrib) time as entered by the owner. NULL = not set.';
COMMENT ON COLUMN public.platform_settings.ramadan_suhoor_time IS
  '1431: daily suhoor time as entered by the owner. NULL = not set.';

CREATE OR REPLACE FUNCTION public.guard_platform_settings_owner_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    IF TG_OP = 'UPDATE' AND NEW.require_provider_documents IS DISTINCT FROM OLD.require_provider_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change provider document requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_provider_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change provider document requirements';
      END IF;
    END IF;
    -- 1317: the driver licence requirement is owner-only, same pattern.
    IF TG_OP = 'UPDATE' AND NEW.require_captain_vehicle_documents IS DISTINCT FROM OLD.require_captain_vehicle_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver licence requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_captain_vehicle_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver licence requirements';
      END IF;
    END IF;
    -- 1378: which payment methods a customer order may use is owner-only,
    -- same pattern. NULL (no restriction) is the column default, so an INSERT
    -- that sets any list is an owner write.
    IF TG_OP = 'UPDATE' AND NEW.order_payment_methods IS DISTINCT FROM OLD.order_payment_methods THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the order payment methods';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.order_payment_methods IS NOT NULL THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the order payment methods';
      END IF;
    END IF;
    -- 393: cancellation/refusal suspension durations are owner-only.
    IF NEW.cancel_suspension_days IS DISTINCT FROM OLD.cancel_suspension_days THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
      END IF;
    END IF;
    IF NEW.refusal_suspension_days IS DISTINCT FROM OLD.refusal_suspension_days THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
      END IF;
    END IF;
    -- 443: the WhatsApp OTP destination is owner-only.
    IF NEW.whatsapp_otp_number IS DISTINCT FROM OLD.whatsapp_otp_number THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the WhatsApp OTP destination';
      END IF;
    END IF;
    -- 442/S4 (preserved by the 443 rebase): feature flags are owner-only.
    IF TG_OP = 'UPDATE' AND NEW.feature_flags IS DISTINCT FROM OLD.feature_flags THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change feature flags';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.feature_flags IS DISTINCT FROM '{}'::jsonb THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can set feature flags';
      END IF;
    END IF;
    -- 1431: Ramadan mode is owner-only, same pattern. The switch defaults
    -- to false and the dates/times to NULL, so an INSERT that sets any of
    -- them is an owner write.
    IF TG_OP = 'UPDATE' AND (NEW.ramadan_mode_enabled IS DISTINCT FROM OLD.ramadan_mode_enabled
        OR NEW.ramadan_start_date IS DISTINCT FROM OLD.ramadan_start_date
        OR NEW.ramadan_end_date IS DISTINCT FROM OLD.ramadan_end_date
        OR NEW.ramadan_iftar_time IS DISTINCT FROM OLD.ramadan_iftar_time
        OR NEW.ramadan_suhoor_time IS DISTINCT FROM OLD.ramadan_suhoor_time) THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change Ramadan mode settings';
      END IF;
    ELSIF TG_OP = 'INSERT' AND (NEW.ramadan_mode_enabled IS TRUE
        OR NEW.ramadan_start_date IS NOT NULL
        OR NEW.ramadan_end_date IS NOT NULL
        OR NEW.ramadan_iftar_time IS NOT NULL
        OR NEW.ramadan_suhoor_time IS NOT NULL) THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change Ramadan mode settings';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DO $p1431$
BEGIN
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'platform_settings'
         AND column_name IN ('ramadan_mode_enabled', 'ramadan_start_date',
                             'ramadan_end_date', 'ramadan_iftar_time',
                             'ramadan_suhoor_time')) <> 5 THEN
    RAISE EXCEPTION '1431 post-check failed: Ramadan columns are missing';
  END IF;
  IF position('ramadan_mode_enabled' IN pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1431 post-check failed: guard does not cover ramadan_mode_enabled';
  END IF;
END
$p1431$;
