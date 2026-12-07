-- 1097 — a captain's withdrawal is approved by the financial admin of the region that covers him,
-- and by the owner only while no such admin exists.
--
-- The owner's decision (2026-12-07): the financial admin of the captain's region approves. If there
-- is no financial admin right now, the owner executes it himself, as owner, until one is appointed.
--
-- Three things this file is careful about, because each is a way the rule could be wrong:
--
-- 1. "No financial admin exists" is a state, not an inference. It is
--    _financial_admins_covering(region) IS EMPTY, computed from the same two sources
--    has_permission reads - an explicit admin_permission_grants row for
--    FINANCIAL_SETTLEMENT_APPROVE whose region contains the captain's, or the level default set
--    _default_admin_permissions_for (875) - and filtered by _is_active_admin_uid. If the door read
--    one source and the report read another, the two would disagree the moment a grant is revoked
--    or an admin is deactivated, and the fallback would fire in one place and not the other.
--    Both read _captain_withdrawal_approval_state, so they cannot disagree.
--
-- 2. The fallback cannot be a bypass. The door asks the state, never the caller: if a financial
--    admin covers the region, the owner is refused, because the fallback is over for that region.
--    The owner does not get to assert the fallback while an admin exists.
--
-- 3. The audit record distinguishes the two approvers. withdrawal_requests.approval_source is
--    'financial_admin' or 'owner_no_financial_admin' on an approval, so "how much did the owner
--    approve personally before he appointed someone" is a query rather than an archaeology
--    project. The fallback ends by itself when a financial admin is appointed for the region: no
--    flag to flip, nothing to remember.
--
-- Several financial admins covering one region: any of them may approve. Nothing here requires a
-- particular one and nothing requires two, so two admins cannot deadlock a withdrawal.
--
-- Not in this file, deliberately: a small-amount auto-approval threshold. It was offered and not
-- answered, so it is not decided and it is not built.
--
-- Applies on top of 601/805/875 (the door and the permission sources). Anchored string surgery on
-- the body the target has: each anchor must appear exactly once or the file refuses and changes
-- nothing. No top-level BEGIN/COMMIT.

-- ─── 1. who is a financial admin covering this region ────────────────────────────────────
-- Mirrors has_permission's two grant sources and its region rule, for a named admin rather than
-- the caller. Owners are excluded: an owner is not a financial admin, and the fallback is the
-- owner's route.
CREATE OR REPLACE FUNCTION public._financial_admins_covering(p_region uuid)
 RETURNS uuid[] LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(array_agg(DISTINCT a.admin_id), '{}'::uuid[])
    FROM public.admin_region_assignments a
   WHERE p_region IS NOT NULL
     AND NOT public._is_owner_uid(a.admin_id)
     AND public._is_active_admin_uid(a.admin_id)
     AND public._region_in_scope(a.admin_id, p_region)
     AND (
       EXISTS (SELECT 1 FROM public.admin_permission_grants g
                WHERE g.admin_id = a.admin_id
                  AND g.permission = 'FINANCIAL_SETTLEMENT_APPROVE'
                  AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region)))
       OR 'FINANCIAL_SETTLEMENT_APPROVE' = ANY (public._default_admin_permissions_for(a.admin_id))
     );
