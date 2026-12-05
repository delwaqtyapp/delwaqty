-- Rollback for 745: removes everything migration 745 added, in reverse order.
--   * the three anchor-patch blocks (approve-stamp from _offer_exec_approve,
--     publish-stamp from _offer_exec_publish, reject-stamp from
--     decide_approval_request) — each block is removed only if its marker
--     is present, and only if the inserted text occurs exactly once; a
--     postcheck then confirms the marker is gone (649/744 pattern);
--   * the four offers triggers + their four trigger functions;
--   * the _offer_region_approver / _offer_file_approval_request helpers;
--   * the public-read policy replacement (restores USING (true), baseline);
--   * the offers.approval_status column.
-- The auto-filed approval_requests rows are NOT deleted: they are queue
-- history (a pending offer_approve request for a rolled-back offer is
-- decided as 'Offer not found' by the 676 exec, or rejected by an admin).
-- Re-runnable: every removal is a no-op when its object/marker is absent.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

-- Approve-stamp: restore the 676 UPDATE line in _offer_exec_approve.
DO $$
DECLARE
  v_def text;
  v_inserted constant text := $I$  -- 745: approve stamps the status; the flip runs under the guard flag. /* 745 approve-stamp */
  PERFORM set_config('app.offer_admin_update', '1', true);
  UPDATE public.offers SET is_active = true, approval_status = 'approved' WHERE id = p_offer_id;
  PERFORM set_config('app.offer_admin_update', '', true);$I$;
  v_original constant text := $A$  UPDATE public.offers SET is_active = true WHERE id = p_offer_id;$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_approve(uuid,uuid,text)'));
  IF position('/* 745 approve-stamp */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_inserted, ''))) / length(v_inserted) <> 1 THEN
    RAISE EXCEPTION '745 rollback aborted: approve-stamp block not found exactly once in _offer_exec_approve';
  END IF;
  EXECUTE replace(v_def, v_inserted, v_original);
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_approve(uuid,uuid,text)'));
  IF position('/* 745 approve-stamp */' in v_def) > 0 THEN
    RAISE EXCEPTION '745 rollback postcheck failed for _offer_exec_approve (approve-stamp)';
  END IF;
END $$;

-- Publish-stamp: restore the 676 UPDATE block in _offer_exec_publish.
DO $$
DECLARE
  v_def text;
  v_inserted constant text := $I$  -- 745: publish stamps the status; the flip runs under the guard flag. /* 745 publish-stamp */
  PERFORM set_config('app.offer_admin_update', '1', true);
  UPDATE public.offers
     SET is_active = true,
         approval_status = 'approved',
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;
  PERFORM set_config('app.offer_admin_update', '', true);$I$;
  v_original constant text := $A$  UPDATE public.offers
     SET is_active = true,
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_publish(uuid,uuid,text)'));
  IF position('/* 745 publish-stamp */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_inserted, ''))) / length(v_inserted) <> 1 THEN
    RAISE EXCEPTION '745 rollback aborted: publish-stamp block not found exactly once in _offer_exec_publish';
  END IF;
  EXECUTE replace(v_def, v_inserted, v_original);
  v_def := pg_get_functiondef(to_regprocedure('public._offer_exec_publish(uuid,uuid,text)'));
  IF position('/* 745 publish-stamp */' in v_def) > 0 THEN
    RAISE EXCEPTION '745 rollback postcheck failed for _offer_exec_publish (publish-stamp)';
  END IF;
END $$;

-- Reject-stamp: remove the inserted block from decide_approval_request.
DO $$
DECLARE
  v_def text;
  v_inserted constant text := $I$    -- 745: a rejected offer is stamped on the offer row (G7). /* 745 reject-stamp */
    IF v_request.request_type IN ('offer_approve', 'offer_publish') THEN
      PERFORM set_config('app.offer_admin_update', '1', true);
      UPDATE public.offers
         SET approval_status = 'rejected', is_active = false
       WHERE id = COALESCE(v_request.entity_id, (v_request.payload->>'offer_id')::uuid);
      PERFORM set_config('app.offer_admin_update', '', true);
    END IF;
$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.decide_approval_request(uuid,text,text)'));
  IF position('/* 745 reject-stamp */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_inserted, ''))) / length(v_inserted) <> 1 THEN
    RAISE EXCEPTION '745 rollback aborted: reject-stamp block not found exactly once in decide_approval_request';
  END IF;
  EXECUTE replace(v_def, v_inserted, '');
  v_def := pg_get_functiondef(to_regprocedure('public.decide_approval_request(uuid,text,text)'));
  IF position('/* 745 reject-stamp */' in v_def) > 0 THEN
    RAISE EXCEPTION '745 rollback postcheck failed for decide_approval_request (reject-stamp)';
  END IF;
END $$;

-- Drop the 745 triggers, then their functions, then the helpers.
DROP TRIGGER IF EXISTS offers_before_insert_pending ON public.offers;
DROP TRIGGER IF EXISTS offers_before_update_guard ON public.offers;
DROP TRIGGER IF EXISTS offers_after_insert_file ON public.offers;
DROP TRIGGER IF EXISTS offers_after_update_file ON public.offers;
DROP FUNCTION IF EXISTS public.offers_force_pending();
DROP FUNCTION IF EXISTS public.offers_guard_approval_state();
DROP FUNCTION IF EXISTS public.offers_file_approval_on_insert();
DROP FUNCTION IF EXISTS public.offers_file_approval_on_repend();
DROP FUNCTION IF EXISTS public._offer_region_approver(uuid);
DROP FUNCTION IF EXISTS public._offer_file_approval_request(uuid);

-- Restore the baseline public-read policies (USING (true)).
DROP POLICY IF EXISTS offers_select_public ON public.offers;
CREATE POLICY offers_select_public ON public.offers AS PERMISSIVE FOR SELECT TO public USING (true);
DROP POLICY IF EXISTS offers_view ON public.offers;
CREATE POLICY offers_view ON public.offers AS PERMISSIVE FOR SELECT TO public USING (true);

-- Drop the column (last: the trigger functions that referenced it are gone).
ALTER TABLE public.offers DROP COLUMN IF EXISTS approval_status;

-- Postcheck: no 745 object or marker remains.
DO $$
BEGIN
  IF to_regprocedure('public._offer_region_approver(uuid)') IS NOT NULL
     OR to_regprocedure('public._offer_file_approval_request(uuid)') IS NOT NULL
     OR to_regprocedure('public.offers_force_pending()') IS NOT NULL
     OR to_regprocedure('public.offers_guard_approval_state()') IS NOT NULL
     OR to_regprocedure('public.offers_file_approval_on_insert()') IS NOT NULL
     OR to_regprocedure('public.offers_file_approval_on_repend()') IS NOT NULL THEN
    RAISE EXCEPTION '745 rollback postcheck failed: a 745 function remains';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'offers'
       AND column_name = 'approval_status'
  ) THEN
    RAISE EXCEPTION '745 rollback postcheck failed: offers.approval_status remains';
  END IF;
  IF position('/* 745 approve-stamp */' in pg_get_functiondef('public._offer_exec_approve(uuid,uuid,text)'::regprocedure)) > 0
     OR position('/* 745 publish-stamp */' in pg_get_functiondef('public._offer_exec_publish(uuid,uuid,text)'::regprocedure)) > 0
     OR position('/* 745 reject-stamp */' in pg_get_functiondef('public.decide_approval_request(uuid,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '745 rollback postcheck failed: a 745 marker remains in a patched body';
  END IF;
  IF (SELECT count(*) FROM pg_trigger
       WHERE tgrelid = 'public.offers'::regclass
         AND tgname IN ('offers_before_insert_pending', 'offers_before_update_guard',
                        'offers_after_insert_file', 'offers_after_update_file')) <> 0 THEN
    RAISE EXCEPTION '745 rollback postcheck failed: an offers trigger remains';
  END IF;
END $$;

-- Restate the ACLs exactly as the migration's final block did (649/658 pattern).
REVOKE ALL ON FUNCTION public._offer_exec_approve(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_approve(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._offer_exec_publish(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._offer_exec_publish(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.decide_approval_request(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.decide_approval_request(uuid, text, text) TO authenticated, postgres, service_role;
