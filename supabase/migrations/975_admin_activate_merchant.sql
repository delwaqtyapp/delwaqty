-- 975_admin_activate_merchant.sql
-- forward
--
-- WHAT THIS DOES
--   Adds public.admin_activate_merchant(uuid): the one admin action that takes a
--   shop live, and the only supported way to reach status 'active' after 968.
--   It also stops the two creation paths that assert 'active' from asserting it,
--   because after 968 that assertion is refused whenever the shop has no pin.
--
-- THE HOLE, AND WHERE IT IS CLOSED
--   968 installs trg_merchants_require_coordinates: no row may be 'active'
--   without both latitude and longitude, and the finance region is computed from
--   them at the moment the shop goes live. Two creation paths on master insert
--   'active' with no coordinates at all - decide_work_request's merchant branch
--   and _provision_business_target's merchant branch - so once 968 is applied
--   they fail at the trigger with a check_violation the admin app cannot
--   interpret. Before 968 they succeeded, and that is exactly how production
--   came to hold an active shop with no pin.
--
-- PARTIAL COVERAGE, SAID PLAINLY
--   resolve_my_merchant still creates whatever it creates today. It is not
--   touched here: its live body on production matches no branch in this
--   repository, so rewriting it would mean rewriting a function nobody can read.
--   Part 1 therefore closes the hole at the trigger rather than at every writer.
--   If resolve_my_merchant inserts an active shop with no pin, 968's trigger is
--   what refuses it, today, without this migration having to know what that
--   function does.
--
-- WHY THE STATUS IS COMPUTED AT CREATION AND NOT ALWAYS 'pending'
--   An approval that already knows the answer should not ask again. A creation
--   path that holds the shop's coordinates can create it live; one that does not
--   leaves it pending for an admin to activate. Today neither path knows a pin -
--   work_requests has no coordinate columns at all - so both compute 'pending',
--   and the day one of them learns the address the same line starts producing
--   'active' with no second migration and no new decision to make.
--
-- THE PINS
--   Both rewritten bodies are pinned to md5(prosrc) as measured on production on
--   2026-12-06, and the text below is those bodies with exactly one line changed.
--   A PIN IS ONLY AS GOOD AS THE BODY YOU COMPARED IT AGAINST: lift the last
--   definition in chain order across every migration, not the last match inside
--   the file you expect it in.
--   HASH CONVENTION: every md5 here is md5(prosrc) INCLUDING the newline
--   immediately after the opening dollar tag, which is what Postgres stores.
--   Excluding that newline shifts every hash and makes the pins fail against
--   bodies that are byte-identical in the database.
--   The two ways this kind of check lies, for whoever generates the next one: a
--   pin that compares the wrong thing passes for the wrong reason, and a pin
--   check that fails for the wrong reason trains the next person to bypass it.
--
-- REQUIRES 968
--   The preflight refuses to run unless 968 is applied: a missing
--   trg_merchants_require_coordinates or merchants.finance_region_id is a named
--   error, not a half-working activation path. Merge order is 968 first.
--
-- STATUS: NEVER EXECUTED.
--   Written, not run. Neither this file nor its pgTAP test has touched a
--   database. Treat every claim in this header as unverified text until a run is
--   green, and keep saying so in the PR body until then.
--
-- NUMBER
--   975. 968 is the finance region; 971 is #947's skipped-migration ACLs; 972,
--   973 and 974 are claimed by the money chain (#921), the insurance
--   policy-drop and #890. Claimed by asking the number guard, not by reading a
--   sentence: this file was written as 972 and renumbered when the guard said
--   the slot was gone. Next free after this: 976.


-- ---------- Preflight: 968 must be here, and the bodies must be these --------
DO $$
DECLARE
  v_got text;
  v_bad text[] := '{}';
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_merchants_require_coordinates' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '975_requires_968: trg_merchants_require_coordinates is absent; apply 968 first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'finance_region_id') THEN
    RAISE EXCEPTION '975_requires_968: public.merchants.finance_region_id is absent; apply 968 first';
  END IF;

  FOREACH v_got IN ARRAY ARRAY['public.decide_work_request(uuid,text,text)',
                               'public._provision_business_target(uuid,text,text)'] LOOP
    IF to_regprocedure(v_got) IS NULL THEN
      v_bad := v_bad || (v_got || ' (absent)');
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '975_preflight_absent: %', array_to_string(v_bad, ', ');
  END IF;

  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.decide_work_request(uuid,text,text)');
  IF v_got IS DISTINCT FROM '3294cf82f570bfe4d355a6d0618841a6' THEN
    RAISE EXCEPTION '975_preflight_drift: decide_work_request has prosrc md5 % but this migration was written against 3294cf82f570bfe4d355a6d0618841a6', coalesce(v_got, '(absent)');
  END IF;

  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._provision_business_target(uuid,text,text)');
  IF v_got IS DISTINCT FROM '210b188a035f1ab30553ebdd1b1eebe8' THEN
    RAISE EXCEPTION '975_preflight_drift: _provision_business_target has prosrc md5 % but this migration was written against 210b188a035f1ab30553ebdd1b1eebe8', coalesce(v_got, '(absent)');
  END IF;
