-- Refuse to dump as a role that cannot see every row.
--
-- Run this as the dumping role, before pg_dump. A role that is neither superuser nor
-- BYPASSRLS does not fail on a table whose RLS hides rows: it dumps what it can see,
-- and every object count in the resulting file still matches. The check has to be
-- before the dump, because afterwards the only symptom is a smaller file.
--
-- Production's dump role is the project's postgres role (rolsuper, rolbypassrls).
-- Measured 2026-12-09 on bttnlkmwhorjamzemwda.
DO $dump$
DECLARE
  v_super boolean;
  v_bypass boolean;
BEGIN
  SELECT rolsuper, rolbypassrls INTO v_super, v_bypass FROM pg_roles WHERE rolname = current_user;
  IF v_super IS NULL THEN
    RAISE EXCEPTION 'assert_dump_role: current_user % has no pg_roles row', current_user;
  END IF;
  IF NOT v_super AND NOT coalesce(v_bypass, false) THEN
    RAISE EXCEPTION 'assert_dump_role: % is neither superuser nor BYPASSRLS. A dump taken as it would pass every object count and miss rows. Connect as the project''s postgres role.', current_user;
  END IF;
  RAISE NOTICE 'assert_dump_role: % may read every row (superuser=%, bypassrls=%)', current_user, v_super, v_bypass;
END
$dump$;
