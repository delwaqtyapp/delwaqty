-- 880_acl_tightening_rollback.sql
-- Restores the ACLs 880 found, not the ACLs we assumed it found. Re-runnable.
--
-- 880 captures (apply_id, function, grantee, privilege) before it revokes
-- anything, with the grantee as a ROLE NAME. This file removes every grant on
-- those four functions and puts back exactly the saved rows, so a database whose
-- starting state differs from ours gets its own state back instead of ours.
--
-- It runs with operator authority on a production database, so it trusts nothing
-- it reads: every row is validated before anything is granted, an unknown role,
-- a privilege other than EXECUTE, a function that is not one of the four, or a
-- snapshot spanning more than one apply cycle is a loud refusal. With no capture
-- table at all it refuses too, rather than guessing.
SET lock_timeout = '5s';

DO $$
DECLARE
  v_n         int;
  v_applies   int;
  v_bad_role  text;
  v_bad_priv  text;
  v_bad_fn    text;
BEGIN
  IF to_regclass('public._acl_tightening_880_prestate') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: public._acl_tightening_880_prestate is absent, so this rollback cannot know what to restore. It restores the pre-state 880 captured and must not run on a database where 880 never applied.';
  END IF;

  SELECT count(*), count(DISTINCT apply_id) INTO v_n, v_applies
    FROM public._acl_tightening_880_prestate;

  IF v_n = 0 THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state is empty, so there is nothing to restore.';
  END IF;
  IF v_applies <> 1 THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state spans % apply cycles. A snapshot that outlived its apply cycle would restore grants from a state that no longer exists.', v_applies;
  END IF;

  SELECT grantee INTO v_bad_role FROM public._acl_tightening_880_prestate
   WHERE grantee <> 'PUBLIC'
     AND NOT EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = grantee)
   LIMIT 1;
  IF v_bad_role IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state names role %, which does not exist on this database. Refusing rather than skipping it.', v_bad_role;
  END IF;

  SELECT privilege_type INTO v_bad_priv FROM public._acl_tightening_880_prestate
   WHERE privilege_type <> 'EXECUTE' LIMIT 1;
  IF v_bad_priv IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state carries privilege %, and this rollback only restores EXECUTE.', v_bad_priv;
  END IF;

  -- Resolve the saved name rather than comparing its text: regprocedure::text is
  -- unqualified when public is on the search path and qualified when it is not,
  -- so a text comparison rejects the very rows the migration wrote.
  SELECT function_name INTO v_bad_fn FROM public._acl_tightening_880_prestate
   WHERE to_regprocedure(function_name) IS NULL
      OR to_regprocedure(function_name) NOT IN (
           'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
           'public.is_admin(uuid)'::regprocedure,
           'public.is_supervisor_of(uuid,uuid)'::regprocedure,
           'public._is_global_admin_uid(uuid)'::regprocedure)
   LIMIT 1;
  IF v_bad_fn IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state names function %, which is not one of the four 880 touches.', v_bad_fn;
  END IF;
END $$;

-- Remove every grant on the four functions - from every role that holds one, not
-- from the four roles we expected. A grant to an unexpected role would otherwise
-- survive the rollback and show up later as a permission change nobody asked for.
DO $$
DECLARE f record; g record;
BEGIN
  FOR f IN SELECT unnest(ARRAY[
             'public._storage_doc_admin_scope(uuid,text)',
             'public.is_admin(uuid)',
             'public.is_supervisor_of(uuid,uuid)',
             'public._is_global_admin_uid(uuid)']) AS fn LOOP
    FOR g IN SELECT DISTINCT COALESCE(r.rolname, 'PUBLIC') AS who
                FROM pg_proc p
                CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
                LEFT JOIN pg_roles r ON r.oid = a.grantee
               WHERE p.oid = to_regprocedure(f.fn)
                 AND a.privilege_type = 'EXECUTE' LOOP
      IF g.who = 'PUBLIC' THEN
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', f.fn);
      ELSE
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %I', f.fn, g.who);
      END IF;
    END LOOP;
  END LOOP;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT DISTINCT function_name, grantee, privilege_type
             FROM public._acl_tightening_880_prestate LOOP
    IF r.grantee = 'PUBLIC' THEN
      EXECUTE format('GRANT %s ON FUNCTION %s TO PUBLIC',
                     r.privilege_type, r.function_name);
    ELSE
      EXECUTE format('GRANT %s ON FUNCTION %s TO %I',
                     r.privilege_type, r.function_name, r.grantee);
    END IF;
  END LOOP;
END $$;

-- Postcheck: the live ACL equals the captured pre-state, in both directions -
-- nothing missing, and nothing this rollback invented.
DO $$
DECLARE v_diff int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM (
      SELECT p.oid::regprocedure::text AS f,
             COALESCE(r.rolname, 'PUBLIC') AS g,
             a.privilege_type AS t
        FROM pg_proc p
        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
        LEFT JOIN pg_roles r ON r.oid = a.grantee
       WHERE p.oid IN (
               'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
               'public.is_admin(uuid)'::regprocedure,
               'public.is_supervisor_of(uuid,uuid)'::regprocedure,
               'public._is_global_admin_uid(uuid)'::regprocedure)
         AND a.privilege_type = 'EXECUTE'
    ) live
    FULL JOIN (SELECT DISTINCT function_name, grantee, privilege_type
                 FROM public._acl_tightening_880_prestate) saved
      ON saved.function_name = live.f
     AND saved.grantee = live.g
     AND saved.privilege_type = live.t
   WHERE live.f IS NULL OR saved.function_name IS NULL;

  IF v_diff <> 0 THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: the live ACL differs from the captured pre-state in % entries', v_diff;
  END IF;
END $$;
