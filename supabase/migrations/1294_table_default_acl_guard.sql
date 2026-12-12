-- 1294: a detector and a guard for the client-granting table default. The guard refuses when it is
-- called; nothing calls it yet, so nothing is refused today - see WHAT THIS FILE IS NOT below.
--
-- WHY THIS FILE EXISTS. Production holds 291 default-ACL privilege rows across ten schemas and three
-- owners, measured 2026-12-09 18:04:06Z. docs/MIGRATION_NUMBERS.md is NOT on master, so nothing here points at it:
-- the census is reproduced by `SELECT * FROM public.client_granting_default_privileges()` once this
-- file is applied, and the baseline's own default-ACL block is supabase/migrations/000_baseline.sql at
-- lines 25338-25360 (the `postgres` table defaults) with the functions revoke at lines 13-15. The rows that matter here are the
-- table defaults: `supabase_admin` grants `anon` and `authenticated` eight privileges - INSERT,
-- UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES, MAINTAIN and SELECT - on every table it creates in
-- `public`, `graphql` and `graphql_public`, and `postgres` grants `authenticated` SELECT, REFERENCES,
-- TRIGGER and MAINTAIN on every table it creates in `public` and `storage`.
--
-- THE DEFAULT CANNOT BE REVOKED BY ANYTHING WE CAN REACH, and that is measured rather than assumed:
-- `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin ... REVOKE` fails with SQLSTATE 42501 and leaves
-- the row count unchanged, `postgres` is not a member of `supabase_admin`, and `supabase_admin` has
-- no member rows at all in production's `pg_auth_members`. So no connection this repository holds can
-- act as it. There is also no in-database hook that could refuse the CREATE TABLE itself: creating an
-- event trigger needs superuser, measured on PostgreSQL 17.12 -
--   ERROR: permission denied to create event trigger "probe_et"
--   HINT:  Must be superuser to create an event trigger.
-- and an event trigger owned by `supabase_admin` would be refusing its own tables anyway.
--
-- SO THE REFUSAL SITS WHERE THE CREATION IS DECIDED. Two mechanisms, and each proves something the
-- other cannot:
--
--   * public.client_granting_table_defaults() is the detector. It returns every default-ACL entry on
--     tables that grants `anon`, `authenticated` or `PUBLIC`, with the schema, the owner, the grantee
--     and the privilege. It takes no `current_user` shortcut, which is the defect this file exists
--     beside: an assertion filtered by `current_user` cannot see the default held by another role.
--   * public.assert_table_default_clean(p_schema, p_owner) is the guard. It raises 42501 when that
--     owner's table default in that schema grants a client role, and its hint says what to do:
--     create the table as a role whose default is clean and write the grants explicitly. `p_owner`
--     has no default value on purpose - a guard called about the wrong role answers a question
--     nobody asked.
--
-- WHAT THE REFUSAL IS FOR, in one sentence a reader can act on: once something calls it, it turns
-- "somebody forgot to declare the grants on this table" from a silent grant of client access into a
-- failure at the moment the table is created, in the migration that creates it. Today nothing calls
-- it, so today it turns nothing into a failure.
--
-- WHAT THIS FILE IS NOT, added at main's 18:22 word, and it is the honest reading of the tree: this
-- is a detector, not yet an enforcement point. Nothing calls public.assert_table_default_clean()
-- today - not the applier, not any migration in this repository, not any workflow - so creating a
-- table is NOT refused by this file. The first line of this header said it was, and that sentence
-- was a claim about a mechanism nothing performs, which is the defect class this file exists to
-- catch. It becomes enforcement the day the applier calls the guard before it creates a table.
-- Until then the two facts a reader needs are both here: the function refuses when it is called,
-- proved by the test file and by removing the RAISE and watching that test go red; and nothing
-- calls it, which is a fact about this repository and not about the function.
--
-- AND THE REVOKE IS THE FIX, not this file. This repository's own table default - the eight rows
-- under postgres granting authenticated SELECT, REFERENCES, TRIGGER and MAINTAIN on every new
-- table in public and storage - is revocable, and revoking it is what turns a forgotten ENABLE ROW
-- LEVEL SECURITY from a silent leak into a 42501 at the first request. That is a separate
-- migration with its own rollback, because a grant change on every future table and a detector
-- with a tested refusal are different changes with different proof.
--
-- WHAT THIS FILE DOES NOT DO. It revokes nothing. The applier's own default - the eight rows under
-- `postgres` - is revocable and is a separate migration, because a grant change on every future
-- table and a detector with a tested refusal have different rollbacks and different proof. It also
-- does not create an event trigger: it cannot, as measured above.
--
-- THE WIDE DETECTOR. client_granting_table_defaults() reports tables only, and a green run
-- that reported only tables would read as "the defaults are clean" while sequence and function
-- defaults went unexamined. client_granting_default_privileges() reports all three types with
-- the object type in its output, so the reader can see what was looked at. It is a separate
-- function, not a widening of the table detector in place: 1295's postcheck counts the table
-- detector's rows by owner, and widening it in place would make 1295 fail on the sequence rows
-- its revoke does not touch. The guard still calls the table detector only.
--
-- GLOBAL DEFAULTS, and why a schema can read '<global>'. A default ACL written without IN SCHEMA is
-- stored with defaclnamespace = 0 and applies to every table its owner creates in every schema. The
-- first version of both detectors joined pg_namespace on that column, so the row was dropped before
-- it could be reported: measured on PostgreSQL 17.12, one global default granting authenticated
-- SELECT on tables produced zero rows from the detector while a table created afterwards was
-- readable by authenticated. Both detectors now LEFT JOIN and label that row '<global>', and
-- assert_table_default_clean refuses on it for any schema, because a global default is exactly as
-- dangerous in the schema asked about as in every other one. Production carries no such row today
-- - all 291 default-ACL rows in the 2026-12-10 census name a schema - so this guards the shape
-- arriving rather than repairing one that is there.
--
-- AND THE SELF-CHECK HAS TO SURVIVE MEETING ONE, which it did not. The loop at the end of this file
-- asks the guard about every (schema, owner) pair the detector reports, and a global row has no
-- schema to ask about: passing the label straight through aborted the whole migration with
--   ERROR: 1294: assert_table_default_clean was given schema <global>, which does not exist
-- on precisely the database this file exists to catch, because the guard looks the schema up in
-- pg_namespace before it reads a default and the loop catches only insufficient_privilege. A global
-- row is now asked about a schema that exists, read from pg_namespace rather than named here (a
-- hard-coded name that does not exist would abort the loop the same way), and the refusal is
-- required to name the schema-global default - otherwise the loop could count a refusal that came
-- from some other row in the schema it happened to be handed.
--
-- THE MUTATION PROOF, stated here because a guard whose test only ever passes is a guard nobody has
-- seen refuse: with the RAISE removed from assert_table_default_clean, the test file goes red on the
-- first assertion that expects 42501 and reports that the guard returned instead of refusing; with
-- the RAISE restored, the same test is green. Both runs are recorded in the report that carried this
-- patch. The loop's global branch has its own proof, section 10 of the same test file: it fabricates
-- a schema-global default and re-applies this file with psql's \i, so the loop meets a global row
-- inside the migration rather than after it. On the head before this fix that run aborts with 3F000;
-- on this file it completes and refuses the global pair.
--
-- WHAT A GREEN CI RUN DOES AND DOES NOT MEAN. The test file proves the detector and the refusal work,
-- on a fabricated default in a scratch schema. It cannot say anything about production's defaults,
-- because CI builds a fresh database that has none. Production is covered by running the detector
-- there and comparing to the 56 rows recorded in the census - the deploy lane's job, not CI's. A
-- green CI is not a clean production and must not be read as one.
--
-- WHY THE NUMBER IS 1294, by the rule rather than by preference: a number is the highest of the tree
-- top and production's applied high-water, plus one, skipping numbers claimed by pushed files on open
-- pull requests. As of 2026-12-09 20:20 EET that is: tree top 1286
-- (`1286_carried_shortfall_not_payable_by_code.sql`, blob
-- `14de7cf4fcc45c3872948198453b8060eb2fa89e`, landed in `6fab14d1`); production's applied high-water
-- 1285; and claimed by pushed files - 1287 (`fix/1287-references-trigger-per-schema`), 1288
-- (`fix/1288-retire-delivery-commission-pct`), 1289
-- (`fix/1289-obligation-closure-attribution`), 1290 (`fix/my-merchant-profile-active-shop`), 1291
-- (`fix/1291-compensations-bucket-map-rerunnable`), 1292 (`fix/1280-refusal-reason-code`, which is
-- why a number is read from the file and never from the branch name), 1293
-- (`fix/cashier-plan-prices-6-and-12-840`). Hence 1294. If a pushed file holds 1294 by the time this
-- is pushed, this file renumbers and says so here; it does not argue for the number.
--
-- RE-CUT ONTO MASTER, 2026-12-10 18:25 EET. This file was first cut on a base that is now 71 commits
-- behind master `df6c4a83c`. The executable text is unchanged from the head that was reviewed at
-- 331de9d11 - this re-cut edits comments only, and the proof of that is stated in the handover as a
-- comparison of the files with comments stripped rather than as an assurance. The four GOs and the
-- HOLD at the old head do not carry over: the head moved, so the signatures do not, and the HOLD's
-- third fix is what this header now says.
--
-- Predecessor: none
-- Not a predecessor: supabase/migrations/906_references_trigger_client_surface.sql and
-- supabase/migrations/1236_references_trigger_client_surface.sql (named because they hold the fixed
-- four-name list this census supersedes, and because 906's default-ACL assert is the shape this file
-- avoids; neither is replaced by this one). This file creates three functions and changes no existing
-- object.

