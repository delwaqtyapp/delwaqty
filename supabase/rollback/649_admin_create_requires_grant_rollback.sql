-- Rollback for 649: removes the inserted ADMIN_CREATE block from the live
-- _admin_exec_create body (anchor-based; everything else preserved, including 584).
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $$
DECLARE
  v_def text;
  v_insert constant text := $I$  -- 649: a non-owner needs an EXPLICIT ADMIN_CREATE grant (the default
  -- matrix does not count), unscoped or covering the target region. /* 649 */
  IF NOT public._is_owner_uid(p_actor)
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_permission_grants g
        WHERE g.admin_id = p_actor
          AND g.permission = 'ADMIN_CREATE'
          AND (g.region_id IS NULL
               OR (p_region_id IS NOT NULL
                   AND public._region_within(g.region_id, p_region_id)))
     ) THEN
    RAISE EXCEPTION 'Not authorized: ADMIN_CREATE has not been granted to you'
      USING ERRCODE = '42501';
  END IF;
$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '649: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 649 */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '649 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '649 rollback aborted: inserted block not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
END $$;

REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
