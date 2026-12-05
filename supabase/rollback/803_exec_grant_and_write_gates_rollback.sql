-- Rollback for migration 803: restore every function body to its pinned
-- pre-image and drop the helper. Re-runnable.
--
-- Wrapped in one transaction on purpose: a rollback that fails halfway
-- would otherwise leave some function bodies restored and others not. Run it
-- as a file (psql -f), not statement by statement; the COMMIT is at the end
-- of this file, so a rehearsal that wants to undo it must strip both lines
-- and run the body inside its own wrapper.

-- Run this ONLY immediately after 803's own apply. It restores verbatim
-- pre-images, so if a later migration has improved one of these bodies, running
-- it afterwards silently reverts that improvement. The guard below refuses in
-- that case: every body must be either the 803 body or its pre-803 body.

BEGIN;

DO $safe$
DECLARE
  v_bad text := '';
  v_md5 text;
  v_sig text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)',
    'public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer, p_amount numeric, p_evidence_url text, p_via_approval boolean)',
    'public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)',
    'public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text)',
    'public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text)',
    'public._exec_requires_grant(uuid,text,uuid)'
  ] LOOP
    SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    IF v_md5 IS NULL THEN
      v_bad := v_bad || v_sig || ' MISSING; ';
    ELSIF v_md5 NOT IN (
      '71e48f14d6ebd1c7444e4167ff4fa48b','d61c40f3c01495dc8568d1b52dc76b2c',
      '7c188273bd820c01f0a29a90c6c341d2','fd77030a23c48b5fdaa271693a6ff49f',
      '39dc430976de156c191ae5bbd6c8e282','2549973d4cf2de76539f86c3b4cf1544',
      '16e04883a450744e77f551c13f711d7f','1aab658807a199381e85dd4afd85d96f',
      '6db8fcfa18477aba1b21892be1696c9c','47fc0674c56dba8b5e0a3b726fb306f6',
      '2614dd64f44d57311e9d8a66f3e04d26','8ff3d10f6ebfbc18ce82d286beeb7a49'
    ) THEN
      v_bad := v_bad || v_sig || ' md5 ' || v_md5 || ' is neither the 803 body nor the pre-803 body; ';
    END IF;
  END LOOP;
  IF v_bad <> '' THEN
    RAISE EXCEPTION '803 rollback refused, a later migration has changed these bodies: %', v_bad;
  END IF;
END
$safe$;


