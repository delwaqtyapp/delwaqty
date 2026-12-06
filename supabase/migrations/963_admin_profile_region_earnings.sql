-- 963: get_admin_profile's earnings figure means what the app says it means, and
-- the region walk it needs exists once instead of twice.
--
-- THE DEFECT. get_admin_profile returns total_earnings as
--   SUM(platform_commissions.commission_amount) WHERE member_id = <the admin's own id>
--   AND status = 'fulfilled'                                        (000_baseline:9782)
-- Two things are wrong with it and only one is the status string. 'fulfilled' is
-- not a status any writer produces (000_baseline:346 admits computed, settled,
-- reversed; 958 documents the vocabulary on the column and the CHECK), so the
-- figure is always zero. Underneath that, member_id is the paying member on a
-- commission row - a driver, a merchant owner, a provider owner, never an admin -
-- so the sum is empty even with the status repaired. The app renders the field as
-- "Revenue earned from your managed region" (lib/l10n/app_en.arb:1992-1993,
-- admin_profile_page.dart:175), which is region-scoped revenue.
--
-- THE FIX, THREE PARTS:
-- 1. public._user_effective_regions(p_user_id uuid, p_region_id uuid) is the
--    assignment walk _kpi_effective_regions (374:16) performs for auth.uid(),
--    now for any user id. Same rules, same return convention: NULL means every
--    region (owner or country admin), '{}' means none, an array means those.
-- 2. public._kpi_effective_regions(p_region_id uuid) becomes a call to it with
--    auth.uid(), so the walk lives in one place and every existing caller keeps
--    its exact behaviour and signature.
-- 3. public.get_admin_profile(p_email text) sums platform commission in the
--    TARGET admin's regions, over the statuses that exist: settled plus computed,
--    which is the mapping 488:29-31 and 958 use (fulfilled = settled, pending =
--    computed, reversed = never earned). All time, no window: the card says
--    revenue earned, not revenue earned this month.
--
-- WHO SEES WHAT. An admin sees their own profile; an owner sees any admin's. The
-- figure is scoped to the profile's admin, not the caller, so an owner looking at
-- a governorate admin sees that governorate. No new grant is needed and none is
-- added: the existing self-or-owner check (000_baseline:9752-9754) does the work,
-- and the sum reads through _user_in_regions the way every revenue view does. A
-- scoped admin with no assignment gets '{}' and therefore 0, never the
-- platform-wide number.
--
-- Guards: full-body CREATE OR REPLACE with a pin on the body each one replaces,
-- accepting its own body so a re-run is a no-op and refusing a body that moved.
-- _user_effective_regions does not exist before this migration, so it has no pin;
-- its own comment says what it is.
-- Rollback: supabase/rollback/963_admin_profile_region_earnings_rollback.sql
-- restores both replaced bodies byte for byte, postchecks their pins, and drops
-- the helper afterwards, in that order.
-- Test: supabase/tests/963_admin_profile_region_earnings_test.sql.


