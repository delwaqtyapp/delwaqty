-- 654: backfill each member's region from their last known location.
--
-- _user_in_regions(user, regions) reads only user_region_preferences, so a user
-- without a row is invisible to every region-filtered command-center count.
-- That is an under-count, not a leak - a regional admin sees fewer members than
-- exist in their region, never members from another one. The owner decided
-- (2026-12-03, via main) to fill the gap with data rather than by adding a
-- fallback inside _user_in_regions: backfill each member's region from their
-- last known location. _user_in_regions itself is unchanged.
--
-- What it does: _backfill_user_region_preferences(p_limit) inserts one
-- preference row per user that has none, with source='detected' (the code the
-- app writes for a detected region), taken from the user's newest
-- location_updates row resolved through geo_region_for_point(..., 3).
--
-- ADR-057 is respected: only HIGH and MEDIUM confidence is persisted, the same
-- gate the app applies before it saves a detected region
-- (RegionPreferencePolicy.shouldPersistDetected). APPROX and LOW answers need
-- the user's confirmation in the app and are never written here; an invalid or
-- missing point is skipped. That is why this does not use _point_region_id,
-- which deliberately degrades APPROX to the containing unit for read-side use.
--
-- It never overwrites: only users with no preference row are considered, and
-- the insert is ON CONFLICT (user_id) DO NOTHING, so a manual or verified
-- choice always wins. The app is less conservative on its own path - it will
-- replace an existing 'detected' row with a fresher detected one
-- (RegionPreferencePolicy.shouldUpdate). The asymmetry is deliberate: a
-- historical pass must not touch a row that the user or the app already set,
-- and the app takes over updates from the next launch.
--
-- Re-runnable: a second run inserts nothing. p_limit bounds one run; the
-- migration calls it once unbounded, which is the right size for this database
-- (one indexed lookup per user without a preference). On a much larger table,
-- call it repeatedly with a limit until it returns 0.
--
-- Users with no location row, or whose newest point is APPROX / LOW / invalid,
-- keep no preference and stay out of region-filtered counts until the app
-- detects them. New users are populated by the app's own detection path; this
-- migration adds no trigger and no scheduled job.
--
-- Known limit: location history accumulates only as people use the app, so a
-- manual re-run of _backfill_user_region_preferences() is worthwhile once that
-- history exists. It is idempotent and safe to run at any time.
--
-- Rollback: supabase/rollback/654_backfill_user_region_from_location_rollback.sql
-- (drops the helper; the data is additive and is not deleted automatically).
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public._backfill_user_region_preferences(p_limit integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inserted integer;
BEGIN
  WITH missing AS (
    SELECT u.id, l.latitude, l.longitude
      FROM public.users u
      JOIN LATERAL (
        SELECT lu.latitude, lu.longitude
          FROM public.location_updates lu
         WHERE lu.user_id = u.id
         ORDER BY lu.recorded_at DESC
         LIMIT 1
      ) l ON true
     WHERE NOT EXISTS (
       SELECT 1 FROM public.user_region_preferences p WHERE p.user_id = u.id
     )
     ORDER BY u.id
     LIMIT CASE WHEN p_limit IS NULL THEN NULL ELSE p_limit END
  ), resolved AS (
    SELECT m.id, g.region_id
      FROM missing m
      CROSS JOIN LATERAL public.geo_region_for_point(m.latitude, m.longitude, 3) g
     WHERE g.confidence IN ('HIGH', 'MEDIUM')
       AND g.region_id IS NOT NULL
  ), ins AS (
    INSERT INTO public.user_region_preferences (user_id, region_id, source, updated_at)
    SELECT r.id, r.region_id, 'detected', now()
      FROM resolved r
    ON CONFLICT (user_id) DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO v_inserted FROM ins;
  RETURN v_inserted;
END;
$function$;

REVOKE ALL ON FUNCTION public._backfill_user_region_preferences(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._backfill_user_region_preferences(integer) TO service_role;

DO $run$
DECLARE
  v_n integer;
BEGIN
  v_n := public._backfill_user_region_preferences(NULL);
  RAISE NOTICE '654: backfilled % user region preference rows from last known location', v_n;
  PERFORM public.write_audit(
    'USER_REGION_BACKFILLED', 'user_region_preferences', '654',
    jsonb_build_object('inserted', v_n, 'source', 'detected',
                       'policy', 'HIGH/MEDIUM only (ADR-057)'));
END $run$;