CREATE OR REPLACE FUNCTION public.update_member_dob(p_date_of_birth date, p_member_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target uuid;
BEGIN
  v_target := COALESCE(p_member_id, auth.uid());
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_date_of_birth IS NOT NULL THEN
    IF p_date_of_birth > now()::date THEN
      RAISE EXCEPTION 'Date of birth cannot be in the future';
    END IF;
    IF p_date_of_birth < '1900-01-01'::date THEN
      RAISE EXCEPTION 'Date of birth is invalid';
    END IF;
  END IF;
  IF p_member_id IS NOT NULL
     AND p_member_id <> auth.uid()
     AND NOT public.has_permission('MEMBER_VIEW', public._member_region_id(p_member_id)) THEN
    RAISE EXCEPTION 'Not authorized for this member';
  END IF;
  UPDATE public.users SET date_of_birth = p_date_of_birth WHERE id = v_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.decide_user_verification(p_user_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_current text;
  v_new text;
  v_has_docs boolean;
  v_target_regid uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'Invalid decision';
  END IF;
  IF p_decision = 'reject'
     AND btrim(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;

  SELECT region_id INTO v_target_regid
    FROM public.user_region_preferences
   WHERE user_id = p_user_id
   ORDER BY updated_at DESC
   LIMIT 1;

  IF NOT (public._is_owner_uid(auth.uid())
          OR (v_target_regid IS NOT NULL
              AND public.has_permission('MEMBER_MODERATE', public._ops_scope_region(v_target_regid)))) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT verification_status,
         id_card_url IS NOT NULL AND profile_photo_url IS NOT NULL
    INTO v_current, v_has_docs
    FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF v_current NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'Verification already decided';
  END IF;

  v_new := CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'rejected' END;

  UPDATE public.users
    SET verification_status = v_new,
        rejection_reason = CASE
          WHEN p_decision = 'reject' THEN btrim(p_reason)
          ELSE NULL
        END,
        rejection_reason_at = CASE
          WHEN p_decision = 'reject' THEN now()
          ELSE NULL
        END,
        updated_at = now()
    WHERE id = p_user_id;

  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_user_id,
    CASE WHEN p_decision = 'approve' THEN 'Verification approved'
         ELSE 'Verification rejected' END,
    CASE WHEN p_decision = 'approve'
         THEN 'You can now use the platform.'
         ELSE COALESCE(btrim(p_reason), 'Please review your documents.') END,
    'verification',
    jsonb_build_object(
      'status', v_new,
      'reason', p_reason
    ),
    CASE WHEN p_decision = 'approve' THEN '/profile' ELSE '/pending-verification' END,
    'verification-decide-' || p_user_id::text || '-' || gen_random_uuid()::text
  );

  PERFORM public.write_audit(
    'VERIFICATION_DECIDED',
    'users',
    p_user_id::text,
    jsonb_build_object(
      'decision', p_decision,
      'reason', p_reason,
      'had_documents', v_has_docs
    )
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_service_booking_status(p_booking_id uuid, p_status text, p_final_price numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_book service_bookings%ROWTYPE;
  v_is_customer boolean;
  v_is_provider boolean;
  v_is_admin boolean := false;
  v_region uuid;
  v_allowed boolean := false;
  v_cur_status text;
  v_provider_uid uuid;
  v_gross numeric;
  v_rate numeric;
  v_commission numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_status NOT IN ('confirmed','inProgress','completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATUS');
  END IF;
  IF p_final_price IS NOT NULL AND p_final_price <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PRICE');
  END IF;

  SELECT * INTO v_book
    FROM public.service_bookings
   WHERE id = p_booking_id
   FOR UPDATE;
  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;

  v_is_customer := v_book.user_id = v_uid;
  v_is_provider := public.is_service_provider_owner(v_book.provider_id);

  -- Admin branch is region-scoped (195/196): the booking's region is the
  -- booking customer's users.region_id; NULL-region customers fall back to
  -- owner/global admins only (_admin_scope_allows), matching the 194
  -- incident pattern and the 190 appeals precedent.
  IF NOT (v_is_customer OR v_is_provider) THEN
    IF public._is_owner_uid(v_uid) THEN
      v_is_admin := true;
    ELSE
      SELECT region_id INTO v_region FROM public.users WHERE id = v_book.user_id;
      v_is_admin := (public.has_permission('SERVICE_MANAGE', NULL, NULL)
                  OR public.has_permission('MEMBER_MODERATE', NULL, NULL))
                AND public._admin_scope_allows(v_region);
    END IF;
  END IF;

  IF NOT (v_is_customer OR v_is_provider OR v_is_admin) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_YOUR_BOOKING');
  END IF;

  v_cur_status := v_book.status;
  IF v_cur_status IN ('completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TERMINAL_STATE', 'status', v_cur_status);
  END IF;

  -- Role transition matrix.
  IF v_is_customer THEN
    v_allowed := p_status = 'cancelled' AND v_cur_status IN ('pending','confirmed');
  ELSIF v_is_provider THEN
    v_allowed := (v_cur_status = 'pending'    AND p_status = 'confirmed')
              OR (v_cur_status = 'confirmed'  AND p_status = 'inProgress')
              OR (v_cur_status = 'inProgress' AND p_status = 'completed');
  ELSE -- region-scoped admin: support cancellation only
    v_allowed := p_status = 'cancelled';
  END IF;

  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_TRANSITION',
      'from', v_cur_status, 'to', p_status);
  END IF;

  -- Only the provider may quote the final price, and only while the booking
  -- is live (196: commission base = provider final_price, else estimate).
  IF p_final_price IS NOT NULL AND NOT v_is_provider THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_PROVIDER_ONLY');
  END IF;

  -- 199: completion needs a real price. A quote-less completion (NULL
  -- estimate, no stored final, no completion-time quote) would price the
  -- platform commission at zero.
  IF p_status = 'completed'
     AND COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0) <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
  END IF;

  UPDATE public.service_bookings
     SET status = p_status,
         final_price = CASE WHEN p_final_price IS NOT NULL THEN p_final_price ELSE final_price END,
         completed_at = CASE WHEN p_status = 'completed' THEN now() ELSE completed_at END,
         updated_at = now()
   WHERE id = p_booking_id;

  -- Completion records the platform's commission on the provider: the agreed
  -- price (final when set, else the estimate) at the provider rate, once.
  -- 197: price from the POST-update values - p_final_price lands in the same
  -- statement, so the pre-update v_book copy is stale here.
  IF p_status = 'completed' THEN
    SELECT user_id INTO v_provider_uid
      FROM public.service_providers WHERE id = v_book.provider_id;
    IF v_provider_uid IS NOT NULL THEN
      v_gross := COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0);
      v_rate := public.get_commission_rate('provider', v_book.category_type, v_provider_uid);
      IF v_rate IS NULL THEN
        RAISE EXCEPTION 'COMMISSION_RATE_MISSING provider' USING ERRCODE = 'P0001';
      END IF;
      v_commission := public.calculate_commission(v_gross, v_rate);
      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_provider_uid, 'service_booking', p_booking_id, v_gross, v_rate,
              v_commission, v_gross - v_commission, 'EGP', 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'status', p_status);
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_live_share(p_ride_id uuid, p_duration_minutes integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
  v_token uuid;
  v_expires timestamptz;
BEGIN
  SELECT * INTO v_ride FROM rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;

  IF NOT (
    v_ride.rider_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = v_ride.driver_id AND d.user_id = auth.uid())
    OR public._is_owner_uid(auth.uid())
    OR public.has_permission('MEMBER_VIEW_LOCATION', public._ops_scope_region(public._member_region_id(v_ride.rider_id)))
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  v_token := gen_random_uuid();
  v_expires := NOW() + (p_duration_minutes || ' minutes')::interval;

  INSERT INTO live_share_sessions (ride_id, user_id, share_token, expires_at, is_active)
  VALUES (p_ride_id, auth.uid(), v_token, v_expires, true);

  RETURN jsonb_build_object('success', true, 'share_token', v_token, 'expires_at', v_expires);
END;
$function$;

CREATE OR REPLACE FUNCTION public.stop_live_share(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_session RECORD;
BEGIN
  SELECT * INTO v_session FROM live_share_sessions WHERE id = p_session_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'session_not_found');
  END IF;

  IF NOT (
    v_session.user_id = auth.uid()
    OR public._is_owner_uid(auth.uid())
    OR public.has_permission('MEMBER_VIEW_LOCATION', public._ops_scope_region(public._member_region_id(v_session.user_id)))
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  UPDATE live_share_sessions SET is_active = false WHERE id = p_session_id;
  RETURN jsonb_build_object('success', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_update_member_profile(p_member_id uuid, p_full_name text DEFAULT NULL::text, p_phone text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target_role text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT role INTO v_target_role FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF NOT public.has_permission('MEMBER_MODERATE', public._ops_scope_region(public._member_region_id(p_member_id))) THEN
    RAISE EXCEPTION 'Not authorized for this member';
  END IF;
  IF p_full_name IS NULL AND p_phone IS NULL THEN
    RAISE EXCEPTION 'Nothing to update';
  END IF;

  UPDATE public.users
     SET full_name = COALESCE(NULLIF(btrim(p_full_name), ''), full_name),
         phone = COALESCE(NULLIF(btrim(p_phone), ''), phone),
         updated_at = now()
   WHERE id = p_member_id;

  PERFORM public.write_audit(
    'MEMBER_PROFILE_UPDATED',
    'users',
    p_member_id::text,
    jsonb_build_object(
      'full_name', p_full_name,
      'phone', p_phone
    )
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_or_create_grace(p_user_id uuid)
 RETURNS grace_accounts
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.grace_accounts;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  IF auth.uid() <> p_user_id
     AND NOT public.has_permission('MEMBER_MODERATE', public._ops_scope_region(public._member_region_id(p_user_id))) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN
    INSERT INTO public.grace_accounts (user_id) VALUES (p_user_id)
    ON CONFLICT (user_id) DO NOTHING;
    SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  END IF;
  RETURN v_row;
END;
$function$;

CREATE OR REPLACE FUNCTION public.add_admin_note(p_complaint_id uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin       uuid := auth.uid();
  v_complainant uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT complainant_id INTO v_complainant
    FROM public.complaints
   WHERE id = p_complaint_id;

  IF NOT public.has_permission('MEMBER_VIEW_COMPLAINTS', public._ops_scope_region(public._member_region_id(v_complainant))) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  UPDATE complaints
  SET admin_notes = array_append(COALESCE(admin_notes, '{}'), p_note),
      updated_at = NOW()
  WHERE id = p_complaint_id;

  IF v_complainant IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key,
       sender_id, priority, send_push)
    VALUES
      (v_complainant,
       'Admin Note Added',
       'An administrator has added a note to your complaint.',
       'complaint_note',
       jsonb_build_object('entity_type', 'complaint', 'entity_id', p_complaint_id::text, 'action', 'admin_note'),
       '/my-complaints',
       'complaint-note-' || p_complaint_id::text || '-' || now()::text,
       v_admin, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

    INSERT INTO public.member_events (user_id, event_type, payload)
    VALUES (v_complainant, 'complaint_created',
            jsonb_build_object('complaint_id', p_complaint_id::text, 'action', 'admin_note'))
    ON CONFLICT DO NOTHING;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.restore_user(p_user_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status text;
  v_sanction record;
  v_revoked int := 0;
BEGIN
  SELECT account_status INTO v_status
  FROM public.users
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF public._is_active_admin_uid(p_user_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;

  IF v_status IS DISTINCT FROM 'restricted' AND v_status IS DISTINCT FROM 'suspended' THEN
    RAISE EXCEPTION 'Member account is not restricted or suspended';
  END IF;

  IF NOT public.has_permission('MEMBER_MODERATE', public._member_region_id(p_user_id)) THEN
    RAISE EXCEPTION 'Not authorized for this member';
  END IF;

  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  FOR v_sanction IN
    SELECT s.id
    FROM public.sanctions s
    WHERE s.target_user_id = p_user_id
      AND s.is_active
      AND s.action_status = 'active'
  LOOP
    PERFORM public._member_exec_revoke_sanction(
      auth.uid(), v_sanction.id, p_reason
    );
    v_revoked := v_revoked + 1;
  END LOOP;

  PERFORM public._enforce_member_status(p_user_id);

  SELECT account_status INTO v_status
  FROM public.users
  WHERE id = p_user_id;

  RETURN jsonb_build_object(
    'success', true,
    'revoked_sanctions', v_revoked,
    'account_status', v_status
  );
END;
$function$;

DROP FUNCTION IF EXISTS public._has_explicit_grant(uuid,text,uuid);
-- 803 follow-up: the region resolver is 803's too, so the rollback drops it.
DROP FUNCTION IF EXISTS public._account_region_id(uuid);

COMMIT;

-- 803 follow-up: _exec_requires_grant goes back to its pre-803 body, the one
-- that reads only the grant row. The body below is prod's own definition, so
-- the digest assertion at the end is a real check.
DO $gate$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._exec_requires_grant(uuid,text,uuid)');
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '803 rollback abort: _exec_requires_grant is missing';
  END IF;
  IF v_md5 IS DISTINCT FROM '8ff3d10f6ebfbc18ce82d286beeb7a49'
     AND v_md5 IS DISTINCT FROM '2614dd64f44d57311e9d8a66f3e04d26' THEN
    RAISE EXCEPTION '803 rollback abort: _exec_requires_grant md5 % is neither the 803 body nor the pre-803 body', v_md5;
  END IF;
END
$gate$;

CREATE OR REPLACE FUNCTION public._exec_requires_grant(p_actor uuid, p_permission text, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  -- the owner holds every permission
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  -- operational paths reach the execs with a non-admin actor and keep their
  -- own authorization; an inactive admin account is refused outright
  IF NOT public._is_active_admin_uid(p_actor) THEN
    IF EXISTS (
      SELECT 1 FROM public.users u
       WHERE u.id = p_actor AND u.role IN ('admin','owner')
    ) THEN
      RAISE EXCEPTION 'Not authorized: admin account is not active'
        USING ERRCODE = '42501';
    END IF;
    RETURN;
  END IF;
  IF p_permission IS NULL OR NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission' USING ERRCODE = '42501';
  END IF;
  -- the explicit grant is the only source; the default matrix does not count
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = p_actor
       AND g.permission = p_permission
       AND (g.region_id IS NULL
            OR (p_region_id IS NOT NULL
                AND public._region_within(g.region_id, p_region_id)))
  ) THEN
    RAISE EXCEPTION 'Not authorized: % has not been granted to you', p_permission
      USING ERRCODE = '42501';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public._exec_requires_grant(uuid, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._exec_requires_grant(uuid, text, uuid) TO service_role;

DO $post$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._exec_requires_grant(uuid,text,uuid)');
  IF v_md5 IS DISTINCT FROM '2614dd64f44d57311e9d8a66f3e04d26' THEN
    RAISE EXCEPTION '803 rollback postcheck failed: _exec_requires_grant is not back to its pre-803 body (md5 %, expected 2614dd64f44d57311e9d8a66f3e04d26)', v_md5;
  END IF;
  RAISE NOTICE '803 rollback: _exec_requires_grant restored to its pre-803 body';
END
$post$;


-- ── 11. the five exec callers go back to passing whatever they passed before ──
-- Their pre-803 bodies are prod's own, so each postcheck below is a real check.
CREATE OR REPLACE FUNCTION public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status text;
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT account_status INTO v_status FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is already deactivated';
  END IF;

  -- 1. Soft-delete and anonymize user record
  UPDATE public.users SET
    account_status = 'deactivated',
    anonymized_at = now(),
    email = 'deleted-' || p_member_id::text || '@anonymized.invalid',
    full_name = NULL,
    phone = NULL,
    username = NULL,
    avatar_url = NULL,
    id_card_url = NULL,
    profile_photo_url = NULL,
    trade_license_url = NULL,
    driving_license_url = NULL
  WHERE id = p_member_id;

  -- 2. Cascade driver deactivation (if driver profile exists)
  IF EXISTS (SELECT 1 FROM public.drivers WHERE user_id = p_member_id) THEN
    UPDATE public.drivers SET
      is_online = false,
      is_active = false,
      status = 'suspended',
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 3. Cascade merchant deactivation (if merchant profile exists)
  IF EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = p_member_id) THEN
    UPDATE public.merchants SET
      is_open = false,
      status = 'suspended',
      updated_at = now()
    WHERE owner_user_id = p_member_id;
  END IF;

  -- 4. Deactivate all notification tokens for this user
  IF to_regclass('public.notification_tokens') IS NOT NULL THEN
    UPDATE public.notification_tokens SET
      is_active = false,
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 5. Record timeline event & audit log
  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, 'account_deactivated', 'Account deleted',
          jsonb_build_object('reason', p_reason));

  PERFORM public.write_audit(
    'MEMBER_DELETED', 'users', p_member_id::text,
    jsonb_build_object('actor', p_actor::text, 'reason', p_reason));
END;
$function$;

CREATE OR REPLACE FUNCTION public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer DEFAULT 0, p_amount numeric DEFAULT 0, p_evidence_url text DEFAULT NULL::text, p_via_approval boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_role text;
  v_status text;
  v_sanction_id uuid;
  v_event_type text;
  v_title text;
  v_body text;
BEGIN
  IF NOT public._valid_member_sanction_type(p_sanction_type) THEN
    RAISE EXCEPTION 'Invalid sanction type';
  END IF;
  -- 658: the approver must hold the code for this sanction type. /* 658 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE p_sanction_type
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(p_member_id));
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT role, account_status INTO v_role, v_status
  FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is deactivated';
  END IF;
  IF p_sanction_type = 'permanent_ban'
     AND EXISTS (
       SELECT 1 FROM public.sanctions
       WHERE target_user_id = p_member_id
         AND sanction_type = 'permanent_ban'
         AND is_active
         AND action_status = 'active'
     ) THEN
    RAISE EXCEPTION 'Member already has an active permanent ban';
  END IF;

  INSERT INTO public.sanctions
    (target_user_id, target_role, sanction_type, reason, amount, duration_days,
     end_date, evidence_url, approving_admin_id, issued_by)
  VALUES (
    p_member_id, v_role, p_sanction_type, p_reason, p_amount, p_duration_days,
    CASE WHEN p_duration_days > 0
         THEN now() + (p_duration_days || ' days')::interval
         ELSE NULL END,
    p_evidence_url,
    CASE WHEN p_via_approval THEN p_actor ELSE NULL END,
    p_actor
  )
  RETURNING id INTO v_sanction_id;

  PERFORM public._enforce_member_status(p_member_id);

  v_event_type := CASE p_sanction_type
    WHEN 'suspension' THEN 'suspension'
    WHEN 'temporary_ban' THEN 'ban'
    WHEN 'permanent_ban' THEN 'ban'
    ELSE 'moderation_action'
  END;
  v_title := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Account permanently banned'
    WHEN 'temporary_ban' THEN 'Account temporarily banned'
    WHEN 'suspension' THEN 'Account suspended'
    WHEN 'fine' THEN 'Account fined'
    ELSE 'Account restricted'
  END;
  v_body := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Your account has been permanently banned.'
    WHEN 'temporary_ban' THEN 'Your account has been temporarily banned.'
    WHEN 'suspension' THEN 'Your account has been suspended.'
    WHEN 'fine' THEN 'A fine has been applied to your account.'
    ELSE 'Your account has been restricted.'
  END;

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, v_event_type, v_title,
          jsonb_build_object('sanction_id', v_sanction_id::text,
                             'sanction_type', p_sanction_type,
                             'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_ISSUED', 'sanctions', v_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', p_member_id::text,
                       'sanction_type', p_sanction_type, 'reason', p_reason,
                       'via_approval', p_via_approval));

  -- Member-facing notification carries NO admin identity (title is neutral).
  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_member_id, 'Moderation', v_body, 'moderation',
    jsonb_build_object('sanction_id', v_sanction_id::text,
                       'sanction_type', p_sanction_type),
    '/profile',
    'sanction-' || v_sanction_id::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  RETURN v_sanction_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
BEGIN
  SELECT target_user_id INTO v_member_id FROM public.sanctions WHERE id = p_sanction_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sanction not found';
  END IF;
  -- 661: lifting a sanction needs the code imposing it needs. /* 661 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE (SELECT s.sanction_type FROM public.sanctions s WHERE s.id = p_sanction_id)
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(v_member_id));
  IF NOT EXISTS (
    SELECT 1 FROM public.sanctions WHERE id = p_sanction_id AND action_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Sanction is not active';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  UPDATE public.sanctions
    SET action_status = 'revoked', is_active = false, updated_at = now()
    WHERE id = p_sanction_id;

  PERFORM public._enforce_member_status(v_member_id);

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (v_member_id, 'moderation_action', 'Sanction lifted',
          jsonb_build_object('sanction_id', p_sanction_id::text, 'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_REVOKED', 'sanctions', p_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', v_member_id::text,
                       'reason', p_reason));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    v_member_id, 'Moderation', 'Your account status has been restored.', 'moderation',
    jsonb_build_object('sanction_id', p_sanction_id::text),
    '/profile',
    'sanction-revoke-' || p_sanction_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$;

CREATE OR REPLACE FUNCTION public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the approver must hold OFFER_APPROVE (owner passes outright;
  -- a region-less merchant needs an unscoped grant, per 658/655).
  v_region_id := public._merchant_region_id(v_merchant_id);
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_APPROVE', v_region_id);
  UPDATE public.offers SET is_active = true WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_APPROVED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;

CREATE OR REPLACE FUNCTION public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the publisher must hold OFFER_PUBLISH (owner passes outright).
  v_region_id := public._merchant_region_id(v_merchant_id);
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_PUBLISH', v_region_id);
  UPDATE public.offers
     SET is_active = true,
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_PUBLISHED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;

DO $post11$
DECLARE
  v_bad text := '';
  v_md5 text;
  v_sig text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)',
    'public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer, p_amount numeric, p_evidence_url text, p_via_approval boolean)',
    'public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)',
    'public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text)',
    'public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text)'
  ] LOOP
    SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    IF v_md5 IS DISTINCT FROM (CASE v_sig
      WHEN 'public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)' THEN '71e48f14d6ebd1c7444e4167ff4fa48b'
      WHEN 'public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer, p_amount numeric, p_evidence_url text, p_via_approval boolean)' THEN '7c188273bd820c01f0a29a90c6c341d2'
      WHEN 'public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)' THEN '39dc430976de156c191ae5bbd6c8e282'
      WHEN 'public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text)' THEN '16e04883a450744e77f551c13f711d7f'
      WHEN 'public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text)' THEN '6db8fcfa18477aba1b21892be1696c9c'
      END) THEN
      v_bad := v_bad || v_sig || ' md5 ' || coalesce(v_md5,'MISSING') || '; ';
    END IF;
  END LOOP;
  IF v_bad <> '' THEN
    RAISE EXCEPTION '803 rollback abort: %', v_bad;
  END IF;
  RAISE NOTICE '803 rollback: the five exec callers are back on their pre-803 bodies';
END
$post11$;
