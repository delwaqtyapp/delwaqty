-- 480: a verified badge must not outlive the conditions it was granted under.
-- set_verified_badge only grants for an active, approved, non-anonymized member with the
-- right role. Nothing removed the badge afterwards, so a suspended or rejected member kept
-- it. This trigger clears the badge (and its by/at stamps) the moment the member stops
-- meeting those conditions, whoever makes the change, and writes an audit row. It never
-- grants. Re-granting stays with set_verified_badge. Existing rows are not touched.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.
DO $a0$
BEGIN
  IF to_regprocedure('public.users_auto_clear_verified_badge()') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'users_zz_auto_clear_verified_badge' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '480: pre-image changed (function or trigger already exists)';
  END IF;
END $a0$;

CREATE FUNCTION public.users_auto_clear_verified_badge()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF NEW.verified_badge IS TRUE
     AND (NEW.account_status IS DISTINCT FROM 'active'
          OR NEW.verification_status IS DISTINCT FROM 'approved'
          OR NEW.anonymized_at IS NOT NULL
          OR NEW.role NOT IN ('driver', 'merchant', 'provider')) THEN
    NEW.verified_badge := false;
    NEW.verified_badge_by := NULL;
    NEW.verified_badge_at := NULL;
    PERFORM public.write_audit('VERIFIED_BADGE_AUTO_REVOKED', 'users', NEW.id::text,
      jsonb_build_object('account_status', NEW.account_status, 'verification_status', NEW.verification_status));
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.users_auto_clear_verified_badge() FROM PUBLIC, anon, authenticated;

-- Named so it fires after users_guard_verified_badge (triggers run alphabetically):
-- the guard has already checked the client's own change by then.
CREATE TRIGGER users_zz_auto_clear_verified_badge
  BEFORE UPDATE OF account_status, verification_status, anonymized_at, role ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.users_auto_clear_verified_badge();