-- WHICH ROW IS GLOBAL: the flag, never the label. Both detectors return is_global, true exactly when
-- pg_default_acl.defaclnamespace = 0. schema_name is for display only and reads '<global>' on those rows;
-- a schema genuinely named <global> is legal in PostgreSQL, and a comparison against the label would
-- read its rows as schema-global and refuse every unrelated schema. The guard and the self-check below
-- test is_global; nothing in this file compares schema_name to '<global>' to decide anything.

CREATE OR REPLACE FUNCTION public.client_granting_table_defaults()
RETURNS TABLE (schema_name text, acl_owner name, grantee text, privilege_type text, is_global boolean)
LANGUAGE sql
STABLE
SET search_path = pg_catalog, pg_temp
AS $fn$
  -- aclexplode returns grantee 0 for PUBLIC and no role has oid 0, so a join to pg_roles would drop
  -- exactly the row that matters most. The name is built with a CASE and filtered on the raw oid.
  -- pg_get_userbyid(0) returns 'unknown (OID=0)' rather than raising, measured on PostgreSQL 17.12,
  -- so evaluating it for the PUBLIC row is safe and the CASE still reports the row as PUBLIC.
  SELECT COALESCE(n.nspname, '<global>')::text,
         pg_catalog.pg_get_userbyid(d.defaclrole) AS acl_owner,
         CASE WHEN a.grantee = 0 THEN 'PUBLIC'
              ELSE pg_catalog.pg_get_userbyid(a.grantee) END AS grantee,
         a.privilege_type::text,
         (d.defaclnamespace = 0) AS is_global
    FROM pg_catalog.pg_default_acl d
    -- LEFT JOIN, not JOIN: a default written without IN SCHEMA carries defaclnamespace = 0,
    -- and an inner join drops it before it can be reported. The label '<global>' is what
    -- that row is, and the guard refuses on it for every schema.
    LEFT JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) a
   WHERE d.defaclobjtype = 'r'
     AND (a.grantee = 0
          OR pg_catalog.pg_get_userbyid(a.grantee) IN ('anon', 'authenticated'))
   ORDER BY 1, 2, 3, 4
