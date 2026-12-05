-- 891: take the write-class grants off the extension relations in public.
--
-- Five relations in public carry anon and authenticated write-class grants that
-- no migration in this repo handed out. They come from the extensions:
--
--   geography_columns, geometry_columns, spatial_ref_sys   PostGIS, owner supabase_admin
--   tap_funky, pg_all_foreign_keys                         pgtap views
--
-- The grants themselves are a dump artifact: Supabase's baseline grants ALL on
-- every table in public to anon and authenticated, and these relations were
-- created after that baseline. Nothing in the app writes any of them.
--
-- 864 tried this and could not finish: the migration role is neither the owner
-- of the PostGIS relations nor a member of the owner role, so REVOKE printed
--   WARNING: no privileges could be revoked for "<rel>"
-- exited 0, and changed nothing. 864 recorded the refusals (55000 and 42501) and
-- its own audit table shows the grants still there. 448's section 6 then named
-- those five relations as a written-down residue instead of filtering them out.
--
-- This migration makes the attempt properly instead of by hand: for each named
-- relation it revokes only where the applier can actually act on it, and it
-- raises a warning naming the ones it could not touch, so a run that did
-- nothing cannot be mistaken for a run that succeeded. The pgtap views are
-- created in a database the harness has touched, owned by the role that created
-- the extension, so those two are expected to go through.
--
-- Reads are left alone on purpose. anon SELECT on spatial_ref_sys is harmless
-- and authenticated SELECT is used by ST_Transform paths; only INSERT, UPDATE,
-- DELETE, TRUNCATE, REFERENCES and TRIGGER are revoked.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $mig$
DECLARE
  v_names   text[] := ARRAY['geography_columns','geometry_columns',
                            'spatial_ref_sys','tap_funky','pg_all_foreign_keys'];
  r         record;
  v_revoked text[] := '{}';
  v_blocked text[] := '{}';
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
      EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER '
                     'ON TABLE %s FROM anon, authenticated', r.rel);
      v_revoked := v_revoked || r.relname;
    ELSE
      v_blocked := v_blocked || (r.relname || ' (owner ' || r.owner || ')');
    END IF;
  END LOOP;

  RAISE NOTICE '891: revoked write-class grants on %',
    coalesce(array_to_string(v_revoked, ', '), '(none)');

  IF cardinality(v_blocked) > 0 THEN
    RAISE WARNING '891: could not revoke on % - the applier is not the owner and '
                  'not a member of the owner role, so those grants stay',
      array_to_string(v_blocked, ', ');
  END IF;
END
$mig$;
