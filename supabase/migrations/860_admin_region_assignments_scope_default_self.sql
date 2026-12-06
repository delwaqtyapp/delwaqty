-- 860: an assignment that does not say its scope is 'self' (one region), never 'descendants'.
--
-- WHY. admin_region_assignments.scope defaulted to 'descendants'. An active
-- admin with a 'descendants' assignment on a region whose parent_region_id IS
-- NULL is a country admin (_is_country_admin_uid, 356): _admin_write_scope then
-- returns true for every region, including a NULL one. So an INSERT that named
-- a root region and said nothing about scope silently made a platform-wide
-- admin, decided by a column default and not by anyone. Adding an admin to a
-- region looked like the safe act and was the widest grant in the system.
--
-- WHAT. Only the column default changes: 'descendants' -> 'self'. The column was
-- and stays NOT NULL with CHECK (scope IN ('self','descendants')), so the only
-- way to country level is a value someone typed. No existing row changes.
--
-- LANDED SEPARATELY, IN 946. The ALTER at the end of this file is also
-- migration 946_admin_region_scope_default_self.sql, which lands it on its own
-- ahead of the rest of the backlog. Read the two together: 946 sets the default,
-- and the guard below was widened in that change so this file does not abort on
-- a database 946 has already fixed.
--
-- WHO IS AFFECTED. No production writer relied on the column default: every
-- INSERT in _admin_exec_create, _admin_exec_region and admin_assign_region_by_id
-- names scope, and authenticated has had no direct write on the table since
-- 603. The reachable "say nothing, get country" paths are the PARAMETER defaults
-- ('descendants') on those functions and on create_admin_account and
-- assign_admin_region, the create-admin Edge Function and the Dart
-- assignRegion default. They are not touched here and are removed in the
-- follow-up. 15 pgTAP files inserted without scope and relied on this default;
-- they now state 'descendants' so they mean what they meant before.
--
-- Who gains access: nobody. Rows already stored keep their scope. A caller that
-- omits scope now gets one region instead of a subtree.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_default text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_default
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public.admin_region_assignments'::regclass AND a.attname = 'scope';
  -- 946 lands this same ALTER on its own, ahead of the rest of this backlog.
  -- Once it has, the default here is already 'self' and refusing would abort the
  -- applier over work that is already done. Both defaults are accepted; the
  -- ALTER below is the same statement either way.
  IF v_default IS NOT DISTINCT FROM '''self''::text' THEN
    RAISE NOTICE '860: scope default is already ''self'' (946); the ALTER below is a no-op';
  ELSIF v_default IS DISTINCT FROM '''descendants''::text' THEN
    RAISE EXCEPTION '860 aborted: scope default is not the expected descendants default: %', v_default;
  END IF;
END $guard$;

ALTER TABLE public.admin_region_assignments ALTER COLUMN scope SET DEFAULT 'self';
