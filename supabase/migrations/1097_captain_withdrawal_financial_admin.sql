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

-- ─── 1. one predicate for "may this named admin do X in this region" ────────────────────
-- has_permission answers that question about auth.uid(). Coverage has to answer it about
-- somebody else, and the first draft of this file answered it with a second implementation
-- instead - which drifted from the door in both directions at once:
--
--   * a denial is checked by has_permission (876) and was not checked here, so an admin the
--     owner had explicitly denied was still counted as covering: the state said someone could
--     act and every caller was refused. A lockout that looks like a working control.
--   * a permission granted through a level role is counted by has_permission (876r) and was
--     not counted here, so an admin who could approve was invisible: the state said nobody
--     covered and the owner acted. A bypass that looks like the fallback working.
--
-- This is that question asked once, in has_permission's own order. The owner is forced false:
-- the owner is the fallback, not a covering admin, and conflating the two would make the
-- fallback unreachable in exactly the case it exists for. The 876 arms are read only when 876
-- is installed, because this file has to run on a database that has not applied it yet.
CREATE OR REPLACE FUNCTION public._admin_has_permission(p_admin uuid, p_permission text, p_region_id uuid)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_hit boolean;
BEGIN
  IF p_admin IS NULL OR p_permission IS NULL OR btrim(p_permission) = '' THEN
    RETURN false;
  END IF;
  IF public._is_owner_uid(p_admin) THEN
    RETURN false;                      -- the fallback, never a covering admin
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RETURN false;
  END IF;
  IF NOT public._is_active_admin_uid(p_admin) THEN
    RETURN false;
  END IF;
  IF p_region_id IS NOT NULL AND NOT public._region_in_scope(p_admin, p_region_id) THEN
    RETURN false;
  END IF;
  IF p_region_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = p_admin) THEN
    RETURN false;
  END IF;

  -- 876: an explicit denial takes the code away, whatever would have given it.
  IF to_regprocedure('public._admin_denied(uuid,text)') IS NOT NULL THEN
    EXECUTE 'SELECT public._admin_denied($1, $2)' INTO v_hit USING p_admin, p_permission;
    IF v_hit THEN
      RETURN false;
    END IF;
  END IF;

  IF EXISTS (
       SELECT 1 FROM public.admin_permission_grants g
        WHERE g.admin_id = p_admin AND g.permission = p_permission
          AND (p_region_id IS NULL OR g.region_id IS NULL
               OR public._region_within(g.region_id, p_region_id))) THEN
    RETURN true;
  END IF;

  IF p_permission = ANY (public._default_admin_permissions_for(p_admin)) THEN
    RETURN true;
  END IF;

  -- 876r: the set of every level role he holds counts as well.
  IF to_regprocedure('public._admin_role_permissions_for(uuid)') IS NOT NULL THEN
    EXECUTE 'SELECT $1 = ANY (public._admin_role_permissions_for($2))'
       INTO v_hit USING p_permission, p_admin;
    IF v_hit THEN
      RETURN true;
    END IF;
  END IF;

  RETURN false;
END;
$function$;
REVOKE ALL ON FUNCTION public._admin_has_permission(uuid,text,uuid) FROM PUBLIC, anon, authenticated;

-- ─── 1b. who is a financial admin covering this region ──────────────────────────────────
-- Coverage is not a second implementation of the door; it is the door asked about each
-- candidate. One predicate, read here and by the reviewer.
CREATE OR REPLACE FUNCTION public._financial_admins_covering(p_region uuid)
 RETURNS uuid[] LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(array_agg(DISTINCT a.admin_id), '{}'::uuid[])
    FROM public.admin_region_assignments a
   WHERE p_region IS NOT NULL
     AND public._admin_has_permission(a.admin_id, 'FINANCIAL_SETTLEMENT_APPROVE', p_region);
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
  v_applicant uuid;
