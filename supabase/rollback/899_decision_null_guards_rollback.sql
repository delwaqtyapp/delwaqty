-- 899 rollback: put the four decision RPCs back to their pre-899 bodies.
--
-- 899 added one predicate to each of four functions - `IF p_decision IS NULL THEN
-- RETURN ... INVALID_DECISION` - so that a NULL decision is refused instead of
-- falling through to the branch that acts. Nothing else in those bodies changed,
-- and 899 creates no function, trigger, table or cron job of its own.
--
-- Reverting therefore means restoring four bodies verbatim from the migration that
-- last wrote each one, which is what this file carries: not a reconstruction, so the
-- digest assertions are real checks rather than a restatement.
--
-- Each block is a guard and its replacement in one unit. If the function is missing,
-- or holds a body that is neither the 899 body nor the pre-899 body, the block
-- raises and no DDL runs: a separate CREATE OR REPLACE after a raising guard is not
-- a guard at all, because psql carries on and the replacement lands anyway.
--
-- The guard compares three things, not one: the body digest, prosecdef and
-- proconfig. A body hash says nothing about the execution boundary, and the
-- replacement carries SECURITY DEFINER and search_path with it - so a later change
-- to either, made without touching the body, would pass a body-only guard and then
-- be silently overwritten. A function-level setting such as lock_timeout shows up in
-- proconfig the same way, so it is covered by the same comparison. The function is
-- also resolved by exact signature rather than by argument count, because a count
-- matches every overload of that width and would let a same-shaped overload stand in
-- for the one 899 replaced.
--
-- Re-runnable: a second run finds the pre-899 body, which is where it wants to be,
-- and does nothing. No BEGIN/COMMIT (migration_txn_lint).

-- ─── decide_id_verification (pre-899 body from 872 (id-card approval grants the badge)) ───
DO $gate_decide_id_verification$
DECLARE
  v_body text := $body_decide_id_verification$
CREATE OR REPLACE FUNCTION public.decide_id_verification(p_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v public.customer_id_verifications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF p_decision = 'reject' AND btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;
  SELECT * INTO v FROM public.customer_id_verifications WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Verification not found'; END IF;
  -- Decisions are owner-only for now, mirroring decide_work_request.
  IF NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF v.status <> 'pending' THEN RAISE EXCEPTION 'Verification already decided'; END IF;

  IF p_decision = 'reject' THEN
    UPDATE public.customer_id_verifications
       SET status = 'rejected', rejection_reason = btrim(p_reason),
           decided_by = auth.uid(), decided_at = now(), updated_at = now()
     WHERE id = v.id;
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
    VALUES (v.user_id, 'تعذر توثيق حسابك', btrim(p_reason), 'account',
            jsonb_build_object('verification_id', v.id, 'status', 'rejected'),
            '/profile', 'id-verification-decided-' || v.id::text, 'customer', true);
    PERFORM public.write_audit('ID_VERIFICATION_REJECTED', 'customer_id_verifications', v.id::text,
      jsonb_build_object('reason', btrim(p_reason)));
    RETURN;
  END IF;

  UPDATE public.customer_id_verifications
     SET status = 'verified', decided_by = auth.uid(), decided_at = now(), updated_at = now()
   WHERE id = v.id;
  -- 872: an approved ID card is what verifies a customer's account. The badge is
  -- written by set_verified_badge, so it keeps one gate, one writer and one audit
  -- row (VERIFIED_BADGE_GRANTED next to this decision's ID_VERIFICATION_VERIFIED).
  -- Customers only: a merchant, provider or captain who reaches this flow keeps
  -- today's behaviour, because their badge is gated by their operating review
  -- (users.verification_status), not by an ID photo. If set_verified_badge raises,
  -- the whole decision rolls back: no verified row without a badge.
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = v.user_id AND u.role = 'customer') THEN
    -- this decision already sends its own notification; suppress the generic one
    PERFORM set_config('app.suppress_badge_notification', 'on', true);
    PERFORM public.set_verified_badge(v.user_id, true, 'ID verification ' || v.id::text);
    PERFORM set_config('app.suppress_badge_notification', '', true);
  END IF;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v.user_id, 'حسابك اتوثق', 'بطاقتك اتقبلت وحسابك بقى موثق.', 'account',
          jsonb_build_object('verification_id', v.id, 'status', 'verified'),
          '/profile', 'id-verification-decided-' || v.id::text, 'customer', true);
  PERFORM public.write_audit('ID_VERIFICATION_VERIFIED', 'customer_id_verifications', v.id::text,
    jsonb_build_object('user', v.user_id::text));
