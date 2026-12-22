-- 1410: revoke anon's and authenticated's SELECT and UPDATE on every sequence that postgres creates
--       in public and storage, so a new sequence stops arriving with the setval hole.
--
-- WHY THIS FILE EXISTS. A default ACL is the grant a sequence gets by being created; it is not a
-- grant on any sequence that exists today. 1296 revoked authenticated's UPDATE and SELECT on 36
-- sequences that already existed, and that fixed those 36 and nothing else: every sequence postgres
-- creates in public or storage is born with the same privileges, so 1296's work has to be repeated
-- for every sequence anyone adds. This file is the row behind that - the difference between cleaning
-- a room and closing the window.
--
-- THE SHAPE, measured on production bttnlkmwhorjamzemwda 2026-12-20 14:56 from pg_default_acl where
-- defaclobjtype = 'S'. Five rows, eleven client-role grants - not the twelve rows a 2026-12-10 count
-- reported, which counted grants rather than rows:
--
--   postgres       | storage        | anon=rwU authenticated=rwU service_role=rwU postgres=rwU
--   postgres       | public         | authenticated=rwU service_role=rwU postgres=rwU backup=r backup_ro=r
--   supabase_admin | public         | anon=rwU authenticated=rwU service_role=rwU postgres=rwU
--   supabase_admin | graphql        | same
--   supabase_admin | graphql_public | same
--
-- r is SELECT, w is UPDATE, U is USAGE. The hole is w: UPDATE on a sequence is setval, so any holder
-- can reset it and the next insert reuses an id - a duplicate key at best, a row overwritten at
-- worst. SELECT lets a holder read the current value. Both come off. USAGE stays, because USAGE is
-- what nextval needs and nextval is what carries an insert: 1296 measured that removing it refuses
-- inserts, and a reader who cleans USAGE along with SELECT and UPDATE drops money writes. That
-- measurement is 1296's and is cited here rather than repeated.
--
-- WHAT IS NOT REVOKED, and why each. service_role keeps its grant: it is the backend key, not a
-- client one, and nothing in this repository shows a client holding it. postgres keeps its own row,
-- because it is the owner. backup and backup_ro keep SELECT on postgres|public, because reading a
-- sequence's value is what those read-only roles are for.
--
-- THE THREE ROWS THIS FILE CANNOT TOUCH, measured rather than argued. ALTER DEFAULT PRIVILEGES FOR
-- ROLE x can only be run by a member of x. Read on production 2026-12-21 14:19 in the dashboard SQL
-- editor, which is the only session any lane can open:
--
--   select current_user, session_user, current_setting('is_superuser'),
--          pg_has_role(current_user, 'supabase_admin', 'MEMBER')
--     -> postgres | postgres | off | false
--   set role supabase_admin;
--     -> ERROR: 42501: permission denied to set role "supabase_admin"
--
-- There is no dashboard control that switches the editor's role, and postgres is not a superuser on
-- this project, so it cannot act for another role either. WHAT WOULD BE NEEDED, so that the next
-- reader knows this is a wall and not a TODO: a session that is supabase_admin - a credential no lane
-- holds, the same wall that put 1406 through the dashboard by hand - or a platform-side change by
-- Supabase. Until one of those exists these three rows stay, and this file says so in its output on
-- every apply rather than reading as five rows done.
--
-- NO BODY PIN. This file installs no function and replaces no body, so there is nothing here to pin
-- by hash. Its assertions are structural, read from pg_default_acl through 1294's census function at
-- the moment they run, rather than a digest typed into this header. A file that pins the body it
-- installs refuses its own correct output over one byte; that is 1408's lesson, and the way to avoid
-- repeating it is not to have a pin this file does not need.
--
-- WHAT THIS FILE DOES NOT DO. It does not revoke on any existing sequence: 1296 did that for its 36
-- and its scope is its own. It does not touch net.http_request_queue or its PUBLIC INSERT - the
-- pg_net carve-out: PUBLIC can queue an HTTP request the database will then make, the sanctioned
-- writer is net.http_post, and that needs its own decision and its own file. It does not touch table
-- or function defaults (1294 and 1295 are those); its object type is 'S' only. It does not add a
-- global, schema-less default: if one exists that grants a client role the pre-block refuses,
-- because a global default applies to every schema and this file measured two.
--
-- AND THE NOTICE PRINTS WHAT IT EXAMINED, not only what it found. A file that examined nothing and
-- found nothing to revoke is not the same as a file that examined two rows and found them clean, and
-- a notice that reads the same for both is a notice that reassures when it should alarm. So the no-op
-- message carries the count of postgres-owned sequence defaults it looked at in public and storage,
-- and says in as many words when that count is zero.
--
-- REVERSAL. supabase/rollback/1410_revoke_postgres_sequence_defaults_rollback.sql restores exactly
-- the two rows this file changes and nothing else. Rolling it back re-opens the hole for every
-- sequence created afterwards, in both schemas; roll back only with that said out loud.

