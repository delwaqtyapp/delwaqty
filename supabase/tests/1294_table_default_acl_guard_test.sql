-- 1294: the guard must refuse, and the test proves it by making it refuse.
--
-- Runs inside one transaction and rolls back, so the scratch schema and its defaults leave nothing
-- behind. It needs no superuser: a role can set its own default ACL in a schema it may create in, and
-- the guard reads the catalogue rather than any privilege, so this runs where the guard runs.
--
-- If the RAISE inside assert_table_default_clean is removed, the first DO block below reports that the
-- guard answered instead of refusing and the file fails. That is the mutation proof.
--
-- Sections 1-9 call the guard and the detectors directly. Section 10 asks a different question: does
-- the migration's OWN self-check loop survive meeting a schema-global row? The loop runs inside the
-- migration, so the only way to put a global row in front of it is to re-apply the migration with one
-- present, which section 10 does with psql's \i. Against the head before that fix it aborts with
-- 3F000 "schema <global> does not exist", so the section can fail.

BEGIN;

CREATE SCHEMA t1294_dirty;
CREATE SCHEMA t1294_clean;
CREATE SCHEMA t1294_public;
CREATE SCHEMA t1294_seq;
CREATE SCHEMA t1294_fn;

-- a default that grants a client role: the case the guard exists for
ALTER DEFAULT PRIVILEGES IN SCHEMA t1294_dirty GRANT SELECT, INSERT ON TABLES TO anon;

-- a default that grants only a non-client role: must pass
ALTER DEFAULT PRIVILEGES IN SCHEMA t1294_clean GRANT SELECT ON TABLES TO service_role;

-- a default that grants PUBLIC, which no role join would see
ALTER DEFAULT PRIVILEGES IN SCHEMA t1294_public GRANT SELECT ON TABLES TO PUBLIC;

-- a sequence default and a function default granting a client role: the wide detector's cases
ALTER DEFAULT PRIVILEGES IN SCHEMA t1294_seq GRANT USAGE ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA t1294_fn GRANT EXECUTE ON FUNCTIONS TO authenticated;

