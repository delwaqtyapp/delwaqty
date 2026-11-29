-- 491: notify a member when a sanction is issued or revoked. Reuses _notify_user (489).
CREATE OR REPLACE FUNCTION public._trg_notify_sanction() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
    IF TG_OP = 'INSERT' THEN
      PERFORM public._notify_user(NEW.target_user_id,
        U&'\062A\0645 \062A\0637\0628\064A\0642 \0625\062C\0631\0627\0621 \0639\0644\0649 \062D\0633\0627\0628\0643',
        U&'\0635\062F\0631 \0625\062C\0631\0627\0621 \0625\062F\0627\0631\064A \0628\062D\0642 \062D\0633\0627\0628\0643' || COALESCE(U&' \002D ' || NEW.reason, ''),
        'An action was applied to your account',
        'An administrative action was issued on your account.' || COALESCE(' Reason: ' || NEW.reason, ''),
        'security', 'sanction', NEW.id, 'issued', '/notifications', 'sanc:' || NEW.id || ':issued', 'all');
    ELSIF NEW.action_status = 'revoked' AND OLD.action_status IS DISTINCT FROM 'revoked' THEN
      PERFORM public._notify_user(NEW.target_user_id,
        U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0625\062C\0631\0627\0621 \0639\0644\0649 \062D\0633\0627\0628\0643',
        U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0625\062C\0631\0627\0621 \0627\0644\0625\062F\0627\0631\064A \0627\0644\0630\064A \0635\062F\0631 \0628\062D\0642 \062D\0633\0627\0628\0643',
        'The action on your account was revoked',
        'The administrative action on your account was revoked.',
        'security', 'sanction', NEW.id, 'revoked', '/notifications', 'sanc:' || NEW.id || ':revoked', 'all');
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block a sanction
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_sanction() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_sanction_ins ON public.sanctions;
CREATE TRIGGER trg_notify_sanction_ins AFTER INSERT ON public.sanctions
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_sanction();
DROP TRIGGER IF EXISTS trg_notify_sanction_upd ON public.sanctions;
CREATE TRIGGER trg_notify_sanction_upd AFTER UPDATE OF action_status ON public.sanctions
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_sanction();