END;
$function$;
$body_decide_id_verification$;
  v_md5 text;
  v_bodies integer;
  v_definer boolean;
  v_config text;
BEGIN
  -- to_regprocedure, not pronargs: an argument count matches every overload of that
  -- width, so a same-shaped overload would satisfy this guard while the function
  -- 899 replaced is missing. The signature is the identity.
  SELECT count(*) INTO v_bodies
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_id_verification(uuid,text,text)');
  IF v_bodies = 0 THEN
    RAISE EXCEPTION 'public.decide_id_verification(uuid,text,text) is not in public, so there is no body to put back. A same-named overload with a different signature is not the function 899 replaced';
  END IF;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_id_verification(uuid,text,text)');
  IF v_md5 = '1479fa3e391a406d7de3ae1a82f6ceee' THEN
    RAISE NOTICE 'decide_id_verification: already the pre-899 body, nothing to do';
    RETURN;
  END IF;
  IF v_md5 <> '82f36e110a96e3e361c5884b687cbbed' THEN
    RAISE EXCEPTION 'decide_id_verification: prosrc md5 % is neither the 899 body (%) nor the pre-899 body (%), so this rollback refuses to guess', v_md5, '82f36e110a96e3e361c5884b687cbbed', '1479fa3e391a406d7de3ae1a82f6ceee';
  END IF;
  -- The body hash does not describe the execution boundary. If a later migration
  -- changed SECURITY DEFINER or search_path - or set a function-level setting such as
  -- lock_timeout - without touching the body, the hash still matches, and the
  -- replacement below would put the old boundary back and report success. That is a
  -- silent privilege change on a rollback, so this refuses instead.
  IF NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_id_verification: the live definition is prosecdef=%, proconfig=%, and this rollback restores SECURITY DEFINER with search_path=public, pg_temp. The body is the one 899 wrote, so a later change moved the execution boundary; restoring the body would silently undo it. Put the attributes back first, or roll back by hand with that change in view', v_definer, coalesce(v_config, '<none>');
  END IF;
  EXECUTE v_body;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_id_verification(uuid,text,text)');
  IF v_md5 <> '1479fa3e391a406d7de3ae1a82f6ceee' OR NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_id_verification: after this block the body is md5 %, prosecdef=%, proconfig=%, and the pre-899 state is md5 1479fa3e391a406d7de3ae1a82f6ceee, SECURITY DEFINER with search_path=public, pg_temp', v_md5, v_definer, coalesce(v_config, '<none>');
  END IF;
  RAISE NOTICE 'decide_id_verification: restored the pre-899 body';
END
$gate_decide_id_verification$;

-- ─── decide_work_request (pre-899 body from 525 (area admin)) ───
DO $gate_decide_work_request$
DECLARE
  v_body text := $body_decide_work_request$
