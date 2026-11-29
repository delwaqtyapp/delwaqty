-- 499: commission and pricing notices in AR/EN by users.language.
--  * commission rule inserted for one account -> that user; for account_type merchant/driver/provider -> the active
--    users of that role (set-based). Service-type/category rules are platform-wide lines: no notice.
--  * an admin changes a provider's own prices (hourly / fixed min / fixed max) -> that provider (not when they change it).
-- Delivery and ride pricing tables are platform-wide tariffs: no notice. No admin names or notes in any text.
CREATE OR REPLACE FUNCTION public.notify_commission_rule() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_pct text := trim_scale(NEW.rate)::text || '%';
  v_future boolean := NEW.effective_from > CURRENT_DATE;
  v_uid uuid;
BEGIN
  BEGIN
    IF NEW.entity_type = 'account' THEN
      BEGIN
        v_uid := NEW.entity_key::uuid;
      EXCEPTION WHEN OTHERS THEN
        RETURN NEW;
      END;
      PERFORM public._notify_user(v_uid, U&'\062A\0645 \062A\062D\062F\064A\062B \0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629',
        U&'\0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629 \0639\0644\0649 \062D\0633\0627\0628\0643 \0627\0644\0622\0646 ' || v_pct || CASE WHEN v_future THEN U&' \0627\0628\062A\062F\0627\0621\064B \0645\0646 ' || NEW.effective_from::text ELSE '' END || U&'.',
        U&'Your commission rate was updated',
        'Your commission rate is now ' || v_pct || CASE WHEN v_future THEN ' starting ' || NEW.effective_from::text ELSE '' END || '.',
        'system', 'commission_rule', NEW.id, 'updated', NULL, 'commission-' || NEW.id::text || '-' || v_uid::text);
    ELSIF NEW.entity_type = 'account_type' AND NEW.entity_key IN ('merchant','driver','provider') THEN
      INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push, audience)
      SELECT u.id,
             CASE WHEN COALESCE(u.language, 'ar') = 'en' THEN 'Commission rate updated' ELSE U&'\062A\0645 \062A\062D\062F\064A\062B \0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629' END,
             CASE WHEN COALESCE(u.language, 'ar') = 'en'
                  THEN 'The commission rate for your account type is now ' || v_pct || CASE WHEN v_future THEN ' starting ' || NEW.effective_from::text ELSE '' END || '.'
                  ELSE U&'\0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629 \0639\0644\0649 \0646\0648\0639 \062D\0633\0627\0628\0643 \0627\0644\0622\0646 ' || v_pct || CASE WHEN v_future THEN U&' \0627\0628\062A\062F\0627\0621\064B \0645\0646 ' || NEW.effective_from::text ELSE '' END || U&'.' END,
             'system', jsonb_build_object('entity_type', 'commission_rule', 'entity_id', NEW.id, 'action', 'updated'), NULL,
             'commission-' || NEW.id::text || '-' || u.id::text, 'normal', true, 'all'
        FROM public.users u
       WHERE u.role = NEW.entity_key AND u.account_status = 'active' AND u.anonymized_at IS NULL
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_commission_rule() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS commission_rules_notify ON public.commission_rules;
CREATE TRIGGER commission_rules_notify AFTER INSERT ON public.commission_rules
  FOR EACH ROW EXECUTE FUNCTION public.notify_commission_rule();

CREATE OR REPLACE FUNCTION public.notify_provider_pricing_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
    IF NEW.user_id IS NOT NULL AND auth.uid() IS NOT NULL AND auth.uid() IS DISTINCT FROM NEW.user_id THEN
      PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \062A\062D\062F\064A\062B \0623\0633\0639\0627\0631 \062E\062F\0645\062A\0643',
        U&'\0642\0627\0645\062A \0627\0644\0625\062F\0627\0631\0629 \0628\062A\062D\062F\064A\062B \0623\0633\0639\0627\0631 \062E\062F\0645\062A\0643. \0631\0627\062C\0639 \0623\0633\0639\0627\0631\0643 \0641\064A \062D\0633\0627\0628\0643.',
        U&'Your service prices were updated', 'The admin updated your service prices. Review them in your account.',
        'system', 'service_provider', NEW.id, 'pricing_updated', NULL,
        'provider-pricing-' || NEW.id::text || '-' || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS'));
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_provider_pricing_change() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS service_providers_notify_pricing ON public.service_providers;
CREATE TRIGGER service_providers_notify_pricing AFTER UPDATE OF hourly_rate, fixed_price_min, fixed_price_max ON public.service_providers
  FOR EACH ROW WHEN (OLD.hourly_rate IS DISTINCT FROM NEW.hourly_rate OR OLD.fixed_price_min IS DISTINCT FROM NEW.fixed_price_min OR OLD.fixed_price_max IS DISTINCT FROM NEW.fixed_price_max)
  EXECUTE FUNCTION public.notify_provider_pricing_change();