DO $t$
DECLARE v_state text; v_msg text; v_hint text;
BEGIN
  -- 1. the dirty default is refused, with the grantee and the privilege named in the message
  BEGIN
    PERFORM public.assert_table_default_clean('t1294_dirty', current_user);
    RAISE EXCEPTION '1294 test: the guard answered cleanly for a schema whose default grants anon, so the refusal is not wired';
  EXCEPTION WHEN insufficient_privilege THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_hint = PG_EXCEPTION_HINT;
    IF v_msg NOT LIKE '%anon SELECT%' AND v_msg NOT LIKE '%anon INSERT%' THEN
      RAISE EXCEPTION '1294 test: refused, but the message does not name the grantee and privilege: %', v_msg;
    END IF;
    IF v_hint IS NULL OR v_hint NOT LIKE '%exact GRANT statements%' OR v_hint NOT LIKE '%supervising partner%' THEN
      RAISE EXCEPTION '1294 test: refused without saying what to do instead; hint was %', v_hint;
    END IF;
    RAISE NOTICE '1294 test: refused (42501) and the hint says what to do';
  END;

  -- 2. a default granting only a non-client role passes
  PERFORM public.assert_table_default_clean('t1294_clean', current_user);
  RAISE NOTICE '1294 test: a service_role-only default is not refused';

  -- 3. PUBLIC is refused and reported as PUBLIC, not as a missing role
  BEGIN
    PERFORM public.assert_table_default_clean('t1294_public', current_user);
    RAISE EXCEPTION '1294 test: the guard answered cleanly for a PUBLIC default';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '1294 test: a PUBLIC default is refused';
  END;
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
                  WHERE d.schema_name = 't1294_public' AND d.grantee = 'PUBLIC') THEN
    RAISE EXCEPTION '1294 test: the detector did not report the PUBLIC grant as PUBLIC';
  END IF;

  -- 4. a schema that does not exist refuses rather than answering clean
  BEGIN
    PERFORM public.assert_table_default_clean('t1294_absent', current_user);
    RAISE EXCEPTION '1294 test: the guard answered cleanly for a schema that does not exist';
  EXCEPTION WHEN invalid_schema_name THEN
    RAISE NOTICE '1294 test: a missing schema raises 3F000';
  END;

  -- 5. no owner means no answer, rather than an answer about current_user
  BEGIN
    PERFORM public.assert_table_default_clean('t1294_dirty', NULL);
    RAISE EXCEPTION '1294 test: the guard accepted a NULL owner';
  EXCEPTION WHEN invalid_parameter_value THEN
    RAISE NOTICE '1294 test: a NULL owner raises 22023';
  END;

  -- 6. the detector reports the dirty pair and not the clean one
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
                  WHERE d.schema_name = 't1294_dirty' AND d.acl_owner = current_user) THEN
    RAISE EXCEPTION '1294 test: the detector did not report the dirty pair';
  END IF;
  IF EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
              WHERE d.schema_name = 't1294_clean') THEN
    RAISE EXCEPTION '1294 test: the detector reported the clean schema';
  END IF;
  RAISE NOTICE '1294 test: detector reports the dirty pair and skips the clean one';

  -- 7. the wide detector reports sequence and function defaults, with the type named
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
                  WHERE d.schema_name = 't1294_seq' AND d.object_type = 'sequence'
                    AND d.grantee = 'authenticated' AND d.privilege_type = 'USAGE') THEN
    RAISE EXCEPTION '1294 test: the wide detector did not report the sequence default as sequence/USAGE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
                  WHERE d.schema_name = 't1294_fn' AND d.object_type = 'function'
                    AND d.grantee = 'authenticated' AND d.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION '1294 test: the wide detector did not report the function default as function/EXECUTE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
                  WHERE d.schema_name = 't1294_dirty' AND d.object_type = 'table') THEN
    RAISE EXCEPTION '1294 test: the wide detector did not report the table default as table';
  END IF;
  IF EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
              WHERE d.schema_name = 't1294_clean') THEN
    RAISE EXCEPTION '1294 test: the wide detector reported the clean schema';
  END IF;
  -- 8. the table detector stays table-only: it must not see the sequence or function defaults
  IF EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
              WHERE d.schema_name IN ('t1294_seq', 't1294_fn')) THEN
    RAISE EXCEPTION '1294 test: the table detector reported a sequence or function default';
  END IF;
  RAISE NOTICE '1294 test: wide detector reports sequence, function and table with the type named, and the table detector stays table-only';

  -- 9. a SCHEMA-GLOBAL default - written without IN SCHEMA, so defaclnamespace = 0 - is refused
  --    for a schema that has no default of its own. This is the case both detectors used to drop
  --    on an inner join to pg_namespace: the guard answered clean while a table created under it
  --    was readable by the client role. Proved by making it refuse, then revoked so the rest of
  --    the run is unaffected (the whole file rolls back as well).
  ALTER DEFAULT PRIVILEGES GRANT SELECT ON TABLES TO anon;
  BEGIN
    PERFORM public.assert_table_default_clean('t1294_clean', current_user);
    RAISE EXCEPTION '1294 test: the guard answered cleanly under a schema-global default that grants anon, so the <global> row is still being dropped';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '1294 test: a schema-global default is refused for a schema that has no default of its own';
  END;
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
                  WHERE d.schema_name = '<global>' AND d.object_type = 'table' AND d.grantee = 'anon') THEN
    RAISE EXCEPTION '1294 test: the wide detector did not report the schema-global default as <global>';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
                  WHERE d.schema_name = '<global>' AND d.grantee = 'anon') THEN
    RAISE EXCEPTION '1294 test: the table detector did not report the schema-global default as <global>';
  END IF;
  ALTER DEFAULT PRIVILEGES REVOKE SELECT ON TABLES FROM anon;
  PERFORM public.assert_table_default_clean('t1294_clean', current_user);
  RAISE NOTICE '1294 test: with the global default revoked the same schema passes again, so the refusal was the row and not the schema';
END
$t$;

-- 10. THE MIGRATION'S SELF-CHECK LOOP MUST SURVIVE MEETING A GLOBAL ROW. Section 9 proves the guard
--     refuses a global default when it is called directly; that is a different claim from this file's
--     DO block completing when the catalogue carries one, and only the first was tested. The loop
--     runs inside the migration, so a global row has to be in the catalogue when the migration runs:
--     \i re-applies the real file, not a copy of its logic. The runner hands each file to psql from
--     the repo root, which is what makes the relative path resolve.
ALTER DEFAULT PRIVILEGES GRANT SELECT ON TABLES TO anon;
\i supabase/migrations/1294_table_default_acl_guard.sql
DO $t10$
BEGIN
  -- Reaching this block at all is the assertion: a loop that aborted on the '<global>' label would
  -- have stopped the \i above with 3F000. The check says what the loop met.
  IF NOT EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
                  WHERE d.schema_name = '<global>' AND d.grantee = 'anon') THEN
    RAISE EXCEPTION '1294 test: the global default was not in the catalogue when the migration was re-applied';
  END IF;
  RAISE NOTICE '1294 test: the migration re-applied with a schema-global client default present and its self-check loop completed and refused it';
END
$t10$;

ALTER DEFAULT PRIVILEGES REVOKE SELECT ON TABLES FROM anon;

ROLLBACK;
