-- 745: offers go live only after admin approval (D-64, ADR-166).
--
-- Today a merchant's new offer starts is_active=true and the public reads
-- every offer (offers_select_public / offers_view are USING (true)), so an
-- offer is live the moment it is created and the admin/merchant direct
-- update policies let is_active be flipped without the approval exec.
-- The 676 workaround (the owner toggles is_active directly) is a live
-- bypass around approval. From here:
--   * offers.approval_status text CHECK (pending_review/approved/rejected),
--     NOT NULL DEFAULT 'pending_review'. Backfill: is_active=true rows
--     (already live) -> 'approved'; is_active=false -> 'pending_review'
--     (they stay hidden). The backfill UPDATE is idempotent on re-run.
--   * BEFORE INSERT forces is_active=false, approval_status='pending_review'
--     (service_role inserts bypass, per DESIGN: the platform backend, not
--     a user path, may seed offers; the DB holder's postgres inserts still
--     go pending and are approved through the exec path).
--   * AFTER INSERT auto-files an approval_requests row (request_type
--     'offer_approve', entity_type 'offers', entity_id AND payload.offer_id
--     both set — 676 reads payload.offer_id, the reject stamp reads
--     entity_id; requested_by = merchant owner; required_approver = the
--     most-specific region admin holding OFFER_APPROVE for the merchant's
--     region, or NULL so only the owner can decide). Filing is idempotent:
--     an already-pending request is never duplicated and never fails the
--     merchant's insert. The approver is also notified (same row shape as
--     submit_approval_request).
--   * BEFORE UPDATE guard + re-pend in ONE trigger function (firing-order
--     safe): a content edit to an APPROVED offer, or to a REJECTED offer
--     (resubmission, DT-08), resets it to pending_review + inactive and a
--     fresh request is filed; any direct change to is_active or
--     approval_status raises 42501. The flip is allowed only when the
--     session flag app.offer_admin_update = '1' (see F1 below).
--   * Public read: offers_select_public / offers_view now show only
--     approval_status='approved' AND is_active AND inside the starts_at /
--     expires_at window. Merchant reads own offers in any status (existing
--     merchant policies, unchanged); admin reads in-scope offers (existing
--     admin policy, unchanged).
--   * Anchor patches: _offer_exec_approve / _offer_exec_publish (676) also
--     stamp approval_status='approved' (publish keeps its starts_at stamp);
--     decide_approval_request stamps approval_status='rejected' (+
--     is_active=false) on the linked offer when an offer_approve /
--     offer_publish request is rejected (G7; the reason is already required
--     for rejection). Region scoping of the approver is 676's
--     _exec_requires_grant with _merchant_region_id — unchanged, verified,
--     not re-built.
-- F1 (shadow finding, DECIDED by the lead 2026-12-05): DESIGN §4.3 said the
-- guard trigger should allow the flip "if the caller is service_role".
-- That cannot work: the 676 execs are SECURITY DEFINER, so current_user
-- inside them (and in triggers fired by their statements) is the FUNCTION
-- OWNER, not service_role — a service_role test would raise on the approve
-- path itself. The discriminator is a session flag instead (the live 681
-- precedent: set_config('chat.reopen_via_rpc','true',true)): the three
-- patched paths set app.offer_admin_update='1' (transaction-local) before
-- their UPDATE on offers and clear it after; the guard allows the flip
-- only when the flag is set. A direct flip by merchant, admin, or a
-- service_role client is refused — stronger than DESIGN's letter, which
-- left service_role direct flips open. The DB holder's emergency path is
-- to set the flag first (documented here, not a code path).
-- Apply after 676 (this migration aborts if the 676 execs are missing —
-- that is the proof 676 is applied). H3 (746) applies after this one.
-- Design: docs/adr/ADR-166.md. Decisions: D-64, DT-08.
-- Anchor patches of the LIVE bodies (649/658/676 pattern): each block
-- aborts unless its anchor is present exactly once and the 745 marker is
-- absent (re-runnable no-op).
-- Rollback: supabase/rollback/745_offer_approval_workflow_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public._offer_exec_approve(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._offer_exec_publish(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '745 aborted: the 676 offer execs are missing - apply 676 first';
  END IF;
  IF to_regprocedure('public.decide_approval_request(uuid,text,text)') IS NULL
     OR to_regprocedure('public._merchant_region_id(uuid)') IS NULL
     OR to_regprocedure('public._region_within(uuid,uuid)') IS NULL
     OR to_regprocedure('public._exec_requires_grant(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '745 aborted: a function 745 patches or reads is missing';
  END IF;
  IF to_regclass('public.offers') IS NULL
     OR to_regclass('public.approval_requests') IS NULL
     OR to_regclass('public.regions') IS NULL
     OR to_regclass('public.merchants') IS NULL
     OR to_regclass('public.admin_region_assignments') IS NULL
     OR to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('public.admin_management') IS NULL
     OR to_regclass('public.users') IS NULL
     OR to_regclass('public.notifications') IS NULL THEN
    RAISE EXCEPTION '745 aborted: a table 745 reads is missing';
  END IF;
END
$a0$;

-- ------------------------------------------------------- H1: the column + backfill --

-- Backfill runs BEFORE the triggers below are created, so it is never
-- blocked by the guard. Live offers stay live; hidden ones stay pending.
ALTER TABLE public.offers
  ADD COLUMN IF NOT EXISTS approval_status text NOT NULL DEFAULT 'pending_review'
  CHECK (approval_status IN ('pending_review', 'approved', 'rejected'));

UPDATE public.offers SET approval_status = 'approved' WHERE is_active IS TRUE;

-- ------------------------------------------------------- H2: resolver + filing --

-- Most-specific region admin who can actually approve this merchant's
-- offers: assigned to the merchant's region or an ancestor of it (depth 0
-- = the region itself), active, holding an EXPLICIT OFFER_APPROVE grant
-- covering the region (unscoped grant counts). NULL when nobody qualifies
-- — then only the owner can decide (safe fallback, never a stuck offer).
-- The 676 grant check at decide time is the real gate; this only picks a
-- plausible required_approver for the queue.
CREATE OR REPLACE FUNCTION public._offer_region_approver(p_merchant_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH RECURSIVE anc(region_id, depth) AS (
    SELECT public._merchant_region_id(p_merchant_id), 0
     WHERE public._merchant_region_id(p_merchant_id) IS NOT NULL
    UNION ALL
    SELECT r.parent_region_id, a.depth + 1
      FROM public.regions r
      JOIN anc a ON r.id = a.region_id
     WHERE r.parent_region_id IS NOT NULL
  )
  SELECT ara.admin_id
    FROM anc
    JOIN public.admin_region_assignments ara ON ara.region_id = anc.region_id
    JOIN public.admin_management m ON m.admin_id = ara.admin_id AND m.is_active
    JOIN public.users u ON u.id = ara.admin_id AND u.role = 'admin'
   WHERE EXISTS (
     SELECT 1 FROM public.admin_permission_grants g
      WHERE g.admin_id = ara.admin_id
        AND g.permission = 'OFFER_APPROVE'
        AND (g.region_id IS NULL
             OR public._region_within(g.region_id, public._merchant_region_id(p_merchant_id)))
   )
   ORDER BY anc.depth ASC, ara.admin_id ASC
   LIMIT 1
$function$;
REVOKE ALL ON FUNCTION public._offer_region_approver(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_region_approver(uuid) TO service_role;

-- File the approval request for one offer. Idempotent: an already-pending
-- request for this offer is never duplicated, and a concurrent duplicate
-- (unique_violation on approval_requests_pending_unique) is swallowed —
-- the merchant's insert/update must never fail because of filing.
-- The approver (or the owner when there is none) is notified, same row
-- shape as submit_approval_request.
CREATE OR REPLACE FUNCTION public._offer_file_approval_request(p_offer_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_owner uuid;
  v_approver uuid;
  v_notify uuid;
  v_req uuid;
BEGIN
  SELECT merchant_id INTO v_merchant_id FROM public.offers WHERE id = p_offer_id;
  IF v_merchant_id IS NULL THEN
    RETURN;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.approval_requests
     WHERE request_type = 'offer_approve' AND entity_id = p_offer_id AND state = 'pending'
  ) THEN
    RETURN;
  END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = v_merchant_id;
  IF v_owner IS NULL THEN
    RETURN;
  END IF;
  v_approver := public._offer_region_approver(v_merchant_id);
  BEGIN
    INSERT INTO public.approval_requests
      (request_type, entity_type, entity_id, payload, requested_by,
       required_approver, state)
    VALUES (
      'offer_approve', 'offers', p_offer_id,
      jsonb_build_object('offer_id', p_offer_id::text),
      v_owner, v_approver, 'pending'
    )
    RETURNING id INTO v_req;
  EXCEPTION WHEN unique_violation THEN
    RETURN;
  END;
  v_notify := COALESCE(v_approver, (SELECT id FROM public.users WHERE role = 'owner' LIMIT 1));
  IF v_notify IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
    VALUES (
      v_notify,
      'New approval request',
      'offer_approve for offers',
      'approval',
      jsonb_build_object('request_id', v_req::text, 'request_type', 'offer_approve'),
      '/admin/approvals',
      'approval-request-' || v_req::text
    );
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._offer_file_approval_request(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_file_approval_request(uuid) TO service_role;

-- ------------------------------------------------------- H2b: triggers --

-- New offers start pending and inactive. A service_role insert (platform
-- backend seeding, per DESIGN) bypasses; every user path goes pending.
CREATE OR REPLACE FUNCTION public.offers_force_pending()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user = 'service_role' THEN
    RETURN NEW;
  END IF;
  NEW.is_active := false;
  NEW.approval_status := 'pending_review';
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.offers_force_pending() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.offers_force_pending() TO service_role;

-- Guard + re-pend in ONE function (firing-order safe: the guard compares
-- the caller-supplied NEW first; the re-pend mutates NEW after the guard
-- has passed, so it can never trip itself).
--   * flag set (approval execs, 681 pattern) -> allow everything;
--   * direct change to is_active / approval_status -> 42501;
--   * content edit to an APPROVED offer, or to a REJECTED offer
--     (resubmission) -> back to pending_review + inactive; the AFTER
--     UPDATE trigger files the fresh request.
CREATE OR REPLACE FUNCTION public.offers_guard_approval_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_setting('app.offer_admin_update', true) = '1' THEN
    RETURN NEW;
  END IF;
  IF NEW.is_active IS DISTINCT FROM OLD.is_active
     OR NEW.approval_status IS DISTINCT FROM OLD.approval_status THEN
    RAISE EXCEPTION 'Offer approval state is changed only by the approval process'
      USING ERRCODE = '42501';
  END IF;
  IF OLD.approval_status IN ('approved', 'rejected')
     AND (NEW.title IS DISTINCT FROM OLD.title
       OR NEW.description IS DISTINCT FROM OLD.description
       OR NEW.discount_type IS DISTINCT FROM OLD.discount_type
       OR NEW.discount_value IS DISTINCT FROM OLD.discount_value
       OR NEW.minimum_order IS DISTINCT FROM OLD.minimum_order
       OR NEW.maximum_discount IS DISTINCT FROM OLD.maximum_discount
       OR NEW.product_ids IS DISTINCT FROM OLD.product_ids
       OR NEW.starts_at IS DISTINCT FROM OLD.starts_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
       OR NEW.branch_id IS DISTINCT FROM OLD.branch_id
       OR NEW.category_id IS DISTINCT FROM OLD.category_id
       OR NEW.is_automatic IS DISTINCT FROM OLD.is_automatic
       OR NEW.merchant_id IS DISTINCT FROM OLD.merchant_id) THEN
    NEW.approval_status := 'pending_review';
    NEW.is_active := false;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.offers_guard_approval_state() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.offers_guard_approval_state() TO service_role;

CREATE OR REPLACE FUNCTION public.offers_file_approval_on_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._offer_file_approval_request(NEW.id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.offers_file_approval_on_insert() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.offers_file_approval_on_insert() TO service_role;

CREATE OR REPLACE FUNCTION public.offers_file_approval_on_repend()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.approval_status = 'pending_review'
     AND OLD.approval_status IN ('approved', 'rejected') THEN
    PERFORM public._offer_file_approval_request(NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.offers_file_approval_on_repend() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.offers_file_approval_on_repend() TO service_role;

DROP TRIGGER IF EXISTS offers_before_insert_pending ON public.offers;
CREATE TRIGGER offers_before_insert_pending
  BEFORE INSERT ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.offers_force_pending();

DROP TRIGGER IF EXISTS offers_before_update_guard ON public.offers;
CREATE TRIGGER offers_before_update_guard
  BEFORE UPDATE ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.offers_guard_approval_state();

DROP TRIGGER IF EXISTS offers_after_insert_file ON public.offers;
CREATE TRIGGER offers_after_insert_file
  AFTER INSERT ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.offers_file_approval_on_insert();

DROP TRIGGER IF EXISTS offers_after_update_file ON public.offers;
CREATE TRIGGER offers_after_update_file
  AFTER UPDATE ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.offers_file_approval_on_repend();

-- ------------------------------------------------------- H3: public read --

-- The public sees only live, approved, in-window offers. Merchant reads own
-- offers in any status and admin reads in-scope offers through their own
-- (unchanged) policies; RLS ORs the permissive policies.
DROP POLICY IF EXISTS offers_select_public ON public.offers;
CREATE POLICY offers_select_public ON public.offers
  FOR SELECT TO public
  USING (approval_status = 'approved' AND is_active
         AND (starts_at IS NULL OR starts_at <= now())
         AND (expires_at IS NULL OR expires_at > now()));

DROP POLICY IF EXISTS offers_view ON public.offers;
CREATE POLICY offers_view ON public.offers
  FOR SELECT TO public
  USING (approval_status = 'approved' AND is_active
         AND (starts_at IS NULL OR starts_at <= now())
         AND (expires_at IS NULL OR expires_at > now()));

-- ------------------------------------------------------- H4: anchor patches --

-- _offer_exec_approve (676): approve stamps approval_status='approved'.
-- The UPDATE line is REPLACED (not inserted-before): the flag is set
-- before it and cleared after it, inside the same exec.
DO $m745_approve$
DECLARE
  v_def text;
  v_anchor constant text := $A$  UPDATE public.offers SET is_active = true WHERE id = p_offer_id;$A$;
  v_replacement constant text := $I$  -- 745: approve stamps the status; the flip runs under the guard flag. /* 745 approve-stamp */
  PERFORM set_config('app.offer_admin_update', '1', true);
  UPDATE public.offers SET is_active = true, approval_status = 'approved' WHERE id = p_offer_id;
  PERFORM set_config('app.offer_admin_update', '', true);$I$;
BEGIN
  IF to_regprocedure('public._offer_exec_approve(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '745 aborted: _offer_exec_approve missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_approve(uuid,uuid,text)'));
  IF position('/* 745 approve-stamp */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '745 aborted: approve anchor not found exactly once in _offer_exec_approve - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_replacement);
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_approve(uuid,uuid,text)'));
  IF position('/* 745 approve-stamp */' in v_def) = 0 THEN
    RAISE EXCEPTION '745 postcheck failed for _offer_exec_approve';
  END IF;
END $m745_approve$;

-- _offer_exec_publish (676): publish stamps approval_status='approved' and
-- keeps its starts_at stamp.
DO $m745_publish$
DECLARE
  v_def text;
  v_anchor constant text := $A$  UPDATE public.offers
     SET is_active = true,
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;$A$;
  v_replacement constant text := $I$  -- 745: publish stamps the status; the flip runs under the guard flag. /* 745 publish-stamp */
  PERFORM set_config('app.offer_admin_update', '1', true);
  UPDATE public.offers
     SET is_active = true,
         approval_status = 'approved',
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;
  PERFORM set_config('app.offer_admin_update', '', true);$I$;
BEGIN
  IF to_regprocedure('public._offer_exec_publish(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '745 aborted: _offer_exec_publish missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_publish(uuid,uuid,text)'));
  IF position('/* 745 publish-stamp */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '745 aborted: publish anchor not found exactly once in _offer_exec_publish - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_replacement);
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_publish(uuid,uuid,text)'));
  IF position('/* 745 publish-stamp */' in v_def) = 0 THEN
    RAISE EXCEPTION '745 postcheck failed for _offer_exec_publish';
  END IF;
END $m745_publish$;

-- decide_approval_request (baseline): a rejected offer is stamped on the
-- offer row (G7), so the merchant reads the outcome there. Inserted before
-- the rejected-request UPDATE (744 pattern). The offer is found via
-- entity_id, falling back to payload.offer_id (both are written by the
-- auto-file trigger and by submit_approval_request callers, 676 test).
DO $m745_reject$
DECLARE
  v_def text;
  v_anchor constant text := $A$    UPDATE public.approval_requests
      SET state = 'rejected', reason = p_reason,
          decided_by = auth.uid(), decided_at = now()
      WHERE id = p_request_id;$A$;
  v_insert constant text := $I$    -- 745: a rejected offer is stamped on the offer row (G7). /* 745 reject-stamp */
    IF v_request.request_type IN ('offer_approve', 'offer_publish') THEN
      PERFORM set_config('app.offer_admin_update', '1', true);
      UPDATE public.offers
         SET approval_status = 'rejected', is_active = false
       WHERE id = COALESCE(v_request.entity_id, (v_request.payload->>'offer_id')::uuid);
      PERFORM set_config('app.offer_admin_update', '', true);
    END IF;
$I$;
BEGIN
  IF to_regprocedure('public.decide_approval_request(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '745 aborted: decide_approval_request missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.decide_approval_request(uuid,text,text)'));
  IF position('/* 745 reject-stamp */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '745 aborted: reject anchor not found exactly once in decide_approval_request - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.decide_approval_request(uuid,text,text)'));
  IF position('/* 745 reject-stamp */' in v_def) = 0 THEN
    RAISE EXCEPTION '745 postcheck failed for decide_approval_request';
  END IF;
END $m745_reject$;

-- ------------------------------------------------------- H5: ACLs + postcheck --

-- Anchor patches keep existing grants; restate them explicitly so a fresh
-- apply and a re-apply agree (649/658/744 pattern). decide_approval_request
-- keeps its baseline ACL (authenticated + postgres + service_role).
REVOKE ALL ON FUNCTION public._offer_exec_approve(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_approve(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._offer_exec_publish(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_publish(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.decide_approval_request(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.decide_approval_request(uuid, text, text) TO authenticated, postgres, service_role;

DO $post$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'offers'
       AND column_name = 'approval_status'
  ) THEN
    RAISE EXCEPTION '745 postcheck failed: offers.approval_status missing';
  END IF;
  IF position('/* 745 approve-stamp */' in pg_get_functiondef('public._offer_exec_approve(uuid,uuid,text)'::regprocedure)) = 0
     OR position('/* 745 publish-stamp */' in pg_get_functiondef('public._offer_exec_publish(uuid,uuid,text)'::regprocedure)) = 0
     OR position('/* 745 reject-stamp */' in pg_get_functiondef('public.decide_approval_request(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '745 postcheck failed: a 745 marker is missing from a patched body';
  END IF;
  IF position('/* 676 */' in pg_get_functiondef('public._approval_apply(approval_requests,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '745 postcheck failed: the 676 branches are missing from _approval_apply';
  END IF;
  IF (SELECT count(*) FROM pg_trigger
       WHERE tgrelid = 'public.offers'::regclass
         AND tgname IN ('offers_before_insert_pending', 'offers_before_update_guard',
                        'offers_after_insert_file', 'offers_after_update_file')) <> 4 THEN
    RAISE EXCEPTION '745 postcheck failed: an offers trigger is missing';
  END IF;
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'offers'
         AND policyname IN ('offers_select_public', 'offers_view')
         AND qual LIKE '%approval_status = ''approved''%') <> 2 THEN
    RAISE EXCEPTION '745 postcheck failed: a public-read policy was not replaced';
  END IF;
END
$post$;