CREATE OR REPLACE FUNCTION public.decide_work_request(p_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.work_requests%ROWTYPE;
  u public.users%ROWTYPE;
  v_role text;
  v_prov jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF p_decision = 'reject' AND btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;
  SELECT * INTO r FROM public.work_requests WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Request not found'; END IF;
  -- Decisions are owner-only for now (no regional MEMBER_MODERATE promotion).
  -- Widening later is one line here; list_work_requests keeps the wider scope.
  IF NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF r.status <> 'pending' THEN RAISE EXCEPTION 'Request already decided'; END IF;

  IF p_decision = 'reject' THEN
    UPDATE public.work_requests
       SET status = 'rejected', rejection_reason = btrim(p_reason),
           decided_by = auth.uid(), decided_at = now(), updated_at = now()
     WHERE id = r.id;
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
    VALUES (r.user_id, 'تعذر قبول طلبك', btrim(p_reason), 'account',
            jsonb_build_object('work_request_id', r.id, 'status', 'rejected'),
            '/profile', 'work-request-decided-' || r.id, 'customer', true);
    PERFORM public.write_audit('WORK_REQUEST_REJECTED', 'work_requests', r.id::text,
      jsonb_build_object('account_type', r.account_type, 'reason', p_reason));
    RETURN;
  END IF;

  SELECT * INTO u FROM public.users WHERE id = r.user_id FOR UPDATE;
  IF NOT FOUND OR u.account_status <> 'active' OR u.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'Member is not active';
  END IF;
  IF u.role <> 'customer' THEN RAISE EXCEPTION 'Member is no longer a customer'; END IF;
  v_role := r.account_type;

  IF v_role = 'area_admin' THEN
    -- Area admin is a profile, not a database admin: users.role stays 'customer'.
    IF r.region_id IS NULL
       OR NOT EXISTS (SELECT 1 FROM public.regions g WHERE g.id = r.region_id AND g.is_active) THEN
      RAISE EXCEPTION 'REGION_REQUIRED';
    END IF;
    INSERT INTO public.area_admin_profiles(user_id, region_id, background_check_status, required_from)
    SELECT r.user_id, r.region_id,
           CASE WHEN t.background_check_required_from IS NOT NULL
                 AND t.background_check_required_from <= current_date THEN 'required' ELSE 'not_required' END,
           t.background_check_required_from
      FROM (SELECT 1) x
      LEFT JOIN public.area_admin_terms t ON t.active
    ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id, is_active = true, updated_at = now();
  ELSE
    UPDATE public.users
       SET role = v_role, user_type = v_role, verification_status = 'approved',
           id_card_url = coalesce(r.id_card_path, id_card_url),
           driving_license_url = coalesce(r.driving_license_path, driving_license_url),
           trade_license_url = coalesce(r.trade_license_path, trade_license_url),
           updated_at = now()
     WHERE id = r.user_id;

    IF v_role = 'driver' THEN
      IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE user_id = r.user_id) THEN
        INSERT INTO public.drivers(user_id, full_name, phone, vehicle_type, is_verified,
                                   verification_status, is_active, status)
        VALUES (r.user_id, r.display_name, coalesce(r.contact_phone, u.phone), r.service, true,
                'verified', true, 'offline');
      END IF;
    ELSIF v_role = 'merchant' THEN
      -- Direct insert on purpose: merchants must never go through the category
      -- router of _provision_business_target (names like 'other' route to providers).
      IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = r.user_id) THEN
        INSERT INTO public.merchants(owner_user_id, name, email, phone, type, status, is_open,
                                     delivery_fee, min_order, delivery_time_min, rating)
        VALUES (r.user_id, r.display_name, coalesce(u.email, ''), coalesce(r.contact_phone, u.phone),
                r.service, 'active', true, 15, 0, 30, 5.0);
      END IF;
      IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = r.user_id) THEN
        RAISE EXCEPTION 'Provisioning failed';
      END IF;
    ELSE
      -- providers use the same provisioning as the admin approval path: canonical
      -- category spelling (service_categories.type), rating 5.0, available.
      v_prov := public._provision_business_target(r.user_id, r.service, r.display_name);
      IF v_prov->>'service_provider_id' IS NULL THEN
        RAISE EXCEPTION 'Provisioning failed';
      END IF;
    END IF;
  END IF;

  UPDATE public.work_requests
     SET status = 'approved', decided_by = auth.uid(), decided_at = now(), updated_at = now()
   WHERE id = r.id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (r.user_id, 'تم قبول طلبك', CASE WHEN v_role = 'area_admin' THEN 'مبروك! اتقبل طلبك كمدير منطقة. هنتواصل معاك بالخطوات الجاية.' ELSE 'مبروك! اتقبل طلبك. حمّل التطبيق المناسب وسجّل دخولك بنفس الحساب.' END,
          'account', jsonb_build_object('work_request_id', r.id, 'status', 'approved', 'account_type', v_role),
          '/profile/app-invitations', 'work-request-decided-' || r.id, 'customer', true);
  PERFORM public.write_audit('WORK_REQUEST_APPROVED', 'work_requests', r.id::text,
    jsonb_build_object('account_type', v_role, 'service', r.service));
