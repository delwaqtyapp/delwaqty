-- 891: no client role holds REFERENCES or TRIGGER on any relation in public.
--
-- 449's section 6 sweeps public for anon REFERENCES/TRIGGER and fails, naming
-- twelve grant rows on six relations. Measured in CI (run 47575602813, the
-- temporary diagnostic that prints current_user and ownership):
--
--   who | postgres | off          -- the migration role is not a superuser
--   rel | geography_columns   | v | supabase_admin
--   rel | geometry_columns    | v | supabase_admin
--   rel | pg_all_foreign_keys | v | supabase_admin
--   rel | spatial_ref_sys     | r | supabase_admin
--   rel | tap_funky           | v | supabase_admin
--   rel | service_reviews_public | v | postgres
--
-- So there are two different things in that list, and they need two different
-- answers.
--
-- service_reviews_public is ours. It is a view created by 587/588 and owned by
-- the role that applies migrations. It still carries anon REFERENCES and
-- TRIGGER because nothing in this repo has ever swept those two privileges:
-- 667's audit covers INSERT, UPDATE, DELETE, TRUNCATE and MAINTAIN, and 864's
-- sweep on the triage branch does the same set. REFERENCES and TRIGGER are the
-- two nobody looked at, and 449's sweep is the first thing that did.
--
-- The other five belong to supabase_admin. The applier is neither the owner nor
-- a member of that role and is not a superuser, so REVOKE on them prints
--   WARNING: no privileges could be revoked for "<rel>"
-- exits 0 and changes nothing. 864 measured the same wall for the three PostGIS
-- relations, and this run measures it for the two pgtap views as well: they are
-- extension objects in the same image, owned by the same role.
--
-- This migration therefore sweeps every relation in public, not a name list,
-- because the next view someone creates in public would otherwise need its own
-- migration. Where the applier can act it revokes; where it cannot it says which
-- relations it left alone, so a run that changed nothing cannot be mistaken for
-- a run that succeeded.
--
-- Only REFERENCES and TRIGGER. SELECT, INSERT, UPDATE and DELETE are the app's
-- surface and are governed by RLS and by the earlier sweeps; TRUNCATE is already
-- clean in every database we build and 667 audits it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $mig$
DECLARE
  r         record;
  v_revoked text[] := '{}';
  v_blocked text[] := '{}';
BEGIN
  FOR r IN
    SELECT c.oid::regclass AS rel, c.relname, pg_get_userbyid(c.relowner) AS owner
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relkind IN ('r','p','v','m','f')
       AND (has_table_privilege('anon', c.oid, 'REFERENCES')
         OR has_table_privilege('anon', c.oid, 'TRIGGER')
         OR has_table_privilege('authenticated', c.oid, 'REFERENCES')
         OR has_table_privilege('authenticated', c.oid, 'TRIGGER'))
     ORDER BY c.relname
  LOOP
    IF pg_has_role(current_user, r.owner, 'MEMBER') THEN
      EXECUTE format('REVOKE REFERENCES, TRIGGER ON TABLE %s FROM anon, authenticated', r.rel);
      v_revoked := v_revoked || r.relname;
    ELSE
      v_blocked := v_blocked || (r.relname || ' (owner ' || r.owner || ')');
    END IF;
  END LOOP;

  RAISE NOTICE '891: revoked REFERENCES/TRIGGER on %',
    coalesce(array_to_string(v_revoked, ', '), '(none)');

  IF cardinality(v_blocked) > 0 THEN
    RAISE WARNING '891: could not revoke on % - the applier is not the owner, '
                  'not a member of the owner role and not a superuser, so those '
                  'grants stay',
      array_to_string(v_blocked, ', ');
  END IF;
END
$mig$;
