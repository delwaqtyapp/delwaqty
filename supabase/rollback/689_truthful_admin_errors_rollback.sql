-- Rollback for 689: the member lists go back to silent empty sets, the
-- metrics go back to all zeros, the audit RPCs go back to a silent
-- NULL, get_or_create_grace goes back to inserting before validating,
-- and get_admin_permissions loses the 'is_admin' field (ADM-008/011/
-- 013/015 return). The ADM-012 Dart patch must be reverted in the
-- same PR. No BEGIN/COMMIT.

DO $rollback689$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamp with time zone,uuid,integer,integer)',
       $a$  -- 689: a signed-in caller without the code gets a refusal, not an
  -- empty list that looks like "no members" (ADM-011).
  IF NOT (public._is_owner_uid(v_uid) OR public.has_permission('MEMBER_VIEW', NULL)) THEN
    RAISE EXCEPTION 'Not authorized: MEMBER_VIEW has not been granted to you' USING ERRCODE = '42501';
  END IF;$a$,
       $i$  IF NOT (public._is_owner_uid(v_uid) OR public.has_permission('MEMBER_VIEW', NULL)) THEN
    RETURN;
  END IF;$i$),
      ('public.list_members(text,text,text,uuid,timestamp with time zone,integer)',
       $a$  -- 689: a signed-in caller without the code gets a refusal, not an
  -- empty list that looks like "no members" (ADM-011).
  IF NOT public.has_permission('MEMBER_VIEW', NULL) THEN
    RAISE EXCEPTION 'Not authorized: MEMBER_VIEW has not been granted to you' USING ERRCODE = '42501';
  END IF;$a$,
       $i$  IF NOT public.has_permission('MEMBER_VIEW', NULL) THEN
    RETURN;
  END IF;$i$),
      ('public.admin_dashboard_metrics()',
       $a$  IF v_uid IS NULL THEN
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
  END IF;$a$,
       $i$  IF v_uid IS NULL OR NOT public.has_permission('ANALYTICS_VIEW', NULL) THEN
    RETURN jsonb_build_object(
      'totalUsers',0,'totalDrivers',0,'totalMerchants',0,'activeDrivers',0,
      'pendingVerifications',0,'totalDeliveries',0,'pendingOrders',0,
      'completedDeliveries',0,'totalRevenue',0,'revenueToday',0,
      'revenueThisMonth',0,'newUsersToday',0,'newUsersThisMonth',0);
  END IF;$i$),
      ('public.get_or_create_grace(uuid)',
       $a$  -- 689: validate the user before inserting (ADM-013): a bogus id
  -- used to hit the grace_accounts FK as a 409.
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN$a$,
       $i$  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN$i$),
      ('public.platform_collection_audit()',
       $a$  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 689: a signed-in caller gets a refusal, not a silent NULL that
  -- looks like "no data" (ADM-008).
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized: platform owner only' USING ERRCODE = '42501';
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;$i$),
      ('public.platform_settlement_audit()',
       $a$  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 689: a signed-in caller gets a refusal, not a silent NULL that
  -- looks like "no data" (ADM-008).
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized: platform owner only' USING ERRCODE = '42501';
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '689 rollback aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $rollback689$;

DO $rollback689b$
DECLARE
  v_sig text := 'public.get_admin_permissions(uuid)';
  v_def text;
  v_false text := $a$'authorized', false, 'is_admin', (public._is_owner_uid(p_admin_id) OR public._is_active_admin_uid(p_admin_id)), 'grants', '[]'::jsonb, 'effective', '[]'::jsonb$a$;
  v_true_anchor text := $a$  RETURN jsonb_build_object(
    'authorized', true,
    'is_admin', (public._is_owner_uid(p_admin_id) OR public._is_active_admin_uid(p_admin_id)),
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective)
  );$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_false, ''))) / length(v_false) <> 2 THEN
    RAISE EXCEPTION '689 rollback aborted: false-return anchor not found exactly twice in %', v_sig;
  END IF;
  v_def := replace(v_def, v_false,
    $a$'authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb$a$);
  IF (length(v_def) - length(replace(v_def, v_true_anchor, ''))) / length(v_true_anchor) <> 1 THEN
    RAISE EXCEPTION '689 rollback aborted: true-return anchor not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def, v_true_anchor,
    $a$  RETURN jsonb_build_object(
    'authorized', true,
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective)
  );$a$);
  EXECUTE v_def;
END $rollback689b$;
