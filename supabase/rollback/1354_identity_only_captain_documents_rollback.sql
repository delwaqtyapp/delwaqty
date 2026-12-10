-- Rollback for 1354. Restores both live bodies to the exact text this file replaced - quoted
-- verbatim from 000_baseline.sql:8195 and 790:443 rather than retyped, because prosrc includes
-- whitespace and a retyped body restores the wrong bytes - and then REQUIRES the restore: the
-- postcheck fails if either body is anything but the pinned pre-image, so a rollback that left the
-- new rule in place cannot report success.
--
-- The first version of this file retyped both bodies, and its own postcheck refused it with
-- "driver_application_documents_ready is md5 884c4120..., not the pre-image 33925845...". That is
-- the postcheck doing its job, and it is why the text below is quoted rather than written.
--
-- PROVED ON A SUBSTITUTED CHAIN, not on production.
--
-- Order: bodies first, then the setter, then the column. Dropping the column before the bodies are
-- restored would leave a function reading a column that no longer exists, which fails at call time
-- on every captain rather than at rollback time.

CREATE OR REPLACE FUNCTION public.driver_application_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT NOT EXISTS (
  SELECT 1 FROM (VALUES('driving_license'),('vehicle_registration')) required(doc_type)
  WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents doc
    JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
    WHERE doc.driver_id=p_driver_id AND doc.doc_type=required.doc_type
    AND doc.status IN ('pending','verified')
    AND (doc.expires_at IS NULL OR doc.expires_at >= current_date)));
$function$
;

CREATE OR REPLACE FUNCTION public.driver_missing_documents_790(p_driver_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT coalesce(array_agg(m.t ORDER BY m.t), ARRAY[]::text[]) FROM (
  SELECT r.t::text AS t FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
   WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents doc
     JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
     WHERE doc.driver_id=p_driver_id AND doc.doc_type=r.t AND doc.status IN ('pending','verified')
       AND (doc.expires_at IS NULL OR doc.expires_at >= current_date))
  UNION ALL
  SELECT 'identity'::text WHERE NOT public._driver_identity_on_file(p_driver_id)
 ) m;
$function$;
REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC, anon, authenticated;

-- The two functions this migration added are dropped, not left behind. The two-argument rule reads
-- platform_settings.require_captain_vehicle_documents, so leaving it in place after the column goes
-- would leave a SECURITY DEFINER function that raises on every call, and the captain count would
-- keep answering against a switch that no longer exists.
DROP FUNCTION IF EXISTS public.driver_missing_documents_790(uuid, boolean);
DROP FUNCTION IF EXISTS public.admin_captains_affected_by_docs_switch();

DROP FUNCTION IF EXISTS public.set_require_captain_vehicle_documents(boolean);
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS require_captain_vehicle_documents;

-- The third body: guard_platform_settings_owner_fields, restored to 443's text verbatim, because a
-- rollback that left the captain branch in place would keep a control the migration was rolled back
-- for. The postcheck below requires the pre-image digest, so a restore that did not take cannot pass.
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

DO $post_guard1354$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'guard_platform_settings_owner_fields';
  IF v_md5 IS DISTINCT FROM '074e58ae24b148f7441b91c8db05d45e' THEN
    RAISE EXCEPTION '1354 rollback: guard_platform_settings_owner_fields is md5 %, not the 443 pre-image 074e58ae24b148f7441b91c8db05d45e; the restore did not take', coalesce(v_md5,'absent');
  END IF;
END
$post_guard1354$;

DO $post1354$
DECLARE
  v_ready text;
  v_miss  text;
BEGIN
  SELECT md5(p.prosrc) INTO v_ready
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_application_documents_ready'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  IF v_ready IS DISTINCT FROM '33925845726efeafd2ac624de3476f00' THEN
    RAISE EXCEPTION '1354 rollback: driver_application_documents_ready is md5 %, not the pre-image 33925845726efeafd2ac624de3476f00; the restore did not take', coalesce(v_ready,'absent');
  END IF;

  SELECT md5(p.prosrc) INTO v_miss
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_missing_documents_790'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  IF v_miss IS DISTINCT FROM '441f38402df407080ec543116d632896' THEN
    RAISE EXCEPTION '1354 rollback: driver_missing_documents_790 is md5 %, not the pre-image 441f38402df407080ec543116d632896; the restore did not take', coalesce(v_miss,'absent');
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='platform_settings'
                AND column_name='require_captain_vehicle_documents') THEN
    RAISE EXCEPTION '1354 rollback: the switch column still exists';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public'
                AND p.proname IN ('driver_missing_documents_790','admin_captains_affected_by_docs_switch')
                AND pg_get_function_identity_arguments(p.oid)
                    IN ('p_driver_id uuid, p_include_vehicle boolean','')) THEN
    RAISE EXCEPTION '1354 rollback: a function this migration added still exists; the rollback is not complete';
  END IF;

  RAISE NOTICE '1354 rollback: both bodies restored to their pre-image hashes, the setter dropped, the switch column dropped';
END
$post1354$;