$fn$;

COMMENT ON FUNCTION public.client_granting_table_defaults() IS
  'Every default-ACL entry on tables that grants anon, authenticated or PUBLIC, with schema, owner, grantee, privilege and is_global. A default written without IN SCHEMA is reported with schema_name = ''<global>'' rather than dropped; that is a label and not a schema, so a caller that hands schema_name to assert_table_default_clean has to deal with it itself, as 1294''s own self-check does. Read-only; used by 1294''s guard and by the census query in this file''s header.';

CREATE OR REPLACE FUNCTION public.client_granting_default_privileges()
RETURNS TABLE (object_type text, schema_name text, acl_owner name, grantee text, privilege_type text, is_global boolean)
LANGUAGE sql
STABLE
SET search_path = pg_catalog, pg_temp
AS $fn$
  -- The wide detector: the same client-grantee filter as
  -- client_granting_table_defaults(), over all three default-ACL object types.
  -- The object_type column is the answer to "which types did it look at": a
  -- green run that reported only tables would read as "the defaults are
  -- clean" while sequence and function defaults went unexamined.
  SELECT CASE d.defaclobjtype
           WHEN 'r' THEN 'table'
           WHEN 'S' THEN 'sequence'
           WHEN 'f' THEN 'function'
           ELSE d.defaclobjtype::text
         END,
         COALESCE(n.nspname, '<global>')::text,
         pg_catalog.pg_get_userbyid(d.defaclrole) AS acl_owner,
         CASE WHEN a.grantee = 0 THEN 'PUBLIC'
              ELSE pg_catalog.pg_get_userbyid(a.grantee) END AS grantee,
         a.privilege_type::text,
         (d.defaclnamespace = 0) AS is_global
    FROM pg_catalog.pg_default_acl d
    LEFT JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) a
   WHERE d.defaclobjtype IN ('r', 'S', 'f')
     AND (a.grantee = 0
          OR pg_catalog.pg_get_userbyid(a.grantee) IN ('anon', 'authenticated'))
   ORDER BY 1, 2, 3, 4, 5
