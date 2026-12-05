-- Rollback for 687: all seven money RPCs go back to owner-only
-- (ADM-005 returns). Reverses the fifteen 687 anchors. No BEGIN/COMMIT.
-- After this rollback, only the owner can approve top-ups / settlements,
-- adjust or top up wallets, look up holders, or list commission top-ups.

DO $rollback687$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.approve_topup_request(uuid)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  -- Sensitive financial approval is OWNER-only. A normal admin is never a
  -- substitute unless an explicit, separately-protected financial role exists.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      ('public.approve_topup_request(uuid)',
       $a$  -- 687: a delegate approves only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$a$,
       $i$  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$i$),
      ('public.reject_topup_request(uuid,text)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      ('public.reject_topup_request(uuid,text)',
       $a$  -- 687: a delegate rejects only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$a$,
       $i$  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$i$),
      ('public.approve_settlement_request(uuid)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_SETTLEMENT_APPROVE
  -- (in any region — the settlement's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$i$),
      ('public.approve_settlement_request(uuid)',
       $a$  -- 687: a delegate approves only settlements in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE',
           public._ops_scope_region(s.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;$a$,
       $i$  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;$i$),
      ('public.wallet_adjust(uuid,numeric,text)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region. The code gate runs first, so a non-holder
  -- still gets FORBIDDEN_OWNER_ONLY; a holder may never adjust their
  -- own wallet (SELF_ADJUST).
  if not public._is_owner_uid(v_caller) then
    if not public.has_permission('FINANCIAL_WALLET_MANAGE',
          public._ops_scope_region(public._member_region_id(p_account_id))) then
      return jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
    end if;
    if p_account_id = v_caller then
      return jsonb_build_object('ok', false, 'code', 'SELF_ADJUST');
    end if;
  end if;$a$,
       $i$  if not public._is_owner_uid(v_caller) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  end if;$i$),
      ('public.wallet_adjust(uuid,numeric,text)',
       $a$     'Admin adjustment' || coalesce(' - ' || p_note, ''), v_after)$a$,
       $i$     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)$i$),
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region (the prior owner-only gate removed a
  -- TOPUP_APPROVE gate that let any region admin credit any wallet
  -- without a request + approval). The code gate runs first, so a
  -- non-holder still gets FORBIDDEN_OWNER_ONLY; a holder may never
  -- top up their own wallet (SELF_ADJUST).
  IF NOT public._is_owner_uid(v_caller) THEN
    IF NOT public.has_permission('FINANCIAL_WALLET_MANAGE',
          public._ops_scope_region(public._member_region_id(p_account_id))) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
    END IF;
    IF p_account_id = v_caller THEN
      RETURN jsonb_build_object('ok', false, 'code', 'SELF_ADJUST');
    END IF;
  END IF;$a$,
       $i$  -- OWNER ONLY. This removes the prior (owner OR TOPUP_APPROVE-admin) gate that
  -- let any region admin credit any wallet without a request + approval.
  IF NOT public._is_owner_uid(v_caller) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$     'Admin direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)$a$,
       $i$     'Owner direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)$i$),
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$    jsonb_build_object('actor', v_caller, 'actor_role',
      CASE WHEN public._is_owner_uid(v_caller) THEN 'owner' ELSE 'admin' END,$a$,
       $i$    jsonb_build_object('actor', v_caller, 'actor_role', 'owner',$i$),
      ('public.admin_lookup_wallet_holder(uuid)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region. The lookup is audited (see below).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_WALLET_MANAGE',
           public._ops_scope_region(public._member_region_id(p_account_id)))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      ('public.admin_lookup_wallet_holder(uuid)',
       $a$  -- 610 F28 audit: an admin lookup exposes an arbitrary holder's identity$a$,
       $i$  -- 610 F28 audit: an owner lookup exposes an arbitrary holder's identity$i$),
      ('public.owner_list_commission_topups(text,integer)',
       $a$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region). Rows are filtered per merchant region below, so a
  -- delegate sees only the shops in their scope.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$i$),
      ('public.owner_list_commission_topups(text,integer)',
       $a$    FROM (SELECT * FROM public.merchant_commission_topups WHERE (p_status IS NULL OR status = p_status)
          AND public._region_in_scope(auth.uid(), public._ops_scope_region(public._merchant_region_id(merchant_id))) ORDER BY created_at DESC$a$,
       $i$    FROM (SELECT * FROM public.merchant_commission_topups WHERE p_status IS NULL OR status = p_status ORDER BY created_at DESC$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '687 rollback aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $rollback687$;
