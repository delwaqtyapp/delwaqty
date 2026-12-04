-- 682: a new merchant/provider starts unrated (0), never 5.0.
--
-- Live defect (V3-003, and the cleanup list note 1): every new store is
-- auto-provisioned with rating 5.0 -- _provision_business_target writes 5.0
-- into both the merchants INSERT and the service_providers INSERT -- so the
-- SIM TEST SHOP, the three zz-demo shops and ShowMasr all show "5.0 stars"
-- with 0 reviews and 0 orders. The merchants table default is already 0
-- (000_baseline.sql:110); only this function lies.
--
-- Correction on the "two spots in 000_baseline.sql" claim: the baseline
-- function is not the live image any more. handle_new_user (the second
-- baseline spot) was redefined by 475 and creates NO merchants row at all,
-- so it needs no change. The live image of _provision_business_target is
-- migration 438, which still writes 5.0 in both branches -- that is the one
-- function redefined here. (The owner's own driver row, baseline:8719,
-- also carries 5.0; it is the owner's operational identity, not a
-- customer-facing shop rating, and is deliberately left alone.)
--
-- Fix: both INSERTs now write 0.0. Nothing else in the function changes.
--
-- Data correction in the same migration: existing rows whose 5.0 was never
-- earned are corrected to 0 -- a rating with zero reviews is fake by
-- definition, so only rows with total_reviews = 0 (merchants) /
-- rating_count = 0 (service_providers) change. A real 5.0 earned from
-- reviews is untouched. This is the cleanup list's ask ("correct current
-- ratings to 0 where there are no reviews") applied at migration time by
-- the DB keeper; it does not delete anything.
--
-- Preimage guard pins the live 438 body by full md5 under the exact
-- regprocedure signature (method calibrated on 438: md5 of the canonical
-- pg_get_functiondef text, i.e. CREATE OR REPLACE ... $function$ + newline).
-- Any drift aborts the migration before anything changes. Old image:
-- md5 dca21b5c4058f0922a35b426308b2312, length 3365. New image:
-- md5 5134d046cd92cc500cb37adf4641cd59, length 3496.
-- The DB keeper re-verifies the old pin against prod before applying.
--
-- No BEGIN/COMMIT (lint, from 470). Rollback: re-apply the 438 body
-- (supabase/rollback/682_merchant_rating_zero_default_rollback.sql).
-- Note the rollback restores the 5.0 writes but does NOT restore the
-- corrected rows (the UPDATE is one-way by design).

DO $g$
DECLARE
  v_md5 text := (SELECT md5(pg_get_functiondef(p.oid)) FROM pg_proc p
                 JOIN pg_namespace n ON n.oid = p.pronamespace
                 WHERE p.oid = 'public._provision_business_target(uuid,text,text)'::regprocedure);
BEGIN
  IF v_md5 IS DISTINCT FROM 'dca21b5c4058f0922a35b426308b2312' THEN
    RAISE EXCEPTION '682: _provision_business_target drifted (md5 %), aborting', v_md5;
  END IF;
END $g$;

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
        0.0, -- 682: a new provider starts unrated, never 5.0 with zero reviews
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
        0.0 -- 682: a new store starts unrated, never 5.0 with zero reviews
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

-- Correct the fake 5.0 already live (zero reviews = never earned).
UPDATE public.merchants SET rating = 0 WHERE rating = 5.0 AND total_reviews = 0;
UPDATE public.service_providers SET rating = 0 WHERE rating = 5.0 AND rating_count = 0;

-- Postchecks: properties preserved; the behaviour test lives in
-- supabase/tests/682_merchant_rating_zero_default_test.sql (pgTAP, rolled back).
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = 'public._provision_business_target(uuid,text,text)'::regprocedure
       AND p.prosecdef
       AND p.proconfig = ARRAY['search_path=public, pg_temp']
  ) THEN
    RAISE EXCEPTION '682: _provision_business_target properties changed';
  END IF;
END $$;