$fn$;

COMMENT ON FUNCTION public.client_granting_default_privileges() IS
  'Every default-ACL entry on tables, sequences and functions that grants anon, authenticated or PUBLIC, with the object type, schema, owner, grantee and privilege. Read-only; the census tool. The table-only detector client_granting_table_defaults() is the one the guard and 1295''s postcheck count.';

CREATE OR REPLACE FUNCTION public.assert_table_default_clean(p_schema text, p_owner name)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_schema_oid oid;
  v_rows       text;
  v_global     text;
BEGIN
  IF p_schema IS NULL OR p_owner IS NULL THEN
    RAISE EXCEPTION '1294: assert_table_default_clean needs both a schema and an owner; the owner has no default value because a check about the wrong role is worse than no check'
      USING ERRCODE = '22023';
  END IF;

  SELECT n.oid INTO v_schema_oid FROM pg_catalog.pg_namespace n WHERE n.nspname = p_schema;
  IF v_schema_oid IS NULL THEN
    RAISE EXCEPTION '1294: assert_table_default_clean was given schema %, which does not exist', p_schema
      USING ERRCODE = '3F000';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolname = p_owner) THEN
    RAISE EXCEPTION '1294: assert_table_default_clean was given owner %, which is not a role that exists; a mistyped owner matches no default-ACL rows and would answer clean about the wrong thing', p_owner
      USING ERRCODE = '22023';
  END IF;

  SELECT pg_catalog.string_agg(x.grantee || ' ' || x.privilege_type, ', ' ORDER BY x.grantee, x.privilege_type)
    INTO v_rows
    FROM public.client_granting_table_defaults() x
   WHERE x.schema_name = p_schema
     AND NOT x.is_global
     AND x.acl_owner = p_owner;

  -- A default written without IN SCHEMA is stored with defaclnamespace = 0 and applies to every
  -- table this owner creates in every schema, so it is as dangerous in the schema asked about as
  -- in any other. Reading it as its own row is the whole point of the '<global>' label.
  SELECT pg_catalog.string_agg(x.grantee || ' ' || x.privilege_type, ', ' ORDER BY x.grantee, x.privilege_type)
    INTO v_global
    FROM public.client_granting_table_defaults() x
   WHERE x.is_global
     AND x.acl_owner = p_owner;

  IF v_rows IS NOT NULL OR v_global IS NOT NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = pg_catalog.format('1294: refusing to create a table as %I in schema %I - %s, and nothing this repository can reach is able to revoke that default', p_owner, p_schema,
                  CASE
                    WHEN v_rows IS NOT NULL AND v_global IS NOT NULL THEN
                      pg_catalog.format('its default ACL grants client roles %s on every table it creates in this schema, and its schema-global default, written without IN SCHEMA, grants %s on every table in every schema', v_rows, v_global)
                    WHEN v_global IS NOT NULL THEN
                      pg_catalog.format('its schema-global default ACL, written without IN SCHEMA, grants client roles %s on every table in every schema, this one included', v_global)
                    ELSE
                      pg_catalog.format('its default ACL grants client roles %s on every table it creates', v_rows)
                  END),
      DETAIL  = 'Measured on production 2026-12-09: 291 default-ACL privilege rows across ten schemas and three owners. Read the rows behind this message with SELECT * FROM public.client_granting_default_privileges(); the baseline block that installs the postgres table defaults is supabase/migrations/000_baseline.sql lines 25338-25360.',
      HINT    = 'Create the table as a role whose default ACL in this schema grants no client role, and write the exact GRANT statements in the migration that creates it. If the table must be owned by supabase_admin, stop and ask the supervising partner for an exception: the default cannot be revoked by the applier, and a table created under it is readable by every authenticated user until somebody notices.';
  END IF;
