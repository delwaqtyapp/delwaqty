-- 1314: a captain is asked for his national ID and nothing else, until the platform switches the
-- vehicle papers on for everybody at once.
--
-- THE DECISION, 9 December: the national ID is the only document required of a captain, at signup
-- and at approval. The driving licence and the vehicle registration are still collected, still
-- optional, and one platform setting makes them mandatory for both gates at the same time. That
-- setting defaults to OFF and is flipped from the admin panel with no build and no migration.
--
-- WHY IT IS URGENT RATHER THAN TIDY. Measured on production 2026-12-10, read-only: 5 drivers, all
-- 5 is_verified, and all 5 fail the three-document predicate 790 installed - 2 missing the
-- identity only, 1 missing licence and registration, 2 missing all three. driver_documents holds
-- 5 rows and none of them is doc_type 'identity'. So every verified captain on the platform is
-- short of the rule that is supposed to be gating approval, and the wall a new captain meets at
-- signup is the one this file removes.
--
-- THE INVERSION THIS FILE ENDS. driver_application_documents_ready (000_baseline:8195) demanded
-- exactly two documents, licence and registration, and no identity; driver_missing_documents_790
-- (790:443) demanded those two AND the identity. Approval was therefore stricter than signup, and
-- a captain could pass the gate he meets at registration and fail the one that judges him for
-- work. Both gates now read ONE rule: the set returned by driver_missing_documents_790, and
-- "ready" is that set being empty. There is no second list to drift.
--
-- TWO LIVE BODIES, BOTH PINNED, AND THE PINS WERE CHECKED AGAINST THE LIVE TEXT. Both functions
-- were grepped across every file under supabase/migrations for the signature, for replace(, for
-- EXECUTE format and for EXECUTE $tag$ blocks, not only for CREATE OR REPLACE FUNCTION:
--   driver_application_documents_ready(uuid)  one writer, 000_baseline.sql:8195, no splice.
--       Pre-image md5 33925845726efeafd2ac624de3476f00 length 448 - which is exactly the body
--       production reports, so production is running the baseline's text.
--   driver_missing_documents_790(uuid)        one writer, 790:443, no splice; 791 only calls it.
--       Pre-image md5 441f38402df407080ec543116d632896 length 581.
-- Each pin is asserted before the rewrite, and the file refuses rather than patching a body it was
-- not written against.
--
-- THE SWITCH IS READ AT CALL TIME, WHICH IS WHAT MAKES IT A SWITCH. public.platform_settings is a
-- single row (id = 'default') that already carries require_provider_documents, chat_calls_enabled,
-- maintenance_mode and the settlement settings. The new column is a NOT NULL boolean defaulting to
-- false, and the predicate reads it on every call:
--     coalesce((select s.require_captain_vehicle_documents from public.platform_settings s
--                where s.id = 'default'), false)
-- Nothing is baked into either body, so a flip takes effect on the next call with no deploy and no
-- migration. That sentence is the difference between this file and 790.
--
-- IT IS A SECOND COLUMN AND NOT A WIDENING, MEASURED RATHER THAN ASSUMED. require_provider_documents
-- was grepped: it is read by guard_platform_settings_owner_fields (000_baseline:11390) and by the
-- signup trigger that derives verification_status for role IN ('merchant','provider')
-- (000_baseline:11456), and written by set_require_provider_documents (000_baseline:17470). Every
-- reader is on the merchant/provider path. A captain is a driver: different actor, different
-- document set, so widening that column would have coupled two products' onboarding.
--
-- WHO FLIPS IT. set_require_captain_vehicle_documents(p_required) mirrors the existing setter: only
-- the platform owner may change document requirements, and it writes an audit row. A limit worth
-- stating: platform_settings carries an admin UPDATE policy, so an admin can still set the column
-- directly; the same is true of the provider switch today. Closing that would mean rewriting
-- guard_platform_settings_owner_fields, which is a third live body and a decision of its own.
--
-- WHAT IT DOES NOT DO. It does not require the identity document to be VERIFIED, only present:
-- _driver_identity_on_file is 790's predicate and this file does not touch it. It does not touch
-- the three-document reporting surfaces (admin_driver_document_gaps_790, the Arabic document names)
-- - they read driver_missing_documents_790 and therefore follow the switch for free.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS require_captain_vehicle_documents boolean NOT NULL DEFAULT false;

-- THE SWITCH IS OWNER-ONLY AT THE TABLE, NOT ONLY AT THE RPC. guard_platform_settings_owner_fields
-- (live body 443_whatsapp_otp_number_rebased.sql, BEFORE INSERT OR UPDATE) refuses a non-owner on
-- five columns and knows nothing about a sixth. platform_settings' admin UPDATE policy is
-- USING (public._is_country_admin_uid(auth.uid())) since 367:104, so any active country admin
-- passes the row check and the trigger is the only thing between them and a column write. An
-- owner-gated setter beside a column any country admin can set is not owner-only, so the branch
-- below is part of this file and the RPC is not the whole control.
--
-- The branch mirrors the provider one, including its TG_OP shape: an UPDATE compares against OLD,
-- an INSERT has no OLD, so an INSERT is judged on the value alone. Three other branches in this
-- trigger read OLD with no TG_OP guard and therefore raise 'record "old" is not assigned yet' for
-- any authenticated INSERT - a separate defect, already recorded elsewhere, and deliberately not
-- carried by this file.
--
-- PIN. The body replaced here is md5 074e58ae24b148f7441b91c8db05d45e length 2005, measured on
-- PG 17 on 2026-12-10 by installing 443's text and reading prosrc back.
DO $guard1314$
DECLARE
  v_md5 text;
  v_len integer;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'guard_platform_settings_owner_fields';
  IF v_md5 IS DISTINCT FROM '074e58ae24b148f7441b91c8db05d45e' OR v_len IS DISTINCT FROM 2005 THEN
    RAISE EXCEPTION '1314: guard_platform_settings_owner_fields is md5 % length %, not the body this file was written against (074e58ae24b148f7441b91c8db05d45e / 2005); refusing to patch a body it was not written against', coalesce(v_md5,'absent'), coalesce(v_len::text,'absent');
  END IF;
END
$guard1314$;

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
    -- 1314: the captain vehicle-document switch is owner-only, at the table and not only at the RPC.
    IF TG_OP = 'UPDATE' AND NEW.require_captain_vehicle_documents IS DISTINCT FROM OLD.require_captain_vehicle_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change captain document requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_captain_vehicle_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change captain document requirements';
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

DO $m1314$
DECLARE
  v_md5  text;
  v_len  integer;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'driver_application_documents_ready'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  -- Three states, and absent is a valid one. Present and matching pins; present and different
  -- refuses, because patching a body this file was not written against is how a rewrite silently
  -- discards somebody else's change; ABSENT installs, because there is nothing to pin and refusing
  -- to CREATE OR REPLACE something that is not there is refusing to do the job. That third state is
  -- not hypothetical: driver_application_documents_ready was added to file 790 by a commit that landed while 790 was already below
  -- the applied high-water, so a database that ran 790 before it has the file's registry row and
  -- not its function. Production was measured on 2026-12-10 and carries the pinned body, so the
  -- state is latent here rather than live, which is exactly when it is cheap to handle.
  IF v_md5 IS NULL THEN
    RAISE NOTICE '1314 pre-image: driver_application_documents_ready is ABSENT, so this file installs its own body';
  ELSIF v_md5 IS DISTINCT FROM '33925845726efeafd2ac624de3476f00' OR v_len IS DISTINCT FROM 448 THEN
    RAISE EXCEPTION '1314: driver_application_documents_ready is present but is md5 % length %, not the body this file was written against (33925845726efeafd2ac624de3476f00 / 448); refusing to patch a body it was not written against', v_md5, v_len;
  END IF;

  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'driver_missing_documents_790'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  -- Three states, and absent is a valid one. Present and matching pins; present and different
  -- refuses, because patching a body this file was not written against is how a rewrite silently
  -- discards somebody else's change; ABSENT installs, because there is nothing to pin and refusing
  -- to CREATE OR REPLACE something that is not there is refusing to do the job. That third state is
  -- not hypothetical: driver_missing_documents_790 was added to file 790 by a commit that landed while 790 was already below
  -- the applied high-water, so a database that ran 790 before it has the file's registry row and
  -- not its function. Production was measured on 2026-12-10 and carries the pinned body, so the
  -- state is latent here rather than live, which is exactly when it is cheap to handle.
  IF v_md5 IS NULL THEN
    RAISE NOTICE '1314 pre-image: driver_missing_documents_790 is ABSENT, so this file installs its own body';
  ELSIF v_md5 IS DISTINCT FROM '441f38402df407080ec543116d632896' OR v_len IS DISTINCT FROM 581 THEN
    RAISE EXCEPTION '1314: driver_missing_documents_790 is present but is md5 % length %, not the body this file was written against (441f38402df407080ec543116d632896 / 581); refusing to patch a body it was not written against', v_md5, v_len;
  END IF;
END
$m1314$;

-- The rule, in one place. Identity is always required; the two vehicle papers only while the switch
-- is on.
--
-- WHY IT TAKES THE FLAG AS WELL AS READING IT. A function that reads the switch inside itself cannot
-- answer "how many captains would this block" while the switch is off: it answers the identity-only
-- residue, which is a different number, and the panel needs the count BEFORE the flip. So the flag is
-- a parameter with NULL meaning "read the settings row", which is what every existing caller gets and
-- what the gate keeps doing, and true/false meaning "include / exclude the papers regardless". The
-- one-argument form below delegates with NULL, so no caller changes meaning, and there is still ONE
-- body holding the rule - the count and the gate cannot drift because they are the same expression.
CREATE OR REPLACE FUNCTION public.driver_missing_documents_790(p_driver_id uuid, p_include_vehicle boolean DEFAULT NULL)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT coalesce(array_agg(m.t ORDER BY m.t), ARRAY[]::text[]) FROM (
  SELECT 'identity'::text AS t WHERE NOT public._driver_identity_on_file(p_driver_id)
  UNION ALL
  SELECT r.t::text AS t FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
   WHERE coalesce(p_include_vehicle,
                  (SELECT s.require_captain_vehicle_documents
                     FROM public.platform_settings s WHERE s.id = 'default'), false)
     AND NOT EXISTS(SELECT 1 FROM public.driver_documents doc
       JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
       WHERE doc.driver_id=p_driver_id AND doc.doc_type=r.t AND doc.status IN ('pending','verified')
         AND (doc.expires_at IS NULL OR doc.expires_at >= current_date))
 ) m;
$function$;

-- The one-argument form every existing caller uses, delegating with NULL so that "read the switch"
-- stays the default rather than becoming a second code path.
CREATE OR REPLACE FUNCTION public.driver_missing_documents_790(p_driver_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT public.driver_missing_documents_790(p_driver_id, NULL::boolean);
$function$;
REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid, boolean) FROM PUBLIC, anon, authenticated;

-- THE COUNT, AND WHY IT IS THE SAME EXPRESSION AS THE GATE RATHER THAN A SECOND ONE. If the count and
-- the gate are two renderings of the rule they drift, and the drift is silent in the worst direction:
-- the panel says five while the gate blocks six, or says none while the gate blocks three. So this
-- calls driver_missing_documents_790 twice for the same captain, once with the papers included and
-- once without, and counts the captains where the first answer is longer. That difference IS the
-- vehicle-paper requirement, it is computed by the function that owns the rule, and no document type
-- is named a second time anywhere.
--
-- WHAT IT COUNTS, SAID PLAINLY. Captains who are missing a driving licence or a vehicle registration
-- right now, whatever the switch is set to: the number is the same fact from both directions, so the
-- panel can show it before a flip rather than after one. A captain missing ONLY the identity document
-- is not counted here, because this switch does not govern that paper and 790 already refused him.
-- The predicate is over active captains, which is d.status = 'active' - the same test 471:311 uses,
-- and the column defaults to 'offline' so a captain who has never been on shift is not counted.
CREATE OR REPLACE FUNCTION public.admin_captains_affected_by_docs_switch()
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public._is_country_admin_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Only the platform owner or a country admin can read how many captains the document requirement holds back';
  END IF;
  SELECT count(*) INTO v_n
    FROM public.drivers d
   WHERE d.status = 'active'
     AND cardinality(public.driver_missing_documents_790(d.id, true))
         > cardinality(public.driver_missing_documents_790(d.id, false));
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_captains_affected_by_docs_switch() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_captains_affected_by_docs_switch() TO authenticated;

-- The signup gate, now the same rule rather than a second list of two documents.
CREATE OR REPLACE FUNCTION public.driver_application_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT public.driver_missing_documents_790(p_driver_id) = ARRAY[]::text[];
$function$;

REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.set_require_captain_vehicle_documents(p_required boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the platform owner can change captain document requirements';
  END IF;

  INSERT INTO public.platform_settings (id, require_captain_vehicle_documents, updated_at)
  VALUES ('default', COALESCE(p_required, false), now())
  ON CONFLICT (id) DO UPDATE
    SET require_captain_vehicle_documents = COALESCE(p_required, false),
        updated_at = now();

  PERFORM public.write_audit(
    'SET_REQUIRE_CAPTAIN_VEHICLE_DOCUMENTS',
    'platform_settings',
    'default',
    jsonb_build_object('require_captain_vehicle_documents', COALESCE(p_required, false))
  );

  -- The count rides in the same answer so the panel gets the state and the number as one moment.
  -- It is admin_captains_affected_by_docs_switch() and not a second query, so the setter, the panel
  -- and the gate cannot disagree about what "affected" means.
  RETURN jsonb_build_object('success', true,
    'require_captain_vehicle_documents', COALESCE(p_required, false),
    'affected', public.admin_captains_affected_by_docs_switch());
END;
$function$;

REVOKE ALL ON FUNCTION public.set_require_captain_vehicle_documents(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_require_captain_vehicle_documents(boolean) TO authenticated, service_role;

-- Postchecks. The rewrite is proved by a marker rather than by a hash of this file's own output: a
-- hash filled in after running the file is a hash of what the machine produced, and the next edit to
-- the file silently invalidates it. The load-bearing pin is the pre-image, asserted above.
DO $post1314$
DECLARE
  v_ready  text;
  v_miss   text;
  v_col    record;
BEGIN
  SELECT p.prosrc INTO v_ready
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_application_documents_ready'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  IF v_ready IS NULL OR position('driver_missing_documents_790' in v_ready) = 0 THEN
    RAISE EXCEPTION '1314: driver_application_documents_ready was not rewritten to read the one rule (body: %)', left(coalesce(v_ready,'absent'), 120);
  END IF;

  SELECT p.prosrc INTO v_miss
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_missing_documents_790'
     AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid';
  IF v_miss IS NULL
     OR position('require_captain_vehicle_documents' in v_miss) = 0
     OR position('_driver_identity_on_file' in v_miss) = 0 THEN
    RAISE EXCEPTION '1314: driver_missing_documents_790 does not carry both the switch and the identity predicate (body: %)', left(coalesce(v_miss,'absent'), 160);
  END IF;
  IF md5(v_miss) = '441f38402df407080ec543116d632896' THEN
    RAISE EXCEPTION '1314: driver_missing_documents_790 is byte-identical to the body this file replaced, so the rewrite did not take';
  END IF;

  SELECT is_nullable, column_default INTO v_col
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'platform_settings'
     AND column_name = 'require_captain_vehicle_documents';
  IF v_col IS NULL THEN
    RAISE EXCEPTION '1314: platform_settings.require_captain_vehicle_documents was not created';
  END IF;
  IF v_col.is_nullable <> 'NO' OR v_col.column_default IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION '1314: the switch must be NOT NULL DEFAULT false, found nullable=% default=%', v_col.is_nullable, coalesce(v_col.column_default,'none');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'guard_platform_settings_owner_fields'
       AND position('require_captain_vehicle_documents' in p.prosrc) > 0
  ) THEN
    RAISE EXCEPTION '1314: guard_platform_settings_owner_fields does not guard the captain switch, so any country admin could set it through a direct UPDATE';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'driver_missing_documents_790'
       AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid, p_include_vehicle boolean'
  ) THEN
    RAISE EXCEPTION '1314: the two-argument rule is absent, so the count has nothing to agree with';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'driver_missing_documents_790'
       AND pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid'
       AND position('NULL::boolean' in p.prosrc) > 0
  ) THEN
    RAISE EXCEPTION '1314: the one-argument form does not delegate to the two-argument rule, so there are two rules again';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                  WHERE n.nspname = 'public' AND p.proname = 'admin_captains_affected_by_docs_switch') THEN
    RAISE EXCEPTION '1314: admin_captains_affected_by_docs_switch is absent';
  END IF;

  RAISE NOTICE '1314: both gates now read one rule; the vehicle papers are % (platform_settings.require_captain_vehicle_documents)', CASE WHEN (SELECT require_captain_vehicle_documents FROM public.platform_settings WHERE id='default') THEN 'REQUIRED' ELSE 'optional' END;
END
$post1314$;
