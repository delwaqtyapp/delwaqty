-- Rollback for 853. Drops the switch, the triggers, the read RPCs and the
-- single-order acceptance table. 749 is untouched, and insurance_settings keeps
-- whatever value the switch last gave it, so the feature stays as it was left.
--
-- ALSO REMOVE the 853 test line from the CI list, in the same change:
--   sed -i '/853_platform_switches_and_insurance_complete_test/d' .github/workflows/ci.yml
DO $r$
BEGIN
  IF to_regclass('public.platform_features') IS NULL THEN
    RAISE EXCEPTION '853 rollback: 853 not applied';
  END IF;
END $r$;

DROP TRIGGER IF EXISTS ins_settings_sync_feature ON public.insurance_settings;
DROP TRIGGER IF EXISTS dit_needs_feature ON public.driver_insurance_topups;
DROP TRIGGER IF EXISTS mit_needs_feature ON public.merchant_insurance_topups;
DROP TRIGGER IF EXISTS pf_sync_insurance ON public.platform_features;
DROP TRIGGER IF EXISTS pf_audit ON public.platform_features;

DROP FUNCTION IF EXISTS public.merchant_accept_order_shortfall(uuid);
DROP FUNCTION IF EXISTS public.order_insurance_cover(uuid);
DROP FUNCTION IF EXISTS public.admin_insurance_queue();
DROP FUNCTION IF EXISTS public.merchant_insurance_overview(uuid);
DROP FUNCTION IF EXISTS public.driver_insurance_overview();
DROP FUNCTION IF EXISTS public._trg_insurance_topup_needs_feature();
DROP FUNCTION IF EXISTS public._trg_insurance_settings_to_feature();
DROP FUNCTION IF EXISTS public._trg_feature_to_insurance_settings();
DROP FUNCTION IF EXISTS public._trg_platform_feature_audit();
DROP FUNCTION IF EXISTS public.set_platform_feature(text, boolean, text, boolean);
DROP FUNCTION IF EXISTS public.get_platform_features();
DROP FUNCTION IF EXISTS public._platform_feature_holdings(text);
DROP FUNCTION IF EXISTS public.platform_feature_enabled(text);

DROP TABLE IF EXISTS public.order_insurance_acceptances;
DROP TABLE IF EXISTS public.platform_feature_log;
DROP FUNCTION IF EXISTS public._platform_feature_log_append_only();
DROP TABLE IF EXISTS public.platform_features;
