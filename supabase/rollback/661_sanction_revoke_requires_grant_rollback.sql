-- Rollback for 661: removes the inserted guard from the live
-- _member_exec_revoke_sanction body (anchor-based; everything else preserved).
-- 658's _exec_requires_grant is left in place - it belongs to 658.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $unpatch$
DECLARE
  v_def text;
  v_sig constant text := 'public._member_exec_revoke_sanction(uuid,uuid,text)';
  v_insert constant text := $i$  -- 661: lifting a sanction needs the code imposing it needs. /* 661 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE (SELECT s.sanction_type FROM public.sanctions s WHERE s.id = p_sanction_id)
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(v_member_id));
$i$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 661 */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '661 rollback aborted: inserted block not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
END $unpatch$;