DO $seq_default_pre$
DECLARE
  v_global   text;
  v_census   text;
  v_targeted int;
  v_usage    boolean;
  v_examined int;
BEGIN
  -- The census is 1294's detector, and using it is the reason this file can report what it saw
  -- rather than describe what it expected. Absent, this file refuses instead of inventing a read.
  IF to_regprocedure('public.client_granting_default_privileges()') IS NULL THEN
    RAISE EXCEPTION '1410 pre: public.client_granting_default_privileges() is missing, so this file cannot read the census it reports. Apply 1294 first; nothing has been changed';
  END IF;

  -- A global default applies to every schema. This file measured two schema-scoped rows and will not
  -- touch a default it has not measured.
  SELECT string_agg(format('%s owned by %s grants %s %s',
                           c.schema_name, c.acl_owner, c.grantee, c.privilege_type), '; '
                    ORDER BY c.acl_owner, c.grantee, c.privilege_type)
    INTO v_global
    FROM public.client_granting_default_privileges() c
   WHERE c.object_type = 'sequence' AND c.is_global;
  IF v_global IS NOT NULL THEN
    RAISE EXCEPTION '1410 pre: a global (schema-less) sequence default grants a client role: %. It applies to every schema, and this file measured public and storage only. Read it, then widen this file deliberately', v_global;
  END IF;

  -- The pre-image, and the two facts the postcheck compares against: how many entries this file is
  -- about to change, and whether authenticated holds USAGE in public (which must survive).
  SELECT string_agg(format('%s|%s|%s|%s',
                           c.schema_name, c.acl_owner, c.grantee, c.privilege_type), '; '
                    ORDER BY c.schema_name, c.acl_owner, c.grantee, c.privilege_type),
         count(*) FILTER (WHERE c.acl_owner = 'postgres'
                            AND c.schema_name IN ('public', 'storage')
                            AND c.grantee IN ('anon', 'authenticated')
                            AND c.privilege_type IN ('SELECT', 'UPDATE')),
         bool_or(c.acl_owner = 'postgres' AND c.schema_name = 'public'
                 AND c.grantee = 'authenticated' AND c.privilege_type = 'USAGE')
    INTO v_census, v_targeted, v_usage
    FROM public.client_granting_default_privileges() c
   WHERE c.object_type = 'sequence' AND NOT c.is_global;

  -- What this file examined, as distinct from what it found: the default-ACL rows themselves, for
  -- postgres, on sequences, in the two schemas it is about. Zero here means the census saw no such
  -- row at all, which is a fact about the target rather than a clean bill of health.
  SELECT count(*)
    INTO v_examined
    FROM pg_catalog.pg_default_acl d
   WHERE d.defaclobjtype = 'S'
     AND d.defaclrole = 'postgres'::regrole
     AND d.defaclnamespace IN (SELECT n.oid FROM pg_catalog.pg_namespace n
                                WHERE n.nspname IN ('public', 'storage'));

  PERFORM set_config('delwaqty.seq_default_1410_targeted', coalesce(v_targeted, 0)::text, true);
  PERFORM set_config('delwaqty.seq_default_1410_examined', coalesce(v_examined, 0)::text, true);
  PERFORM set_config('delwaqty.seq_default_1410_usage', coalesce(v_usage, false)::text, true);

  RAISE NOTICE '1410 pre-image: % client-granting sequence default entr%s in place, % of them the postgres-owned SELECT/UPDATE this file revokes: %',
    coalesce(array_length(string_to_array(v_census, '; '), 1), 0),
    CASE WHEN v_census IS NULL THEN 'y' ELSE 'ies' END,
    coalesce(v_targeted, 0),
    coalesce(v_census, '(none)');
END
$seq_default_pre$;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE SELECT, UPDATE ON SEQUENCES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA storage
  REVOKE SELECT, UPDATE ON SEQUENCES FROM anon, authenticated;

DO $seq_default_post$
DECLARE
  v_remain  text;
  v_admin   text;
  v_usage   boolean;
  v_targeted int;
  v_examined int;
