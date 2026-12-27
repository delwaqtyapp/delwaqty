-- 1439: the ACL residue tripwire becomes callable as an invariant assert, so the chain build and
-- the nightly production job re-check it after every migration instead of only where 1412 ran.
--
-- WHY THIS EXISTS. tool/chain_invariant_asserts.txt is the list the chain build and the production
-- job read, and it needs a first entry or the empty-list refusal has nothing to accept: a rule with
-- no legal entry is a wall, not a rule. This is the smallest honest entry - it does not invent a new
-- invariant, it makes 1412's existing one callable by the machinery, which calls `PERFORM fn()` and
-- treats a raised exception as the failure.
--
-- THE INVARIANT IS 1412'S, NOT A SECOND DEFINITION OF IT. 1412 defines three functions: the residue
-- query (every client REFERENCES/TRIGGER grant on a relation in public), a twelve-row allowlist
-- (three supabase_admin-owned postgis relations, four client grants each), and the set difference
-- between them. This function calls that difference and raises when it returns any row. Nothing
-- here re-states the allowlist or the query: if 1412's definition changes, this assert changes with
-- it, which is the property that stops two copies of one invariant drifting apart.
--
-- WHY THE HEADER COUNT IS NOT TYPED. The allowlist's size is derived by 1412 and printed by it, and
-- this file does not carry a number that would go stale the next time a postgis relation is added.
-- The postcheck below asserts the function exists, takes no arguments and is not client surface;
-- what it refuses on is the residue, at call time, on the database it is called against.
--
-- NUMBER. 1439, allocated by main on 2026-12-27 15:33 EET. Measured at cut: master 712f171e, tree
-- top 1434, production high-water 1434, and 1435-1438 held as claims above it.
--
-- Rollback: supabase/rollback/1439_acl_residue_invariant_assert_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public._1439_acl_residue_invariant()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_rows text;
BEGIN
  SELECT string_agg(format('%s | %s | %s', r.object_name, r.grantee, r.privilege), E'\n')
    INTO v_rows
    FROM public._1412_unexpected_residue() r;
  IF v_rows IS NOT NULL THEN
    RAISE EXCEPTION '1439: client REFERENCES/TRIGGER residue outside 1412''s allowlist - % row(s): %',
      (SELECT count(*) FROM public._1412_unexpected_residue()), v_rows;
  END IF;
END
$fn$;

COMMENT ON FUNCTION public._1439_acl_residue_invariant() IS
  '1439: the invariant assert the chain build and the production job call after every migration. Raises when 1412''s residue set difference returns any row. Returns void; a pass is an absence of exception, not a value.';

-- A guard that notices new client surface must not itself be new client surface. 1294's shape, on
-- 1294's reasoning, the same way 1412 revoked its own three.
REVOKE ALL ON FUNCTION public._1439_acl_residue_invariant() FROM PUBLIC, anon, authenticated, service_role;

-- ─── postchecks ──────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_oid oid := to_regprocedure('public._1439_acl_residue_invariant()');
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1439: the assert function was not installed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = v_oid AND p.pronargs <> 0) THEN
    RAISE EXCEPTION '1439: the assert takes arguments; the machinery calls it as fn() and it must take none';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1439: a client role can execute the assert; it is internal surface';
  END IF;
  IF to_regprocedure('public._1412_unexpected_residue()') IS NULL THEN
    RAISE EXCEPTION '1439: 1412''s residue function is missing - this assert is a wrapper over it, not a second definition, and it will not run without it';
  END IF;
END
$post$;
