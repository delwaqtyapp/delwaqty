-- 1378: platform_settings.order_payment_methods becomes an owner-only field.
--
-- 1377 added the column that decides which payment methods a customer order may
-- be created with (NULL = no restriction, '{cash}' = the cash-only launch). It
-- did not add the column to guard_platform_settings_owner_fields(), so any admin
-- whom the platform_settings UPDATE policy admits (a country admin, 367) could
-- switch InstaPay, Vodafone Cash, the wallet or cards on or off. Every other
-- launch switch on this row (provider documents, captain vehicle documents,
-- suspension durations, the WhatsApp OTP number, feature flags) is owner-only.
--
-- What changes: the guard, re-issued from 1317 verbatim with one block added for
-- order_payment_methods, in the same UPDATE / INSERT shape as the other
-- switches. Nothing else in the body changes. CREATE OR REPLACE keeps the
-- function's owner and grants, and the trigger (trg_guard_platform_settings_owner_fields,
-- baseline) already fires BEFORE INSERT OR UPDATE, so it needs no change.
--
-- Callers with no auth.uid() (postgres, migrations, the service key without a
-- user claim) are not affected: the guard has always skipped them.
--
-- Rollback: supabase/rollback/1378_order_payment_methods_owner_only_rollback.sql
-- restores the 1317 body verbatim.
--
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

-- 0. Precondition: the column 1377 creates is there.
DO $pre1378$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema = 'public' AND table_name = 'platform_settings'
                   AND column_name = 'order_payment_methods') THEN
    RAISE EXCEPTION '1378 aborted: platform_settings.order_payment_methods is missing; apply 1377 first';
  END IF;
END
$pre1378$;

-- 1. The guard, re-issued from 1317 with order_payment_methods added.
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

-- 2. Post-check: the installed guard covers the new column.
DO $p1378$
BEGIN
  IF position('order_payment_methods' IN pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1378 post-check failed: guard does not cover order_payment_methods';
  END IF;
END
$p1378$;
