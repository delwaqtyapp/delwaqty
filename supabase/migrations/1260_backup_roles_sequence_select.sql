-- 1260: let the production backup roles read sequences, so pg_dump can finish.
--
-- NUMBER AUTHORITY: master 198f00c3d has no docs/MIGRATION_NUMBERS.md (that ledger is unmerged, #1369).
-- 1260 was confirmed against the migration directory (top file there: 1256) and tool/check_migration_numbers.py
-- (passes, no shared number), plus every ref on origin (nothing at 1260 or above). 1257-1259 are held by
-- open branches and are not on master; 1260 applies only after they do.
--
-- The nightly dump failed with: permission denied for sequence commission_rates_id_seq. pg_dump
-- reads last_value from every sequence in the schema it dumps. The backup roles were granted SELECT
-- on tables (the default ACL for relations in public carries backup=r and backup_ro=r, see 1208) and
-- never on sequences, so the first sequence stops the whole dump.
--
-- What is granted: SELECT on sequences only. On a sequence, SELECT allows reading last_value and
-- nothing else. nextval and setval need USAGE and UPDATE, which are not granted, so the roles stay
-- read-only: a backup can look at a counter and cannot move it.
--
-- Two statements per role, both needed:
--   1. GRANT SELECT ON ALL SEQUENCES IN SCHEMA public: the sequences that exist now.
--   2. ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON SEQUENCES: the
--      sequence the next migration creates. Without it the dump breaks again the first time anyone
--      adds a serial column. `postgres` is the role the applier runs as, so it is the owner whose
--      default ACL applies to what migrations create.
--
-- Which roles: the two the tree already names as backup roles, `backup` and `backup_ro` (1208 reads
-- prod's relation default as {..., backup=r, backup_ro=r}). The workflow takes its role from a secret
-- (PGUSER), so which of the two the dump uses is not in the tree; both get the same read-only grant
-- so the fix does not depend on guessing. Neither role exists on staging or on a local stack, so each
-- is granted only if it exists, and the notice says which were skipped. A role that does not exist is
-- not an error here, it is the normal state off production.
--
-- REVERSIBLE: supabase/rollback/1260_backup_roles_sequence_select_rollback.sql revokes both.
-- No data changes, no object is created or dropped.

DO $grant$
DECLARE
  v_role   text;
  v_done   text[] := '{}';
  v_skip   text[] := '{}';
  v_seq    record;
  v_missing text[];
BEGIN
  FOREACH v_role IN ARRAY ARRAY['backup', 'backup_ro'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
      v_skip := v_skip || v_role;
      CONTINUE;
    END IF;
    EXECUTE format('GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO %I', v_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON SEQUENCES TO %I', v_role);
    v_done := v_done || v_role;

    -- The check names the thing under test: every sequence in public, for this role.
    SELECT array_agg(c.relname::text ORDER BY c.relname) INTO v_missing
      FROM pg_class c
      JOIN pg_sequence sq ON sq.seqrelid = c.oid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND NOT has_sequence_privilege(v_role, sq.seqrelid, 'SELECT');
    IF v_missing IS NOT NULL THEN
      RAISE EXCEPTION '1260: % still cannot SELECT sequence(s): % (a sequence owned by another role cannot be granted by postgres)', v_role, v_missing;
    END IF;
    -- Read-only means read-only: if the role can move a counter, this grant is not what was meant.
    FOR v_seq IN
      SELECT c.relname FROM pg_class c JOIN pg_sequence sq ON sq.seqrelid = c.oid JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public'
         AND (has_sequence_privilege(v_role, sq.seqrelid, 'USAGE') OR has_sequence_privilege(v_role, sq.seqrelid, 'UPDATE'))
    LOOP
      RAISE EXCEPTION '1260: % can write sequence %: it holds USAGE or UPDATE, so it is not read-only', v_role, v_seq.relname;
    END LOOP;

    IF NOT EXISTS (
      SELECT 1 FROM pg_default_acl d
        JOIN pg_namespace n ON n.oid = d.defaclnamespace
       WHERE n.nspname = 'public' AND d.defaclobjtype = 'S'
         AND d.defaclrole = 'postgres'::regrole
         AND EXISTS (SELECT 1 FROM aclexplode(d.defaclacl) a
                      WHERE a.grantee = v_role::regrole AND a.privilege_type = 'SELECT')
    ) THEN
      RAISE EXCEPTION '1260: no default SELECT on sequences in public for % after the ALTER DEFAULT PRIVILEGES', v_role;
    END IF;
  END LOOP;

  RAISE NOTICE '1260: sequence SELECT granted to: %; role absent, skipped: %',
    coalesce(nullif(array_to_string(v_done, ', '), ''), 'none'),
    coalesce(nullif(array_to_string(v_skip, ', '), ''), 'none');
END
$grant$;
