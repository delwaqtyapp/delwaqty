-- Rollback for 658: removes the inserted guard call from each live exec body
-- (anchor-based; everything else preserved, including 649's block and 553's
-- cleanup), then drops the guard helper.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $unpatch$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code (see _exec_requires_grant). /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_CREATE', p_region_id);
$i$),
      ('public._admin_exec_deactivate(uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
$i$),
      ('public._admin_exec_reactivate(uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
$i$),
      ('public._admin_exec_region(uuid,uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
$i$),
      ('public._admin_exec_role(uuid,uuid,text,text)',
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_ROLE_ASSIGN', NULL);
$i$),
      ('public._admin_exec_supervisor(uuid,uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUPERVISOR_ASSIGN', NULL);
$i$),
      ('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
       $i$  -- 658: the approver must hold the code for this sanction type. /* 658 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE p_sanction_type
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(p_member_id));
$i$),
      ('public._member_exec_delete(uuid,uuid,text)',
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);
$i$),
      ('public._reward_config_exec(uuid,uuid,text,jsonb,text)',
       $i$  -- 658: the approver must hold SETTINGS_EDIT, covering the region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'SETTINGS_EDIT', p_region_id);
$i$)
    ) AS t(sig, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 658 */' in v_def) = 0 THEN
      CONTINUE; -- this function was never patched
    END IF;
    IF (length(v_def) - length(replace(v_def, r.ins, ''))) / length(r.ins) <> 1 THEN
      RAISE EXCEPTION '658 rollback aborted: inserted block not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.ins, '');
  END LOOP;
END $unpatch$;

DROP FUNCTION IF EXISTS public._exec_requires_grant(uuid, text, uuid);