END
$function$;
$body_decide_work_request$;
  v_md5 text;
  v_bodies integer;
  v_definer boolean;
  v_config text;
BEGIN
  -- to_regprocedure, not pronargs: an argument count matches every overload of that
  -- width, so a same-shaped overload would satisfy this guard while the function
  -- 899 replaced is missing. The signature is the identity.
  SELECT count(*) INTO v_bodies
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_work_request(uuid,text,text)');
  IF v_bodies = 0 THEN
    RAISE EXCEPTION 'public.decide_work_request(uuid,text,text) is not in public, so there is no body to put back. A same-named overload with a different signature is not the function 899 replaced';
  END IF;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_work_request(uuid,text,text)');
  IF v_md5 = '3294cf82f570bfe4d355a6d0618841a6' THEN
    RAISE NOTICE 'decide_work_request: already the pre-899 body, nothing to do';
    RETURN;
  END IF;
  IF v_md5 <> 'f9892472e3629370e27f60706819a120' THEN
    RAISE EXCEPTION 'decide_work_request: prosrc md5 % is neither the 899 body (%) nor the pre-899 body (%), so this rollback refuses to guess', v_md5, 'f9892472e3629370e27f60706819a120', '3294cf82f570bfe4d355a6d0618841a6';
  END IF;
  -- The body hash does not describe the execution boundary. If a later migration
  -- changed SECURITY DEFINER or search_path - or set a function-level setting such as
  -- lock_timeout - without touching the body, the hash still matches, and the
  -- replacement below would put the old boundary back and report success. That is a
  -- silent privilege change on a rollback, so this refuses instead.
  IF NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_work_request: the live definition is prosecdef=%, proconfig=%, and this rollback restores SECURITY DEFINER with search_path=public, pg_temp. The body is the one 899 wrote, so a later change moved the execution boundary; restoring the body would silently undo it. Put the attributes back first, or roll back by hand with that change in view', v_definer, coalesce(v_config, '<none>');
  END IF;
  EXECUTE v_body;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_work_request(uuid,text,text)');
  IF v_md5 <> '3294cf82f570bfe4d355a6d0618841a6' OR NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_work_request: after this block the body is md5 %, prosecdef=%, proconfig=%, and the pre-899 state is md5 3294cf82f570bfe4d355a6d0618841a6, SECURITY DEFINER with search_path=public, pg_temp', v_md5, v_definer, coalesce(v_config, '<none>');
  END IF;
  RAISE NOTICE 'decide_work_request: restored the pre-899 body';
END
$gate_decide_work_request$;

-- ─── owner_decide_settlement_request (pre-899 body from 749 (settlement fix)) ───
DO $gate_owner_decide_settlement_request$
DECLARE
  v_body text := $body_owner_decide_settlement_request$