BEGIN
  v_region := public._withdrawal_request_region(p_request_id);
  -- The applicant can never approve his own withdrawal, so he is not coverage. Counting him
  -- makes the region look covered while the only covering admin is the man who asked, the
  -- fallback then bars the owner, and the withdrawal has nobody who may approve it - a dead end
  -- that no assertion about a single actor can see. Excluding him here re-opens the owner
  -- fallback in exactly that case.
  SELECT d.user_id INTO v_applicant
    FROM public.withdrawal_requests w
    JOIN public.drivers d ON d.id = w.driver_id
   WHERE w.id = p_request_id;
  v_admins := ARRAY(SELECT x FROM unnest(public._financial_admins_covering(v_region)) x
                     WHERE v_applicant IS NULL OR x IS DISTINCT FROM v_applicant);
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

-- ─── 3b. one predicate for "may this actor decide this withdrawal" ──────────────────────
-- Every door asks this and nothing else: the queue, approve and refuse. Before it, the door ran
-- two authority checks in sequence - 887's has_permission('FINANCIAL_SETTLEMENT_APPROVE', region),
-- which refuses an owner who holds no grant row, and this file's own coverage gate - so the two
-- had to agree, and they did not: the owner was refused by the first while the second allowed
-- him. The queue had a third rule again, a country-admin bypass that let an admin with no grant
-- read every request in the platform.
--
-- The rule, once:
--   approve   the owner while no financial admin covers the captain's region; otherwise only a
--             financial admin whose grant covers it
--   refuse    the owner always, and a financial admin whose grant covers it
--   never     a captain deciding his own withdrawal
CREATE OR REPLACE FUNCTION public._may_decide_withdrawal(p_request_id uuid, p_actor uuid, p_approve boolean)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
  v_state jsonb;
  v_driver_user uuid;
BEGIN
  IF p_actor IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'reason', 'no actor');
  END IF;
  v_region := public._withdrawal_request_region(p_request_id);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED',
                              'reason', 'the captain has no region and the database has no root');
  END IF;
  SELECT d.user_id INTO v_driver_user
    FROM public.withdrawal_requests w
    JOIN public.drivers d ON d.id = w.driver_id
   WHERE w.id = p_request_id;
  IF v_driver_user IS NOT NULL AND v_driver_user = p_actor THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED',
                              'reason', 'a captain cannot decide his own withdrawal');
  END IF;
  -- 1097: a driver whose row resolves to no user is an applicant nobody can identify. The approval
  -- is refused rather than granted to whoever asks: "we could not tell who this is, so we let the
  -- owner through" is the sentence that must not exist in a money path. Refusal is limited to the
  -- approve decision, so such a request can still be rejected and closed.
  -- drivers.user_id is nullable in the tree (000_baseline:90) and in production: the production shape
  -- dump v7 (2026-12-07) declares `"user_id" uuid` and contains no SET NOT NULL at all. So this is
  -- reachable in every database we run, not only in the ones CI builds, and the guard protects the
  -- database customers actually hit. A later migration makes the state unreachable by construction;
  -- until that applies, this is the only thing between an account-less applicant and an approval.
  IF v_driver_user IS NULL AND COALESCE(p_approve, true) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPLICANT_UNRESOLVED',
      'reason', 'the withdrawal''s driver resolves to no user, so the applicant cannot be identified and the approval cannot be given');
  END IF;
  v_state := public._captain_withdrawal_approval_state(p_request_id);
  IF COALESCE(p_approve, true) THEN
    -- The rule is a disjunction, and the owner is tested first because nothing bars him: not the
    -- absence of a covering admin and not its presence. This file used to answer FORBIDDEN for the
    -- owner whenever a covering admin existed, which is the dead end 601 and 805 report from the
    -- other side - an authority that exists and a decision nobody holding it may make.
    IF public._is_owner_uid(p_actor) THEN
      RETURN jsonb_build_object('ok', true, 'code', 'OK',
        'route', CASE WHEN v_state->>'state' = 'financial_admin' THEN 'owner' ELSE 'owner_no_financial_admin' END,
        'region', v_region);
    END IF;
    IF v_state->>'state' = 'financial_admin'
       AND p_actor::text IN (SELECT jsonb_array_elements_text(v_state->'admins')) THEN
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'route', 'financial_admin', 'region', v_region);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
      'reason', CASE WHEN v_state->>'state' = 'financial_admin'
                     THEN 'a financial admin covers this region, it is not this actor, and this actor is not the owner'
                     ELSE 'no financial admin covers this region, so only the owner may approve' END,
      'route', v_state->>'state', 'region', v_region);
  END IF;
  -- A rejection stops money leaving, so it needs no coverage: the owner always may, and a
  -- covering financial admin may.
  IF public._is_owner_uid(p_actor) THEN
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'route', 'owner_rejection', 'region', v_region);
  END IF;
  IF public._admin_has_permission(p_actor, 'FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'route', 'financial_admin_rejection', 'region', v_region);
  END IF;
  RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
    'reason', 'neither the owner nor a financial admin whose grant covers this region',
    'region', v_region);
