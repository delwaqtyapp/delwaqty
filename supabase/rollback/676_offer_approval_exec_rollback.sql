-- Rollback for 676: the offer approval workflow goes back to dead.
--
-- WARNING: after this rollback, deciding an 'offer_approve' or
-- 'offer_publish' request in the approvals center raises 'Unsupported
-- request type' again, exactly as before 676. The direct path (owner or
-- OFFER_CREATE admin toggling offers.is_active) keeps working.
--
-- The two exec functions are dropped and the two WHEN branches are stripped
-- out of _approval_apply. The signature, SECURITY DEFINER flag, search_path
-- and grants of _approval_apply are unchanged by 676, so no restore of that
-- body is needed beyond removing the inserted text. Run as the migration
-- owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_def text;
  v_sig constant text := 'public._approval_apply(approval_requests,text)';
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
  IF position('/* 676 */' in v_def) = 0 THEN
    RAISE EXCEPTION '676 rollback aborted: _approval_apply does not carry the 676 branches';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '676 rollback aborted: inserted text not found exactly once in _approval_apply';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 676 */' in v_def) > 0 THEN
    RAISE EXCEPTION '676 rollback postcheck failed';
  END IF;
  IF position('Unsupported request type' in v_def) = 0 THEN
    RAISE EXCEPTION '676 rollback postcheck failed: ELSE branch missing';
  END IF;
END
$rollback$;

DROP FUNCTION IF EXISTS public._offer_exec_approve(uuid, uuid, text);
DROP FUNCTION IF EXISTS public._offer_exec_publish(uuid, uuid, text);