CREATE OR REPLACE FUNCTION public.owner_decide_settlement_request(p_request_id uuid, p_decision text, p_reason text DEFAULT NULL, p_transfer_window text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.settlement_requests%ROWTYPE; v_user uuid; v_wid uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the requesting
  -- account (the account the money leaves).
  IF public._749_settlement_request_region(p_request_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the requesting account''s region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_settlement_request_region(p_request_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_decision NOT IN ('approved', 'postponed') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION'); END IF;
  SELECT * INTO r FROM public.settlement_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF p_decision = 'postponed' AND char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF p_decision = 'approved' AND char_length(btrim(COALESCE(p_transfer_window, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TRANSFER_WINDOW_REQUIRED');
  END IF;
  IF r.requester_type = 'driver' THEN
    SELECT user_id INTO v_user FROM public.drivers WHERE id = r.requester_id;
  ELSE
    SELECT owner_user_id INTO v_user FROM public.merchants WHERE id = r.requester_id;
  END IF;
  -- 749 review fix (security): no self-approval. A country admin who also owns
  -- the requesting account holds FINANCIAL_SETTLEMENT_APPROVE for his own
  -- region, so without this line he approves his own settlement request and the
  -- region-scoped grant above is satisfied by the same person on both sides.
  IF v_user IS NOT NULL AND v_user = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'detail', 'self_approval_blocked');
  END IF;
  IF p_decision = 'approved' THEN
    UPDATE public.settlement_requests SET status = 'approved', decided_by = auth.uid(), decided_at = now(),
      promised_transfer_window = left(btrim(p_transfer_window), 120) WHERE id = p_request_id;
    -- Payout leg (ASSUMPTION A4): a row in the corresponding
    -- *_insurance_withdrawals table, 'pending' until the money is sent;
    -- the transfer goes to payout_account_number.
    IF r.requester_type = 'driver' THEN
      INSERT INTO public.driver_insurance_withdrawals (driver_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('driver', r.requester_id, public._driver_region(r.requester_id));
    ELSE
      INSERT INTO public.merchant_insurance_withdrawals (merchant_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('merchant', r.requester_id, public._merchant_region(r.requester_id));
    END IF;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تمت الموافقة على طلب التسوية',
            'هنحوّل لك فلوس التأمين خلال ' || btrim(p_transfer_window) || '. قدامك ' || v_grace::text || ' ساعة تشحن تاني بعد التحويل وإلا الحساب هيبقى أوفلاين.',
            'settlement_approved', jsonb_build_object('request_id', p_request_id, 'withdrawal_id', v_wid, 'transfer_window', p_transfer_window), 'high', true);
    RETURN jsonb_build_object('ok', true, 'withdrawal_id', v_wid);
  ELSE
    UPDATE public.settlement_requests SET status = 'postponed', decided_by = auth.uid(), decided_at = now(),
      postponement_reason = left(btrim(p_reason), 300) WHERE id = p_request_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم تأجيل طلب التسوية', 'تم تأجيل طلب التسوية: ' || left(btrim(p_reason), 300),
            'settlement_postponed', jsonb_build_object('request_id', p_request_id), 'normal', true);
    RETURN jsonb_build_object('ok', true);
  END IF;
END;
$function$;
$body_owner_decide_settlement_request$;
  v_md5 text;
  v_bodies integer;
  v_definer boolean;
  v_config text;
BEGIN
  -- to_regprocedure, not pronargs: an argument count matches every overload of that
  -- width, so a same-shaped overload would satisfy this guard while the function
  -- 899 replaced is missing. The signature is the identity.
  SELECT count(*) INTO v_bodies
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.owner_decide_settlement_request(uuid,text,text,text)');
  IF v_bodies = 0 THEN
    RAISE EXCEPTION 'public.owner_decide_settlement_request(uuid,text,text,text) is not in public, so there is no body to put back. A same-named overload with a different signature is not the function 899 replaced';
  END IF;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.owner_decide_settlement_request(uuid,text,text,text)');
  IF v_md5 = '049a0cfe2d91df80ef2b393b727918dd' THEN
    RAISE NOTICE 'owner_decide_settlement_request: already the pre-899 body, nothing to do';
    RETURN;
  END IF;
  IF v_md5 <> 'adfe5d938d03e8f149c41fe3737f7fd6' THEN
    RAISE EXCEPTION 'owner_decide_settlement_request: prosrc md5 % is neither the 899 body (%) nor the pre-899 body (%), so this rollback refuses to guess', v_md5, 'adfe5d938d03e8f149c41fe3737f7fd6', '049a0cfe2d91df80ef2b393b727918dd';
  END IF;
  -- The body hash does not describe the execution boundary. If a later migration
  -- changed SECURITY DEFINER or search_path - or set a function-level setting such as
  -- lock_timeout - without touching the body, the hash still matches, and the
  -- replacement below would put the old boundary back and report success. That is a
  -- silent privilege change on a rollback, so this refuses instead.
  IF NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'owner_decide_settlement_request: the live definition is prosecdef=%, proconfig=%, and this rollback restores SECURITY DEFINER with search_path=public, pg_temp. The body is the one 899 wrote, so a later change moved the execution boundary; restoring the body would silently undo it. Put the attributes back first, or roll back by hand with that change in view', v_definer, coalesce(v_config, '<none>');
  END IF;
  EXECUTE v_body;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.owner_decide_settlement_request(uuid,text,text,text)');
  IF v_md5 <> '049a0cfe2d91df80ef2b393b727918dd' OR NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'owner_decide_settlement_request: after this block the body is md5 %, prosecdef=%, proconfig=%, and the pre-899 state is md5 049a0cfe2d91df80ef2b393b727918dd, SECURITY DEFINER with search_path=public, pg_temp', v_md5, v_definer, coalesce(v_config, '<none>');
  END IF;
  RAISE NOTICE 'owner_decide_settlement_request: restored the pre-899 body';
END
$gate_owner_decide_settlement_request$;

-- ─── decide_user_verification (pre-899 body from 803 (exec grants and write gates)) ───
DO $gate_decide_user_verification$
DECLARE
  v_body text := $body_decide_user_verification$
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
BEGIN
  -- 803: the owner is not an admin_management row, so admit him explicitly.
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'Invalid decision';
  END IF;
  IF p_decision = 'reject'
     AND btrim(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;

  -- 803: verification decides payout eligibility, so only an explicit grant
  -- counts; the default MEMBER_MODERATE matrix does not. The region comes from
  -- the one resolver, so a member with no region on file is country scope
  -- instead of being refused for having no region.
  IF NOT (public._is_owner_uid(auth.uid())
          OR public._has_explicit_grant(auth.uid(), 'MEMBER_MODERATE',
               public._account_region_id(p_user_id))) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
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
$body_decide_user_verification$;
  v_md5 text;
  v_bodies integer;
  v_definer boolean;
  v_config text;
BEGIN
  -- to_regprocedure, not pronargs: an argument count matches every overload of that
  -- width, so a same-shaped overload would satisfy this guard while the function
  -- 899 replaced is missing. The signature is the identity.
  SELECT count(*) INTO v_bodies
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_user_verification(uuid,text,text)');
  IF v_bodies = 0 THEN
    RAISE EXCEPTION 'public.decide_user_verification(uuid,text,text) is not in public, so there is no body to put back. A same-named overload with a different signature is not the function 899 replaced';
  END IF;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_user_verification(uuid,text,text)');
  IF v_md5 = '7066e4c2648c785fc2084cb7c124c83c' THEN
    RAISE NOTICE 'decide_user_verification: already the pre-899 body, nothing to do';
    RETURN;
  END IF;
  IF v_md5 <> '4a1d3f7dd857f93161ce6d4853e067c8' THEN
    RAISE EXCEPTION 'decide_user_verification: prosrc md5 % is neither the 899 body (%) nor the pre-899 body (%), so this rollback refuses to guess', v_md5, '4a1d3f7dd857f93161ce6d4853e067c8', '7066e4c2648c785fc2084cb7c124c83c';
  END IF;
  -- The body hash does not describe the execution boundary. If a later migration
  -- changed SECURITY DEFINER or search_path - or set a function-level setting such as
  -- lock_timeout - without touching the body, the hash still matches, and the
  -- replacement below would put the old boundary back and report success. That is a
  -- silent privilege change on a rollback, so this refuses instead.
  IF NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_user_verification: the live definition is prosecdef=%, proconfig=%, and this rollback restores SECURITY DEFINER with search_path=public, pg_temp. The body is the one 899 wrote, so a later change moved the execution boundary; restoring the body would silently undo it. Put the attributes back first, or roll back by hand with that change in view', v_definer, coalesce(v_config, '<none>');
  END IF;
  EXECUTE v_body;
  SELECT md5(p.prosrc), p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_md5, v_definer, v_config
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_user_verification(uuid,text,text)');
  IF v_md5 <> '7066e4c2648c785fc2084cb7c124c83c' OR NOT v_definer OR v_config IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION 'decide_user_verification: after this block the body is md5 %, prosecdef=%, proconfig=%, and the pre-899 state is md5 7066e4c2648c785fc2084cb7c124c83c, SECURITY DEFINER with search_path=public, pg_temp', v_md5, v_definer, coalesce(v_config, '<none>');
  END IF;
  RAISE NOTICE 'decide_user_verification: restored the pre-899 body';
END
$gate_decide_user_verification$;
