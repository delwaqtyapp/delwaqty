-- 666: sanctions writes go through the exec path only (#1503).
--
-- 362 replaced the baseline `is_admin()` write policies on public.sanctions with
-- region-scoped ones and kept INSERT / UPDATE / DELETE for authenticated, and
-- the baseline grants those privileges to authenticated. Together that let any
-- in-region admin write the table straight through
-- PostgREST: create a sanction with no approval path, flip action_status, or
-- delete a row - bypassing 658 (an approval needs an explicit grant) and 661 (a
-- lift needs the matching code) without ever calling either.
--
-- Fix, the same shape 603 used for the admin_* tables: revoke the write
-- privileges from authenticated and drop the three write policies. SELECT stays,
-- so the admin pages keep reading the table. The anon revokes below are a no-op
-- safety net - 448 already revoked anon's INSERT / UPDATE / DELETE / TRUNCATE on
-- this table, so only authenticated was ever exploitable.
--
-- Every writer today is SECURITY DEFINER, so none of them loses anything:
--   _member_exec_sanction        the issue path (658 checks the approval grant)
--   _member_exec_revoke_sanction the revoke path (661 checks the code)
--   apply_retention_policies     the retention sweep (deletes closed rows only)
-- No client writes the table: the Flutter admin reads sanctions and issues or
-- revokes through the issue_sanction / revoke_sanction RPCs, and no edge
-- function writes it. A SECURITY INVOKER writer would break here, so the guard
-- below aborts if one appears.
--
-- Guard: aborts if any non-SECURITY-DEFINER function in public writes sanctions,
-- or if the table carries a write policy this migration does not know about.
-- Rollback: supabase/rollback/666_sanctions_write_lockdown_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g666$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure::text AS sig
      FROM pg_proc p
      JOIN pg_namespace ns ON ns.oid = p.pronamespace
     WHERE ns.nspname = 'public'
       AND NOT p.prosecdef
       AND p.prosrc ~* '(insert[[:space:]]+into|update|delete[[:space:]]+from)[[:space:]]+(public\.)?sanctions\y'
  LOOP
    RAISE EXCEPTION '666 aborted: % writes public.sanctions without SECURITY DEFINER - it would lose the privilege',
      r.sig;
  END LOOP;

  FOR r IN
    SELECT policyname, cmd FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'sanctions' AND cmd <> 'SELECT'
       AND policyname NOT IN ('admins insert sanctions',
                              'admins update sanctions',
                              'admins delete sanctions')
  LOOP
    RAISE EXCEPTION '666 aborted: unknown write policy % (%) on public.sanctions', r.policyname, r.cmd;
  END LOOP;
END $g666$;

DROP POLICY IF EXISTS "admins insert sanctions" ON public.sanctions;
DROP POLICY IF EXISTS "admins update sanctions" ON public.sanctions;
DROP POLICY IF EXISTS "admins delete sanctions" ON public.sanctions;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.sanctions FROM authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.sanctions FROM anon;

-- Post-check: nothing write-shaped is left, SELECT survived, and the definer
-- writers are still definer.
DO $p666$
DECLARE
  r record;
  d text;
BEGIN
  FOR r IN
    SELECT policyname, cmd FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'sanctions' AND cmd <> 'SELECT'
  LOOP
    RAISE EXCEPTION '666: write policy % (%) survived', r.policyname, r.cmd;
  END LOOP;

  IF has_table_privilege('authenticated', 'public.sanctions', 'INSERT')
     OR has_table_privilege('authenticated', 'public.sanctions', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.sanctions', 'DELETE')
     OR has_table_privilege('authenticated', 'public.sanctions', 'TRUNCATE') THEN
    RAISE EXCEPTION '666: authenticated still holds a write privilege on public.sanctions';
  END IF;
  IF has_table_privilege('anon', 'public.sanctions', 'INSERT')
     OR has_table_privilege('anon', 'public.sanctions', 'UPDATE')
     OR has_table_privilege('anon', 'public.sanctions', 'DELETE')
     OR has_table_privilege('anon', 'public.sanctions', 'TRUNCATE') THEN
    RAISE EXCEPTION '666: anon still holds a write privilege on public.sanctions';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.sanctions', 'SELECT') THEN
    RAISE EXCEPTION '666: authenticated lost SELECT on public.sanctions';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'sanctions' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '666: the select policy on public.sanctions is gone';
  END IF;

  -- The two exec paths are the supported writers: they must exist and stay
  -- definer, or the lockdown has broken the very paths it depends on (#1507).
  FOREACH d IN ARRAY ARRAY[
    'public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
    'public._member_exec_revoke_sanction(uuid,uuid,text)']
  LOOP
    IF to_regprocedure(d) IS NULL THEN
      RAISE EXCEPTION '666: % is missing - the exec path could not write sanctions', d;
    END IF;
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = to_regprocedure(d)) THEN
      RAISE EXCEPTION '666: % is no longer SECURITY DEFINER and cannot write sanctions', d;
    END IF;
  END LOOP;
  -- The two policy writers are checked when they exist.
  FOREACH d IN ARRAY ARRAY[
    'public.apply_retention_policies()']
  LOOP
    IF to_regprocedure(d) IS NOT NULL
       AND NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = to_regprocedure(d)) THEN
      RAISE EXCEPTION '666: % is no longer SECURITY DEFINER and cannot write sanctions', d;
    END IF;
  END LOOP;
END $p666$;
