-- 676: the offer approval workflow can actually execute.
--
-- Live hole, proven in code (master 528a50f4): `_valid_approval_type`
-- (000_baseline:3366) accepts 'offer_approve' and 'offer_publish', the
-- approvals-center UI lists both types
-- (lib/features/admin/presentation/pages/admin_approvals_center_page.dart:36-37),
-- and `submit_approval_request` lets either be filed — but `_approval_apply`
-- (000_baseline:1329) has no WHEN branch for either, so deciding one raises
-- 'Unsupported request type'. The owner cannot approve or publish an offer
-- through the approvals center; the same failure hits every delegate. 658
-- already knew ("offer_approve and offer_publish are valid approval types
-- that _approval_apply rejects ... 658 does not change that") and left it.
--
-- Workaround today: the owner can toggle an offer live directly — the
-- "offers admin manage" policy (356) needs OFFER_CREATE + write scope, both
-- of which the owner passes — so no offer is stuck, only the moderated path
-- is dead. This migration restores the moderated path instead of removing
-- the types, because the types are the moderation surface: a merchant's
-- offer goes live only after the owner (or a delegate holding the code)
-- approves it in the center.
--
-- Fix: two small exec functions in the 658 family, `_offer_exec_approve`
-- and `_offer_exec_publish`, both gated by 658's `_exec_requires_grant`
-- (explicit grant only; the owner passes outright; a suspended admin is
-- refused outright by the 675 direction), plus the two missing WHEN
-- branches in `_approval_apply`, anchor-patched the 649/658 way.
--
-- Semantics, kept minimal on purpose: offers has no approval-status column
-- (only `is_active`), so approve and publish both resolve to "live now".
-- Approve sets `is_active = true`; publish additionally stamps `starts_at`
-- when it is NULL. Both write an audit row. A full pending_review workflow
-- (merchant offers start inactive, a status column, review rows) is a
-- follow-up needing the owner's decision, not part of this fix.
--
-- Pre-image: `_approval_apply` is the 000_baseline body; 649/651/658 never
-- rewrote it, so no md5 pin is recorded here — the DO block below enforces
-- the anchor count instead (one occurrence of the ELSE branch inside that
-- body), the same method 658 used for unpinned anchors. If prod drifted,
-- the migration aborts before changing anything.
-- Apply after 674 and 675 (queue order). Depends on 658
-- (`_exec_requires_grant`) and 652 (`_merchant_region_id` via
-- `_exec_requires_grant`'s region argument — the region is resolved here
-- with `_merchant_region_id`, already on master).
-- Rollback: supabase/rollback/676_offer_approval_exec_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public._exec_requires_grant(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '676 aborted: _exec_requires_grant missing (apply 658 first)';
  END IF;
  IF to_regprocedure('public._approval_apply(approval_requests,text)') IS NULL THEN
    RAISE EXCEPTION '676 aborted: _approval_apply missing';
  END IF;
  IF to_regprocedure('public._merchant_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '676 aborted: _merchant_region_id missing';
  END IF;
  IF position('/* 676 */' in pg_get_functiondef('public._approval_apply(approval_requests,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '676 aborted: _approval_apply already carries the 676 branches';
  END IF;
END
$a0$;

-- --------------------------------------------- offer execs (658 family) --

CREATE OR REPLACE FUNCTION public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the approver must hold OFFER_APPROVE (owner passes outright;
  -- a region-less merchant needs an unscoped grant, per 658/655).
  v_region_id := public._merchant_region_id(v_merchant_id);
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_APPROVE', v_region_id);
  UPDATE public.offers SET is_active = true WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_APPROVED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;
REVOKE ALL ON FUNCTION public._offer_exec_approve(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_approve(uuid, uuid, text) TO service_role;

CREATE OR REPLACE FUNCTION public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the publisher must hold OFFER_PUBLISH (owner passes outright).
  v_region_id := public._merchant_region_id(v_merchant_id);
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_PUBLISH', v_region_id);
  UPDATE public.offers
     SET is_active = true,
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_PUBLISHED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;
REVOKE ALL ON FUNCTION public._offer_exec_publish(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_publish(uuid, uuid, text) TO service_role;

-- --------------------------------------------- _approval_apply branches --

DO $patch$
DECLARE
  v_def text;
  v_sig constant text := 'public._approval_apply(approval_requests,text)';
  v_anchor constant text := E'    ELSE\n      RAISE EXCEPTION \'Unsupported request type\';\n  END CASE;';
  v_insert constant text := $i$    WHEN 'offer_approve' THEN /* 676 */
      PERFORM public._offer_exec_approve(
        auth.uid(),
        (v_payload->>'offer_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'offer_publish' THEN /* 676 */
      PERFORM public._offer_exec_publish(
        auth.uid(),
        (v_payload->>'offer_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

$i$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 676 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '676 aborted: anchor not found exactly once in _approval_apply - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 676 */' in v_def) = 0 THEN
    RAISE EXCEPTION '676 postcheck failed';
  END IF;
END
$patch$;
