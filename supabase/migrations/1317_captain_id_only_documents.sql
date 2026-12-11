-- 1317: the national ID photo is the only document a captain must hold, at
-- onboarding and at approval. The driving licence and the vehicle registration
-- are optional behind one platform-level switch, default OFF, flippable from
-- the admin panel without a build. (Founder decision, 2026-12-09, in the
-- register; CEO implementation: one setting, not the two-switch draft.)
--
-- What changes, and why each piece is here:
--   1. platform_settings.require_captain_vehicle_documents (default false): the switch.
--      One boolean, same table and same owner-only pattern as
--      require_provider_documents. It is set through
--      set_require_captain_vehicle_documents (owner only), which the admin
--      settings page calls on the same owner-exclusive card as the merchant
--      switch, and read by the client from platform_public_config. Flipping it
--      needs no build: the owner control that calls the setter ships in this same
--      change, on the admin settings page, next to the merchant-document switch.
--      If that control is ever split into a different change, this sentence has
--      to name that change instead, or it becomes false. Default false is fail-safe
--      rather than fail-open: the national ID is required in both states and is
--      not behind this switch, so an unset or unreadable value can only under-ask
--      for the two documents the rule calls optional.
--   2. _captain_vehicle_documents_required(): the single server-side reader. Every gate
--      below reads it; no gate hardcodes the list.
--   3. set_require_captain_vehicle_documents(p_required): owner-only setter RPC,
--      mirroring set_require_provider_documents. Turning it OFF approves
--      nothing automatically: driver approval stays an admin decision made by
--      calling review_driver_application. (The provider setter auto-approves
--      pending merchants when switched off; that behaviour is NOT copied here,
--      because a captain's approval is a separate human decision, not a
--      consequence of the flag.)
--   4. guard_platform_settings_owner_fields(): re-issued from 443 with the
--      new column added. Only the owner can change it.
--   5. app_public_config + platform_public_config: the new column exposed to
--      the same readers as require_provider_documents, so the client can read
--      the required list from the server instead of hardcoding it.
--   6. _driver_doc_on_file_1317(): the one presence rule for the two
--      vehicle documents, and the answer it gives is "not on file": a licence or
--      registration row counts only when it is pending/verified, its expiry was
--      confirmed by an admin, and that date has not passed. An expiry nobody
--      confirmed is not a fact, so the row is not on file. Every reader below
--      and the approval check in review_driver_application go through this one
--      function because they disagreed: the predicates counted a row with no
--      expiry at all as present while approval refused that same row with
--      EXPIRY_REQUIRED, so the admin screen said ready and the approval said no,
--      about one captain, in one file. The rule also settles the bucket
--      question: the file is looked for in the bucket the row itself names
--      (doc.storage_bucket), as _driver_identity_on_file,
--      _driver_identity_verified_790 and the 791 readers already do, instead of
--      a hard-coded 'driver-documents'.
--   7. driver_application_documents_ready: redefined. Identity is always
--      required (via _driver_identity_on_file); the two licences are required
--      only when the switch is ON, and count only through the presence rule
--      above. This is the single control point for onboarding
--      (complete_driver_onboarding) and for the approval predicate call in
--      review_driver_application. With the switch OFF that means an admin can
--      approve a captain holding only his national ID, with no licence and no
--      vehicle registration on file. That is the founder decision at the top of
--      this file, not an oversight in the predicate.
--   8. driver_missing_documents_790: redefined. The licence rows are missing
--      only when the switch is ON, through the same presence rule; identity is
--      missing when no ID is on file. driver_approval_documents_ready needs no
--      change: it is cardinality(missing)=0, so it follows the switch through
--      this function, and admin_driver_application_view's ready_to_approve
--      follows the same way.
--   9. driver_approval_documents_ready: EXECUTE revoked from authenticated, and
--      the vehicle bucket becomes a rule rather than a convention.
--      790:504-505 revoked the wrapper from PUBLIC and anon and then granted it
--      to authenticated. Its body is cardinality(driver_missing_documents_790())
--      =0 with no admin gate, so that grant let any logged-in account ask
--      whether any captain's paperwork is complete, for any driver uuid - the
--      same probe 1314 closed on driver_application_documents_ready. lib/ has
--      zero callers; the admin screen reads ready_to_approve from the gated
--      admin_driver_application_view, which calls the wrapper as owner and keeps
--      working. postgres and service_role keep EXECUTE for the SECURITY DEFINER
--      callers. The presence rule reads the bucket the row names, so a CHECK
--      constraint makes any other bucket impossible for the two vehicle types
--      (identity keeps both buckets: a work-request photo is adopted by
--      reference from 'identity-documents').
--  10. review_driver_application: body from 791, changes marked 1317.
--      EXPIRY_REQUIRED keeps its own code and answers in two places, both
--      gated on the switch: inside the readiness branch when an existing row
--      is not on file per the presence rule, and in the expiry check that
--      follows the identity checks, which runs only while the switch is ON.
--      When the switch is OFF the two vehicle documents are not required, so
--      their expiry cannot refuse; the identity is checked separately and
--      always. The distinct-document count is 3 when the switch is ON and 1
--      (identity) when OFF.
--
--  11. The captain's copy. A captain who uploaded a licence whose expiry no
--      admin has confirmed has done the thing he was asked to do, and must not be
--      told he has not done it. complete_driver_onboarding now answers
--      EXPIRY_REQUIRED when every document he is missing is one he has already
--      uploaded, and the two notices that name missing documents (the grace
--      suspension and the identity approval) name each one by the state it is
--      actually in. All three read the same presence rule and the same missing
--      list, so the sentence and the refusal cannot drift apart.
--      The mirror of that defect, and the reason the waiting state names the two
--      vehicle documents instead of any document that is uploaded and not on
--      file: an identity can be in that shape (an expired row, or a row the
--      captain uploaded with a past date) but no admin can confirm a date on one,
--      because 791's setter accepts only the expiry-bearing types. A captain
--      refused for a date on a document no admin can date is refused by a system
--      that cannot be satisfied, so the waiting state applies to the licence and
--      the registration only, and an identity in that shape is answered with the
--      document.
--      The direction of the rule is a decision rather than an accident: the ON
--      state is stricter on purpose. With the switch OFF the captain is the one
--      holding no papers at all, and only the ID is required; with it ON he is
--      asking to work on a licence and a registration, so a row that exists must
--      be usable - present, its date confirmed by an admin, and not passed. A
--      captain whose licence is uploaded and waiting for that date is correctly
--      not ready, and the notice names which of the two he is waiting on. When
--      the switch is OFF, a licence or registration row that exists and has
--      expired does not refuse: those documents are not required, so their
--      expiry is not a fact the approval judges, and the screen
--      (ready_to_approve) and the approval give the same answer about the
--      same captain in both states. (Fix, HOLD item 1: this reverses the
--      earlier "refused in both states" sentence, which made the screen say
--      ready while the approval said no about the same captain.)
--
--  12. The nightly expiry sweep reads the switch (enforce_driver_holds_791
--      redefined; Abqar's decision by delegation from the Founder). A
--      licence or a registration is an optional document type, so when the
--      switch is OFF the sweep does not flag it and does not hold offers
--      for it. Insurance is not behind the switch, so an expired insurance
--      is flagged and held in both states. The renewal notice for an expired
--      licence or registration stays as a courtesy when OFF, with no flag
--      behind it and no hold after it; when ON the same notice is
--      hold-backed (14-day grace, then the hold). A captain approved under
--      OFF who uploaded a licence before the switch was turned off is
--      therefore not held the night after for a document the platform told
--      him was optional.
--
-- What this deliberately does NOT change:
--   - The client. The onboarding screen now asks for the national ID and
--     follows the vehicle switch (in this change); the admin review dialog
--     still hardcodes the two licences, and that is an app fix. The flow
--     cannot complete with ID only until the dialog is fixed.
--   - Already-approved captains: the gate is evaluated at onboarding
--     completion and at (re-)approval only, so flipping the switch suspends
--     nobody. A captain approved before this migration is refused at his next
--     re-approval until an identity document is on file, with no exemption:
--     production holds no verified captain to exempt - all five verified rows
--     are owner, QA and pilot accounts - and a branch for a population that
--     does not exist is a line nothing can reach.
--   - The reject path: rejection still clears pending licence/registration
--     rows only; the identity review is separate
--     (admin_review_driver_identity).
--
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

-- 1. The switch.
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS require_captain_vehicle_documents boolean DEFAULT false NOT NULL;

-- 2. The single server-side reader.
CREATE OR REPLACE FUNCTION public._captain_vehicle_documents_required()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT coalesce((SELECT require_captain_vehicle_documents FROM public.platform_settings WHERE id='default'), false);
$function$;
REVOKE ALL ON FUNCTION public._captain_vehicle_documents_required() FROM PUBLIC, anon, authenticated;

-- 3. Owner-only setter, mirroring set_require_provider_documents.
CREATE OR REPLACE FUNCTION public.set_require_captain_vehicle_documents(p_required boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the platform owner can change driver licence requirements';
  END IF;

  INSERT INTO public.platform_settings (id, require_captain_vehicle_documents, updated_at)
  VALUES ('default', COALESCE(p_required, false), now())
  ON CONFLICT (id) DO UPDATE
    SET require_captain_vehicle_documents = COALESCE(p_required, false),
        updated_at = now();

  -- 1317: turning the requirement OFF approves nothing automatically.
  -- Driver approval stays an admin decision (review_driver_application).

  PERFORM public.write_audit(
    'SET_REQUIRE_DRIVER_LICENSES',
    'platform_settings',
    'default',
    jsonb_build_object('require_captain_vehicle_documents', COALESCE(p_required, false))
  );

  RETURN jsonb_build_object(
    'ok', true,
    'require_captain_vehicle_documents', COALESCE(p_required, false)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.set_require_captain_vehicle_documents(p_required boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_require_captain_vehicle_documents(p_required boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_require_captain_vehicle_documents(p_required boolean) TO postgres;
GRANT EXECUTE ON FUNCTION public.set_require_captain_vehicle_documents(p_required boolean) TO service_role;

-- 4. The guard, re-issued from 443 with the new column added.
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
    -- 1317: the driver licence requirement is owner-only, same pattern.
    IF TG_OP = 'UPDATE' AND NEW.require_captain_vehicle_documents IS DISTINCT FROM OLD.require_captain_vehicle_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver licence requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_captain_vehicle_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver licence requirements';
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

-- 5. The views expose the switch to the same readers as require_provider_documents.
CREATE OR REPLACE VIEW public.app_public_config AS SELECT id,
    app_name,
    support_email,
    support_phone,
    maintenance_mode,
    min_app_version_android,
    min_app_version_ios,
    require_provider_documents,
    require_captain_vehicle_documents
   FROM platform_settings;

CREATE OR REPLACE VIEW public.platform_public_config
WITH (security_barrier = true) AS
-- 1317: the new column is APPENDED (position 4). CREATE OR REPLACE VIEW
-- matches columns by position: putting it before discovery_radius_km would
-- try to rename position 3 and fail. Column order is not a contract here;
-- the post-check asserts presence, not order.
SELECT id, require_provider_documents, discovery_radius_km, require_captain_vehicle_documents
  FROM public.platform_settings
  WHERE id = 'default';
COMMENT ON VIEW public.platform_public_config IS
  '564: the only platform_settings values non-admin clients read '
  '(signup document rule, driver licence rule, discovery radius). '
  'Owner-run, row id=default. 1317 adds require_captain_vehicle_documents.';
REVOKE ALL ON public.platform_public_config FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.platform_public_config TO anon, authenticated;

-- 6. The presence rule for the vehicle documents, in one place.
-- What "on file" means, and it is one answer for every reader:
--   * a row of that type, pending or verified, and
--   * an expiry an admin confirmed (expires_confirmed_at), not one the captain
--     left empty, and that date is today or later, and
--   * the file it names exists in the bucket the row itself names.
-- The last point is the asymmetry this replaces: both predicates looked the
-- file up in a hard-coded 'driver-documents' while the identity readers used
-- doc.storage_bucket, so a vehicle row naming its real bucket counted as
-- missing with its file sitting in storage, and nothing errored. The column is
-- the authority; the CHECK constraint below makes the other value impossible for
-- these two types.
CREATE OR REPLACE FUNCTION public._driver_doc_on_file_1317(p_driver_id uuid, p_doc_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(
  SELECT 1 FROM public.driver_documents doc
  JOIN storage.objects obj ON obj.bucket_id=doc.storage_bucket AND obj.name=doc.file_url
  WHERE doc.driver_id=p_driver_id
    AND doc.doc_type=p_doc_type
    AND doc.status IN ('pending','verified')
    AND doc.expires_confirmed_at IS NOT NULL
    AND doc.expires_at IS NOT NULL
    AND doc.expires_at >= current_date);
$function$;
REVOKE ALL ON FUNCTION public._driver_doc_on_file_1317(uuid, text) FROM PUBLIC, anon, authenticated;

-- 7. The predicate: identity always, licences only when the switch is ON, and a
-- licence counts only through the presence rule above.
CREATE OR REPLACE FUNCTION public.driver_application_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT public._driver_identity_on_file(p_driver_id)
   AND (NOT public._captain_vehicle_documents_required()
    OR (public._driver_doc_on_file_1317(p_driver_id,'driving_license')
    AND public._driver_doc_on_file_1317(p_driver_id,'vehicle_registration')));
$function$;

REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC, anon, authenticated;
-- 1314 revoked EXECUTE from PUBLIC, anon and authenticated on this predicate
-- (live disclosure: any logged-in account could probe any captain's
-- paperwork). That revoke stands: no grant to authenticated here. The claim
-- that "the app calls this predicate directly as authenticated" is false on
-- this tree (1314 measured zero callers in lib/), so no caller justifies a
-- re-grant. postgres and service_role keep EXECUTE: the SECURITY DEFINER
-- callers (complete_driver_onboarding, review_driver_application) run as the
-- owner and reach the predicate through them.
GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO service_role;

-- 8. The missing list: licence rows only when the switch is ON, and a licence
-- counts only through the presence rule above. Same rule, same bucket lookup, so
-- this list and driver_application_documents_ready cannot disagree.
-- Which required documents a captain lacks: the ID (this file's
-- _driver_identity_on_file), always; licence and registration only when the
-- 1317 switch is ON. Every place that judges a captain for approval or re-review
-- uses this answer.
CREATE OR REPLACE FUNCTION public.driver_missing_documents_790(p_driver_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT coalesce(array_agg(m.t ORDER BY m.t), ARRAY[]::text[]) FROM (
  SELECT r.t::text AS t FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
   WHERE public._captain_vehicle_documents_required()
     AND NOT public._driver_doc_on_file_1317(p_driver_id, r.t)
  UNION ALL
  SELECT 'identity'::text WHERE NOT public._driver_identity_on_file(p_driver_id)
 ) m;
$function$;

-- 790 revokes this helper from PUBLIC, anon and authenticated with no grant:
-- it is server-side only (the approval path calls it as owner). Keep that
-- access model; the test calls it as owner (role 'none'), never as
-- authenticated.
REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid) FROM PUBLIC, anon, authenticated;

-- 9. The approval wrapper closed to the client roles, and the vehicle bucket
-- made a rule.
-- 790:504-505 revoked this wrapper from PUBLIC and anon and then granted EXECUTE
-- to authenticated. Its body carries no admin gate, so that grant let any
-- logged-in account learn whether any captain's paperwork is complete for any
-- driver uuid. lib/ has zero callers (measured); the admin screen reads
-- ready_to_approve from the gated admin_driver_application_view, which calls the
-- wrapper as owner and is unaffected. The predicate it wraps is already closed
-- the same way (1314, and section 7 above).
REVOKE EXECUTE ON FUNCTION public.driver_approval_documents_ready(uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.driver_approval_documents_ready(uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public.driver_approval_documents_ready(uuid) TO service_role;

-- The presence rule reads the bucket the row names, so a vehicle row naming any
-- other bucket would be a rule that only holds because nobody has written the
-- other value yet. 790 already constrains storage_bucket to
-- ('driver-documents','identity-documents'); the two vehicle types are uploaded
-- to 'driver-documents' and nowhere else, while identity legitimately uses both,
-- so this constraint is scoped to the vehicle types. NOT VALID: it binds every
-- new insert and update from here, without asserting anything about rows this
-- migration cannot see. The census that would let it be validated, and the
-- validation itself, are written out rather than assumed:
--   SELECT count(*) FROM public.driver_documents
--    WHERE doc_type IN ('driving_license','vehicle_registration')
--      AND storage_bucket <> 'driver-documents';
--   ALTER TABLE public.driver_documents
--     VALIDATE CONSTRAINT driver_documents_vehicle_bucket_1317;
DO $c1317$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname='driver_documents_vehicle_bucket_1317'
                   AND conrelid='public.driver_documents'::regclass) THEN
    ALTER TABLE public.driver_documents
      ADD CONSTRAINT driver_documents_vehicle_bucket_1317
      CHECK (doc_type NOT IN ('driving_license','vehicle_registration')
             OR storage_bucket='driver-documents') NOT VALID;
  END IF;
END $c1317$;

-- 10. The approval path, body from 791.
-- review_driver_application: body from 791, changes marked 1317 (licence switch).
CREATE OR REPLACE FUNCTION public.review_driver_application(p_driver_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.drivers%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('success',false,'reason','DRIVER_NOT_FOUND'); END IF;
 -- 790: approving needs the right to open the documents (DRIVER_VERIFY in scope).
 IF NOT public._storage_doc_admin_scope(d.user_id,'DRIVER_VERIFY') THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 IF p_approve IS NULL THEN RETURN jsonb_build_object('success',false,'reason','INVALID_DECISION'); END IF;
 IF p_approve THEN
  -- 790's specific code answers first. The readiness predicate below carries
  -- the identity requirement too, because complete_driver_onboarding consults
  -- it, so leaving the generic check ahead of this one collapses "no national
  -- ID on file" into "documents missing". An admin then cannot tell an upload
  -- problem from a review problem, and the client's IDENTITY_DOCUMENT_MISSING
  -- string is unreachable however carefully it is written.
  IF NOT public._driver_identity_on_file(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_DOCUMENT_MISSING');
  END IF;
  -- 1317: readiness answers false for two different reasons and the admin has
  -- to be told which. An existing licence or registration row that is not on
  -- file per the presence rule (no admin-confirmed expiry, or one that has
  -- passed) is EXPIRY_REQUIRED; anything else is a missing document. The same
  -- row is caught by the expiry check further down when readiness passes
  -- because the switch is OFF, so both places answer the same code.
  IF NOT public.driver_application_documents_ready(p_driver_id) THEN
   IF EXISTS(SELECT 1 FROM public.driver_documents x
       WHERE x.driver_id=p_driver_id
         AND x.doc_type IN ('driving_license','vehicle_registration')
         AND x.status IN ('pending','verified')
         AND NOT public._driver_doc_on_file_1317(p_driver_id, x.doc_type)) THEN
    RETURN jsonb_build_object('success',false,'reason','EXPIRY_REQUIRED');
   END IF;
   RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
  END IF;
  -- 790: the identity on file must be the one an admin reviewed, not a pending
  -- replacement that would inherit the number recorded for the previous photo.
  IF NOT public._driver_identity_verified_790(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_NOT_REVIEWED');
  END IF;
  IF d.national_id_number IS NULL OR d.national_id_number !~ '^[0-9]{14}$' THEN
   RETURN jsonb_build_object('success',false,'reason','NATIONAL_ID_NUMBER_REQUIRED');
  END IF;
  IF public._driver_phone_key(d.phone) IS NULL THEN
   RETURN jsonb_build_object('success',false,'reason','PHONE_REQUIRED');
  END IF;
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>p_driver_id
       AND (o.national_id_number=d.national_id_number
            OR (public._driver_phone_key(d.phone) IS NOT NULL
                AND public._driver_phone_key(o.phone)=public._driver_phone_key(d.phone)))) THEN
   RETURN jsonb_build_object('success',false,'reason','DUPLICATE_IDENTITY');
  END IF;
  -- 1317 (fix, HOLD item 1): the expiry check for the two vehicle documents
  -- runs only while the switch is ON. When the switch is OFF those documents
  -- are not required, so an expired row for one of them must not refuse an
  -- approval the screen already calls ready: the view (ready_to_approve) and
  -- this approval have to give the same answer about the same captain. The
  -- identity is checked separately and always (IDENTITY_DOCUMENT_MISSING and
  -- IDENTITY_NOT_REVIEWED above), so gating this check cannot let an
  -- unchecked identity through. When the switch is ON the check runs exactly
  -- as before, and an expired licence or registration still refuses.
  IF public._captain_vehicle_documents_required()
     AND EXISTS(SELECT 1 FROM public.driver_documents x
      WHERE x.driver_id=p_driver_id
        AND x.doc_type IN ('driving_license','vehicle_registration')
        AND x.status IN ('pending','verified')
        AND NOT public._driver_doc_on_file_1317(p_driver_id, x.doc_type)) THEN
   RETURN jsonb_build_object('success',false,'reason','EXPIRY_REQUIRED');
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.vehicles WHERE driver_id=p_driver_id AND is_active) THEN
   RETURN jsonb_build_object('success',false,'reason','ACTIVE_VEHICLE_REQUIRED');
  END IF;
 ELSE
  IF btrim(COALESCE(p_reason,''))='' THEN RETURN jsonb_build_object('success',false,'reason','REASON_REQUIRED'); END IF;
 END IF;
 IF p_approve THEN
  -- 1317: approval never leaves a verified captain without the documents the
  -- switch requires: the ID alone when the switch is OFF, all three when it is
  -- ON. The ID given in a work request becomes a document row first.
  PERFORM public._driver_adopt_work_request_id(p_driver_id);
  IF (SELECT count(DISTINCT x.doc_type) FROM public.driver_documents x WHERE x.driver_id=p_driver_id
        AND x.status IN ('pending','verified') AND x.doc_type IN ('driving_license','vehicle_registration','identity'))
       < (CASE WHEN public._captain_vehicle_documents_required() THEN 3 ELSE 1 END) THEN
   RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
  END IF;
  UPDATE public.driver_documents SET status='verified',
    reviewed_at=now(), rejection_reason=NULL
    WHERE driver_id=p_driver_id AND status='pending'
      AND (expires_at IS NULL OR expires_at >= current_date);
 ELSE
  UPDATE public.driver_documents SET status='rejected',
    reviewed_at=now(), rejection_reason=p_reason
    WHERE driver_id=p_driver_id AND status='pending'
      AND doc_type IN ('driving_license','vehicle_registration');
 END IF;
 UPDATE public.drivers SET is_verified=p_approve,
   verification_status=CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,
   identity_grace_until=CASE WHEN p_approve THEN NULL ELSE identity_grace_until END,
   accepts_deliveries=CASE WHEN p_approve AND identity_suspended_at IS NOT NULL AND coalesce(identity_suspension_offers_on,false)
     AND cardinality(coalesce(service_types,ARRAY[]::text[]))>0 THEN true ELSE accepts_deliveries END,
   identity_suspended_at=CASE WHEN p_approve THEN NULL ELSE identity_suspended_at END,
   identity_suspension_offers_on=CASE WHEN p_approve THEN NULL ELSE identity_suspension_offers_on END,
   rereview_required_at=CASE WHEN p_approve THEN NULL ELSE rereview_required_at END,
   rereview_reason=CASE WHEN p_approve THEN NULL ELSE rereview_reason END,
   updated_at=now()
   WHERE id=p_driver_id;
 -- A driver-only member's approval follows the reviewed driver application.
 -- Do not approve unrelated roles or clear any account suspension.
 UPDATE public.users
    SET verification_status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
        updated_at=now()
  WHERE id=d.user_id
    AND role IN ('driver','delivery') AND user_type IN ('driver','delivery');
 IF p_approve THEN UPDATE public.vehicles SET is_verified=true WHERE driver_id=p_driver_id AND is_active; END IF;
 INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
 VALUES(d.user_id,CASE WHEN p_approve THEN 'تمت مراجعة حساب السائق' ELSE 'مستندات السائق محتاجة مراجعة' END,
 CASE WHEN p_approve THEN 'تم قبول المستندات وتفعيل حساب السائق' ELSE p_reason END,
 'verification',jsonb_build_object('driver_id',p_driver_id,'approved',p_approve),'/driver/documents',true);
 -- 790: the background check is reported, never a gate.
 RETURN jsonb_build_object('success',true,'background_check_status',d.background_check_status);
END; $function$;

REVOKE ALL ON FUNCTION public.review_driver_application(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_driver_application(uuid, boolean, text) TO authenticated;

-- 11. The captain's copy: the state of each missing document, named the same
-- way the refusal names it.
-- _driver_doc_on_file_1317 answers "is it here and usable". This answers
-- the other half - "is it here at all" - with the same row test and the date
-- clauses left out, so the pair cannot disagree about whether a row exists.
CREATE OR REPLACE FUNCTION public._driver_doc_uploaded_1317(p_driver_id uuid, p_doc_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(
  SELECT 1 FROM public.driver_documents doc
  JOIN storage.objects obj ON obj.bucket_id=doc.storage_bucket AND obj.name=doc.file_url
  WHERE doc.driver_id=p_driver_id
    AND doc.doc_type=p_doc_type
    AND doc.status IN ('pending','verified'));
$function$;
REVOKE ALL ON FUNCTION public._driver_doc_uploaded_1317(uuid, text) FROM PUBLIC, anon, authenticated;

-- Any document in this list that is uploaded and only waiting for its date.
-- Only the two vehicle documents can be in that state: 791's
-- admin_set_driver_document_expiry accepts the expiry-bearing types and refuses
-- 'identity', so an identity has no date for an admin to confirm. An identity
-- that is uploaded and not on file is one whose date has passed, and the thing
-- its owner needs is a new document, not a confirmation nobody can give.
CREATE OR REPLACE FUNCTION public._driver_missing_awaiting_expiry_1317(p_driver_id uuid, p_missing text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(SELECT 1 FROM unnest(p_missing) m(t)
   WHERE m.t IN ('driving_license','vehicle_registration')
     AND public._driver_doc_uploaded_1317(p_driver_id, m.t)
     AND NOT public._driver_doc_on_file_1317(p_driver_id, m.t));
$function$;
REVOKE ALL ON FUNCTION public._driver_missing_awaiting_expiry_1317(uuid, text[]) FROM PUBLIC, anon, authenticated;

-- The same list _driver_missing_docs_ar_790 renders, with the state appended to
-- the entries that are uploaded and waiting: 790's builder stays as it is for
-- anything that still calls it.
CREATE OR REPLACE FUNCTION public._driver_missing_docs_ar_1317(p_driver_id uuid, p_missing text[])
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT array_to_string(ARRAY(SELECT (CASE t
     WHEN 'driving_license' THEN 'رخصة القيادة'
     WHEN 'vehicle_registration' THEN 'رخصة المركبة'
     ELSE 'صورة البطاقة الشخصية' END)
   || CASE WHEN t IN ('driving_license','vehicle_registration')
           AND public._driver_doc_uploaded_1317(p_driver_id, t)
           AND NOT public._driver_doc_on_file_1317(p_driver_id, t)
           THEN ' (مرفوعة ومستنية تأكيد تاريخ الانتهاء)' ELSE '' END
  FROM unnest(p_missing) WITH ORDINALITY u(t,i) ORDER BY i), ' و');
$function$;
REVOKE ALL ON FUNCTION public._driver_missing_docs_ar_1317(uuid, text[]) FROM PUBLIC, anon, authenticated;

-- The captain's own refusal, body from 431 with the branch marked 1317.
CREATE OR REPLACE FUNCTION public.complete_driver_onboarding(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.drivers%ROWTYPE;
BEGIN
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 IF auth.uid() IS NULL OR d.user_id IS DISTINCT FROM auth.uid() THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 -- 1317: a captain who uploaded his licence and is waiting for an admin to
 -- confirm its date has done what he was asked to do. The two answers here are
 -- the admin path's two answers, from the same presence rule: EXPIRY_REQUIRED
 -- when every document he is missing is one he has already uploaded,
 -- REQUIRED_DOCUMENTS_MISSING when something is really not there.
 IF NOT public.driver_application_documents_ready(p_driver_id) THEN
  -- Only the two vehicle documents have a date an admin can confirm, so only they
  -- can be "uploaded and waiting for one". An identity in the missing list is
  -- absent or past its date, and the answer for it is the document, not the date.
  IF NOT EXISTS(
       SELECT 1 FROM unnest(public.driver_missing_documents_790(p_driver_id)) m(t)
       WHERE m.t NOT IN ('driving_license','vehicle_registration')
          OR NOT public._driver_doc_uploaded_1317(p_driver_id, m.t)) THEN
   RETURN jsonb_build_object('success',false,'reason','EXPIRY_REQUIRED');
  END IF;
  RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.vehicles WHERE driver_id=p_driver_id AND is_active=true) THEN
  RETURN jsonb_build_object('success',false,'reason','ACTIVE_VEHICLE_REQUIRED');
 END IF;
 UPDATE public.drivers SET onboarding_completed=true,onboarding_step=5,
   service_types=CASE WHEN NOT coalesce(d.onboarding_completed,false) AND coalesce(cardinality(service_types),0)=0 THEN ARRAY['food','grocery','parcel']::text[] ELSE service_types END,
   accepts_deliveries=CASE WHEN NOT coalesce(d.onboarding_completed,false) THEN true ELSE accepts_deliveries END,
   verification_status=CASE WHEN is_verified THEN verification_status ELSE 'pending' END,
   updated_at=now() WHERE id=p_driver_id;
 RETURN jsonb_build_object('success',true);
END; $function$;

-- The grace suspension notice, body from 790 with the notice line marked 1317.
CREATE OR REPLACE FUNCTION public.enforce_driver_identity_grace()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; n integer := 0;
BEGIN
 FOR r IN SELECT id,user_id FROM public.drivers
   WHERE is_verified AND identity_grace_until IS NOT NULL AND identity_grace_until < now()
     AND identity_suspended_at IS NULL
   FOR UPDATE
 LOOP
  -- The missing-documents answer is taken again inside the statement that
  -- suspends, so a document that arrives while the loop runs cannot be missed.
  UPDATE public.drivers SET identity_suspension_offers_on=accepts_deliveries, identity_suspended_at=now(),
    accepts_deliveries=false, updated_at=now()
   WHERE id=r.id AND identity_suspended_at IS NULL
     AND cardinality(public.driver_missing_documents_790(r.id))>0;
  IF NOT FOUND THEN CONTINUE; END IF;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'الطلبات الجديدة وقفت لحد ما ترفع المستندات',
    -- 1317: built from the same list and the same rule as the refusal the
    -- captain meets at onboarding, so an uploaded document waiting for its date
    -- is named as that and not as a document he never sent.
    'انتهت مهلة رفع المستندات الناقصة ('||public._driver_missing_docs_ar_1317(r.id, public.driver_missing_documents_790(r.id))||'). '
      ||CASE WHEN public._driver_missing_awaiting_expiry_1317(r.id, public.driver_missing_documents_790(r.id))
             THEN 'المستندات المرفوعة مستنية الإدارة تأكد تاريخ انتهائها. ' ELSE '' END
      ||'حسابك ورصيدك زي ما هم. ارفعها من صفحة المستندات، ولما الإدارة تقبلها الطلبات ترجع علطول.',
   'verification',jsonb_build_object('driver_id',r.id,'identity_suspended',true),'/driver/documents',true,'driver_identity_suspended_790:'||r.id
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_identity_suspended_790:'||r.id);
  n := n+1;
 END LOOP;
 RETURN n;
END; $function$;
REVOKE ALL ON FUNCTION public.enforce_driver_identity_grace() FROM PUBLIC, anon, authenticated;

-- The identity-approval notice, body from 790 with the notice line marked 1317.
CREATE OR REPLACE FUNCTION public.admin_review_driver_identity(p_driver_id uuid, p_approve boolean, p_national_id_number text DEFAULT NULL, p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE g text; d public.drivers%ROWTYPE; n text := btrim(coalesce(p_national_id_number,''));
BEGIN
 g := public._driver_admin_gate_790(p_driver_id);
 IF g IS NOT NULL THEN RETURN jsonb_build_object('success',false,'reason',g); END IF;
 IF p_approve IS NULL THEN RETURN jsonb_build_object('success',false,'reason','INVALID_DECISION'); END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 PERFORM public._driver_adopt_work_request_id(p_driver_id);
 IF p_approve THEN
  IF n !~ '^[0-9]{14}$' THEN RETURN jsonb_build_object('success',false,'reason','NATIONAL_ID_NUMBER_INVALID'); END IF;
  IF NOT public._driver_identity_on_file(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_DOCUMENT_MISSING');
  END IF;
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>p_driver_id AND o.national_id_number=n) THEN
   RETURN jsonb_build_object('success',false,'reason','DUPLICATE_NATIONAL_ID');
  END IF;
  UPDATE public.driver_documents SET status='verified',reviewed_at=now(),rejection_reason=NULL
   WHERE driver_id=p_driver_id AND doc_type='identity' AND status='pending'
     AND (expires_at IS NULL OR expires_at >= current_date);
  -- The grace and the suspension end only when no document is missing any more.
  UPDATE public.drivers SET national_id_number=n,
    identity_grace_until=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_grace_until END,
    accepts_deliveries=CASE WHEN identity_suspended_at IS NOT NULL AND coalesce(identity_suspension_offers_on,false)
      AND cardinality(public.driver_missing_documents_790(p_driver_id))=0
      AND cardinality(coalesce(service_types,ARRAY[]::text[]))>0 THEN true ELSE accepts_deliveries END,
    identity_suspended_at=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_suspended_at END,
    identity_suspension_offers_on=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_suspension_offers_on END,
    updated_at=now()
   WHERE id=p_driver_id;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
  VALUES(d.user_id,'تم قبول صورة البطاقة',
   CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0
        THEN 'تمت مراجعة بطاقتك وقبولها. الطلبات الجديدة شغالة معاك.'
         ELSE 'تمت مراجعة بطاقتك وقبولها. لسه ناقص في حسابك: '||public._driver_missing_docs_ar_1317(p_driver_id, public.driver_missing_documents_790(p_driver_id))||'.'
           ||CASE WHEN public._driver_missing_awaiting_expiry_1317(p_driver_id, public.driver_missing_documents_790(p_driver_id))
                  THEN ' المستندات المرفوعة مستنية الإدارة تأكد تاريخ انتهائها.' ELSE '' END END,
   'verification',jsonb_build_object('driver_id',p_driver_id,'identity_approved',true),'/driver/documents',true);
 ELSE
  IF btrim(coalesce(p_reason,''))='' THEN RETURN jsonb_build_object('success',false,'reason','REASON_REQUIRED'); END IF;
  -- The decision follows the photo: a later replacement must not bring a rejected
  -- photo back into the readiness or adoption fallbacks.
  INSERT INTO public.driver_identity_rejections_790(driver_id,storage_bucket,file_url,reason)
  SELECT p_driver_id,x.storage_bucket,x.file_url,p_reason FROM public.driver_documents x
   WHERE x.driver_id=p_driver_id AND x.doc_type='identity' AND x.status IN ('pending','verified')
  ON CONFLICT (driver_id,storage_bucket,file_url) DO UPDATE SET rejected_at=now(),reason=excluded.reason;
  IF NOT EXISTS(SELECT 1 FROM public.driver_documents x WHERE x.driver_id=p_driver_id AND x.doc_type='identity' AND x.status IN ('pending','verified')) THEN
   INSERT INTO public.driver_identity_rejections_790(driver_id,storage_bucket,file_url,reason)
   SELECT p_driver_id,'identity-documents',w.id_card_path,p_reason FROM public.work_requests w
    WHERE w.user_id=d.user_id AND w.status IN ('pending','approved') AND w.id_card_path IS NOT NULL
    ORDER BY w.created_at DESC LIMIT 1
   ON CONFLICT (driver_id,storage_bucket,file_url) DO UPDATE SET rejected_at=now(),reason=excluded.reason;
  END IF;
  UPDATE public.driver_documents SET status='rejected',reviewed_at=now(),rejection_reason=p_reason
   WHERE driver_id=p_driver_id AND doc_type='identity' AND status IN ('pending','verified');
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
  VALUES(d.user_id,'صورة البطاقة محتاجة تتعدل',p_reason,
   'verification',jsonb_build_object('driver_id',p_driver_id,'identity_approved',false),'/driver/documents',true);
 END IF;
 RETURN jsonb_build_object('success',true);
END; $function$;
REVOKE ALL ON FUNCTION public.admin_review_driver_identity(uuid,boolean,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_driver_identity(uuid,boolean,text,text) TO authenticated;

-- 12. The nightly expiry sweep reads the switch (Abqar's decision by
-- delegation from the Founder). A licence or a registration is an optional
-- document type, so when the switch is OFF the sweep does not flag it and
-- does not hold offers for it. Insurance is not behind the switch, so an
-- expired insurance is flagged and held in both states. The renewal notice
-- for an expired licence or registration stays as a courtesy when OFF, with
-- no flag behind it and no hold after it; when ON the same notice is
-- hold-backed (14-day grace, then the hold). A captain approved under OFF
-- who uploaded a licence before the switch was turned off is therefore not
-- held the night after for a document the platform told him was optional.
CREATE OR REPLACE FUNCTION public.enforce_driver_holds_791()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; n integer := 0;
BEGIN
 -- Phone hold: unchanged, the switch does not touch it.
 FOR r IN SELECT id,user_id FROM public.drivers WHERE is_verified AND offers_hold_at IS NULL
     AND public._driver_phone_key(phone) IS NULL AND accepts_deliveries FOR UPDATE LOOP
  PERFORM public._driver_hold_offers_791(r.id,'phone');
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'ضيف رقم موبايلك','لازم يكون عندك رقم موبايل عشان العميل أو المحل يقدروا يكلموك في التوصيل. ضيف الرقم من بياناتك والطلبات الجديدة هترجع علطول. حسابك ورصيدك زي ما هم.',
   'verification',jsonb_build_object('driver_id',r.id,'phone_required',true),'/driver/profile',true,'driver_phone_hold_791:'||r.id
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_phone_hold_791:'||r.id);
  n := n+1;
 END LOOP;
 -- Expiry flag and hold-backed notice, for required document types only.
 -- Insurance is required in both states; the licence and the registration
 -- are required only while the switch is ON.
 FOR r IN SELECT d.id,d.user_id,min(x.expires_at) AS exp FROM public.drivers d
     JOIN public.driver_documents x ON x.driver_id=d.id
      AND x.status IN ('pending','verified') AND x.expires_at < current_date
      AND (x.doc_type='insurance'
           OR (public._captain_vehicle_documents_required()
               AND x.doc_type IN ('driving_license','vehicle_registration')))
     WHERE d.is_verified GROUP BY d.id,d.user_id LOOP
  UPDATE public.drivers SET doc_expiry_flagged_at=coalesce(doc_expiry_flagged_at,now()) WHERE id=r.id;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'مستند منتهي: جدده','أحد مستنداتك (الرخصة أو رخصة المركبة أو التأمين) انتهى. ارفع النسخة الجديدة من صفحة المستندات خلال 14 يوم، وبعدها الطلبات الجديدة بتقف لحد ما الإدارة تأكد التجديد.',
   'verification',jsonb_build_object('driver_id',r.id,'expired',true),'/driver/documents',true,'driver_doc_expired_791:'||r.id||':'||r.exp
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_doc_expired_791:'||r.id||':'||r.exp);
  n := n+1;
 END LOOP;
 -- Courtesy renewal notice, for optional document types while the switch is
 -- OFF. No flag is set, so no hold follows it. Drivers already flagged for
 -- a required document are not notified twice: they already have the
 -- hold-backed notice above.
 FOR r IN SELECT d.id,d.user_id,min(x.expires_at) AS exp FROM public.drivers d
     JOIN public.driver_documents x ON x.driver_id=d.id AND x.doc_type IN ('driving_license','vehicle_registration')
      AND x.status IN ('pending','verified') AND x.expires_at < current_date
     WHERE d.is_verified AND NOT public._captain_vehicle_documents_required()
       AND d.doc_expiry_flagged_at IS NULL
     GROUP BY d.id,d.user_id LOOP
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'مستند منتهي: جدده','أحد مستنداتك الاختيارية (الرخصة أو رخصة المركبة) انتهى. ارفع النسخة الجديدة من صفحة المستندات لو حابب. المستند اختياري، فانتهاؤه مش بيوقف طلباتك.',
   'verification',jsonb_build_object('driver_id',r.id,'expired',true),'/driver/documents',true,'driver_doc_expired_courtesy_791:'||r.id||':'||r.exp
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_doc_expired_courtesy_791:'||r.id||':'||r.exp);
 END LOOP;
 -- Hold after 14 days, only while the captain still has an expired required
 -- document. A flag set while the switch was ON does not hold him after the
 -- switch goes OFF, because the licence is optional then.
 FOR r IN SELECT d.id FROM public.drivers d WHERE d.is_verified AND d.offers_hold_at IS NULL
     AND d.doc_expiry_flagged_at IS NOT NULL AND d.doc_expiry_flagged_at < now()-interval '14 days'
     AND EXISTS (
       SELECT 1 FROM public.driver_documents x
       WHERE x.driver_id=d.id AND x.status IN ('pending','verified')
         AND x.expires_at < current_date
         AND (x.doc_type='insurance'
              OR (public._captain_vehicle_documents_required()
                  AND x.doc_type IN ('driving_license','vehicle_registration'))))
     FOR UPDATE LOOP
  PERFORM public._driver_hold_offers_791(r.id,'document_expiry');
  n := n+1;
 END LOOP;
 RETURN n;
END; $function$;
REVOKE ALL ON FUNCTION public.enforce_driver_holds_791() FROM PUBLIC, anon, authenticated;

-- 13. Post-checks: the switch exists and defaults OFF, the guard covers it,
-- the bodies carry it, and the views expose it.
DO $p1317$
DECLARE
  v_def text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema='public' AND table_name='platform_settings'
                   AND column_name='require_captain_vehicle_documents'
                   AND data_type='boolean' AND is_nullable='NO'
                   AND column_default='false') THEN
    RAISE EXCEPTION '1317 post-check failed: require_captain_vehicle_documents column missing or wrong shape';
  END IF;
  SELECT pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%require_captain_vehicle_documents%' THEN
    RAISE EXCEPTION '1317 post-check failed: guard does not cover require_captain_vehicle_documents';
  END IF;
  SELECT pg_get_functiondef('public.driver_application_documents_ready(uuid)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_captain_vehicle_documents_required%' OR v_def NOT LIKE '%_driver_identity_on_file%' THEN
    RAISE EXCEPTION '1317 post-check failed: predicate does not read the switch and the identity';
  END IF;
  SELECT pg_get_functiondef('public.driver_missing_documents_790(uuid)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_captain_vehicle_documents_required%' THEN
    RAISE EXCEPTION '1317 post-check failed: missing list does not read the switch';
  END IF;
  SELECT pg_get_functiondef('public._driver_doc_on_file_1317(uuid,text)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%expires_confirmed_at%' OR v_def NOT LIKE '%doc.storage_bucket%' THEN
    RAISE EXCEPTION '1317 post-check failed: presence rule does not read the confirmed expiry and the row bucket';
  END IF;
  SELECT pg_get_functiondef('public.driver_application_documents_ready(uuid)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_driver_doc_on_file_1317%' THEN
    RAISE EXCEPTION '1317 post-check failed: predicate does not read the presence rule';
  END IF;
  SELECT pg_get_functiondef('public.driver_missing_documents_790(uuid)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_driver_doc_on_file_1317%' THEN
    RAISE EXCEPTION '1317 post-check failed: missing list does not read the presence rule';
  END IF;
  SELECT pg_get_functiondef('public.review_driver_application(uuid,boolean,text)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_captain_vehicle_documents_required%' THEN
    RAISE EXCEPTION '1317 post-check failed: review body does not read the switch';
  END IF;
  IF v_def NOT LIKE '%CASE WHEN public._captain_vehicle_documents_required() THEN 3 ELSE 1 END%' THEN
    RAISE EXCEPTION '1317 post-check failed: review document count is not flag-aware';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema='public' AND table_name='platform_public_config'
                   AND column_name='require_captain_vehicle_documents')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema='public' AND table_name='app_public_config'
                   AND column_name='require_captain_vehicle_documents') THEN
    RAISE EXCEPTION '1317 post-check failed: views do not expose require_captain_vehicle_documents';
  END IF;
  IF public._captain_vehicle_documents_required() THEN
    RAISE EXCEPTION '1317 post-check failed: switch is not OFF after install';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                 WHERE n.nspname='public' AND p.proname='set_require_captain_vehicle_documents'
                   AND p.prosecdef) THEN
    RAISE EXCEPTION '1317 post-check failed: setter is not SECURITY DEFINER';
  END IF;
  -- 1314: the predicate stays closed to the client roles after this
  -- migration re-issues it. A re-grant to authenticated here would reopen
  -- the disclosure 1314 closed.
  IF has_function_privilege('authenticated', 'public.driver_application_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1317 post-check failed: authenticated can execute driver_application_documents_ready (1314 revoke undone)';
  END IF;
  IF has_function_privilege('authenticated', 'public.driver_approval_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1317 post-check failed: authenticated can execute driver_approval_documents_ready (the paperwork probe is open)';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.driver_approval_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1317 post-check failed: service_role lost EXECUTE on driver_approval_documents_ready';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname='driver_documents_vehicle_bucket_1317'
                   AND conrelid='public.driver_documents'::regclass) THEN
    RAISE EXCEPTION '1317 post-check failed: the vehicle bucket constraint is missing';
  END IF;
  SELECT pg_get_functiondef('public.complete_driver_onboarding(uuid)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_driver_doc_uploaded_1317%' THEN
    RAISE EXCEPTION '1317 post-check failed: the captain onboarding refusal does not separate uploaded-and-unconfirmed from absent';
  END IF;
  -- The waiting state is the two vehicle documents only: the identity has no date
  -- an admin can confirm, so it must never be described as waiting for one.
  IF v_def NOT LIKE '%m.t NOT IN (''driving_license'',''vehicle_registration'')%' THEN
    RAISE EXCEPTION '1317 post-check failed: the captain refusal treats an identity as a date to confirm';
  END IF;
  SELECT pg_get_functiondef('public._driver_missing_awaiting_expiry_1317(uuid,text[])'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%driving_license%' OR v_def NOT LIKE '%vehicle_registration%' OR v_def NOT LIKE '%p_missing%' THEN
    RAISE EXCEPTION '1317 post-check failed: the waiting flag is not limited to the two vehicle documents';
  END IF;
  SELECT pg_get_functiondef('public._driver_missing_docs_ar_1317(uuid,text[])'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%driving_license%' OR v_def NOT LIKE '%vehicle_registration%' THEN
    RAISE EXCEPTION '1317 post-check failed: the rendered list marks any uploaded document as waiting for a date';
  END IF;
  SELECT pg_get_functiondef('public.enforce_driver_identity_grace()'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_driver_missing_docs_ar_1317%' THEN
    RAISE EXCEPTION '1317 post-check failed: the suspension notice does not name the state of each missing document';
  END IF;
  SELECT pg_get_functiondef('public.admin_review_driver_identity(uuid,boolean,text,text)'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_driver_missing_docs_ar_1317%' THEN
    RAISE EXCEPTION '1317 post-check failed: the identity notice does not name the state of each missing document';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.driver_application_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1317 post-check failed: service_role lost EXECUTE on driver_application_documents_ready';
  END IF;
  SELECT pg_get_functiondef('public.enforce_driver_holds_791()'::regprocedure) INTO v_def;
  IF v_def NOT LIKE '%_captain_vehicle_documents_required%' THEN
    RAISE EXCEPTION '1317 post-check failed: the nightly sweep does not read the switch';
  END IF;
  IF v_def NOT LIKE '%driver_doc_expired_courtesy_791%' THEN
    RAISE EXCEPTION '1317 post-check failed: the nightly sweep has no courtesy notice for optional documents';
  END IF;
END $p1317$;
