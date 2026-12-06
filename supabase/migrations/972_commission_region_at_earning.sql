-- 972: a commission belongs to the region the earning happened in.
--
-- The defect. Every regional money figure attributes a commission by its member's
-- current region preference, not by the region the order or ride was in. Three
-- consequences, all of them money reporting: a member who edits their preference
-- moves last month's regional totals without a single commission row changing; a
-- member with preferences in two regions has the same commission counted in both,
-- so the regional totals can exceed the platform total; and a driver who earns
-- outside their home governorate is counted at home. A total that changes when
-- somebody edits a profile is not a total.
--
-- The fix has two parts, and the second is what stops it recurring:
--
--   1. platform_commissions.region_id records the region at earning time. Writers
--      set it; this migration does NOT backfill it. History resolves through the
--      order or ride where one exists and reports as unassigned where it does not,
--      rather than a guess dressed as data.
--   2. ONE resolver, _commission_region(region_id, reference_type, reference_id),
--      and ONE aggregation, _commission_region_totals(regions, from, to), which
--      always returns exactly 'assigned', 'unassigned' and 'total'. Both money
--      surfaces read that function; neither resolves a region itself, and a caller
--      cannot forget the unassigned case because the split is done for it.
--
-- The arithmetic this makes true, and which the test asserts: every region's
-- assigned total plus the unassigned total equals the platform total. Unassigned is
-- its own bucket, shown only to a caller whose scope is the whole platform, because
-- platform money in no region is nobody's regional total.
--
-- Ordering. The summary body below is the one 958 installs and the profile body is
-- the one 963 installs, because each is the last migration in this chain to re-emit
-- that function and this file sits on top of both. If either has not landed, the
-- guard refuses loudly instead of installing a body written for a different
-- pre-image.
--
-- Every pin in this file is md5(prosrc): the text between the dollar quotes, with
-- the newline after the opening tag and the newline before the closing tag
-- included. Part of this tree pins md5(pg_get_functiondef) instead - 550's header
-- is one, and its numbers differ from these for the same body - so a pin that does
-- not say which measurement it is cannot be checked against anything.
--
-- Rollback: supabase/rollback/972_commission_region_at_earning_rollback.sql
-- restores both bodies and drops the column and the two functions.
-- Test: supabase/tests/972_commission_region_at_earning_test.sql covers the column
-- path and the sum. supabase/tests/972_commission_region_geo_test.sql covers the
-- order and ride resolution, which needs the real boundary data and therefore only
-- runs where that exists.

DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.get_admin_profile(text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '972: public.get_admin_profile is missing';
  END IF;
  IF v_md5 NOT IN ('4b36d1480d4782d659cb6350d2be9bd2', 'c70ea007920b106561234d0302e443cf') THEN
    RAISE EXCEPTION '972: get_admin_profile body is % - neither 963''s body nor this migration''s. 963 must land first. (pins here are md5(prosrc), newline included)', v_md5;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.platform_commission_summary(timestamp with time zone, timestamp with time zone)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '972: public.platform_commission_summary is missing';
  END IF;
  IF v_md5 NOT IN ('7efdb32f2de687ac98ed37da8501f3ee', '8f2f312f87b846d097084c0cb5f15f05') THEN
    RAISE EXCEPTION '972: platform_commission_summary body is % - neither 958''s body nor this migration''s. 958 must land first. (pins here are md5(prosrc), newline included)', v_md5;
  END IF;
END
$guard$;

-- 1. The region at earning time. Nullable, no backfill: a row written before this
-- migration has no recorded region and must say so rather than inherit one.
ALTER TABLE public.platform_commissions
  ADD COLUMN IF NOT EXISTS region_id uuid REFERENCES public.regions(id);

COMMENT ON COLUMN public.platform_commissions.region_id IS
  'The region the earning happened in, recorded by the writer at insert. NULL means it was not recorded (every row written before 972); such a row resolves through its order or ride, or reports as unassigned. Never backfilled from the member''s current region preference, which would make a past total move when somebody edits a profile.';

-- 2. The resolver. Precedence: the recorded region, then the order, then the ride.
-- NULL when none of them yields one, and that NULL is what the aggregation turns
-- into the explicit unassigned bucket.
CREATE OR REPLACE FUNCTION public._commission_region(p_region_id uuid, p_reference_type text, p_reference_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    p_region_id,
    CASE p_reference_type
      WHEN 'order'        THEN public._order_region(p_reference_id)
      WHEN 'order_driver' THEN public._order_region(p_reference_id)
      WHEN 'ride'         THEN public._ride_region(p_reference_id)
      ELSE NULL
    END
  );
$function$;

-- 3. The one aggregation: three keys, always present.
--   assigned   the commission in scope: everything with a region when p_regions is
--              NULL, only rows whose resolved region is in the array otherwise.
--   unassigned rows with no resolvable region, platform-wide, and reported only
--              when p_regions is NULL, because platform money in no region belongs
--              to no scoped admin.
--   total      assigned + unassigned, which for a scoped call is assigned.
-- 'reversed' is excluded because a reversed commission never was money. The status
-- list is enumerated rather than negated, so a fifth status is a decision somebody
-- makes rather than something that falls into a total by default.
CREATE OR REPLACE FUNCTION public._commission_region_totals(p_regions uuid[], p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_from timestamptz := COALESCE(p_from, '1970-01-01'::timestamptz);
  v_to   timestamptz := COALESCE(p_to, now());
  v_assigned numeric := 0;
  v_unassigned numeric := 0;
BEGIN
  SELECT COALESCE(SUM(pc.commission_amount), 0)
    INTO v_assigned
    FROM public.platform_commissions pc
   WHERE pc.status IN ('computed', 'settled', 'deferred')
     AND pc.created_at >= v_from
     AND pc.created_at <= v_to
     AND public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) IS NOT NULL
     AND (p_regions IS NULL
          OR public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) = ANY(p_regions));

  IF p_regions IS NULL THEN
    SELECT COALESCE(SUM(pc.commission_amount), 0)
      INTO v_unassigned
      FROM public.platform_commissions pc
     WHERE pc.status IN ('computed', 'settled', 'deferred')
       AND pc.created_at >= v_from
       AND pc.created_at <= v_to
       AND public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) IS NULL;
  END IF;

  RETURN jsonb_build_object(
    'assigned', v_assigned,
    'unassigned', v_unassigned,
    'total', v_assigned + v_unassigned
  );
END;
$function$;

