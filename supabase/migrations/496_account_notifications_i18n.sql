-- 496: account notices in AR/EN by users.language: role change, verified badge granted/removed.
-- Member deletion: the deleted account cannot be notified, so nothing is sent for it.
-- Reuses _notify_user (489). A failure never blocks the update. No reasons or admin names in the text.
CREATE OR REPLACE FUNCTION public.notify_user_account_changes() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
BEGIN
  BEGIN
    IF NEW.anonymized_at IS NOT NULL OR NEW.account_status IS DISTINCT FROM 'active' THEN
      RETURN NEW;
    END IF;
    IF NEW.role IS DISTINCT FROM OLD.role AND NEW.role IS NOT NULL
       AND NOT (OLD.role = 'customer' AND EXISTS (
             SELECT 1 FROM public.work_requests w
              WHERE w.user_id = NEW.id AND w.status = 'pending' AND w.account_type = NEW.role)) THEN
      -- (an approved work request already sends its own notice)
      PERFORM public._notify_user(NEW.id,
        U&'\062A\0645 \062A\063A\064A\064A\0631 \0646\0648\0639 \062D\0633\0627\0628\0643',
        U&'\0646\0648\0639 \062D\0633\0627\0628\0643 \0627\0644\0622\0646: ' || CASE NEW.role
      WHEN 'customer' THEN U&'\0639\0645\064A\0644'
      WHEN 'merchant' THEN U&'\062A\0627\062C\0631'
      WHEN 'driver' THEN U&'\0633\0627\0626\0642'
      WHEN 'provider' THEN U&'\0645\0632\0648\062F \062E\062F\0645\0629'
      WHEN 'delivery' THEN U&'\0645\0646\062F\0648\0628 \062A\0648\0635\064A\0644'
      WHEN 'admin' THEN U&'\0645\0634\0631\0641'
      WHEN 'owner' THEN U&'\0645\0627\0644\0643'
      ELSE U&'\062C\062F\064A\062F' END || U&'.',
        U&'Your account type changed',
        'Your account type is now: ' || CASE NEW.role
      WHEN 'customer' THEN U&'customer'
      WHEN 'merchant' THEN U&'merchant'
      WHEN 'driver' THEN U&'driver'
      WHEN 'provider' THEN U&'service provider'
      WHEN 'delivery' THEN U&'delivery courier'
      WHEN 'admin' THEN U&'admin'
      WHEN 'owner' THEN U&'owner'
      ELSE 'new' END || '.',
        'account', 'user', NEW.id, 'role_changed', NULL, 'acct-role-' || NEW.id::text || '-' || v_stamp);
    END IF;
    IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge THEN
      IF COALESCE(NEW.verified_badge, false) THEN
        PERFORM public._notify_user(NEW.id,
          U&'\0645\0628\0631\0648\0643\060C \062D\0633\0627\0628\0643 \0645\0648\062B\0651\0642 \2705', U&'\062A\0645 \0645\0646\062D\0643 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642 \0639\0644\0649 \062D\0633\0627\0628\0643.',
          U&'Congratulations, you are verified \2705', 'The verified badge was added to your account.',
          'account', 'user', NEW.id, 'badge_granted', NULL, 'acct-badge-on-' || NEW.id::text || '-' || v_stamp);
      ELSIF COALESCE(OLD.verified_badge, false) THEN
        PERFORM public._notify_user(NEW.id,
          U&'\062A\0645 \0625\0632\0627\0644\0629 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642', U&'\062A\0645 \0625\0632\0627\0644\0629 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642 \0645\0646 \062D\0633\0627\0628\0643. \0631\0627\062C\0639 \0645\0633\062A\0646\062F\0627\062A\0643 \0623\0648 \062A\0648\0627\0635\0644 \0645\0639 \0627\0644\062F\0639\0645.',
          U&'Verified badge removed', 'The verified badge was removed from your account. Review your documents or contact support.',
          'account', 'user', NEW.id, 'badge_revoked', NULL, 'acct-badge-off-' || NEW.id::text || '-' || v_stamp);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_user_account_changes() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS users_notify_account_changes ON public.users;
CREATE TRIGGER users_notify_account_changes AFTER UPDATE OF role, verified_badge ON public.users
  FOR EACH ROW WHEN (OLD.role IS DISTINCT FROM NEW.role OR OLD.verified_badge IS DISTINCT FROM NEW.verified_badge)
  EXECUTE FUNCTION public.notify_user_account_changes();
