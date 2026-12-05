-- Rollback for migration 891: the write-class grants on the extension relations.
--
-- 891 only ever changes two of the five names: the pgtap views, which the role
-- that installs the extension owns. The three PostGIS relations are held by
-- supabase_admin and 891 cannot touch them, so there is nothing to undo there
-- and this file does not pretend otherwise.
--
-- Where 891 did revoke, the rollback puts the grant back, because unlike 864's
-- blanket sweep this one made a real change to a real relation and a rollback
-- that leaves the schema different from where it started is not a rollback. The
-- grant restored is the one the baseline gave: the full write-class set to both
-- roles. It is a hole, which is why the rollback is the thing that puts it back
-- and the migration is the thing that closes it.
--
-- Guarded the same way as the migration: only where the applier can act on the
-- relation.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
DECLARE
  v_names  text[] := ARRAY['geography_columns','geometry_columns',
                           'spatial_ref_sys','tap_funky','pg_all_foreign_keys'];
  r        record;
  v_back   text[] := '{}';
BEGIN
  FOR r IN
    SELECT c.oid::regclass AS rel, c.relname, pg_get_userbyid(c.relowner) AS owner
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relname = ANY (v_names)
       AND c.relkind IN ('r','p','v','m','f')
  LOOP
    IF pg_has_role(current_user, r.owner, 'MEMBER') THEN
      EXECUTE format('GRANT INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER '
                     'ON TABLE %s TO anon, authenticated', r.rel);
      v_back := v_back || r.relname;
    END IF;
  END LOOP;

  RAISE NOTICE '891 rollback: re-granted write-class privileges on %; the '
               'supabase_admin-owned relations were never changed by 891',
    coalesce(array_to_string(v_back, ', '), '(none)');
END
$rb$;