CREATE OR REPLACE FUNCTION public._user_effective_regions(p_user_id uuid, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS uuid[]
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ids uuid[];
  v_sub uuid[];
BEGIN
  IF p_user_id IS NULL THEN
    RETURN '{}';
  END IF;

  -- Owner and country admin see every region: NULL is "no filter", not "none".
  IF public._is_owner_uid(p_user_id) OR public._is_country_admin_uid(p_user_id) THEN
    IF p_region_id IS NULL THEN
      RETURN NULL;
    END IF;
    WITH RECURSIVE t AS (
      SELECT r.id FROM public.regions r WHERE r.id = p_region_id
      UNION ALL
      SELECT r.id FROM public.regions r JOIN t ON r.parent_region_id = t.id
    )
    SELECT coalesce(array_agg(id), '{}') INTO v_sub FROM t;
    RETURN v_sub;
  END IF;

  -- Region-scoped admin: own footprint from assignments.
  WITH RECURSIVE covered AS (
    SELECT r.id, a.scope
      FROM public.regions r
      JOIN public.admin_region_assignments a
        ON a.admin_id = p_user_id AND a.region_id = r.id
    UNION ALL
    SELECT r.id, c.scope
      FROM public.regions r
      JOIN covered c
        ON r.parent_region_id = c.id AND c.scope = 'descendants'
  )
  SELECT coalesce(array_agg(DISTINCT id), '{}') INTO v_ids FROM covered;

  IF p_region_id IS NULL THEN
    RETURN v_ids;
  END IF;
  IF NOT (p_region_id = ANY(v_ids)) THEN
    RETURN '{}';
  END IF;
  WITH RECURSIVE t AS (
    SELECT r.id FROM public.regions r WHERE r.id = p_region_id
    UNION ALL
    SELECT r.id FROM public.regions r JOIN t ON r.parent_region_id = t.id
  )
  SELECT coalesce(array_agg(id), '{}') INTO v_sub FROM t;
  SELECT coalesce(array_agg(u), '{}') INTO v_ids
    FROM (SELECT unnest(v_sub) INTERSECT SELECT unnest(v_ids)) AS i(u);
  RETURN v_ids;
END;
$function$;

COMMENT ON FUNCTION public._user_effective_regions(uuid, uuid) IS
  'Effective region scope of any user: NULL for an owner or country admin (every region), an array for a scoped admin (their assignments plus descendants), {} for a user with no assignment. Same convention as _kpi_effective_regions, which now calls this for auth.uid().';


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public._kpi_effective_regions(uuid)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '963: public._kpi_effective_regions is missing';
  END IF;
  IF v_md5 NOT IN ('372ead8b4829868ba759ff9e489f9026', 'c28407873a296fbd220900d922b503e9') THEN
    RAISE EXCEPTION '963: public._kpi_effective_regions body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._kpi_effective_regions(p_region_id uuid DEFAULT NULL::uuid)
 RETURNS uuid[]
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN public._user_effective_regions(auth.uid(), p_region_id);
END;
$function$;


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.get_admin_profile(text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '963: public.get_admin_profile is missing';
  END IF;
  IF v_md5 NOT IN ('0390c5e5e0029c6f542b51fd3e4bbaba', '4b36d1480d4782d659cb6350d2be9bd2') THEN
    RAISE EXCEPTION '963: public.get_admin_profile body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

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

  IF v_may_see_revenue AND to_regclass('public.platform_commissions') IS NOT NULL THEN
    SELECT COALESCE(SUM(pc.commission_amount), 0)
      INTO v_earnings
      FROM public.platform_commissions pc
     WHERE pc.status IN ('settled', 'computed')
       AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions));
  ELSE
    v_earnings := NULL;
  END IF;

  RETURN jsonb_build_object(
    'email', p_email,
    'role', v_role,
    'is_owner', public._is_owner_uid(v_uid),
    'region_name', v_region_name,
    'total_earnings', v_earnings,
    'revenue_visible', v_may_see_revenue
  );
END;
$function$;

COMMENT ON FUNCTION public.get_admin_profile(text) IS
  'Admin profile card. total_earnings is platform commission (settled plus computed, reversed excluded) on the profile admin''s effective regions, all time: the figure the app labels "Revenue earned from your managed region". It is not the admin''s own commission rows, which is what the baseline body summed.';

-- _user_effective_regions takes an arbitrary subject id and returns that user's
-- region scope, so it must not be executable by everyone. A CREATE FUNCTION grants
-- EXECUTE to PUBLIC by default, and this one had no grant statement at all: the
-- live catalog showed proacl NULL for it, which is PUBLIC EXECUTE, so any caller
-- could have passed somebody else's id and read their assignment scope.
--
-- Nothing in the client calls it. Its callers are SECURITY DEFINER functions that
-- run as the owner, and the owner keeps EXECUTE without a grant. _kpi_effective_regions
-- is left alone deliberately: 374:386 already grants it to authenticated, it takes
-- no subject id (it reads auth.uid()), and the command-centre RPCs call it.
REVOKE ALL ON FUNCTION public._user_effective_regions(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._user_effective_regions(uuid, uuid) TO postgres;
