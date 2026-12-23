-- 1422: public.is_admin(uuid) is executable by authenticated on production, and 880 revoked it.
--
-- WHAT THIS DOES. It restores the state 880 intended for one function: EXECUTE on
-- public.is_admin(uuid) revoked from PUBLIC and from authenticated, with service_role's grant left
-- alone because 880 asserts it and the admin RPCs need it.
--
-- WHAT IT DOES NOT DO, and this paragraph is the point of the header: it does not explain how the
-- grant came back. It cannot. A production read found 880's three other revokes standing, its
-- prestate table present with 13 rows and its registry row holding 880's own SQL, so 880 ran; and
-- a rollback would have restored all four functions rather than this one. What remains is a
-- targeted GRANT run after the apply, outside the registry, from a path the repository cannot see:
-- a manual session, the dashboard SQL editor, a file applied by hand rather than through the
-- applier, or a function-level restore from a dump carrying proacl. Nothing in this repository
-- records sessions or statements, so nothing here can say which. A green apply of this file is
-- evidence that the intended state is installed now; it is NOT evidence that the anomaly is
-- understood, and the next reader should not read it as such.
--
-- WHY A REVOKE IS THE RIGHT SHAPE ANYWAY. A revoke that was undone once can be undone again, and
-- this file is not the answer to that - the test beside it is: supabase/tests/1422_acl_drift_880.sql
-- reads the ACL of all four functions 880 pinned on every run of the database-backed suite, so the
-- next time one of them moves, CI says so instead of a production read six weeks later.
--
-- This does not touch the general question of whether anything re-reads ACLs after apply; that is
-- a separate decision and this file is one instance of it.

DO $pre$
BEGIN
  IF to_regprocedure('public.is_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '1422: public.is_admin(uuid) is missing; 880 was written against it and this file restores one of its revokes';
  END IF;
END
$pre$;

REVOKE ALL ON FUNCTION public.is_admin(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_admin(uuid) FROM authenticated;

-- The result is read back from the catalogue rather than assumed: aclexplode over the effective
-- ACL, which is what 880's prestate table was built from, so the check and the finding speak about
-- the same object.
DO $post$
DECLARE
  v_client_exec boolean;
  v_service_exec boolean;
BEGIN
  -- The same grantee set the drift test asserts on: PUBLIC, anon and authenticated. Asking this
  -- read-back only about PUBLIC and authenticated would let an explicit grant to anon pass the
  -- migration and fail the test that is supposed to be checking the migration - the migration
  -- narrower than its own test is the asymmetry this whole family of findings is about.
  SELECT bool_or(a.grantee IN (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid)
                 AND a.privilege_type = 'EXECUTE')
    INTO v_client_exec
    FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
   WHERE p.oid = 'public.is_admin(uuid)'::regprocedure;

  IF coalesce(v_client_exec, false) THEN
    RAISE EXCEPTION '1422 ASSERT FAILED: PUBLIC or authenticated can still execute is_admin(uuid) after the revoke';
  END IF;

  SELECT bool_or(a.grantee = 'service_role'::regrole::oid AND a.privilege_type = 'EXECUTE')
    INTO v_service_exec
    FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
   WHERE p.oid = 'public.is_admin(uuid)'::regprocedure;

  IF NOT coalesce(v_service_exec, false) THEN
    RAISE EXCEPTION '1422 ASSERT FAILED: service_role lost EXECUTE on is_admin(uuid); the admin RPCs call it through their definer, but 880 pinned that grant deliberately and this file must not move it';
  END IF;
END
$post$;
