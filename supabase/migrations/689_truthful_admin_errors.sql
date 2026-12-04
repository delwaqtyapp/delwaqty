-- 689: tell the caller the truth (ADM-008 + ADM-011 + ADM-013 + ADM-015).
-- The ADM-012 screen fix is Dart-only and ships in the same PR
-- (see admin_work_requests_page.patch); this migration is the
-- server side.
--
-- ADM-008: the revenue/settlement audit RPCs return HTTP 200 with a
-- silent NULL instead of data or an error. A non-owner admin sees
-- "no data" and cannot tell a refusal from an empty platform. Fix:
-- a signed-in non-owner now gets 42501 ('Not authorized: platform
-- owner only') instead of silence. The gate stays owner-only by
-- design — only the silence is fixed; the unauthenticated branch
-- still returns NULL. The admin financial-center caller must surface
-- the error instead of treating NULL as empty.
--
-- ADM-011: member-list RPCs return an empty set instead of refusing
-- non-admins, and the dashboard metrics return all zeros. An empty
-- list looks like "no members" and a zero dashboard looks like
-- "nothing is happening" — the caller cannot tell a refusal from an
-- empty platform. Fix: a signed-in caller without the code now gets
-- 42501 ('Not authorized: MEMBER_VIEW / ANALYTICS_VIEW has not been
-- granted to you') instead of silence. The unauthenticated branches
-- (RETURN with no rows / the zeros object) are untouched.
--   Known caller check: admin_overview_data_source.dart checks
--   admin_has_permission('ANALYTICS_VIEW') before calling metrics and
--   falls back to a scope-gated count, so it never sees the raise.
--   No existing test asserts the silent behavior (no 361/372 test
--   files in supabase/tests/).
--
-- ADM-013: get_or_create_grace tried to INSERT before validating the
-- user, so a bogus id hit the grace_accounts FK as a 409. Fix: an
-- existence check first ('Member not found'), matching issue_sanction's
-- order. Trade-off, accepted: a caller can now distinguish "no such
-- member" from "no grace account" — the caller is the member themself
-- or a MEMBER_MODERATE admin, so this is not a new exposure.
--
-- ADM-015: get_admin_permissions' 'authorized' means "may view this
-- record" (owner, self, or supervisor) — not "is an admin". A merchant
-- viewing itself got authorized=true. Fix the RPC's semantics
-- (additive): every return path now also carries an explicit
-- 'is_admin' field (true iff the subject is the owner or an active
-- admin). 'authorized' is UNCHANGED for backward compatibility — the
-- current Dart callers use it correctly as a view gate. Two stale
-- Dart comments that claim the owner's set omits FINANCIAL_VIEW /
-- SETTINGS_VIEW are fixed in the same PR (see the .patch files).
--
-- Anchor-patched in the 658 style. No BEGIN/COMMIT (from 470).

DO $m689$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      -- ─── member_ops_list: refuse instead of an empty set ───────────────
      ('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamp with time zone,uuid,integer,integer)',
       $a$  IF NOT (public._is_owner_uid(v_uid) OR public.has_permission('MEMBER_VIEW', NULL)) THEN
    RETURN;
  END IF;$a$,
       $i$  -- 689: a signed-in caller without the code gets a refusal, not an
  -- empty list that looks like "no members" (ADM-011).
  IF NOT (public._is_owner_uid(v_uid) OR public.has_permission('MEMBER_VIEW', NULL)) THEN
    RAISE EXCEPTION 'Not authorized: MEMBER_VIEW has not been granted to you' USING ERRCODE = '42501';
  END IF;$i$),
      -- ─── list_members: refuse instead of an empty set ──────────────────
      ('public.list_members(text,text,text,uuid,timestamp with time zone,integer)',
       $a$  IF NOT public.has_permission('MEMBER_VIEW', NULL) THEN
    RETURN;
  END IF;$a$,
       $i$  -- 689: a signed-in caller without the code gets a refusal, not an
  -- empty list that looks like "no members" (ADM-011).
  IF NOT public.has_permission('MEMBER_VIEW', NULL) THEN
    RAISE EXCEPTION 'Not authorized: MEMBER_VIEW has not been granted to you' USING ERRCODE = '42501';
  END IF;$i$),
      -- ─── admin_dashboard_metrics: refuse instead of all zeros ──────────
      ('public.admin_dashboard_metrics()',
       $a$  IF v_uid IS NULL OR NOT public.has_permission('ANALYTICS_VIEW', NULL) THEN
    RETURN jsonb_build_object(
      'totalUsers',0,'totalDrivers',0,'totalMerchants',0,'activeDrivers',0,
      'pendingVerifications',0,'totalDeliveries',0,'pendingOrders',0,
      'completedDeliveries',0,'totalRevenue',0,'revenueToday',0,
      'revenueThisMonth',0,'newUsersToday',0,'newUsersThisMonth',0);
  END IF;$a$,
       $i$  IF v_uid IS NULL THEN
    RETURN jsonb_build_object(
      'totalUsers',0,'totalDrivers',0,'totalMerchants',0,'activeDrivers',0,
      'pendingVerifications',0,'totalDeliveries',0,'pendingOrders',0,
      'completedDeliveries',0,'totalRevenue',0,'revenueToday',0,
      'revenueThisMonth',0,'newUsersToday',0,'newUsersThisMonth',0);
  END IF;
  -- 689: a signed-in caller without the code gets a refusal, not a
  -- dashboard of zeros that looks like "nothing is happening" (ADM-011).
  IF NOT public.has_permission('ANALYTICS_VIEW', NULL) THEN
    RAISE EXCEPTION 'Not authorized: ANALYTICS_VIEW has not been granted to you' USING ERRCODE = '42501';
  END IF;$i$),
      -- ─── get_or_create_grace: validate the user before inserting ───────
      ('public.get_or_create_grace(uuid)',
       $a$  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN$a$,
       $i$  -- 689: validate the user before inserting (ADM-013): a bogus id
  -- used to hit the grace_accounts FK as a 409.
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN$i$),
      -- ─── platform_collection_audit: refuse instead of a silent NULL ─────
      ('public.platform_collection_audit()',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;$a$,
       $i$  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 689: a signed-in caller gets a refusal, not a silent NULL that
  -- looks like "no data" (ADM-008). The gate stays owner-only by
  -- design; only the silence is fixed.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized: platform owner only' USING ERRCODE = '42501';
  END IF;$i$),
      -- ─── platform_settlement_audit: refuse instead of a silent NULL ─────
      ('public.platform_settlement_audit()',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;$a$,
       $i$  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 689: a signed-in caller gets a refusal, not a silent NULL that
  -- looks like "no data" (ADM-008). The gate stays owner-only by
  -- design; only the silence is fixed.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized: platform owner only' USING ERRCODE = '42501';
  END IF;$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '689 aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $m689$;

-- ─── get_admin_permissions: add an explicit 'is_admin' field (ADM-015) ──
-- 'authorized' is unchanged ("may view this record"). The two
-- 'authorized=false' returns share one text, so that anchor is
-- replaced twice (count 2, asserted); the 'authorized=true' return is
-- patched once.
DO $m689b$
DECLARE
  v_sig text := 'public.get_admin_permissions(uuid)';
  v_def text;
  v_false text := $a$'authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb$a$;
  v_true_anchor text := $a$  RETURN jsonb_build_object(
    'authorized', true,
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective)
  );$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_false, ''))) / length(v_false) <> 2 THEN
    RAISE EXCEPTION '689 aborted: false-return anchor not found exactly twice in %', v_sig;
  END IF;
  v_def := replace(v_def, v_false,
    $a$'authorized', false, 'is_admin', (public._is_owner_uid(p_admin_id) OR public._is_active_admin_uid(p_admin_id)), 'grants', '[]'::jsonb, 'effective', '[]'::jsonb$a$);
  IF (length(v_def) - length(replace(v_def, v_true_anchor, ''))) / length(v_true_anchor) <> 1 THEN
    RAISE EXCEPTION '689 aborted: true-return anchor not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def, v_true_anchor,
    $a$  RETURN jsonb_build_object(
    'authorized', true,
    'is_admin', (public._is_owner_uid(p_admin_id) OR public._is_active_admin_uid(p_admin_id)),
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective)
  );$a$);
  EXECUTE v_def;
END $m689b$;
