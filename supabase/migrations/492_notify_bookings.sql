-- 492: notifications for service bookings and restaurant reservations. Reuses _notify_user (489).
CREATE OR REPLACE FUNCTION public._trg_notify_service_booking() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_owner uuid; v_actor uuid := auth.uid();
BEGIN
  BEGIN
    SELECT user_id INTO v_owner FROM public.service_providers WHERE id = NEW.provider_id;
    IF TG_OP = 'INSERT' THEN
      IF v_owner IS NOT NULL AND v_owner IS DISTINCT FROM v_actor THEN
        PERFORM public._notify_user(v_owner, U&'\062D\062C\0632 \062E\062F\0645\0629 \062C\062F\064A\062F',
          U&'\0644\062F\064A\0643 \0637\0644\0628 \062D\062C\0632 \062C\062F\064A\062F \0628\0627\0646\062A\0638\0627\0631 \0631\062F\0643',
          'New service booking', 'You have a new booking request waiting for your response.',
          'service', 'service_booking', NEW.id, 'created', '/provider-bookings', 'sbk:' || NEW.id || ':created', 'provider');
      END IF;
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
      IF v_actor IS NOT DISTINCT FROM NEW.user_id THEN
        IF NEW.status = 'cancelled' AND v_owner IS NOT NULL THEN
          PERFORM public._notify_user(v_owner, U&'\0623\064F\0644\063A\064A \062D\062C\0632 \062E\062F\0645\0629',
            U&'\0642\0627\0645 \0627\0644\0639\0645\064A\0644 \0628\0625\0644\063A\0627\0621 \0627\0644\062D\062C\0632',
            'Booking cancelled', 'The customer cancelled the booking.',
            'service', 'service_booking', NEW.id, 'cancelled', '/provider-bookings', 'sbk:' || NEW.id || ':cancelled:p', 'provider');
        END IF;
      ELSIF NEW.status = 'confirmed' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \062A\0623\0643\064A\062F \062D\062C\0632\0643',
          U&'\0623\0643\062F \0645\0642\062F\0645 \0627\0644\062E\062F\0645\0629 \062D\062C\0632\0643',
          'Booking confirmed', 'The provider confirmed your booking.',
          'service', 'service_booking', NEW.id, 'confirmed', '/home-services/my-bookings', 'sbk:' || NEW.id || ':confirmed', 'customer');
      ELSIF NEW.status = 'inProgress' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\0628\062F\0623 \062A\0646\0641\064A\0630 \0627\0644\062E\062F\0645\0629',
          U&'\0628\062F\0623 \0645\0642\062F\0645 \0627\0644\062E\062F\0645\0629 \0627\0644\062A\0646\0641\064A\0630',
          'Service started', 'The provider started working on your booking.',
          'service', 'service_booking', NEW.id, 'inProgress', '/home-services/my-bookings', 'sbk:' || NEW.id || ':inProgress', 'customer');
      ELSIF NEW.status = 'completed' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\0627\0643\062A\0645\0644\062A \0627\0644\062E\062F\0645\0629',
          U&'\0627\0643\062A\0645\0644\062A \062E\062F\0645\062A\0643\060C \064A\0645\0643\0646\0643 \0645\0631\0627\062C\0639\062A\0647\0627 \0627\0644\0622\0646',
          'Service completed', 'Your service is complete. You can review it now.',
          'service', 'service_booking', NEW.id, 'completed', '/home-services/my-bookings', 'sbk:' || NEW.id || ':completed', 'customer');
      ELSIF NEW.status = 'cancelled' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \0625\0644\063A\0627\0621 \062D\062C\0632\0643',
          U&'\062A\0645 \0625\0644\063A\0627\0621 \062D\062C\0632 \0627\0644\062E\062F\0645\0629',
          'Booking cancelled', 'Your service booking was cancelled.',
          'service', 'service_booking', NEW.id, 'cancelled', '/home-services/my-bookings', 'sbk:' || NEW.id || ':cancelled:c', 'customer');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block a booking action
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_service_booking() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_service_booking_ins ON public.service_bookings;
CREATE TRIGGER trg_notify_service_booking_ins AFTER INSERT ON public.service_bookings
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_service_booking();
DROP TRIGGER IF EXISTS trg_notify_service_booking_upd ON public.service_bookings;
CREATE TRIGGER trg_notify_service_booking_upd AFTER UPDATE OF status ON public.service_bookings
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_service_booking();

CREATE OR REPLACE FUNCTION public._trg_notify_reservation() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_owner uuid; v_actor uuid := auth.uid();
BEGIN
  BEGIN
    SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = NEW.merchant_id;
    IF TG_OP = 'INSERT' THEN
      IF v_owner IS NOT NULL AND v_owner IS DISTINCT FROM v_actor THEN
        PERFORM public._notify_user(v_owner, U&'\062D\062C\0632 \0637\0627\0648\0644\0629 \062C\062F\064A\062F',
          U&'\0644\062F\064A\0643 \0637\0644\0628 \062D\062C\0632 \062C\062F\064A\062F \0628\0627\0646\062A\0638\0627\0631 \062A\0623\0643\064A\062F\0643',
          'New reservation', 'You have a new reservation request waiting for confirmation.',
          'service', 'reservation', NEW.id, 'created', '/merchant-dashboard/reservations', 'rsv:' || NEW.id || ':created', 'provider');
      END IF;
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
      IF v_actor IS NOT DISTINCT FROM NEW.user_id THEN
        IF NEW.status = 'cancelled' AND v_owner IS NOT NULL THEN
          PERFORM public._notify_user(v_owner, U&'\062A\0645 \0625\0644\063A\0627\0621 \062D\062C\0632',
            U&'\0642\0627\0645 \0627\0644\0639\0645\064A\0644 \0628\0625\0644\063A\0627\0621 \0627\0644\062D\062C\0632',
            'Reservation cancelled', 'The customer cancelled the reservation.',
            'service', 'reservation', NEW.id, 'cancelled', '/merchant-dashboard/reservations', 'rsv:' || NEW.id || ':cancelled:m', 'provider');
        END IF;
      ELSIF NEW.status = 'confirmed' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \062A\0623\0643\064A\062F \062D\062C\0632\0643',
          U&'\0623\0643\062F \0627\0644\0645\062A\062C\0631 \062D\062C\0632\0643',
          'Reservation confirmed', 'The venue confirmed your reservation.',
          'service', 'reservation', NEW.id, 'confirmed', '/my-reservations', 'rsv:' || NEW.id || ':confirmed', 'customer');
      ELSIF NEW.status = 'cancelled' THEN
        PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \0625\0644\063A\0627\0621 \062D\062C\0632\0643',
          U&'\062A\0645 \0625\0644\063A\0627\0621 \062D\062C\0632\0643 \0645\0646 \062C\0627\0646\0628 \0627\0644\0645\062A\062C\0631',
          'Reservation cancelled', 'Your reservation was cancelled by the venue.',
          'service', 'reservation', NEW.id, 'cancelled', '/my-reservations', 'rsv:' || NEW.id || ':cancelled:c', 'customer');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block a reservation action
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_reservation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_reservation_ins ON public.reservations;
CREATE TRIGGER trg_notify_reservation_ins AFTER INSERT ON public.reservations
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_reservation();
DROP TRIGGER IF EXISTS trg_notify_reservation_upd ON public.reservations;
CREATE TRIGGER trg_notify_reservation_upd AFTER UPDATE OF status ON public.reservations
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_reservation();
