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
--
-- It leaves its pre-state table behind, on purpose. public._acl_tightening_880_prestate
-- is what this rollback reads to know which grants to put back, and it is the only
-- record of that: dropping it at the end would delete the record and make a second
-- run impossible, because this file refuses to run when the table is absent. So a
-- rollback here does not return the database to its exact pre-migration state - one
-- table remains, empty of consequences and holding the snapshot. A later apply
-- replaces the snapshot; the table is the apply cycle's, not the rollback's.

-- Everything below is ONE DO block, deliberately. A DO block is a single
-- transaction, so a failure after the revoke loop rolls the revokes back. Split
-- across several blocks each one commits on its own, and a failure in the grants
-- would leave the four functions revoked from every role and the transaction that
-- could undo it already gone.
--
-- Every comparison here is by oid, not by name. A role name and a regprocedure
-- both render differently depending on quoting and on the search path, so equal
-- privileges can look different as text and different privileges can look equal.
SET lock_timeout = '5s';

DO $$
DECLARE
  v_n        int;
  v_applies  int;
  v_bad_role text;
  v_bad_priv text;
  v_bad_fn   text;
  v_diff     int;
  f          record;
  g          record;
  r          record;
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

  SELECT s.grantee INTO v_bad_role FROM public._acl_tightening_880_prestate s
   WHERE s.grantee <> 'PUBLIC'
     AND NOT EXISTS (SELECT 1 FROM pg_roles pr WHERE pr.rolname = s.grantee)
   LIMIT 1;
  IF v_bad_role IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state names role %, which does not exist on this database. Refusing rather than skipping it.', v_bad_role;
  END IF;

  SELECT s.privilege_type INTO v_bad_priv FROM public._acl_tightening_880_prestate s
   WHERE s.privilege_type <> 'EXECUTE' LIMIT 1;
  IF v_bad_priv IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state carries privilege %, and this rollback only restores EXECUTE.', v_bad_priv;
  END IF;

  -- Resolve the saved name rather than comparing its text: regprocedure::text is
  -- unqualified when public is on the search path and qualified when it is not,
  -- so a text comparison rejects the very rows the migration wrote.
  SELECT s.function_name INTO v_bad_fn FROM public._acl_tightening_880_prestate s
   WHERE to_regprocedure(s.function_name) IS NULL
      OR to_regprocedure(s.function_name) NOT IN (
           'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
           'public.is_admin(uuid)'::regprocedure,
           'public.is_supervisor_of(uuid,uuid)'::regprocedure,
           'public._is_global_admin_uid(uuid)'::regprocedure)
   LIMIT 1;
  IF v_bad_fn IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK REFUSED: the captured pre-state names function %, which is not one of the four 880 touches.', v_bad_fn;
  END IF;

  -- Remove every grant on the four functions - from every role that holds one,
  -- not from the four roles we expected. A grant to an unexpected role would
  -- otherwise survive the rollback and show up later as a permission change
  -- nobody asked for.
  FOR f IN SELECT unnest(ARRAY[
               'public._storage_doc_admin_scope(uuid,text)',
               'public.is_admin(uuid)',
               'public.is_supervisor_of(uuid,uuid)',
               'public._is_global_admin_uid(uuid)']) AS fn LOOP
    FOR g IN SELECT DISTINCT COALESCE(pr.rolname, 'PUBLIC') AS who
                  FROM pg_proc p
                  CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
                  LEFT JOIN pg_roles pr ON pr.oid = a.grantee
                 WHERE p.oid = to_regprocedure(f.fn)
                   AND a.privilege_type = 'EXECUTE' LOOP
      IF g.who = 'PUBLIC' THEN
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', f.fn);
      ELSE
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %I', f.fn, g.who);
      END IF;
    END LOOP;
  END LOOP;

  -- Put back exactly what was captured. %I quotes a role name that needs it, so
  -- a mixed-case role comes back as itself and not as a lowercased stranger.
  FOR r IN SELECT DISTINCT s.function_name, s.grantee, s.privilege_type
             FROM public._acl_tightening_880_prestate s LOOP
    IF r.grantee = 'PUBLIC' THEN
      EXECUTE format('GRANT %s ON FUNCTION %s TO PUBLIC',
                     r.privilege_type, r.function_name);
    ELSE
      EXECUTE format('GRANT %s ON FUNCTION %s TO %I',
                     r.privilege_type, r.function_name, r.grantee);
    END IF;
  END LOOP;

  -- Postcheck: the live ACL equals the captured pre-state, in both directions -
  -- nothing missing, and nothing this rollback invented. Joined on function oid,
  -- grantee oid (0 is PUBLIC) and privilege, so neither a quoted role name nor
  -- the search path's effect on regprocedure::text can make equal rows look
  -- different or different rows look equal.
  SELECT count(*) INTO v_diff
    FROM (
      SELECT p.oid AS f_oid, a.grantee AS g_oid, a.privilege_type AS t
        FROM pg_proc p
        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
       WHERE p.oid IN (
               'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
               'public.is_admin(uuid)'::regprocedure,
               'public.is_supervisor_of(uuid,uuid)'::regprocedure,
               'public._is_global_admin_uid(uuid)'::regprocedure)
         AND a.privilege_type = 'EXECUTE'
    ) live
    FULL JOIN (
      SELECT DISTINCT to_regprocedure(s.function_name)::oid AS f_oid,
             CASE WHEN s.grantee = 'PUBLIC' THEN 0
                  ELSE (SELECT pr.oid FROM pg_roles pr WHERE pr.rolname = s.grantee)
             END AS g_oid,
             s.privilege_type AS t
        FROM public._acl_tightening_880_prestate s
    ) saved
      ON saved.f_oid = live.f_oid
     AND saved.g_oid = live.g_oid
     AND saved.t = live.t
   WHERE live.f_oid IS NULL OR saved.f_oid IS NULL;

  IF v_diff <> 0 THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: the live ACL differs from the captured pre-state in % entries', v_diff;
  END IF;
END $$;