$function$;
REVOKE ALL ON FUNCTION public._financial_admins_covering(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 2. the one function the door and the report both read ──────────────────────────────
CREATE OR REPLACE FUNCTION public._captain_withdrawal_approval_state(p_request_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
  v_admins uuid[];
BEGIN
  v_region := public._withdrawal_request_region(p_request_id);
  v_admins := public._financial_admins_covering(v_region);
  RETURN jsonb_build_object(
    'region', v_region,
    'admins', to_jsonb(v_admins),
    'state', CASE WHEN v_region IS NULL THEN 'region_unresolved'
                  WHEN array_length(v_admins, 1) IS NULL THEN 'owner_no_financial_admin'
                  ELSE 'financial_admin' END
  );
END;
$function$;
REVOKE ALL ON FUNCTION public._captain_withdrawal_approval_state(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 3. the door's predicate ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._may_approve_captain_withdrawal(p_uid uuid, p_request_id uuid)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_state jsonb;
BEGIN
  IF p_uid IS NULL THEN
    RETURN false;
  END IF;
  v_state := public._captain_withdrawal_approval_state(p_request_id);
  IF v_state->>'state' = 'financial_admin' THEN
    -- the fallback is over for this region: a covering financial admin, and only one of them
    RETURN p_uid::text IN (SELECT jsonb_array_elements_text(v_state->'admins'));
  END IF;
  IF v_state->>'state' = 'owner_no_financial_admin' THEN
    RETURN public._is_owner_uid(p_uid);
  END IF;
  RETURN false;  -- region_unresolved is refused earlier by the door, by name
END;
$function$;
REVOKE ALL ON FUNCTION public._may_approve_captain_withdrawal(uuid,uuid) FROM PUBLIC, anon, authenticated;

-- ─── 4. the record says which approver it was ───────────────────────────────────────────
ALTER TABLE public.withdrawal_requests ADD COLUMN IF NOT EXISTS approval_source text;
DO $ck$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.withdrawal_requests'::regclass
                    AND conname = 'withdrawal_requests_approval_source_check') THEN
    ALTER TABLE public.withdrawal_requests ADD CONSTRAINT withdrawal_requests_approval_source_check
      CHECK (approval_source IS NULL
             OR approval_source IN ('financial_admin', 'owner_no_financial_admin'));
  END IF;
END
$ck$;

-- ─── 5. the door: who may approve, and what the row records ─────────────────────────────
DO $p1$
DECLARE v_def text; v_new text;
  v_a constant text := $q$  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN$q$;
  v_r constant text := $q$  -- 1097: the approver is the financial admin of the region that covers the
  -- captain. While no such admin exists the owner approves, and the row records which of the two
  -- it was, so the two approvals never look identical in the ledger.
  IF auth.uid() IS NULL OR NOT public._may_approve_captain_withdrawal(auth.uid(), p_request_id) THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure);
  IF position('1097: the approver is the financial admin' in v_def) > 0 THEN
    RAISE NOTICE '1097: admin_review_withdrawal gate already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1097: admin_review_withdrawal anchor (the country-admin gate) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p1$;

DO $p2$
DECLARE v_def text; v_new text;
  v_a constant text := $q$           reviewed_by = auth.uid(), rejection_reason = NULL$q$;
  v_r constant text := $q$           reviewed_by = auth.uid(), rejection_reason = NULL,
           approval_source = public._captain_withdrawal_approval_state(p_request_id)->>'state'$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure);
  IF position('approval_source = public._captain_withdrawal_approval_state' in v_def) > 0 THEN
    RAISE NOTICE '1097: admin_review_withdrawal approval record already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1097: admin_review_withdrawal anchor (the approval UPDATE) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p2$;

-- ─── 6. postchecks: the catalog, not this file's intentions ────────────────────────────
DO $post$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._financial_admins_covering(uuid)') IS NULL
     OR to_regprocedure('public._captain_withdrawal_approval_state(uuid)') IS NULL
     OR to_regprocedure('public._may_approve_captain_withdrawal(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1097 postcheck: one of the three functions is missing';
  END IF;

  v_def := pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure);
  IF position('_may_approve_captain_withdrawal(auth.uid(), p_request_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door does not ask the approver predicate';
  END IF;
  IF position('_is_country_admin_uid(auth.uid())' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door still gates on _is_country_admin_uid';
  END IF;
  IF position('approval_source = public._captain_withdrawal_approval_state' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the approval does not record which approver it was';
  END IF;
  IF position('FINANCIAL_SETTLEMENT_APPROVE' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the permission check left the door; it must stay as the server''s own statement of what the action needs';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'withdrawal_requests'
                    AND column_name = 'approval_source') THEN
    RAISE EXCEPTION '1097 postcheck: withdrawal_requests.approval_source is missing';
  END IF;
END
$post$;
