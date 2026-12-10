-- 946: admin_region_assignments.scope defaults to 'self', not 'descendants'.
--
-- This is migration 860's statement, landed on its own. 860 is one of the 68
-- files in supabase/migrations/ above the registry's high-water: production's
-- supabase_migrations.schema_migrations stops at 877, so 860's ALTER has never
-- run and the column still defaults to the widest scope.
--
-- WHAT WAS WRONG. admin_region_assignments.scope defaulted to 'descendants'. An
-- active admin holding a 'descendants' assignment on a region whose
-- parent_region_id IS NULL is a country admin (_is_country_admin_uid, 356), and
-- _admin_write_scope then answers true for every region, including a NULL one.
-- So an INSERT that named a root region and said nothing about scope silently
-- made a platform-wide admin, decided by a column default and by nobody. Adding
-- an admin to a region looked like the safe act and was the widest grant in the
-- system.
--
-- WHAT THIS DOES. Only the default moves: 'descendants' -> 'self'. The column
-- stays NOT NULL with CHECK (scope IN ('self','descendants')), so the only way
-- to country level is a value someone typed. No stored row changes. A caller
-- that omits scope now gets one region instead of a subtree.
--
-- WHO IS AFFECTED. Nothing in the app relies on the default: every INSERT in
-- _admin_exec_create, _admin_exec_region and admin_assign_region_by_id names
-- scope, and authenticated has had no direct write on the table since 603. The
-- pgTAP files that used to insert without a scope were changed to state
-- 'descendants' in the same commit that added 860, so they keep meaning what
-- they meant.
--
-- WHY A SECOND FILE RATHER THAN 860. 860 is not renumbered and nothing else in
-- it is repeated here. Its guard refuses a database whose default is already
-- 'self', and this file produces exactly that state, so the guard was widened to
-- accept either default (one line, in 860). Without that change this file would
-- plant a landmine: the next run that applies the backlog would abort on 860 for
-- work that was already done.
--
-- Idempotent: SET DEFAULT is the same statement on a replay. The assertion after
-- it is not decoration. An ALTER on a table this role does not own raises, but a
-- statement that runs and changes nothing is the failure shape this repo keeps
-- finding, so the file checks the state it claims to have produced.
SET lock_timeout = '5s';

ALTER TABLE public.admin_region_assignments ALTER COLUMN scope SET DEFAULT 'self';

DO $verify$
DECLARE
  v_default text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_default
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public.admin_region_assignments'::regclass
     AND a.attname = 'scope';
  IF v_default IS DISTINCT FROM '''self''::text' THEN
    RAISE EXCEPTION '946: scope default is % after the ALTER, expected ''self''. Nothing here was recorded as done.', coalesce(v_default, 'MISSING');
  END IF;
END
$verify$;
