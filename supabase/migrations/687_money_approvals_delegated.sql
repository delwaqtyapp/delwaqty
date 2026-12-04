-- 687: let non-owner admins do money approvals through their granted codes (ADM-005).
--
-- MONEY — this PR is BLOCKED on the owner's explicit approval. The gates
-- it opens were deliberate owner-only decisions (410 says so in so many
-- words: "Sensitive financial approval is OWNER-only. A normal admin is
-- never a substitute unless an explicit, separately-protected financial
-- role exists"). The "separately-protected financial role" now exists:
-- the FINANCIAL_* codes in the 49-code map, granted explicitly and
-- region-scoped. This PR prepares the delegation; it must NOT open
-- until the owner says money approvals may leave his hands.
--
-- What changes (owner OR holder of the mapped code, region-scoped):
--   approve_topup_request / reject_topup_request -> FINANCIAL_TOPUP_APPROVE,
--     checked against the request's region (two-stage: the code must be
--     held somewhere before the row loads, so a non-holder never learns
--     whether a request id exists; then the region-scoped check);
--   approve_settlement_request -> FINANCIAL_SETTLEMENT_APPROVE, same
--     two-stage shape against the settlement's region;
--   wallet_adjust / admin_direct_topup / admin_lookup_wallet_holder
--     -> FINANCIAL_WALLET_MANAGE, checked against the target account's
--     member region (via _ops_scope_region, so a region-less target
--     scopes to the root);
--   owner_list_commission_topups -> FINANCIAL_TOPUP_APPROVE to list
--     (name kept), with a per-row merchant-region scope filter, so a
--     delegate sees only the shops in their scope.
-- admin_review_payout already works for delegates (557) — untouched.
--
-- Kept exactly as they are: the self-approval blocks (a delegate may
-- never approve their own request/settlement), ALREADY_PROCESSED,
-- ALREADY_CREDITED idempotency, INSUFFICIENT_BALANCE, the audit writes
-- and the notifications. Denial codes are unchanged
-- (FORBIDDEN_OWNER_ONLY / FORBIDDEN) for non-holders, so existing
-- negative assertions still pass. Two new behaviours, both documented:
-- a delegate may never adjust or top up their OWN wallet (SELF_ADJUST)
-- — the approve flows already had SELF_APPROVAL; and audit/description
-- strings that hardcoded 'owner' now say 'admin' for delegate actors
-- ('Owner adjustment' -> 'Admin adjustment', 'Owner direct top-up
-- correction' -> 'Admin direct top-up correction', actor_role
-- 'owner' -> owner/admin by caller).
--
-- Anchor-patched in the 658 style: 15 anchors, each must occur exactly once
-- in its function, else the migration aborts. No BEGIN/COMMIT (470).
-- Depends on 658 (_exec_requires_grant is NOT used here — these RPCs
-- return jsonb error objects instead of raising, so the gate is a
-- has_permission check in the same style), 652 (_ops_scope_region),
-- 651 (has_permission), 358 (_region_in_scope).

DO $m687$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      -- ─── approve_topup_request: stage 1 (code held somewhere) ─────────
      ('public.approve_topup_request(uuid)',
       $a$  -- Sensitive financial approval is OWNER-only. A normal admin is never a
  -- substitute unless an explicit, separately-protected financial role exists.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      -- ─── approve_topup_request: stage 2 (code for the request's region) ─
      ('public.approve_topup_request(uuid)',
       $a$  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$a$,
       $i$  -- 687: a delegate approves only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$i$),
      -- ─── reject_topup_request: stage 1 ─────────────────────────────────
      ('public.reject_topup_request(uuid,text)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      -- ─── reject_topup_request: stage 2 ─────────────────────────────────
      ('public.reject_topup_request(uuid,text)',
       $a$  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$a$,
       $i$  -- 687: a delegate rejects only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;$i$),
      -- ─── approve_settlement_request: stage 1 ───────────────────────────
      ('public.approve_settlement_request(uuid)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_SETTLEMENT_APPROVE
  -- (in any region — the settlement's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$i$),
      -- ─── approve_settlement_request: stage 2 ───────────────────────────
      ('public.approve_settlement_request(uuid)',
       $a$  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;$a$,
       $i$  -- 687: a delegate approves only settlements in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE',
           public._ops_scope_region(s.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;$i$),
      -- ─── wallet_adjust: gate + self-adjust block ───────────────────────
      ('public.wallet_adjust(uuid,numeric,text)',
       $a$  if not public._is_owner_uid(v_caller) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  end if;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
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
  end if;$i$),
      -- ─── wallet_adjust: description no longer hardcodes 'Owner' ────────
      ('public.wallet_adjust(uuid,numeric,text)',
       $a$     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)$a$,
       $i$     'Admin adjustment' || coalesce(' - ' || p_note, ''), v_after)$i$),
      -- ─── admin_direct_topup: gate + self top-up block ──────────────────
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$  -- OWNER ONLY. This removes the prior (owner OR TOPUP_APPROVE-admin) gate that
  -- let any region admin credit any wallet without a request + approval.
  IF NOT public._is_owner_uid(v_caller) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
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
  END IF;$i$),
      -- ─── admin_direct_topup: description no longer hardcodes 'Owner' ───
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$     'Owner direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)$a$,
       $i$     'Admin direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)$i$),
      -- ─── admin_direct_topup: audit actor_role reflects the caller ──────
      ('public.admin_direct_topup(text,uuid,numeric,text)',
       $a$    jsonb_build_object('actor', v_caller, 'actor_role', 'owner',$a$,
       $i$    jsonb_build_object('actor', v_caller, 'actor_role',
      CASE WHEN public._is_owner_uid(v_caller) THEN 'owner' ELSE 'admin' END,$i$),
      -- ─── admin_lookup_wallet_holder: gate ──────────────────────────────
      ('public.admin_lookup_wallet_holder(uuid)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region. The lookup is audited (see below).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_WALLET_MANAGE',
           public._ops_scope_region(public._member_region_id(p_account_id)))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;$i$),
      -- ─── admin_lookup_wallet_holder: comment no longer says 'owner' ────
      ('public.admin_lookup_wallet_holder(uuid)',
       $a$  -- 610 F28 audit: an owner lookup exposes an arbitrary holder's identity$a$,
       $i$  -- 610 F28 audit: an admin lookup exposes an arbitrary holder's identity$i$),
      -- ─── owner_list_commission_topups: gate (name kept) ────────────────
      ('public.owner_list_commission_topups(text,integer)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$a$,
       $i$  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region). Rows are filtered per merchant region below, so a
  -- delegate sees only the shops in their scope.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$i$),
      -- ─── owner_list_commission_topups: per-row merchant-region filter ───
      ('public.owner_list_commission_topups(text,integer)',
       $a$    FROM (SELECT * FROM public.merchant_commission_topups WHERE p_status IS NULL OR status = p_status ORDER BY created_at DESC$a$,
       $i$    FROM (SELECT * FROM public.merchant_commission_topups WHERE (p_status IS NULL OR status = p_status)
          AND public._region_in_scope(auth.uid(), public._ops_scope_region(public._merchant_region_id(merchant_id))) ORDER BY created_at DESC$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '687 aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $m687$;