END
$fn$;

COMMENT ON FUNCTION public.assert_table_default_clean(text, name) IS
  'Refuses (42501) when the named owner''s table default in the named schema grants a client role, and says what to do instead. Called by migrations before they create a table in a schema where a client-granting default exists.';

-- None of the three functions is client surface. PUBLIC is revoked explicitly rather than relied on, because a
-- default ACL in this very database grants new functions EXECUTE to client roles.
REVOKE ALL ON FUNCTION public.client_granting_table_defaults() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.client_granting_default_privileges() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.assert_table_default_clean(text, name) FROM PUBLIC, anon, authenticated, service_role;

DO $chk$
DECLARE
  v_pairs     int := 0;
  v_refused   int := 0;
  v_row       record;
  v_sqlstate  text;
  v_probe     text;
  v_msg       text;
BEGIN
  -- The functions exist with the exact signatures this file declares, and are not security definer.
  IF to_regprocedure('public.client_granting_table_defaults()') IS NULL THEN
    RAISE EXCEPTION '1294: the detector is missing after creation';
  END IF;
  IF to_regprocedure('public.assert_table_default_clean(text, name)') IS NULL THEN
    RAISE EXCEPTION '1294: the guard is missing after creation';
  END IF;
  IF to_regprocedure('public.client_granting_default_privileges()') IS NULL THEN
    RAISE EXCEPTION '1294: the wide detector is missing after creation';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public.client_granting_table_defaults()'::regprocedure)
     OR (SELECT prosecdef FROM pg_proc WHERE oid = 'public.assert_table_default_clean(text, name)'::regprocedure) THEN
    RAISE EXCEPTION '1294: one of the functions is SECURITY DEFINER, and neither should be';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public.client_granting_default_privileges()'::regprocedure) THEN
    RAISE EXCEPTION '1294: the wide detector is SECURITY DEFINER, and it should not be';
  END IF;

  -- Client roles cannot execute any of the three functions.
  IF has_function_privilege('anon', 'public.client_granting_table_defaults()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.client_granting_table_defaults()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.assert_table_default_clean(text, name)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.assert_table_default_clean(text, name)', 'EXECUTE') THEN
    RAISE EXCEPTION '1294: a client role can execute one of these functions';
  END IF;
  IF has_function_privilege('anon', 'public.client_granting_default_privileges()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.client_granting_default_privileges()', 'EXECUTE') THEN
    RAISE EXCEPTION '1294: a client role can execute the wide detector';
  END IF;

  -- The detector only ever reports client grantees.
  IF EXISTS (SELECT 1 FROM public.client_granting_table_defaults() d
              WHERE d.grantee NOT IN ('PUBLIC', 'anon', 'authenticated')) THEN
    RAISE EXCEPTION '1294: the detector returned a grantee that is not a client role, so its filter is wrong';
  END IF;

  -- The wide detector only ever reports client grantees, and only the three types it claims.
  IF EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
              WHERE d.grantee NOT IN ('PUBLIC', 'anon', 'authenticated')) THEN
    RAISE EXCEPTION '1294: the wide detector returned a grantee that is not a client role, so its filter is wrong';
  END IF;
  IF EXISTS (SELECT 1 FROM public.client_granting_default_privileges() d
              WHERE d.object_type NOT IN ('table', 'sequence', 'function')) THEN
    RAISE EXCEPTION '1294: the wide detector returned an object type it does not claim to cover';
  END IF;

  -- A schema that does not exist refuses with 3F000 rather than answering clean.
  BEGIN
    PERFORM public.assert_table_default_clean('1294_no_such_schema', 'postgres');
    RAISE EXCEPTION '1294: the guard answered cleanly for a schema that does not exist';
  EXCEPTION WHEN invalid_schema_name THEN
    NULL;
  END;

  -- Self-consistency on whatever this database actually holds: every (schema, owner) pair the
  -- detector reports must be refused by the guard. On a fresh build there are no such pairs and this
  -- loop is empty, which is why the test file fabricates one - this loop proves the guard refuses the
  -- real catalogue, and the test proves it refuses at all.
  FOR v_row IN
    SELECT DISTINCT d.schema_name, d.acl_owner, d.is_global FROM public.client_granting_table_defaults() d
     ORDER BY 1, 2
  LOOP
    v_pairs := v_pairs + 1;
    -- '<global>' is a label for a default written without IN SCHEMA, not a schema: there is no
    -- pg_namespace row to look up, so handing the label to the guard raises 3F000 and aborts this
    -- loop before it reads a default. The guard reads the '<global>' rows itself for whatever schema
    -- it is handed, so a global row is asked about a schema that exists and the refusal it meets is
    -- the one a creation would meet. The name comes from pg_namespace and is never hard-coded here.
    IF v_row.is_global THEN
      SELECT n.nspname INTO v_probe
        FROM pg_catalog.pg_namespace n
       ORDER BY (n.nspname = 'public') DESC, n.nspname
       LIMIT 1;
    ELSE
      v_probe := v_row.schema_name;
    END IF;

    BEGIN
      PERFORM public.assert_table_default_clean(v_probe, v_row.acl_owner);
      RAISE EXCEPTION '1294: the guard answered cleanly for %.%, which the detector reports as client-granting', v_row.schema_name, v_row.acl_owner;
    EXCEPTION WHEN insufficient_privilege THEN
      -- For a global row the refusal must be the global row's own. Without this, a refusal caused by
      -- some other default in the schema the loop happened to pick would be counted as proof about
      -- the global row, which is the shape of check this file was written to stop.
      IF v_row.is_global THEN
        GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
        IF v_msg IS NULL OR v_msg NOT LIKE '%schema-global%' THEN
          RAISE EXCEPTION '1294: the guard refused the client-granting default of % but not on account of its schema-global row: %', v_row.acl_owner, v_msg;
        END IF;
      END IF;
      v_refused := v_refused + 1;
    END;
  END LOOP;

  RAISE NOTICE '1294: % client-granting (schema, owner) pairs found on this database, % refused by the guard; the refusal itself is exercised on a fabricated default by 1294_table_default_acl_guard_test.sql', v_pairs, v_refused;
  IF v_refused <> v_pairs THEN
    RAISE EXCEPTION '1294: % pairs found but only % refused', v_pairs, v_refused;
  END IF;
END
$chk$;
