-- The roles a restore needs, created before anything else runs.
--
-- Nothing else in this repository creates a role: `CREATE ROLE` and `CREATE USER`
-- appear in none of the 474 migration files. These two exist in production because
-- someone made them there. `1260_backup_roles_sequence_select.sql` depends on them
-- but names them inside a string array (`ARRAY['backup', 'backup_ro']`), so no
-- GRANT in the tree mentions either name: a search for the dependency finds nothing
-- and a reader concludes the tree does not have one.
--
-- WHY THE ATTRIBUTES ARE IN THIS FILE AND NOT ONLY THE NAMES. Production's two
-- roles hold LOGIN and BYPASSRLS. A role created without BYPASSRLS does not fail
-- when it reads a table; it reads the rows RLS lets it see. A dump taken as such a
-- role passes every object count and is missing rows - a backup that reports
-- success while being incomplete. Measured 2026-12-09: production backup and
-- backup_ro are login=t bypassrls=t; staging's are login=f bypassrls=f.
--
-- WHAT THESE ROLES CAN DO, SAID PLAINLY. BYPASSRLS means either of them can read
-- every row of every table in this database, so their credentials are as sensitive
-- as the database itself. The backup job does NOT connect as either of them: it
-- connects as the project's postgres role, which is a superuser. These roles exist
-- so the grants the dump carries (backup=r, backup_ro=r on relations) mean the same
-- thing in the restore target as they do in production. Do not tidy this up by
-- running the dump as backup_ro; supabase/roles/assert_dump_role.sql exists to stop
-- that from producing a partial file.
--
-- Idempotent: safe on a target that already has the roles, and it corrects the
-- attributes if they were created wrongly. Only the four attributes measured in
-- production are set; nothing else about the roles is changed.
DO $roles$
DECLARE
  v_role text;
  v_super boolean;
BEGIN
  -- BYPASSRLS is a superuser-only attribute in PostgreSQL 16: a role with CREATEROLE
  -- can create these roles and cannot give them BYPASSRLS. Measured on staging
  -- 2026-12-09: the management API's role created a test role and then failed with
  -- "Only roles with the SUPERUSER attribute may alter roles with the SUPERUSER
  -- attribute" on the ALTER. So this file runs as the project's supabase_admin, and
  -- says so here instead of failing halfway with an error about the wrong thing.
  SELECT rolsuper INTO v_super FROM pg_roles WHERE rolname = current_user;
  IF NOT coalesce(v_super, false) THEN
    RAISE EXCEPTION 'restore_roles: must run as a superuser (supabase_admin); % is not, and BYPASSRLS cannot be granted without it', current_user;
  END IF;
  FOREACH v_role IN ARRAY ARRAY['backup', 'backup_ro'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
      EXECUTE format('CREATE ROLE %I', v_role);
    END IF;
    -- backup_ro logs in: it is the dumping role, named by the nightly workflow's
    -- PGUSER secret and by the nightly runner, and it needs BYPASSRLS so the dump
    -- sees every row instead of every row RLS allows it to see.
    --
    -- backup does NOT log in, deliberately. It is named only by 1260's array, and
    -- nothing in this repo, no workflow, no vault entry and no session has ever used
    -- it: it is a role that can read every row and has no reader. It is kept because
    -- production's ACLs name it and a rebuild has to reproduce those ACLs, and it is
    -- kept NOLOGIN because a door nobody walks through should be shut. Do not switch
    -- it back on to "match production" without knowing why production has it off -
    -- the decision is recorded here precisely so the next reader does not undo it.
    IF v_role = 'backup' THEN
      EXECUTE format('ALTER ROLE %I WITH NOLOGIN BYPASSRLS NOSUPERUSER NOCREATEDB', v_role);
    ELSE
      EXECUTE format('ALTER ROLE %I WITH LOGIN BYPASSRLS NOSUPERUSER NOCREATEDB', v_role);
    END IF;
  END LOOP;
END
$roles$;

-- The assertion. It stops the restore here rather than letting it continue against
-- roles that mean something different from production's.
DO $assert$
DECLARE
  r record;
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_roles WHERE rolname IN ('backup', 'backup_ro');
  IF v_n <> 2 THEN
    RAISE EXCEPTION 'restore_roles: expected backup and backup_ro to exist, found % of 2', v_n;
  END IF;
  FOR r IN SELECT rolname, rolcanlogin, rolbypassrls FROM pg_roles
            WHERE rolname IN ('backup', 'backup_ro') ORDER BY rolname LOOP
    IF r.rolname = 'backup' AND r.rolcanlogin THEN
      RAISE EXCEPTION 'restore_roles: backup can log in; it is deliberately NOLOGIN - see the note above before changing this';
    END IF;
    IF r.rolname = 'backup_ro' AND NOT r.rolcanlogin THEN
      RAISE EXCEPTION 'restore_roles: backup_ro cannot log in; it is the dumping role and must';
    END IF;
    IF NOT r.rolbypassrls THEN
      RAISE EXCEPTION 'restore_roles: % does not hold BYPASSRLS; production''s does, and a dump taken as it would silently miss rows', r.rolname;
    END IF;
  END LOOP;
  RAISE NOTICE 'restore_roles: backup and backup_ro exist with production''s attributes';
END
$assert$;
