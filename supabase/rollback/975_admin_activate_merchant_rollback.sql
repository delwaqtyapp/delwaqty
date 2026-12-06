-- 975_admin_activate_merchant_rollback.sql
-- reverse of supabase/migrations/975_admin_activate_merchant.sql
--
-- SOURCE PIN: sha256 87811bcacb3635b5234102dc73f5d08c80c6e1b7f45a81fdd38bbb519993f2c7, 439 lines, taken when this rollback was written.
--   If the migration file on disk no longer hashes to that value, this rollback
--   was generated against text that no longer exists: stop and regenerate it
--   rather than running it. A rollback written against a body that later changed
--   is a rollback that cannot run, and nothing in the file would say so.
--
-- WHAT THIS UNDOES
--   1. Drops public.admin_activate_merchant(uuid) and its grant.
--   2. Drops public._merchant_creation_status(numeric, numeric).
--   3. Restores decide_work_request and _provision_business_target to the exact
--      bodies production runs today, i.e. the ones that assert 'active' at
--      creation. Both are the lifted originals, byte for byte, pinned below.
--
-- WHAT THIS DOES NOT UNDO
--   Any shop this migration activated keeps status 'active' and keeps the
--   finance region 968's trigger computed for it. Rolling back the code is not
--   rolling back the data: those rows were legitimately live, and demoting them
--   here would take real shops offline as a side effect of a code revert.
--   If they must go back, that is a separate, named data change.
--
-- HASH CONVENTION: the md5s below are md5(prosrc) INCLUDING the newline
--   immediately after the opening dollar tag, which is what Postgres stores.


-- ---------- 1. the RPC ------------------------------------------------------
DROP FUNCTION IF EXISTS public.admin_activate_merchant(uuid);
DROP FUNCTION IF EXISTS public._merchant_creation_status(numeric, numeric);


-- ---------- 2. decide_work_request, restored (prosrc md5 3294cf82f570bfe4d355a6d0618841a6)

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


-- ---------- 3. _provision_business_target, restored (prosrc md5 210b188a035f1ab30553ebdd1b1eebe8)

CREATE OR REPLACE FUNCTION public._provision_business_target(p_user_id uuid, p_category_type text, p_display_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user record;
  v_cat text := lower(btrim(COALESCE(p_category_type, 'restaurant')));
  v_name text;
  v_merchant_id uuid;
  v_sp_id uuid;
  v_sp_cat text;
BEGIN
  -- 438: occupation spellings map onto the canonical category (399
  -- vocabulary). Without this, 'electrician' missed the home-service test,
  -- fell into the merchant branch and violated merchants_type_check
  -- (23514 -> admin app conflict error), or would have duplicated a
  -- provider already stored under the canonical spelling.
  v_cat := CASE v_cat
    WHEN 'electrician' THEN 'electrical'
    WHEN 'plumber' THEN 'plumbing'
    ELSE v_cat
  END;

  SELECT id, full_name, email, phone, avatar_url, profile_photo_url
    INTO v_user
    FROM public.users
   WHERE id = p_user_id;

  v_name := COALESCE(
    NULLIF(btrim(p_display_name), ''),
    NULLIF(btrim(v_user.full_name), ''),
    'Delwaqty ' || initcap(v_cat)
  );

  IF public._is_home_service_category(v_cat) THEN
    -- Canonical service_categories.type spelling (camelCase for multi-word
    -- types such as acMaintenance), so customer-app category matching works.
    IF v_cat IN ('service', 'home_services', 'homeservices') THEN
      v_sp_cat := 'plumbing';
    ELSE
      SELECT type INTO v_sp_cat
        FROM public.service_categories
       WHERE lower(replace(type, '_', '')) = replace(v_cat, '_', '')
       ORDER BY is_active DESC, created_at ASC
       LIMIT 1;
      v_sp_cat := COALESCE(v_sp_cat, v_cat);
    END IF;
    SELECT id INTO v_sp_id
      FROM public.service_providers
     WHERE user_id = p_user_id
       AND lower(replace(category_type, '_', '')) = lower(replace(v_sp_cat, '_', ''))
     LIMIT 1;

    -- No fallback to the user's first service row: a second category must get
    -- its own service_providers row, never share the first one.

    IF v_sp_id IS NULL THEN
      INSERT INTO public.service_providers (
        user_id, name, category_type, description, profile_image_url,
        rating, rating_count, is_verified, is_available, hourly_rate
      )
      VALUES (
        p_user_id,
        v_name,
        v_sp_cat,
        '',
        COALESCE(v_user.profile_photo_url, v_user.avatar_url),
        5.0,
        0,
        true,
        true,
        NULL -- use live category defaults, preserve provider override semantics (397)
      )
      RETURNING id INTO v_sp_id;
    END IF;
  ELSE
    SELECT id INTO v_merchant_id
      FROM public.merchants
     WHERE owner_user_id = p_user_id AND lower(type) = v_cat
     ORDER BY created_at ASC
     LIMIT 1;

    IF v_merchant_id IS NULL THEN
      INSERT INTO public.merchants (
        owner_user_id, name, email, phone, type, status, is_open,
        delivery_fee, min_order, delivery_time_min, rating
      )
      VALUES (
        p_user_id,
        v_name,
        COALESCE(v_user.email, ''),
        v_user.phone,
        v_cat,
        'active',
        true,
        15,
        0,
        30,
        5.0
      )
      RETURNING id INTO v_merchant_id;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'merchant_id', v_merchant_id,
    'service_provider_id', v_sp_id
  );
END;
$function$;


-- ---------- Postcheck after the reverse (read-only) -------------------------
--   SELECT p.proname, md5(p.prosrc) FROM pg_proc p
--    WHERE p.oid IN (to_regprocedure('public.decide_work_request(uuid,text,text)'),
--                    to_regprocedure('public._provision_business_target(uuid,text,text)'))
--    ORDER BY 1;
--   -- expect 3294cf82f570bfe4d355a6d0618841a6 and 210b188a035f1ab30553ebdd1b1eebe8
--   SELECT to_regprocedure('public.admin_activate_merchant(uuid)') IS NULL;  -- expect t
