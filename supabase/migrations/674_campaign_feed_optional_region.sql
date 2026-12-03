-- 674: get_active_campaigns takes an optional p_region_id; NULL keeps today's
--      behavior (the caller's saved region preference decides).
--
-- Why: the customer home work (search panel, #497) needs the campaign feed for
-- a region the member is browsing, not only the region saved in
-- user_region_preferences.
--
-- Pre-image, pinned: the live body is the sprint-213 body (000_baseline line
-- 9520, archived migration 100, ADR-127) with the guest branch - a guest
-- (auth.uid() NULL) sees national campaigns only. The pin below is the
-- baseline extraction (md5 2083afa1c1c6403f7f7b00a5ef735204, length 1512),
-- to be confirmed against prod by the security reviewer's live read before
-- apply; the A0 gate aborts on any drift, so this file can never patch a body
-- it was not written against.
--
-- The change is two assignments in the authenticated branch:
-- v_saved := _member_region_id(auth.uid()) and
-- v_region := COALESCE(p_region_id, v_saved). An explicit region overrides
-- the saved preference; NULL keeps the 042 behavior. Guests never reach
-- that branch: a guest's explicit p_region_id cannot unlock regional
-- campaigns (pinned by the test).
--
-- Cross-region CTA strip (review fix): a row the caller can see ONLY via
-- the override keeps its banner but loses the redeemable CTA code
-- (b.cta - 'code'). The strip is what stops a Cairo-only copy_code CTA
-- from reaching an Alexandria member who asked for Cairo: the client
-- copies the code to the clipboard and validate_promo has no region
-- check, so the code must not travel cross-region. Rows visible via the
-- saved preference (or national rows, or any row for a guest) keep the
-- full CTA, so the #1585 product decision (cross-region visibility of
-- public marketing) is unchanged.
--
-- Product decision (main, 2026-12-03, #1585): any authenticated member may
-- ask for any region's campaigns. Campaigns are public marketing; accepted.
--
-- The signature changes, so the one-argument function is dropped and the
-- two-argument one is created; a defaulted parameter cannot be added in place
-- without an ambiguous overload. The drop is guarded on the pinned pre-image,
-- and the grants are re-applied to match the live ACL (authenticated +
-- service_role, PUBLIC and anon revoked - baseline lines 24234-24236 and
-- 25115; the security reviewer confirms the live ACL before apply, including
-- whether anon holds EXECUTE live).
--
-- Rollback: supabase/rollback/674_campaign_feed_optional_region_rollback.sql
-- restores the baseline body and ACL byte for byte, pinned both directions.
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh; the applier wraps
-- the batch).

DO $apply$
DECLARE
  v_old_oid oid;
  v_new_oid oid;
  v_src text;
  c_pre_md5 constant text := '2083afa1c1c6403f7f7b00a5ef735204';
  c_pre_len constant int := 1512;
  c_new_md5 constant text := 'c3f9e3efd299f25e27f48fc20a21df72';
  v_new text := $fn$CREATE FUNCTION public.get_active_campaigns(p_locale text DEFAULT 'ar'::text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, code text, campaign_type text, priority text, status text, name_ar text, name_en text, subtitle_ar text, subtitle_en text, description_ar text, description_en text, starts_at timestamp with time zone, ends_at timestamp with time zone, published_at timestamp with time zone, image_path text, cta jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid    uuid := auth.uid();
  v_region uuid;
  v_saved  uuid;
BEGIN
  IF v_uid IS NOT NULL THEN
    -- 674: an explicit region overrides the saved preference; NULL keeps the
    -- 042 behavior. Guests never reach this branch, so a guest p_region_id
    -- cannot unlock regional campaigns.
    v_saved := public._member_region_id(v_uid);
    v_region := COALESCE(p_region_id, v_saved);
  END IF;

  RETURN QUERY
  SELECT c.id,
         c.code,
         c.campaign_type,
         c.priority,
         c.status,
         c.name_ar,
         c.name_en,
         c.subtitle_ar,
         c.subtitle_en,
         c.description_ar,
         c.description_en,
         c.starts_at,
         c.ends_at,
         c.published_at,
         b.image_path,
         -- Cross-region strip: only rows visible via the saved preference
         -- (or national rows, or any row for a guest) keep the full CTA.
         CASE WHEN v_uid IS NULL
                   OR public._campaign_region_visible(c.id, v_saved)
              THEN b.cta
              ELSE b.cta - 'code'
         END AS cta
    FROM public.campaigns c
    LEFT JOIN LATERAL (
      SELECT cb.image_path, cb.cta
        FROM public.campaign_banners cb
       WHERE cb.campaign_id = c.id
         AND cb.placement = 'home_carousel'
         AND cb.is_active
         AND cb.locale = p_locale
       ORDER BY cb.priority ASC, cb.created_at DESC
       LIMIT 1
    ) b ON true
   WHERE c.status = 'published'
     AND c.archived_at IS NULL
     AND (c.starts_at IS NULL OR c.starts_at <= now())
     AND (c.ends_at IS NULL OR c.ends_at >= now())
     AND (
       -- authenticated: 042 region scoping unchanged
       (v_uid IS NOT NULL AND public._campaign_region_visible(c.id, v_region))
       OR
       -- guests (anon): national app-wide banners only
       (v_uid IS NULL AND EXISTS (
         SELECT 1
           FROM public.campaign_targets nt
          WHERE nt.campaign_id = c.id
            AND nt.region_id IS NULL
       ))
     )
   ORDER BY c.priority DESC, c.published_at DESC NULLS LAST, c.created_at DESC;
END;
$body$;$fn$;
BEGIN
  -- Re-runnable: already applied when the 2-arg signature exists with the
  -- reviewed body and the 1-arg signature is gone.
  IF to_regprocedure('public.get_active_campaigns(text,uuid)') IS NOT NULL
     AND to_regprocedure('public.get_active_campaigns(text)') IS NULL THEN
    v_src := (SELECT prosrc FROM pg_proc
               WHERE oid = 'public.get_active_campaigns(text,uuid)'::regprocedure);
    IF md5(v_src) = c_new_md5 THEN
      RAISE NOTICE '674: already applied';
      RETURN;
    END IF;
    RAISE EXCEPTION '674: get_active_campaigns(text,uuid) exists with an unreviewed body (md5 %); review by hand', md5(v_src);
  END IF;

  v_old_oid := 'public.get_active_campaigns(text)'::regprocedure;

  IF to_regprocedure('public.get_active_campaigns(text)') IS NULL THEN
    RAISE EXCEPTION '674: get_active_campaigns(text) is missing; expected the sprint-213 pre-image';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_old_oid);

  -- A0: the body being replaced is the live pre-image this file was written
  -- against. Aborts on any drift.
  IF md5(v_src) <> c_pre_md5 OR length(v_src) <> c_pre_len THEN
    RAISE EXCEPTION '674 A0: get_active_campaigns(text) drifted from the pinned live body (md5 %, length %; expected % / %); review by hand',
      md5(v_src), length(v_src), c_pre_md5, c_pre_len;
  END IF;
  IF position('IF v_uid IS NOT NULL THEN' in v_src) = 0
     OR position('guests (anon): national app-wide banners only' in v_src) = 0
     OR position('public._campaign_region_visible(c.id, v_region)' in v_src) = 0 THEN
    RAISE EXCEPTION '674 A0: the pinned body lost a branch; review by hand';
  END IF;

  -- A0 (live ACL): the guest feed depends on anon NOT holding EXECUTE
  -- (migration 100 granted it once; the Nov-21 baseline snapshot shows it
  -- gone, but no repo migration records the revocation). If anon still
  -- holds it live, 674 would silently break the guest home carousel.
  IF has_function_privilege('anon', v_old_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '674 A0: anon still holds EXECUTE on get_active_campaigns(text); the guest feed would break — review by hand';
  END IF;

  DROP FUNCTION public.get_active_campaigns(text);
  DROP FUNCTION IF EXISTS public.get_active_campaigns(text, uuid);
  EXECUTE v_new;

  -- Postchecks on the installed function.
  v_new_oid := 'public.get_active_campaigns(text,uuid)'::regprocedure;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_new_oid);
  IF md5(v_src) <> c_new_md5 THEN
    RAISE EXCEPTION '674 postcheck: installed body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
  END IF;
  IF position('v_saved := public._member_region_id(v_uid)' in v_src) = 0
     OR position('COALESCE(p_region_id, v_saved)' in v_src) = 0 THEN
    RAISE EXCEPTION '674 postcheck: the region override did not land';
  END IF;
  IF position('b.cta - ''code''' in v_src) = 0 THEN
    RAISE EXCEPTION '674 postcheck: the cross-region CTA code strip did not land';
  END IF;
  IF position('guests (anon): national app-wide banners only' in v_src) = 0 THEN
    RAISE EXCEPTION '674 postcheck: the guest branch is gone';
  END IF;
  IF to_regprocedure('public.get_active_campaigns(text)') IS NOT NULL THEN
    RAISE EXCEPTION '674 postcheck: the one-argument signature still exists';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_new_oid) THEN
    RAISE EXCEPTION '674 postcheck: get_active_campaigns is not SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = v_new_oid
       AND p.proconfig IS NOT NULL
       AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c = 'search_path=public, pg_temp')
  ) THEN
    RAISE EXCEPTION '674 postcheck: search_path hardening is gone';
  END IF;

  -- Re-apply the live ACL on the new signature: a fresh CREATE grants PUBLIC.
  REVOKE ALL ON FUNCTION public.get_active_campaigns(text, uuid) FROM PUBLIC;
  REVOKE ALL ON FUNCTION public.get_active_campaigns(text, uuid) FROM anon;
  GRANT EXECUTE ON FUNCTION public.get_active_campaigns(text, uuid)
    TO authenticated, postgres, service_role;
  IF NOT has_function_privilege('authenticated', v_new_oid, 'EXECUTE')
     OR NOT has_function_privilege('service_role', v_new_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '674 postcheck: a live role lost EXECUTE on get_active_campaigns';
  END IF;
  IF has_function_privilege('anon', v_new_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '674 postcheck: get_active_campaigns is executable beyond the live ACL';
  END IF;
END
$apply$;
