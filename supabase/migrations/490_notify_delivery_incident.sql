-- 490: notify the reporter when an admin resolves a delivery incident. Reuses _notify_user (489).
CREATE OR REPLACE FUNCTION public._trg_notify_delivery_incident() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_link text;
BEGIN
  BEGIN
    IF NEW.status IS NOT DISTINCT FROM OLD.status OR NEW.status <> 'resolved' THEN RETURN NEW; END IF;
    v_link := CASE
      WHEN NEW.reporter_role = 'driver' THEN '/driver/hub'
      WHEN NEW.order_id IS NOT NULL THEN '/orders/' || NEW.order_id || '/tracking'
      ELSE '/notifications' END;
    PERFORM public._notify_user(NEW.reporter_user_id,
      U&'\062A\0645 \062D\0644 \0628\0644\0627\063A \0627\0644\062A\0648\0635\064A\0644',
      U&'\0631\0627\062C\0639 \0641\0631\064A\0642 \0627\0644\0625\062F\0627\0631\0629 \0628\0644\0627\063A\0643 \0648\0623\063A\0644\0642\0647' || CASE NEW.resolution
        WHEN 'redelivered' THEN U&' (\0625\0639\0627\062F\0629 \0627\0644\062A\0648\0635\064A\0644)'
        WHEN 'returned_to_merchant' THEN U&' (\0625\0631\062C\0627\0639 \0644\0644\062A\0627\062C\0631)'
        WHEN 'cancelled' THEN U&' (\0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628)'
        ELSE '' END,
      'Delivery report resolved',
      'The team reviewed and closed your delivery report' || CASE NEW.resolution
        WHEN 'redelivered' THEN ' (redelivery).'
        WHEN 'returned_to_merchant' THEN ' (returned to the merchant).'
        WHEN 'cancelled' THEN ' (order cancelled).'
        ELSE '.' END,
      'delivery', 'delivery_incident', NEW.id, 'resolved', v_link,
      'dinc:' || NEW.id || ':resolved',
      CASE WHEN NEW.reporter_role = 'driver' THEN 'driver' ELSE 'customer' END);
  EXCEPTION WHEN OTHERS THEN NULL; -- never block the incident resolution
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_delivery_incident() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_delivery_incident ON public.delivery_incidents;
CREATE TRIGGER trg_notify_delivery_incident AFTER UPDATE OF status ON public.delivery_incidents
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_delivery_incident();
