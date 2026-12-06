-- Rollback for 971: put both money surfaces back on member-region attribution,
-- drop the two helpers and the column.
--
-- What it restores, byte for byte: get_admin_profile as 963 left it
-- (md5 4b36d1480d4782d659cb6350d2be9bd2) and platform_commission_summary as 958
-- left it (md5 7efdb32f2de687ac98ed37da8501f3ee). Both literals are in this file
-- and both pins are computed from those literals, so a literal that has drifted
-- fails here rather than restoring something else.
--
-- The guard refuses to run against a body that is neither the pre-image nor the
-- one 971 installs, so it cannot overwrite a later change while reporting success.
--
-- The column is dropped, and that discards the region each row recorded. That is
-- the pre-state, but it is not recoverable, so this file says it plainly.
DO $rb$
DECLARE
  v_prof_pre  constant text := '4b36d1480d4782d659cb6350d2be9bd2';
  v_summ_pre  constant text := '7efdb32f2de687ac98ed37da8501f3ee';
  v_prof_post constant text := '140a3d09dcd0ff0ec24c5282ca458804';
  v_summ_post constant text := '8f2f312f87b846d097084c0cb5f15f05';
  v_body_prof text := $body$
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
$body$;
  v_body_summ text := $body$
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
    'total_commission',     (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'fulfilled_commission', (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'settled' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'pending_commission',   (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'computed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'commission_by_rate', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('rate', pc.commission_rate, 'amount', pc.commission_amount)), '[]'::jsonb)
      FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to
        AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))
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
$body$;
  v_live text;
BEGIN
  IF md5(v_body_prof) IS DISTINCT FROM v_prof_pre THEN
    RAISE EXCEPTION '971 rollback: the profile body in this file is %, not the pre-image %', md5(v_body_prof), v_prof_pre;
  END IF;
  IF md5(v_body_summ) IS DISTINCT FROM v_summ_pre THEN
    RAISE EXCEPTION '971 rollback: the summary body in this file is %, not the pre-image %', md5(v_body_summ), v_summ_pre;
  END IF;

  SELECT md5(prosrc) INTO v_live FROM pg_proc WHERE oid = 'public.get_admin_profile(text)'::regprocedure;
  IF v_live IS NULL THEN
    RAISE EXCEPTION '971 rollback: public.get_admin_profile is missing';
  END IF;
  IF v_live NOT IN (v_prof_pre, v_prof_post) THEN
    RAISE EXCEPTION '971 rollback: get_admin_profile is % - neither the pre-image nor 971''s body. Nothing was changed.', v_live;
  END IF;

  SELECT md5(prosrc) INTO v_live FROM pg_proc
   WHERE oid = 'public.platform_commission_summary(timestamp with time zone, timestamp with time zone)'::regprocedure;
  IF v_live IS NULL THEN
    RAISE EXCEPTION '971 rollback: public.platform_commission_summary is missing';
  END IF;
  IF v_live NOT IN (v_summ_pre, v_summ_post) THEN
    RAISE EXCEPTION '971 rollback: platform_commission_summary is % - neither the pre-image nor 971''s body. Nothing was changed.', v_live;
  END IF;

  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.get_admin_profile(p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS %L$ddl$, v_body_prof);

  EXECUTE format($ddl$
CREATE OR REPLACE FUNCTION public.platform_commission_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS %L$ddl$, v_body_summ);

  DROP FUNCTION IF EXISTS public._commission_region_totals(uuid[], timestamp with time zone, timestamp with time zone);
  DROP FUNCTION IF EXISTS public._commission_region(uuid, text, uuid);
  ALTER TABLE public.platform_commissions DROP COLUMN IF EXISTS region_id;

  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.get_admin_profile(text)'::regprocedure)) IS DISTINCT FROM v_prof_pre THEN
    RAISE EXCEPTION '971 rollback postcheck: get_admin_profile did not come back to the pre-image';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.platform_commission_summary(timestamp with time zone, timestamp with time zone)'::regprocedure)) IS DISTINCT FROM v_summ_pre THEN
    RAISE EXCEPTION '971 rollback postcheck: platform_commission_summary did not come back to the pre-image';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='platform_commissions' AND column_name='region_id') THEN
    RAISE EXCEPTION '971 rollback postcheck: platform_commissions.region_id still exists';
  END IF;
  IF to_regprocedure('public._commission_region_totals(uuid[], timestamp with time zone, timestamp with time zone)') IS NOT NULL THEN
    RAISE EXCEPTION '971 rollback postcheck: _commission_region_totals still exists';
  END IF;

  RAISE NOTICE '971 rollback: both surfaces are back on the pre-image and the column is gone';
END
$rb$;
