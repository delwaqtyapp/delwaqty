-- 497: notices in AR/EN by users.language for reviews, merchant replies and suggestion decisions.
-- Review texts, admin notes and resolution notes are never put in a body. Reuses _notify_user (489).
-- All three trigger functions swallow failures and are not callable by clients.
CREATE OR REPLACE FUNCTION public.notify_review_events() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_owner uuid; v_puid uuid; v_driver uuid;
BEGIN
  BEGIN
    IF TG_TABLE_NAME = 'reviews' THEN
      IF TG_OP = 'INSERT' THEN
        SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
        IF v_owner IS NOT NULL AND v_owner IS DISTINCT FROM NEW.user_id THEN
          PERFORM public._notify_user(v_owner, U&'\062A\0642\064A\064A\0645 \062C\062F\064A\062F \0639\0644\0649 \0645\062A\062C\0631\0643 \2B50',
            U&'\0648\0635\0644\0643 \062A\0642\064A\064A\0645 \062C\062F\064A\062F: ' || NEW.rating::text || '/5',
            U&'New review on your store \2B50', 'You received a new review: ' || NEW.rating::text || '/5',
            'system', 'review', NEW.id, 'created', NULL, 'review-new-' || COALESCE(NEW.order_id, NEW.merchant_id)::text || '-' || NEW.user_id::text);
        END IF;
      ELSIF TG_OP = 'UPDATE' AND NEW.merchant_reply IS NOT NULL AND btrim(NEW.merchant_reply) <> ''
            AND (OLD.merchant_reply IS NULL OR btrim(OLD.merchant_reply) = '') THEN
        PERFORM public._notify_user(NEW.user_id, U&'\0627\0644\0645\062A\062C\0631 \0631\062F \0639\0644\0649 \062A\0642\064A\064A\0645\0643',
          U&'\0627\0644\0645\062A\062C\0631 \0631\062F\0651 \0639\0644\0649 \062A\0642\064A\064A\0645\0643. \0627\0641\062A\062D \0627\0644\062A\0642\064A\064A\0645 \0644\0642\0631\0627\0621\0629 \0627\0644\0631\062F.',
          U&'The store replied to your review', 'The store replied to your review. Open it to read the reply.',
          'system', 'review', NEW.id, 'replied', NULL, 'review-reply-' || NEW.id::text);
      END IF;
    ELSIF TG_TABLE_NAME = 'service_reviews' THEN
      SELECT sp.user_id INTO v_puid FROM public.service_providers sp WHERE sp.id = NEW.provider_id;
      IF v_puid IS NOT NULL AND v_puid IS DISTINCT FROM NEW.user_id THEN
        PERFORM public._notify_user(v_puid, U&'\062A\0642\064A\064A\0645 \062C\062F\064A\062F \0644\062E\062F\0645\062A\0643 \2B50',
          U&'\0648\0635\0644\0643 \062A\0642\064A\064A\0645 \062C\062F\064A\062F: ' || NEW.rating::text || '/5',
          U&'New review for your service \2B50', 'You received a new review: ' || NEW.rating::text || '/5',
          'system', 'service_review', NEW.id, 'created', NULL, 'svc-review-' || NEW.provider_id::text || '-' || NEW.user_id::text);
      END IF;
    ELSIF TG_TABLE_NAME = 'ride_ratings' THEN
      IF NEW.ratee_role = 'driver' THEN
        SELECT d.user_id INTO v_driver FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id WHERE r.id = NEW.ride_id;
        IF v_driver IS NOT NULL AND v_driver IS DISTINCT FROM NEW.rater_id THEN
          PERFORM public._notify_user(v_driver, U&'\062A\0642\064A\064A\0645 \062C\062F\064A\062F \0645\0646 \0639\0645\064A\0644 \2B50',
            U&'\0648\0635\0644\0643 \062A\0642\064A\064A\0645 \062C\062F\064A\062F: ' || NEW.stars::text || '/5',
            U&'New rating from a customer \2B50', 'You received a new rating: ' || NEW.stars::text || '/5',
            'system', 'ride_rating', NEW.id, 'created', NULL, 'ride-rating-' || NEW.ride_id::text || '-' || NEW.rater_id::text);
        END IF;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_review_events() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS reviews_notify_events ON public.reviews;