BEGIN
  v_targeted := coalesce(current_setting('delwaqty.seq_default_1410_targeted', true), '0')::int;
  v_examined := coalesce(current_setting('delwaqty.seq_default_1410_examined', true), '0')::int;

  -- 1. A revoke that did not take is a failure, not a no-op. This is the refusal that stops this
  --    file recording a change it did not make: the ALTER above is silent when the applier does not
  --    own the default, and a silent no-op that passes its own postcheck is the defect class this
  --    repository keeps paying for.
  SELECT string_agg(format('%s owned by %s grants %s %s',
                           c.schema_name, c.acl_owner, c.grantee, c.privilege_type), '; '
                    ORDER BY c.schema_name, c.grantee, c.privilege_type)
    INTO v_remain
    FROM public.client_granting_default_privileges() c
   WHERE c.object_type = 'sequence' AND NOT c.is_global
     AND c.acl_owner = 'postgres'
     AND c.schema_name IN ('public', 'storage')
     AND c.grantee IN ('anon', 'authenticated')
     AND c.privilege_type IN ('SELECT', 'UPDATE');
  IF v_remain IS NOT NULL THEN
    RAISE EXCEPTION '1410 post: still granted after the revoke: %. The ALTER did not take effect, so this file refuses rather than recording it. Check that the applier owns the postgres default in both schemas', v_remain;
  END IF;

  -- 2. A no-op is reported, not passed over. If there was nothing to revoke, the apply output says
  --    so in as many words; silence here would read the same as a revoke that worked.
  IF v_targeted = 0 THEN
    RAISE NOTICE '1410: nothing to revoke. Examined % postgres-owned sequence default row(s) on sequences in public and storage, and % of the entries they carry granted SELECT or UPDATE to anon or authenticated, so the two ALTER statements changed no row.%',
      v_examined, v_targeted,
      CASE WHEN v_examined = 0
           THEN ' ZERO ROWS EXAMINED IS NOT A CLEAN BILL OF HEALTH: it means no postgres-owned sequence default exists in either schema on this target, so nothing here was verified. Read pg_default_acl before trusting this run.'
           ELSE ' The rows this file targets were already clean on this target.'
      END;
  ELSE
    RAISE NOTICE '1410: revoked SELECT and UPDATE on sequences from anon and authenticated for postgres in public and storage; % entr%s removed, out of % default row(s) examined',
      v_targeted, CASE WHEN v_targeted = 1 THEN 'y' ELSE 'ies' END, v_examined;
  END IF;

  -- 3. USAGE must survive, because nextval is what carries an insert. Asserted rather than assumed,
  --    and only where it was there before, so a target that never granted it is not a failure.
  v_usage := coalesce(current_setting('delwaqty.seq_default_1410_usage', true), 'false')::boolean;
  IF v_usage AND NOT EXISTS (
       SELECT 1 FROM public.client_granting_default_privileges() c
        WHERE c.object_type = 'sequence' AND NOT c.is_global
          AND c.acl_owner = 'postgres' AND c.schema_name = 'public'
          AND c.grantee = 'authenticated' AND c.privilege_type = 'USAGE') THEN
    RAISE EXCEPTION '1410 post: authenticated lost USAGE on sequences postgres creates in public. USAGE is what nextval needs and what carries an insert, so this file refuses rather than shipping a revoke that drops money writes';
  END IF;

  -- 4. The three rows this file cannot reach, named on every apply with the wall that stops them.
  --    A warning and not an exception: raising here would roll back the two revokes that did work,
  --    and a file that fixes two of five and says so is worth more than one that fixes none and
  --    aborts to make a point. The loudness is this message, the header, and the count below.
  SELECT string_agg(format('%s owned by %s grants %s %s',
                           c.schema_name, c.acl_owner, c.grantee, c.privilege_type), '; '
                    ORDER BY c.schema_name, c.grantee, c.privilege_type)
    INTO v_admin
    FROM public.client_granting_default_privileges() c
   WHERE c.object_type = 'sequence' AND NOT c.is_global
     AND c.acl_owner = 'supabase_admin';
  IF v_admin IS NOT NULL THEN
    RAISE WARNING '1410: sequence defaults owned by supabase_admin still grant a client role and this file cannot reach them: %', v_admin
      USING HINT = 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin needs a session that is supabase_admin. Measured on production 2026-12-21 14:19: the dashboard editor runs as postgres, set role supabase_admin returns 42501 permission denied, postgres is not a member of supabase_admin and not a superuser, and no dashboard control switches the role. Needed: a supabase_admin session (a credential no lane holds) or a platform-side change.';
  END IF;
END
$seq_default_post$;
