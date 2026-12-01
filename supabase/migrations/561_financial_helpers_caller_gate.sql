-- 561: close two caller-identity leaks in the financial helpers.
--
-- (a) has_financial_permission(p_user_id, p_permission) is SECURITY DEFINER and
--     executable by authenticated, and trusts p_user_id. Any signed-in user
--     could ask "does user X hold permission Y" for any X (permission-grant
--     enumeration, owner discovery). Every in-repo caller (RPC gates and the
--     receiving-accounts RLS policy) passes auth.uid(). New rule: when there is
--     an authenticated caller (auth.uid() not null) and p_user_id is somebody
--     else, only the OWNER gets the real answer; everyone else gets FALSE.
--     Backend contexts with no JWT (auth.uid() null: service_role, cron,
--     migrations) keep the old behaviour. Self-calls (RLS and RPC gates) are
--     unchanged.
-- (b) get_commission_rate(account_type, category, user_id) is SECURITY DEFINER
--     and executable by authenticated, so any signed-in user can read any
--     account's commission override. It is NOT gated by caller identity inside
--     the function on purpose: settlement and pricing RPCs legitimately call it
--     for a different user (a driver completing an order asks for the
--     MERCHANT owner's rate), and those RPCs run under the caller's JWT, so a
--     "p_user_id must equal auth.uid()" gate would silently drop account
--     overrides and change real commissions. Instead EXECUTE is revoked from
--     anon and authenticated on every overload. SECURITY DEFINER callers run
--     as the function owner and keep working. No client code calls it (grep of
--     lib/ and the admin/driver/provider apps: none). The migration aborts if
--     any caller-run (non-definer) function, view or policy references it.
-- Pre-image pin (baseline body; prod value to be confirmed by security):
--   has_financial_permission md5(prosrc) = f1da2c4576375dc7f6aad0887abd0dd9

DO $$
DECLARE r record; v_bad text;
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
           WHERE oid = 'public.has_financial_permission(uuid,text)'::regprocedure))
     <> 'f1da2c4576375dc7f6aad0887abd0dd9'
     AND position('561/caller-gate' in (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.has_financial_permission(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '561 A0: has_financial_permission drifted from the pinned pre-image';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.has_financial_permission(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION '561 A0: has_financial_permission is not SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'get_commission_rate' AND pronamespace = 'public'::regnamespace) THEN
    RAISE EXCEPTION '561 A0: get_commission_rate not found';
  END IF;
  -- every overload must be SECURITY DEFINER (else revoke would break callers
  -- that run it as the invoker)
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'get_commission_rate'
               AND pronamespace = 'public'::regnamespace AND NOT prosecdef) THEN
    RAISE EXCEPTION '561 A0: a get_commission_rate overload is not SECURITY DEFINER';
  END IF;
  -- no caller-run function references it
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND NOT p.prosecdef
     AND p.prosrc ~* 'get_commission_rate';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '561 A0: caller-run functions reference get_commission_rate: %', v_bad;
  END IF;
  -- no policy or view references it
  IF EXISTS (SELECT 1 FROM pg_policy p
              WHERE coalesce(pg_get_expr(p.polqual, p.polrelid),'') ~* 'get_commission_rate'
                 OR coalesce(pg_get_expr(p.polwithcheck, p.polrelid),'') ~* 'get_commission_rate') THEN
    RAISE EXCEPTION '561 A0: a policy references get_commission_rate';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class v JOIN pg_namespace n ON n.oid = v.relnamespace
              WHERE n.nspname = 'public' AND v.relkind IN ('v','m')
                AND pg_get_viewdef(v.oid) ~* 'get_commission_rate') THEN
    RAISE EXCEPTION '561 A0: a view references get_commission_rate';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.has_financial_permission(p_user_id uuid, p_permission text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_has_permission BOOLEAN;
BEGIN
  -- 561/caller-gate: a signed-in caller may only ask about themselves; the
  -- owner may ask about anyone. No JWT (backend) keeps the old behaviour.
  IF auth.uid() IS NOT NULL
     AND p_user_id IS DISTINCT FROM auth.uid()
     AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN FALSE;
  END IF;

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

-- (b) snapshot + revoke
CREATE TABLE public._561_revoked_grants(
  fn text NOT NULL, grantee text NOT NULL
);
REVOKE ALL ON public._561_revoked_grants FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._561_revoked_grants ENABLE ROW LEVEL SECURITY;
INSERT INTO public._561_revoked_grants(fn, grantee)
SELECT p.oid::regprocedure::text, g.rolname
  FROM pg_proc p
  CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
  JOIN pg_roles g ON g.oid = x.grantee
 WHERE p.proname = 'get_commission_rate' AND p.pronamespace = 'public'::regnamespace
   AND x.privilege_type = 'EXECUTE' AND g.rolname IN ('anon','authenticated');
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT oid::regprocedure AS f FROM pg_proc
            WHERE proname = 'get_commission_rate' AND pronamespace = 'public'::regnamespace LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.f);
  END LOOP;
  -- postchecks
  IF EXISTS (SELECT 1 FROM pg_proc p
               WHERE p.proname = 'get_commission_rate' AND p.pronamespace = 'public'::regnamespace
                 AND (has_function_privilege('anon', p.oid, 'EXECUTE')
                      OR has_function_privilege('authenticated', p.oid, 'EXECUTE'))) THEN
    RAISE EXCEPTION '561: get_commission_rate still executable by anon/authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p
               WHERE p.proname = 'get_commission_rate' AND p.pronamespace = 'public'::regnamespace
                 AND has_function_privilege('service_role', p.oid, 'EXECUTE')) THEN
    RAISE EXCEPTION '561: service_role lost get_commission_rate';
  END IF;
  IF position('561/caller-gate' in (SELECT prosrc FROM pg_proc
        WHERE oid = 'public.has_financial_permission(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '561: has_financial_permission not patched';
  END IF;
END $$;