CREATE TRIGGER reviews_notify_events AFTER INSERT OR UPDATE OF merchant_reply ON public.reviews
  FOR EACH ROW EXECUTE FUNCTION public.notify_review_events();
DROP TRIGGER IF EXISTS service_reviews_notify_events ON public.service_reviews;
CREATE TRIGGER service_reviews_notify_events AFTER INSERT ON public.service_reviews
  FOR EACH ROW EXECUTE FUNCTION public.notify_review_events();
DROP TRIGGER IF EXISTS ride_ratings_notify_events ON public.ride_ratings;
CREATE TRIGGER ride_ratings_notify_events AFTER INSERT ON public.ride_ratings
  FOR EACH ROW EXECUTE FUNCTION public.notify_review_events();

CREATE OR REPLACE FUNCTION public.notify_suggestion_decision() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('reviewing','accepted','rejected','implemented') THEN
      PERFORM public._notify_user(NEW.user_id,
        CASE NEW.status
      WHEN 'reviewing' THEN U&'\0627\0642\062A\0631\0627\062D\0643 \0642\064A\062F \0627\0644\0645\0631\0627\062C\0639\0629'
      WHEN 'accepted' THEN U&'\062A\0645 \0642\0628\0648\0644 \0627\0642\062A\0631\0627\062D\0643 \2705'
      WHEN 'rejected' THEN U&'\062A\0645 \0627\0644\0631\062F \0639\0644\0649 \0627\0642\062A\0631\0627\062D\0643'
      WHEN 'implemented' THEN U&'\062A\0645 \062A\0646\0641\064A\0630 \0627\0642\062A\0631\0627\062D\0643 \+01F389'
      ELSE NULL END, CASE NEW.status
      WHEN 'reviewing' THEN U&'\0628\062F\0623\0646\0627 \0646\0631\0627\062C\0639 \0627\0642\062A\0631\0627\062D\0643. \0634\0643\0631\064B\0627 \0644\0645\0633\0627\0647\0645\062A\0643.'
      WHEN 'accepted' THEN U&'\0642\0628\0644\0646\0627 \0627\0642\062A\0631\0627\062D\0643. \0634\0643\0631\064B\0627 \0644\0645\0633\0627\0647\0645\062A\0643.'
      WHEN 'rejected' THEN U&'\0631\0627\062C\0639\0646\0627 \0627\0642\062A\0631\0627\062D\0643 \0648\0644\0645 \0646\062A\0645\0643\0646 \0645\0646 \062A\0646\0641\064A\0630\0647 \062D\0627\0644\064A\064B\0627. \0634\0643\0631\064B\0627 \0644\0645\0633\0627\0647\0645\062A\0643.'
      WHEN 'implemented' THEN U&'\0627\0642\062A\0631\0627\062D\0643 \0627\062A\0646\0641\0630 \0641\064A \0627\0644\062A\0637\0628\064A\0642. \0634\0643\0631\064B\0627 \0644\0645\0633\0627\0647\0645\062A\0643.'
      ELSE NULL END, CASE NEW.status
      WHEN 'reviewing' THEN U&'Your suggestion is under review'
      WHEN 'accepted' THEN U&'Your suggestion was accepted \2705'
      WHEN 'rejected' THEN U&'Your suggestion was reviewed'
      WHEN 'implemented' THEN U&'Your suggestion was implemented \+01F389'
      ELSE NULL END, CASE NEW.status
      WHEN 'reviewing' THEN U&'We started reviewing your suggestion. Thanks for your input.'
      WHEN 'accepted' THEN U&'Your suggestion was accepted. Thanks for your input.'
      WHEN 'rejected' THEN U&'We reviewed your suggestion and can\0027t take it forward right now. Thanks for your input.'
      WHEN 'implemented' THEN U&'Your suggestion is now live in the app. Thanks for your input.'
      ELSE NULL END,
        'system', 'suggestion', NEW.id, NEW.status, NULL, 'suggestion-' || NEW.id::text || '-' || NEW.status);
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_suggestion_decision() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS suggestions_notify_decision ON public.suggestions;
CREATE TRIGGER suggestions_notify_decision AFTER UPDATE OF status ON public.suggestions
  FOR EACH ROW EXECUTE FUNCTION public.notify_suggestion_decision();
