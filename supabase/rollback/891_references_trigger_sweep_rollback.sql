-- Rollback for migration 891: the REFERENCES/TRIGGER sweep.
--
-- 891 removes two privileges that nothing in the app uses, from every relation in
-- public it can reach. The rollback puts them back, because a rollback that
-- leaves the schema different from where it started is not a rollback.
--
-- It re-grants on every relation the applier can act on, which is the same rule
-- 891 itself used. That is deliberately the whole reachable set rather than the
-- exact set 891 changed: the grants being restored were baseline-dump artifacts
-- that sat on every relation in public, and re-granting a privilege that was
-- already there is a no-op. If a caller ever needs REFERENCES or TRIGGER on one
-- relation, that is a grant to add in its own migration with a reason, not a
-- rollback to run blind.
--
-- The five relations owned by supabase_admin were never changed by 891 and are
-- not touched here.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
DECLARE
  r       record;
  v_back  text[] := '{}';
BEGIN
  FOR r IN
    SELECT c.oid::regclass AS rel, c.relname, pg_get_userbyid(c.relowner) AS owner
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relkind IN ('r','p','v','m','f')
     ORDER BY c.relname
  LOOP
    IF pg_has_role(current_user, r.owner, 'MEMBER') THEN
      EXECUTE format('GRANT REFERENCES, TRIGGER ON TABLE %s TO anon, authenticated', r.rel);
      v_back := v_back || r.relname;
    END IF;
  END LOOP;

  RAISE NOTICE '891 rollback: re-granted REFERENCES/TRIGGER on %; the '
               'supabase_admin-owned relations were never changed by 891',
    coalesce(array_to_string(v_back, ', '), '(none)');
END
$rb$;