-- Neither helper is client-executable. Both take an arbitrary subject and expose
-- regional money; nothing in the app calls them, and their callers are the two
-- SECURITY DEFINER surfaces that run as the owner.
REVOKE ALL ON FUNCTION public._commission_region(uuid, text, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._commission_region_totals(uuid[], timestamp with time zone, timestamp with time zone) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._commission_region(uuid, text, uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public._commission_region_totals(uuid[], timestamp with time zone, timestamp with time zone) TO postgres;

-- 4. Both money surfaces read the aggregation.
CREATE OR REPLACE FUNCTION public.get_admin_profile(p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_role text;
  v_region_name text;
  v_regions uuid[];
  v_earnings numeric := 0;
  v_may_see_revenue boolean;
  v_totals jsonb;
  v_unassigned numeric;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT id, role INTO v_uid, v_role
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email));
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF v_uid <> auth.uid() AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT COALESCE(NULLIF(r.name_en, ''), r.name_ar)
    INTO v_region_name
    FROM public.admin_region_assignments a
    LEFT JOIN public.regions r ON r.id = a.region_id
   WHERE a.admin_id = v_uid
   ORDER BY a.created_at DESC
   LIMIT 1;

  -- The profile's admin scope, not the caller's: an owner reading another admin's
  -- profile sees that admin's region revenue. NULL = every region, '{}' = none.
  v_regions := public._user_effective_regions(v_uid, NULL);

  -- Revenue is a permission, not a consequence of being an admin. This figure is a
  -- platform commission total, so it is shown only to the owner and to a caller
  -- holding PLATFORM_REVENUE, self-view included. A country-level admin's effective
  -- scope is every region of the country, which on a single-country platform is the
  -- platform total, so narrowing it to their scope is the same number under a
  -- smaller-sounding label. The card keeps the rest of the profile; the figure is
  -- absent and revenue_visible says why.
  v_may_see_revenue := public._is_owner_uid(auth.uid()) OR public.has_permission('PLATFORM_REVENUE');

  IF v_may_see_revenue THEN
    -- 972: the region a commission belongs to is the region the earning happened
    -- in, not where its member happens to sit today. One function resolves it and
    -- splits the platform total into assigned and unassigned, so this surface and
    -- platform_commission_summary cannot attribute the same row differently.
    v_totals := public._commission_region_totals(v_regions);
    v_earnings := (v_totals->>'assigned')::numeric;
    -- Platform money in no region is nobody's regional total; it is shown only to
    -- the caller whose scope is the whole platform.
    v_unassigned := CASE WHEN v_regions IS NULL THEN (v_totals->>'unassigned')::numeric END;
  ELSE
    v_earnings := NULL;
    v_unassigned := NULL;
  END IF;

  RETURN jsonb_build_object(
    'email', p_email,
    'role', v_role,
    'is_owner', public._is_owner_uid(v_uid),
    'region_name', v_region_name,
    'total_earnings', v_earnings,
    'earnings_unassigned', v_unassigned,
    'revenue_visible', v_may_see_revenue
  );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.platform_commission_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_member_id uuid;
  v_has_revenue boolean;
  v_now timestamptz := now();
  v_from timestamptz := COALESCE(p_from, '1970-01-01'::timestamptz);
  v_to   timestamptz := COALESCE(p_to, v_now);
  v_regions uuid[];
BEGIN
  v_member_id := auth.uid();
  IF v_member_id IS NULL OR NOT has_permission('MEMBER_VIEW') THEN
    RETURN NULL;
  END IF;
  v_has_revenue := has_permission('PLATFORM_REVENUE');
  IF NOT v_has_revenue THEN
    RETURN jsonb_build_object('error', 'insufficient_permissions');
  END IF;
  v_regions := public._kpi_effective_regions(NULL);

  RETURN jsonb_build_object(
    'total_commission',     (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) = ANY(v_regions))),
    'fulfilled_commission', (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'settled' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) = ANY(v_regions))),
    'pending_commission',   (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'computed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) = ANY(v_regions))),
    'commission_by_rate', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('rate', pc.commission_rate, 'amount', pc.commission_amount)), '[]'::jsonb)
      FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to
        AND (v_regions IS NULL OR public._commission_region(pc.region_id, pc.reference_type, pc.reference_id) = ANY(v_regions))
    ),
    -- Platform commission rules are global config, not counters.
    'active_rules', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'entity_type', entity_type, 'entity_key', entity_key, 'rate', rate, 'currency', currency
      )), '[]'::jsonb)
      FROM commission_rules WHERE is_active = true
    ),
    'date_from', v_from,
    'date_to',   v_to
  );
END;
$function$
;

DO $post$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.get_admin_profile(text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'c70ea007920b106561234d0302e443cf' THEN
    RAISE EXCEPTION '972 postcheck: get_admin_profile is %, not the body in this file', v_md5;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.platform_commission_summary(timestamp with time zone, timestamp with time zone)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '8f2f312f87b846d097084c0cb5f15f05' THEN
    RAISE EXCEPTION '972 postcheck: platform_commission_summary is %, not the body in this file', v_md5;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'platform_commissions' AND column_name = 'region_id'
  ) THEN
    RAISE EXCEPTION '972 postcheck: platform_commissions.region_id was not created';
  END IF;
END
$post$;
