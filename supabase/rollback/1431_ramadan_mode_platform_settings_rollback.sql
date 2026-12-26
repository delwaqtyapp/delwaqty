-- 1431 rollback: guard_platform_settings_owner_fields() back to the 1378
-- body verbatim, then the Ramadan columns and their check constraint are
-- dropped. Any Ramadan window the owner entered is lost with the columns;
-- that is what rolling this change back means.
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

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
  END IF;
  RETURN NEW;
END;
$function$;

ALTER TABLE public.platform_settings
  DROP CONSTRAINT IF EXISTS platform_settings_ramadan_dates_order;

ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS ramadan_mode_enabled,
  DROP COLUMN IF EXISTS ramadan_start_date,
  DROP COLUMN IF EXISTS ramadan_end_date,
  DROP COLUMN IF EXISTS ramadan_iftar_time,
  DROP COLUMN IF EXISTS ramadan_suhoor_time;

DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1431', 'Ramadan mode platform settings rolled back: 1378 guard restored, Ramadan columns dropped')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
