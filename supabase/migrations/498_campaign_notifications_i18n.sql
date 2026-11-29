-- 498: campaign notices in AR/EN by users.language.
--  * a seller submits a campaign for review -> active owner/country admins;
--  * approved / rejected / paused / expired / published -> the campaign creator (no review reason text);
--  * published (first time per campaign and user) -> the audience, only for non-promotional types
--    (announcement, notice, outage, safety, informational): plain offers/promotions/coupons stay banners.
--    Skipped when the campaign has order/spend eligibility rules (the audience is not just roles).
-- Audience is limited to the campaign's target regions (same helper the banner display uses; a campaign with
-- no targets reaches nobody). A swallowed failure writes an audit row CAMPAIGN_NOTIFY_FAILED.
-- Set-based insert, idempotent per campaign and user, failures swallowed. Reuses the notifications table
-- columns exactly like _notify_user (489). Banners have no lifecycle of their own, so nothing for them.
CREATE OR REPLACE FUNCTION public.notify_campaign_events() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_u uuid;
  v_is_notice boolean;
BEGIN
  BEGIN
    IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;

    IF NEW.status = 'pending_review' AND OLD.status = 'draft' THEN
      FOR v_u IN SELECT u.id FROM public.users u
                  WHERE u.role IN ('admin','owner') AND u.account_status = 'active'
                    AND u.id IS DISTINCT FROM v_actor AND public._is_country_admin_uid(u.id) LOOP
        PERFORM public._notify_user(v_u, U&'\062D\0645\0644\0629 \062C\062F\064A\062F\0629 \0628\0627\0646\062A\0638\0627\0631 \0627\0644\0645\0631\0627\062C\0639\0629', U&'\062A\0645 \0625\0631\0633\0627\0644 \062D\0645\0644\0629 \0644\0644\0645\0631\0627\062C\0639\0629. \0627\0641\062A\062D \0627\0644\062D\0645\0644\0627\062A \0644\0644\0645\0631\0627\062C\0639\0629.',
          U&'Campaign waiting for review', 'A campaign was submitted for review. Open campaigns to review it.',
          'system', 'campaign', NEW.id, 'pending_review', NULL, 'campaign-' || NEW.id::text || '-review-' || v_u::text || '-' || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS'));
      END LOOP;
    END IF;

    IF NEW.created_by IS NOT NULL AND NEW.created_by IS DISTINCT FROM v_actor
       AND NEW.status IN ('approved','rejected','paused','expired','published') THEN
      PERFORM public._notify_user(NEW.created_by,
        CASE NEW.status WHEN 'approved' THEN U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \062D\0645\0644\062A\0643 \2705' WHEN 'rejected' THEN U&'\0644\0645 \062A\062A\0645 \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \062D\0645\0644\062A\0643'
          WHEN 'paused' THEN U&'\062A\0645 \0625\064A\0642\0627\0641 \062D\0645\0644\062A\0643 \0645\0624\0642\062A\064B\0627' WHEN 'expired' THEN U&'\0627\0646\062A\0647\062A \062D\0645\0644\062A\0643' ELSE U&'\062A\0645 \0646\0634\0631 \062D\0645\0644\062A\0643 \+01F389' END,
        CASE NEW.status WHEN 'approved' THEN U&'\0648\0627\0641\0642\0646\0627 \0639\0644\0649 \062D\0645\0644\062A\0643 \0648\0647\062A\0638\0647\0631 \0641\064A \0627\0644\0645\0648\0639\062F \0627\0644\0645\062D\062F\062F.' WHEN 'rejected' THEN U&'\0631\0627\062C\0639\0646\0627 \062D\0645\0644\062A\0643 \0648\0644\0645 \0646\062A\0645\0643\0646 \0645\0646 \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\064A\0647\0627. \0627\0641\062A\062D\0647\0627 \0644\062A\0639\062F\064A\0644\0647\0627 \0648\0625\0639\0627\062F\0629 \0627\0644\0625\0631\0633\0627\0644.'
          WHEN 'paused' THEN U&'\062A\0645 \0625\064A\0642\0627\0641 \062D\0645\0644\062A\0643 \0645\0624\0642\062A\064B\0627.' WHEN 'expired' THEN U&'\0627\0646\062A\0647\062A \0645\062F\0629 \062D\0645\0644\062A\0643.' ELSE U&'\062D\0645\0644\062A\0643 \0645\0646\0634\0648\0631\0629 \0627\0644\0622\0646 \0648\064A\0634\0648\0641\0647\0627 \0627\0644\0639\0645\0644\0627\0621.' END,
        CASE NEW.status WHEN 'approved' THEN U&'Your campaign was approved \2705' WHEN 'rejected' THEN U&'Your campaign was not approved'
          WHEN 'paused' THEN U&'Your campaign was paused' WHEN 'expired' THEN U&'Your campaign ended' ELSE U&'Your campaign is live \+01F389' END,
        CASE NEW.status WHEN 'approved' THEN 'Your campaign was approved and will run on schedule.' WHEN 'rejected' THEN 'We reviewed your campaign and could not approve it. Open it to edit and resubmit.'
          WHEN 'paused' THEN 'Your campaign was paused.' WHEN 'expired' THEN 'Your campaign has ended.' ELSE 'Your campaign is live now.' END,
        'system', 'campaign', NEW.id, NEW.status, NULL, 'campaign-' || NEW.id::text || '-creator-' || NEW.status || '-' || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS'));
    END IF;

    v_is_notice := NEW.campaign_type IN ('announcement','informational','service_announcement','outage','important_notice','emergency_notice','safety_notice');
    IF NEW.status = 'published' AND v_is_notice AND NEW.min_orders IS NULL AND NEW.min_spend IS NULL THEN
      INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push, audience)
      SELECT u.id,
             left(CASE WHEN COALESCE(u.language, 'ar') = 'en' THEN COALESCE(NULLIF(btrim(NEW.name_en), ''), NEW.name_ar) ELSE COALESCE(NULLIF(btrim(NEW.name_ar), ''), NEW.name_en) END, 120),
             left(COALESCE(NULLIF(btrim(CASE WHEN COALESCE(u.language, 'ar') = 'en' THEN COALESCE(NULLIF(btrim(NEW.subtitle_en), ''), NEW.subtitle_ar) ELSE COALESCE(NULLIF(btrim(NEW.subtitle_ar), ''), NEW.subtitle_en) END), ''),
                           CASE WHEN COALESCE(u.language, 'ar') = 'en' THEN 'Tap to read the announcement.' ELSE U&'\0627\0641\062A\062D \0644\0642\0631\0627\0621\0629 \0627\0644\0625\0639\0644\0627\0646.' END), 200),
             'system', jsonb_build_object('entity_type', 'campaign', 'entity_id', NEW.id, 'action', 'published'), NULL,
             'campaign-' || NEW.id::text || '-pub-' || u.id::text,
             CASE WHEN NEW.priority = 'critical' THEN 'high' ELSE 'normal' END, true, 'all'
        FROM public.users u
       WHERE u.account_status = 'active' AND u.anonymized_at IS NULL
         AND public._campaign_region_visible(NEW.id, public._member_region_id(u.id))
         AND (cardinality(COALESCE(NEW.target_roles, '{}')) > 0 AND u.role = ANY(NEW.target_roles)
              OR cardinality(COALESCE(NEW.target_roles, '{}')) = 0 AND u.role NOT IN ('admin','owner'))
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    -- Never block the status change, but leave a trace (error class only, no data).
    BEGIN
      PERFORM public.write_audit('CAMPAIGN_NOTIFY_FAILED', 'campaigns', NEW.id::text,
        jsonb_build_object('to_status', NEW.status, 'sqlstate', SQLSTATE));
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_campaign_events() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS campaigns_notify_events ON public.campaigns;
CREATE TRIGGER campaigns_notify_events AFTER UPDATE OF status ON public.campaigns
  FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.notify_campaign_events();
