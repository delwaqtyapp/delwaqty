-- 880_acl_tightening_rollback.sql
-- Restores the ACLs 880 found, not the ACLs we assumed it found. Re-runnable.
--
-- 880 captures (function, grantee, privilege) for the four functions before it
-- revokes anything. This file removes every grant on those four and puts back
-- exactly the saved rows, so a database whose starting state differs from ours
-- gets its own state back instead of ours. If the capture is missing the
-- rollback refuses rather than guessing: a rollback that guesses when its
-- evidence is absent is the same defect in a different coat.
SET lock_timeout = '5s';

DO $$
DECLARE v_n int;
BEGIN
  IF to_regclass('public._acl_tightening_880_prestate') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: public._acl_tightening_880_prestate is absent, so this rollback cannot know what to restore. It restores the pre-state 880 captured and must not run on a database where 880 never applied.';
  END IF;
  SELECT count(*) INTO v_n FROM public._acl_tightening_880_prestate;
  IF v_n = 0 THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state is empty, so there is nothing to restore.';
  END IF;
END $$;

-- Remove every grant on the four functions, then put back exactly the saved rows.
REVOKE ALL ON FUNCTION public._storage_doc_admin_scope(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_admin(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_supervisor_of(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._is_global_admin_uid(uuid) FROM PUBLIC, anon, authenticated, service_role;

DO $$
DECLARE r record; v_target text;
BEGIN
  FOR r IN SELECT function_name, grantee, privilege_type
             FROM public._acl_tightening_880_prestate LOOP
    v_target := CASE WHEN r.grantee = '0' THEN 'PUBLIC' ELSE quote_ident(r.grantee) END;
    EXECUTE format('GRANT %s ON FUNCTION %s TO %s',
                   r.privilege_type, r.function_name, v_target);
  END LOOP;
END $$;

-- Postcheck: the live ACL equals the captured pre-state, in both directions -
-- nothing missing, and nothing this rollback invented.
DO $$
DECLARE v_diff int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM (
      SELECT p.oid::regprocedure::text AS f, a.grantee::text AS g, a.privilege_type AS t
        FROM pg_proc p
        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
       WHERE p.oid IN (
               'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
               'public.is_admin(uuid)'::regprocedure,
               'public.is_supervisor_of(uuid,uuid)'::regprocedure,
               'public._is_global_admin_uid(uuid)'::regprocedure)
         AND a.privilege_type = 'EXECUTE'
    ) live
    FULL JOIN public._acl_tightening_880_prestate saved
      ON saved.function_name = live.f
     AND saved.grantee = live.g
     AND saved.privilege_type = live.t
   WHERE live.f IS NULL OR saved.function_name IS NULL;

  IF v_diff <> 0 THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: the live ACL differs from the captured pre-state in % entries', v_diff;
  END IF;
END $$;