END $$;


-- ---------- Part 1: the creation rule, in one place -------------------------
-- One expression, used by both creation paths and by the test, so the rule
-- cannot drift between them. No SECURITY DEFINER: it answers a question about
-- its own arguments and touches nothing.
CREATE OR REPLACE FUNCTION public._merchant_creation_status(p_latitude numeric, p_longitude numeric)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $function$
  SELECT CASE
           WHEN p_latitude IS NOT NULL AND p_longitude IS NOT NULL THEN 'active'
           ELSE 'pending'
         END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_creation_status(numeric, numeric) FROM PUBLIC, anon, authenticated;


-- ---------- Part 2: decide_work_request ------------------------------------
-- Lifted verbatim from the body production runs, one line changed: the merchant
-- INSERT no longer asserts 'active'. Everything else, including the comment
-- about the direct insert, is byte-identical. New prosrc md5: d85af56c39b8d7ae71d3505414bd8a86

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
                r.service, public._merchant_creation_status(NULL, NULL), true, 15, 0, 30, 5.0);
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

-- ---------- Part 3: _provision_business_target ------------------------------
-- Lifted verbatim, one line changed for the same reason. New prosrc md5: 45726f984338428e6278506b90659f03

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
        public._merchant_creation_status(NULL, NULL),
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

-- ---------- Part 4: the only supported way to go live -----------------------
-- The trigger computes the finance region; this function only decides that the
-- shop may be live. Keeping that computation in the one trigger is what stops
-- the RPC and the creation paths from disagreeing about it later.
CREATE OR REPLACE FUNCTION public.admin_activate_merchant(p_merchant_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  m public.merchants%ROWTYPE;
  v_prev   text;
  v_region uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Not authorized'; END IF;

  SELECT * INTO m FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'merchant_not_found');
  END IF;

  IF m.status = 'active' THEN
    -- Idempotent on purpose: a second activation is not an error, and it must
    -- not disturb a finance region an admin has set by hand since.
    RETURN jsonb_build_object('ok', true, 'merchant_id', m.id, 'status', 'active',
                              'changed', false, 'finance_region_id', m.finance_region_id);
  END IF;

  IF m.latitude IS NULL OR m.longitude IS NULL THEN
    RAISE EXCEPTION 'merchant_coordinates_required: merchant % has no delivery pin, and a shop cannot go live without one', m.id
      USING ERRCODE = 'check_violation',
            HINT = 'Set the shop''s latitude and longitude first; the pin is what decides its finance region.';
  END IF;

  -- The same two branches the trigger takes, asked here first so an admin gets a
  -- named refusal instead of a raw check_violation from the trigger.
  v_region := public._point_region_id(m.latitude, m.longitude);
  IF v_region IS NULL THEN
    SELECT r.id INTO v_region FROM public.regions r
     WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
    IF v_region IS NULL THEN
      RAISE EXCEPTION 'merchant_no_country_region: merchant % at (%,%) resolves to no region and there is no country region to fall back to', m.id, m.latitude, m.longitude
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  IF NOT public._admin_scope_allows(v_region) THEN
    RAISE EXCEPTION 'outside_region_scope: merchant % is in a region this admin does not cover', m.id
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_prev := m.status;
  UPDATE public.merchants
     SET status = 'active', updated_at = now()
   WHERE id = m.id;

  SELECT * INTO m FROM public.merchants WHERE id = m.id;
  PERFORM public.write_audit('MERCHANT_ACTIVATED', 'merchants', m.id::text,
    jsonb_build_object('previous_status', v_prev,
                       'finance_region_id', m.finance_region_id,
                       'latitude', m.latitude, 'longitude', m.longitude));

  RETURN jsonb_build_object('ok', true, 'merchant_id', m.id, 'status', m.status,
                            'changed', true, 'finance_region_id', m.finance_region_id);
END
$function$;
REVOKE ALL ON FUNCTION public.admin_activate_merchant(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_activate_merchant(uuid) TO authenticated;


-- ---------- Postcheck (read-only, run by hand) ------------------------------
-- 1. The bodies this file installed:
--      SELECT p.proname, md5(p.prosrc) FROM pg_proc p
--       WHERE p.oid IN (to_regprocedure('public.decide_work_request(uuid,text,text)'),
--                       to_regprocedure('public._provision_business_target(uuid,text,text)'))
--       ORDER BY 1;
--      -- expect d85af56c39b8d7ae71d3505414bd8a86 and 45726f984338428e6278506b90659f03
-- 2. No active shop without a finance region:
--      SELECT count(*) FROM public.merchants WHERE status='active' AND finance_region_id IS NULL;  -- expect 0
-- 3. No active shop without a pin:
--      SELECT id, name, status FROM public.merchants
--       WHERE status='active' AND (latitude IS NULL OR longitude IS NULL);  -- expect 0 rows
