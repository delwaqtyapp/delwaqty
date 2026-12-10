-- Rollback for 1314. Restores both live bodies to the exact text this file replaced - quoted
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

DROP FUNCTION IF EXISTS public.set_require_captain_vehicle_documents(boolean);
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS require_captain_vehicle_documents;

DO $post1314$
DECLARE
  v_ready text;
  v_miss  text;
BEGIN
  SELECT md5(p.prosrc) INTO v_ready
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_application_documents_ready';
  IF v_ready IS DISTINCT FROM '33925845726efeafd2ac624de3476f00' THEN
    RAISE EXCEPTION '1314 rollback: driver_application_documents_ready is md5 %, not the pre-image 33925845726efeafd2ac624de3476f00; the restore did not take', coalesce(v_ready,'absent');
  END IF;

  SELECT md5(p.prosrc) INTO v_miss
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_missing_documents_790';
  IF v_miss IS DISTINCT FROM '441f38402df407080ec543116d632896' THEN
    RAISE EXCEPTION '1314 rollback: driver_missing_documents_790 is md5 %, not the pre-image 441f38402df407080ec543116d632896; the restore did not take', coalesce(v_miss,'absent');
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='platform_settings'
                AND column_name='require_captain_vehicle_documents') THEN
    RAISE EXCEPTION '1314 rollback: the switch column still exists';
  END IF;

  RAISE NOTICE '1314 rollback: both bodies restored to their pre-image hashes, the setter dropped, the switch column dropped';
END
$post1314$;
