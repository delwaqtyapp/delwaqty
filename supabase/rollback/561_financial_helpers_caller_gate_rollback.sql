-- Rollback for 561: restore the pre-561 has_financial_permission body and
-- re-grant get_commission_rate EXECUTE from the snapshot.
CREATE OR REPLACE FUNCTION public.has_financial_permission(p_user_id uuid, p_permission text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_has_permission BOOLEAN;
BEGIN
  IF public._is_owner_uid(p_user_id) THEN
    RETURN TRUE;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.financial_permissions
    WHERE user_id = p_user_id
      AND permission = p_permission
      AND revoked_at IS NULL
  ) INTO v_has_permission;

  RETURN COALESCE(v_has_permission, FALSE);
END;
$function$;
DO $$
DECLARE r record;
BEGIN
  IF to_regclass('public._561_revoked_grants') IS NULL THEN
    RAISE EXCEPTION '561 rollback: grant snapshot missing';
  END IF;
  FOR r IN SELECT * FROM public._561_revoked_grants LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %I', r.fn, r.grantee);
  END LOOP;
  DROP TABLE public._561_revoked_grants;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.has_financial_permission(uuid,text)'::regprocedure))
     <> 'f1da2c4576375dc7f6aad0887abd0dd9' THEN
    RAISE EXCEPTION '561 rollback: has_financial_permission not restored to pre-image';
  END IF;
END $$;