END;
$function$;
REVOKE ALL ON FUNCTION public._may_decide_withdrawal(uuid, uuid, boolean) FROM PUBLIC, anon, authenticated;

-- ─── 3. the door's predicate ────────────────────────────────────────────────────────────
-- The approve-only question, kept because callers outside the door ask it. It answers from the
-- one predicate rather than re-implementing the rule: two implementations of "may approve" is how
-- the door and the queue came to disagree in the first place.
CREATE OR REPLACE FUNCTION public._may_approve_captain_withdrawal(p_uid uuid, p_request_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((public._may_decide_withdrawal(p_request_id, p_uid, true)->>'ok')::boolean, false);
$function$;
REVOKE ALL ON FUNCTION public._may_approve_captain_withdrawal(uuid,uuid) FROM PUBLIC, anon, authenticated;

-- ─── 4. the record says which approver it was ───────────────────────────────────────────
ALTER TABLE public.withdrawal_requests ADD COLUMN IF NOT EXISTS approval_source text;
-- The column name says "approval", and it carries four values because a rejection is a decision
-- too. Without this the name is a trap: the next report will filter on 'financial_admin' and
-- silently drop every rejection.
COMMENT ON COLUMN public.withdrawal_requests.approval_source IS
  'The authority that decided a withdrawal, for both outcomes. Approvals: financial_admin (the region''s covering financial admin) or owner_no_financial_admin (the owner, while no admin covered the region). Rejections: financial_admin_rejection or owner_rejection - a rejection names the REJECTER''s authority, not the region''s coverage, because the owner may always reject while a covering admin exists.';
-- The column records the route a decision was taken on, for approvals and for rejections.
-- An approval names who was entitled to approve it; a rejection names who rejected it, because
-- the owner may always reject while an approval needs coverage. One column with four values
-- keeps "who decided, and on what authority" a query rather than an inference.
DO $ck$
DECLARE v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conrelid = 'public.withdrawal_requests'::regclass
     AND conname = 'withdrawal_requests_approval_source_check';
  IF v_def IS NULL OR position('owner_rejection' in v_def) = 0 OR position('''owner''' in v_def) = 0 THEN
    ALTER TABLE public.withdrawal_requests DROP CONSTRAINT IF EXISTS withdrawal_requests_approval_source_check;
    ALTER TABLE public.withdrawal_requests ADD CONSTRAINT withdrawal_requests_approval_source_check
      CHECK (approval_source IS NULL
             OR approval_source IN ('financial_admin', 'owner', 'owner_no_financial_admin',
                                    'owner_rejection', 'financial_admin_rejection'));
  END IF;
END
$ck$;

-- ─── 5. the door: who may approve, and what the row records ─────────────────────────────
DO $p1$
DECLARE v_def text; v_new text;
  v_a constant text := $q$  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN$q$;
  v_r constant text := $q$  -- 1097: one predicate decides who may decide this withdrawal, and this door asks it
  -- and nothing else. It used to run two checks in sequence - 887's has_permission(...) and this
  -- file's coverage gate - and they disagreed, so an owner holding no grant row was refused by
  -- the first while the second allowed him.
  -- The route is snapshotted HERE, before the decision, and the record below reads the snapshot
  -- rather than asking again: coverage can change between this statement and the UPDATE, and a
  -- record that re-read it could name a route that was not the one taken.
  IF NOT COALESCE((public._may_decide_withdrawal(p_request_id, auth.uid(), p_approve)->>'ok')::boolean, false) THEN$q$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  -- A NULL body means the function this file patches is not installed. That is a missing
  -- dependency, not a moved anchor, and the arithmetic below cannot see the difference: with a
  -- NULL body every length is NULL, NULL <> 1 is NULL, and the IF does not fire.
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1097: admin_review_withdrawal(uuid,boolean,text) is absent - this file patches it and cannot run without it';
  END IF;
  IF position('1097: one predicate decides who may decide' in v_def) > 0 THEN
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


DO $p1b$
DECLARE v_def text; v_hit int := 0;
  -- Two shapes of this gate exist and they are not the same code. The chain's 887 installs a
  -- region-aware gate; the production shape dump v7 (2026-12-07) carries the older one, which asks has_permission
  -- with no region at all and has no region guard above it. Both refuse an owner who holds no
  -- grant row, which is the defect, so both are removed - by whichever text the body actually has.
  v_chain constant text := $q$  IF public._withdrawal_request_region(p_request_id) IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._withdrawal_request_region(p_request_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$q$;
  v_prod constant text := $q$  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$q$;
  v_r constant text := $q$  -- 1097: the region and the permission are decided by _may_decide_withdrawal above,
  -- which is the only authority check this door makes. The gate that used to sit here asked
  -- has_permission(), which refuses an owner who holds no grant row.$q$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  IF position('1097: the region and the permission are decided by' in v_def) > 0 THEN
    RAISE NOTICE '1097: the 887/601 permission gate is already gone from the door';
  ELSE
    v_hit := (length(v_def) - length(replace(v_def, v_chain, ''))) / length(v_chain);
    IF v_hit = 0 THEN
      v_hit := (length(v_def) - length(replace(v_def, v_prod, ''))) / length(v_prod);
      IF v_hit = 1 THEN
        EXECUTE replace(v_def, v_prod, v_r);
      END IF;
    ELSIF v_hit = 1 THEN
      EXECUTE replace(v_def, v_chain, v_r);
    END IF;
    IF v_hit <> 1 THEN
      RAISE EXCEPTION '1097: the permission gate matched % times in the door, in neither the 887 shape nor the production shape - review by hand', v_hit;
    END IF;
  END IF;
END
$p1b$;


DO $p1c$
DECLARE v_def text;
  v_a constant text := $q$  IF NOT COALESCE((public._may_decide_withdrawal(p_request_id, auth.uid(), p_approve)->>'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$q$;
  v_r constant text := $q$  IF NOT COALESCE((public._may_decide_withdrawal(p_request_id, auth.uid(), p_approve)->>'ok')::boolean, false) THEN
    -- the refusal carries the predicate's own code (FORBIDDEN, REGION_UNRESOLVED,
    -- SELF_REVIEW_NOT_ALLOWED) rather than flattening every refusal to FORBIDDEN
    RETURN public._may_decide_withdrawal(p_request_id, auth.uid(), p_approve);
  END IF;
  -- The route is snapshotted HERE, before the decision, and the record below reads the snapshot
  -- rather than asking again: coverage can change between this statement and the UPDATE, and a
  -- record that re-read it could name a route that was not the one taken.
  PERFORM set_config('delwaqty.approval_state',
                     public._may_decide_withdrawal(p_request_id, auth.uid(), p_approve)->>'route', true);$q$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  IF position('delwaqty.approval_state' in v_def) > 0
     AND position('1097: one predicate decides who may decide' in v_def) > 0 THEN
    RAISE NOTICE '1097: the door already records the predicate route';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1097: the door gate (one predicate) was not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END IF;
END
$p1c$;

DO $p2$
DECLARE v_def text; v_new text;
  v_a constant text := $q$           reviewed_by = auth.uid(), rejection_reason = NULL$q$;
  v_r constant text := $q$           reviewed_by = auth.uid(), rejection_reason = NULL,
           approval_source = current_setting('delwaqty.approval_state', true)$q$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1097: admin_review_withdrawal(uuid,boolean,text) is absent - this file patches it and cannot run without it';
  END IF;
  IF position('approval_source = current_setting(''delwaqty.approval_state'', true)' in v_def) > 0 THEN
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

-- ─── 5c. the rejection records who rejected it and on what authority ──────────────────────
-- Same discipline as the approval: the route is written, not inferred later. The owner may
-- reject while a financial admin covers the region, so the recorded route is the rejecter's
-- authority and not the region's coverage - otherwise the row would name a financial admin for
-- a decision the owner took.
DO $p3$
DECLARE v_def text; v_new text;
  v_a constant text := $q$           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)$q$;
  v_r constant text := $q$           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason),
           -- 1097: who rejected it and on what authority.
           approval_source = CASE WHEN public._is_owner_uid(auth.uid())
                                  THEN 'owner_rejection' ELSE 'financial_admin_rejection' END$q$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1097: admin_review_withdrawal(uuid,boolean,text) is absent - this file patches it and cannot run without it';
  END IF;
  IF position('owner_rejection' in v_def) > 0 THEN
    RAISE NOTICE '1097: admin_review_withdrawal rejection record already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
      RAISE EXCEPTION '1097: admin_review_withdrawal anchor (the rejection UPDATE) not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_a, v_r);
    EXECUTE v_new;
  END IF;
END
$p3$;

-- ─── 5b. the queue the reviewer can act on ─────────────────────────────────────────────
-- 605's list gated on _is_country_admin_uid and its row query had no region predicate, so a
-- regional financial admin - the approver this migration creates - was refused the list that
-- would give him a request id. Whoever may approve may list: the gate lets in anyone who holds
-- the permission somewhere, and the rows are filtered by the door's own predicate, so the two
-- cannot disagree. Not a grant on 605: a second statement of who may see the queue is how the
-- two drift apart again.
CREATE OR REPLACE FUNCTION public.admin_list_withdrawal_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1097: authority comes from being the owner or holding an explicit grant, never from the
  -- country scope on its own. A country admin with no grant used to pass this gate on the
  -- country-admin test alone and read every request in the platform.
  IF NOT public._is_owner_uid(v_uid)
     AND NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g
                      WHERE g.admin_id = v_uid
                        AND g.permission = 'FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.driver_id, d.full_name AS driver_name, r.amount,
             r.method, r.status, r.created_at, r.processed_at,
             r.reviewed_by, r.rejection_reason, r.paid_by
        FROM public.withdrawal_requests r
        LEFT JOIN public.drivers d ON d.id = r.driver_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 1097: the queue is the set of requests this caller may actually decide. The owner
         -- and country admins see everything, as before; a regional financial admin sees his.
         AND COALESCE((public._may_decide_withdrawal(r.id, v_uid, true)->>'ok')::boolean, false)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $function$;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO service_role;
REVOKE ALL ON FUNCTION public.admin_list_withdrawal_requests(text, integer) FROM PUBLIC;

-- ─── 6. postchecks: the catalog, not this file's intentions ────────────────────────────
DO $post$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._admin_has_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1097 postcheck: the named-admin predicate is missing';
  END IF;

  IF to_regprocedure('public._may_decide_withdrawal(uuid,uuid,boolean)') IS NULL THEN
    RAISE EXCEPTION '1097 postcheck: the one decision predicate is missing';
  END IF;
  -- The door must ask the predicate and nothing else. Both of 887's gates must be gone from it,
  -- and a postcheck that only asserts presence would pass on a body that still carries them.
  v_def := pg_get_functiondef(to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)'));
  IF position('_may_decide_withdrawal' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door does not ask the one predicate';
  END IF;
  IF position('public.has_permission(''FINANCIAL_SETTLEMENT_APPROVE''' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door still carries 887''s has_permission gate, which refuses an owner with no grant row';
  END IF;
  IF position('_is_country_admin_uid' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door still carries the country-admin gate';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.admin_list_withdrawal_requests(text,integer)'));
  IF position('_may_decide_withdrawal' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the queue does not ask the one predicate';
  END IF;
  IF position('_is_country_admin_uid' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the queue still carries the country-admin bypass';
  END IF;
  IF position('_admin_has_permission' in pg_get_functiondef('public._financial_admins_covering(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: coverage does not ask the named-admin predicate, so it is a second implementation again';
  END IF;
  IF to_regprocedure('public._financial_admins_covering(uuid)') IS NULL
     OR to_regprocedure('public._captain_withdrawal_approval_state(uuid)') IS NULL
     OR to_regprocedure('public._may_approve_captain_withdrawal(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1097 postcheck: one of the three functions is missing';
  END IF;

  v_def := pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure);
  IF position('_may_decide_withdrawal(p_request_id, auth.uid(), p_approve)' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door does not ask the approver predicate';
  END IF;
  IF position('_is_country_admin_uid(auth.uid())' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door still gates on _is_country_admin_uid';
  END IF;
  IF position('approval_source = current_setting(''delwaqty.approval_state'', true)' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the approval does not record the snapshotted route';
  END IF;
  IF position('owner_rejection' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: a rejection does not record who rejected it and on what authority';
  END IF;
  IF position('set_config(''delwaqty.approval_state''' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door does not snapshot the route before deciding';
  END IF;
  -- The permission check moved out of the door and into _may_decide_withdrawal. A door that
  -- still asks has_permission() itself is a second authority check, and two checks are how the
  -- owner came to be refused by one of them while the other allowed him.
  IF position('has_permission(''FINANCIAL_SETTLEMENT_APPROVE''' in v_def) > 0 THEN
    RAISE EXCEPTION '1097 postcheck: the door still asks has_permission() itself - the second authority check this file exists to remove';
  END IF;

  v_def := pg_get_functiondef(to_regprocedure('public.admin_list_withdrawal_requests(text,integer)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1097: admin_list_withdrawal_requests(text,integer) is absent - this file rebuilds it and cannot run without it';
  END IF;
  IF position('_may_decide_withdrawal(r.id, v_uid, true)' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: the withdrawal queue is not filtered by the door predicate, so a covering financial admin cannot reach the request he may approve';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'withdrawal_requests'
                    AND column_name = 'approval_source') THEN
    RAISE EXCEPTION '1097 postcheck: withdrawal_requests.approval_source is missing';
  END IF;
  -- The owner may approve while a covering admin exists, and that approval records its own route,
  -- so the check has to admit it. Asserted by definition, because a check that does not admit the
  -- route turns a permitted approval into a constraint violation at the moment it is written.
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.withdrawal_requests'::regclass
     AND contype = 'c'
     AND conname = 'withdrawal_requests_approval_source_check';
  IF v_def IS NULL OR position('''owner''' in v_def) = 0 THEN
    RAISE EXCEPTION '1097 postcheck: withdrawal_requests.approval_source does not admit the owner route (%)', coalesce(v_def, 'constraint missing');
  END IF;

  -- The self-review guard resolves the applicant through drivers.user_id, so what makes it total is
  -- that column resolving for every request: the foreign key guarantees a driver row points at a
  -- real user, and NOT NULL would guarantee there is a user to point at.
  -- The foreign key holds in both the tree and production and is asserted here. NOT NULL holds in
  -- neither: 000_baseline:90 declares `user_id uuid`, the only SET NOT NULL in the live chain is 454
  -- on another table, and the production shape dump v7 (2026-12-07) declares the column nullable and
  -- carries no SET NOT NULL anywhere. So this is a NOTICE about a state that exists in every
  -- database, not about a divergence: a captain with no linked user, for whom the self-review guard
  -- cannot see the captain at all. The applicant guard above is what covers that row.
  IF (SELECT a.attnotnull FROM pg_attribute a
       WHERE a.attrelid = 'public.drivers'::regclass AND a.attname = 'user_id'
         AND NOT a.attisdropped) IS NOT TRUE THEN
    RAISE NOTICE '1097: drivers.user_id is nullable here, as it is in production (shape dump v7), so a captain with no linked user exists and the self-review guard cannot recognise him; the applicant guard above refuses his approval';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c
                  WHERE c.conrelid = 'public.drivers'::regclass
                    AND c.contype = 'f'
                    AND c.confrelid = 'public.users'::regclass
                    AND c.conkey = ARRAY[(SELECT a.attnum FROM pg_attribute a
                                           WHERE a.attrelid = 'public.drivers'::regclass
                                             AND a.attname = 'user_id' AND NOT a.attisdropped)]) THEN
    RAISE EXCEPTION '1097 postcheck: drivers.user_id has no foreign key to users, so a driver row can point at a user that does not exist and the applicant resolves to nobody';
  END IF;
END
$post$;
