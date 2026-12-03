-- Rollback for 674: get_active_campaigns goes back to the pinned live
-- pre-image (sprint-213 body, md5 2083afa1c1c6403f7f7b00a5ef735204, length
-- 1512), so the feed is bound to the saved region preference again.
--
-- WARNING: after this rollback the optional p_region_id is gone; callers that
-- pass it fail. That is the pre-674 behavior, restored deliberately.
--
-- Both directions are pinned: the body being dropped must be the 674 body,
-- and the restored body must hash back to the live pre-image. The ACL is
-- re-applied to the live set (authenticated + service_role, PUBLIC and anon
-- revoked). Run as the migration owner (postgres). No top-level BEGIN/COMMIT
-- (tool/migration_txn_lint.sh).

DO $rollback$
DECLARE
  v_new_oid oid;
  v_old_oid oid;
  v_src text;
  c_674_md5 constant text := 'c3f9e3efd299f25e27f48fc20a21df72';
  c_pre_md5 constant text := '2083afa1c1c6403f7f7b00a5ef735204';
  c_pre_len constant int := 1512;
  v_old text := $fn$CREATE FUNCTION public.get_active_campaigns(p_locale text DEFAULT 'ar'::text)
 RETURNS TABLE(id uuid, code text, campaign_type text, priority text, status text, name_ar text, name_en text, subtitle_ar text, subtitle_en text, description_ar text, description_en text, starts_at timestamp with time zone, ends_at timestamp with time zone, published_at timestamp with time zone, image_path text, cta jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid    uuid := auth.uid();
  v_region uuid;
BEGIN
  IF v_uid IS NOT NULL THEN
    v_region := public._member_region_id(v_uid);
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
         b.cta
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
  -- Already rolled back when the 1-arg signature holds the pre-image body and
  -- the 2-arg signature is gone.
  IF to_regprocedure('public.get_active_campaigns(text,uuid)') IS NULL THEN
    IF to_regprocedure('public.get_active_campaigns(text)') IS NULL THEN
      RAISE EXCEPTION '674 rollback: neither signature exists; review by hand';
    END IF;
    v_src := (SELECT prosrc FROM pg_proc
               WHERE oid = 'public.get_active_campaigns(text)'::regprocedure);
    IF md5(v_src) = c_pre_md5 AND length(v_src) = c_pre_len THEN
      RAISE NOTICE '674 rollback: already on the pre-image';
      RETURN;
    END IF;
    RAISE EXCEPTION '674 rollback: get_active_campaigns(text) holds an unexpected body (md5 %, length %); review by hand',
      md5(v_src), length(v_src);
  END IF;

  -- The body being dropped is the 674 body this file was written against.
  v_new_oid := 'public.get_active_campaigns(text,uuid)'::regprocedure;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_new_oid);
  IF md5(v_src) <> c_674_md5 THEN
    RAISE EXCEPTION '674 rollback: get_active_campaigns(text,uuid) is not the pinned 674 body (md5 %); review by hand', md5(v_src);
  END IF;

  DROP FUNCTION public.get_active_campaigns(text, uuid);
  EXECUTE v_old;

  v_old_oid := 'public.get_active_campaigns(text)'::regprocedure;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_old_oid);
  IF md5(v_src) <> c_pre_md5 OR length(v_src) <> c_pre_len THEN
    RAISE EXCEPTION '674 rollback postcheck: restored body md5 % / length % is not the live pre-image', md5(v_src), length(v_src);
  END IF;
  IF to_regprocedure('public.get_active_campaigns(text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '674 rollback postcheck: the two-argument signature still exists';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_old_oid) THEN
    RAISE EXCEPTION '674 rollback postcheck: get_active_campaigns is not SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = v_old_oid
       AND p.proconfig IS NOT NULL
       AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c = 'search_path=public, pg_temp')
  ) THEN
    RAISE EXCEPTION '674 rollback postcheck: search_path hardening is gone';
  END IF;

  REVOKE ALL ON FUNCTION public.get_active_campaigns(text) FROM PUBLIC;
  REVOKE ALL ON FUNCTION public.get_active_campaigns(text) FROM anon;
  GRANT EXECUTE ON FUNCTION public.get_active_campaigns(text)
    TO authenticated, postgres, service_role;
  IF NOT has_function_privilege('authenticated', v_old_oid, 'EXECUTE')
     OR NOT has_function_privilege('service_role', v_old_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_old_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '674 rollback postcheck: the live ACL did not land';
  END IF;
END
$rollback$;
