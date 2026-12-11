-- 1348: the client REFERENCES/TRIGGER surface, carried from 1236, which carries 906.
--
-- WHY THIS FILE EXISTS. Production's registry high-water is 1290. 906 has no row there, and neither
-- does 1236 - the carrier written for exactly this problem, which is now below the high-water
-- itself and can never be selected again. The keeper measured the surface on the objects, not on
-- the filenames: anon holds REFERENCES on 3 relations and TRIGGER on 3; authenticated holds
-- REFERENCES on 115 and TRIGGER on 114. A permission state, with no evidence anyone used it, and
-- still an open door.
--
-- THE BODY IS 1236'S, VERBATIM, one number higher. 1236's guard already answers the question this
-- file asks: it no-ops with a notice where 906 completed, does the work where 906 never ran, and
-- refuses on a half-finished record rather than guessing. That is the whole idempotence proof for
-- this carrier, and rewriting it would replace a reviewed guard with a new one for no gain.
--
-- WHAT IT KEEPS: the _906_* bookkeeping tables, the markers and the notices still say 906, because
-- they name the migration that measured and wrote them. Renaming a citation makes it false.
--
-- WHAT IT DOES NOT DO: it does not widen the revoke. What 906 could not close - the
-- supabase_admin-owned extension objects, net._http_response and net.http_request_queue, and
-- supabase_admin's default ACLs in four schemas - stays named and asserted in the postcheck rather
-- than filtered out, exactly as 906 left it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1348_references_trigger_client_surface_rollback.sql

-- 1236: the client REFERENCES/TRIGGER surface, carried from 906.
--
-- WHY THIS FILE EXISTS, AND WHY IT IS NOT NEW WORK
--   906 is on master today and, on the keeper's reading, has never run on production: it is
--   one of eleven names on the dead-number list (875, 876, 878, 885, 900, 903, 906, 919, 929,
--   941, 942) and it carries no row in supabase_migrations.schema_migrations. What this
--   repository cannot settle is the registry figure itself, and it does not agree with itself:
--   DEPENDENCIES.txt:27 and docs/migration-deployment.md both say production is at 877, while a
--   note in docs/CODING_RULES_RESEARCH.md speaks of three files above 1023. The two readings
--   lead to different sentences and to the same action here. At 877, 906 sits ABOVE the
--   high-water and is not dead at all: it applies in its turn when the backlog is applied in
--   order, and this file's guard then finds 906's completion marker and no-ops with a notice.
--   At 1023, 906 is below the high-water, can never apply, and this file is the only delivery of
--   the revoke. This file is correct under both, which is why it does not wait for the figure to
--   be resolved. What it does NOT license is the sentence "the client REFERENCES/TRIGGER surface
--   is open on production": that sentence needs the registry read, not this file, and it is not
--   written here.
--   So the revoke that one ruling described as "migration 1119" has in fact existed since 906
--   and, on the dead-number reading, has never been in force. No file numbered 1119 does this
--   work - 1119 in this tree is a goods-return migration on another lane. This
--   file carries 906's body under a number that can apply under every reading.
--
--   The body below is 906's, with one edit: the replay guard. 906's guard stops where 906
--   already completed, which is right for 906 and wrong here: this file delivers the
--   revoke to a database where 906 never ran, so where 906 completed there is nothing to
--   deliver and this file is a no-op with a notice. A half-finished 906 record still
--   refuses. Every statement after the guard checks the flag it sets. The edit is safe
--   because this file has never applied anywhere. Its markers, its _906_* bookkeeping tables
--   and its notices still say 906, because they name the migration that measured
--   and wrote them; renaming them would make this file a rewrite of 906 rather
--   than a carry of it, and a rewrite is what the dead-number rule exists to
--   prevent.
--
-- WHY 1236, AND NOT 1119 AND NOT 906
--   The applier's high-water is the REGISTRY's, not the tree's:
--   tool/apply_migration.py takes it from the digits of `version` in
--   supabase_migrations.schema_migrations. So a number below the tree's top is
--   NOT automatically refused - it is refused only if the registry has already
--   reached it. The tree top was 1207 at 1d1186f31, 1234 at e42e0505 and is 1235 at
--   b94b5049, where this file was re-read.
--   production's registry figure is unresolved between 877 and 1023. A number chosen
--   to be safe therefore has to clear EVERY reading of the registry, not merely be
--   "high": 1236 clears all of them, while 1119 clears only the 1023 reading and
--   would be refused the moment the registry catches up to it.
--
-- WHAT IT DOES, in 906's own words: closes the client REFERENCES and TRIGGER
--   surface in public, adds the ALTER DEFAULT PRIVILEGES that stops the next
--   create table handing it straight back, and asserts a scoped count after the
--   revoke. What it cannot close - the supabase_admin-owned extension objects
--   (geography_columns, geometry_columns, spatial_ref_sys), net._http_response and
--   net.http_request_queue, and supabase_admin's default ACLs in four schemas - is
--   named and asserted in its postcheck rather than filtered out.
--
-- ================= 906's body, verbatim, begins on the next line =================
-- 906: close the client REFERENCES/TRIGGER surface, and stop it being handed out again.
--
-- 892 closed public.service_reviews_public, the one relation in that sweep that
-- was ours to close and small enough to ride along with a test PR. This file
-- closes the rest of what a migration can reach, in one pass, so that nobody
-- has to come back to it.
--
-- Measured before writing it (CI job 145936333980, a database built by applying
-- every migration, applier `postgres` with is_superuser = false):
--
--   * 119 relations in public carried REFERENCES or TRIGGER for anon or
--     authenticated: 116 owned by postgres, 3 owned by supabase_admin.
--   * supabase_functions.hooks and supabase_functions.migrations carried both
--     privileges for anon and authenticated. Their owner is
--     supabase_functions_admin, and postgres IS a member of that role
--     (pg_has_role('postgres','supabase_functions_admin','MEMBER') = true), so
--     a revoke there lands: the probe took hooks from 4 grant rows to 0.
--   * postgres's own default ACL in public granted REFERENCES and TRIGGER to
--     authenticated on every new table. That is the part that keeps this class
--     of finding coming back: 667's default-privilege sweep revoked anon's ALL
--     and authenticated's INSERT/UPDATE/DELETE/TRUNCATE and stopped before
--     these two. The probe revoked it (2 rows -> 0) and then created a table:
--     before the change it carried authenticated:REFERENCES and
--     authenticated:TRIGGER, after it carried nothing.
--
-- What this file cannot close, measured rather than assumed, is named and
-- asserted in the postcheck and in 906's test:
--
--   * geography_columns, geometry_columns (views) and spatial_ref_sys (table)
--     are extension objects owned by supabase_admin. postgres is not a member
--     of supabase_admin (measured false; supabase_admin is the only superuser
--     in the image), so REVOKE on them reports no error and changes nothing:
--     the probe left geography_columns at 4 grant rows. TRIGGER on a view is
--     the part that is not inert, which is why the list is written down and
--     asserted instead of filtered out.
--   * net._http_response and net.http_request_queue, owned by supabase_admin,
--     grant both privileges to PUBLIC. Same wall: the probe left _http_response
--     at 2 rows.
--   * supabase_admin's default ACLs in public, graphql, graphql_public and
--     supabase_functions grant REFERENCES and TRIGGER to anon and authenticated
--     on objects it creates later. ALTER DEFAULT PRIVILEGES FOR ROLE
--     supabase_admin fails with SQLSTATE 42501 "permission denied to change
--     default privileges" and the row count is unchanged, 4 to 4, in all four
--     schemas. A table created later as supabase_admin in any of those schemas
--     will carry the grants again.
--
-- Nothing in the app reads or writes these two privileges: REFERENCES is only
-- needed to create a foreign key and TRIGGER only to create a trigger, and
-- neither client role creates relations.
--
-- The pins in cashier_policy_pins hash REFERENCES and TRIGGER as part of the
-- policy set (471), so the revoke drifts them. This file records what it is
-- about to change before it changes it - the (relation, grantee) pairs it
-- revokes, the pin rows it will move, and the default ACL rows it will drop -
-- and writes only the pins its own revoke moved. A pin that moved for any other
-- reason is refused rather than absorbed: writing it would make someone else's
-- change the new baseline and cashier_policy_pin_drift() would stop reporting
-- it. The proof is not "the relation is in the revoked record" - that only says
-- the relation was touched - but the access surface: recorded before the revoke
-- with REFERENCES and TRIGGER masked off, compared against the live surface
-- after it, refusing with the differing entries printed. The recorded rows are
-- what the rollback restores, exactly.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── replay guard ──────────────────────────────────────────────────────────
-- This file's records are what the rollback restores from. Running it a second
-- time would overwrite them with a snapshot of the already-hardened state, and
-- the rollback would then have nothing to restore and would refuse - a recovery
-- record destroyed by a harmless-looking re-run. So a replay stops here.
SELECT set_config('delwaqty.m1236_noop', 'off', false);

DO $guard$
DECLARE
  v_rec int := 0;
  v_open int := 0;
  v_done int := 0;
BEGIN
  IF to_regclass('public._906_revoked') IS NULL AND to_regclass('public._906_applier') IS NULL THEN
    RETURN;
  END IF;
  -- Each count only over a table that is actually there: a half-dropped record is a
  -- state an operator can leave behind, and it should get a message about the state
  -- rather than a raw "relation does not exist" from inside the guard.
  IF to_regclass('public._906_applier') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FILTER (WHERE completed_at IS NOT NULL),
                    count(*) FILTER (WHERE completed_at IS NULL)
               FROM public._906_applier' INTO v_done, v_open;
  END IF;
  IF to_regclass('public._906_revoked') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public._906_revoked' INTO v_rec;
  END IF;

  -- Finished: the applier marker and the completion marker are the same row. This file
  -- exists to deliver the revoke to a database where 906 never ran. Where 906 completed,
  -- the work is done and there is nothing to deliver, so this file does nothing and says
  -- so. Every later statement checks the flag set here. (A half-finished record still
  -- refuses, below: an operator has to look at what a partial revoke left behind.)
  IF v_done > 0 THEN
    PERFORM set_config('delwaqty.m1236_noop', 'on', false);
    RAISE NOTICE '1236: 906 already completed here (applier and completion marker present); nothing to deliver, this migration is a no-op.';
    RETURN;
  END IF;

  -- Started and did not finish. This is not "already applied", and saying so would send
  -- an operator looking for a migration that never completed: it is a live ACL that may
  -- or may not carry the revoke, plus a record of what the file intended to change.
  IF v_rec > 0 OR v_open > 0 THEN
    RAISE EXCEPTION '906: a previous attempt stopped part-way here - % applier marker row(s) without a '
      'completion marker and % recorded grant row(s) are present, but the completion marker this file writes '
      'at the end is not, so the change did not finish. Nothing is re-recorded, revoked or re-pinned by this '
      'run. Reconcile the live grants, the cashier pins and public._906_* by hand; dropping public._906_* '
      'deliberately is the way to start over.', v_open, v_rec;
  END IF;
END
$guard$;

-- ─── the grants as they stand, read the same way on both sides of the revoke ──
-- The record has to be the delta the revoke actually produced, not a snapshot taken
-- earlier: a GRANT that commits between a snapshot and the revoke would be removed
-- without a record, and the rollback could not bring it back. Relation locks do not
-- close that window - an ACCESS EXCLUSIVE lock on the table does not block a GRANT
-- (measured: 0.03s) - and a row lock on pg_class does, but only for a superuser, and
-- this file's applier is not one (measured: permission denied for table pg_class).
-- So the revoke block brackets each revoke with a read on either side of it and
-- records the difference, which is true by construction for anything that committed
-- before that read. What is left is one statement's width per relation: a grant that
-- commits between that read and the revoke in the same block is removed and not
-- recorded. That window cannot be closed from inside this file - it needs a lock the
-- applier is not permitted to take - so the rollback does not claim the record is
-- complete; it restores what is recorded and refuses if the live surface shows a
-- change the record does not explain.
CREATE OR REPLACE FUNCTION public._906_live_grants(p_rel oid DEFAULT NULL)
RETURNS TABLE (schema_name text, relname text, grantee text, privilege text,
               column_name text, attnum int, is_grantable boolean, rel_oid oid)
LANGUAGE sql
STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $live$
  SELECT DISTINCT n.nspname, c.relname, g.rolname, p.privilege_type, ''::text, 0, p.is_grantable, c.oid
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND (p_rel IS NULL OR c.oid = p_rel)
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
  UNION
  SELECT DISTINCT n.nspname, c.relname, g.rolname, p.privilege_type, a.attname, a.attnum, p.is_grantable, c.oid
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND (p_rel IS NULL OR c.oid = p_rel)
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type = 'REFERENCES'
     AND g.rolname IN ('anon', 'authenticated')
$live$;
REVOKE ALL ON FUNCTION public._906_live_grants(oid) FROM PUBLIC, anon, authenticated, service_role;

-- ─── precheck: nothing has drifted, so any pin that moves below is ours ────
DO $pre$
DECLARE
  v_drift text;
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  -- cashier_policy_pin_drift() returns SETOF text, so its output column is named
  -- after the function: it has to be aliased before it can be aggregated.
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '906: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
END
$pre$;

-- ─── the surface this file proves, defined once ────────────────────────────
-- The facts the 471 pin hash covers for a public table: every policy row, the
-- RLS and force-RLS flags, and the anon/authenticated table and column
-- privileges. $2 asks for the surface as it must read once REFERENCES and
-- TRIGGER are gone for those two roles; column REFERENCES follows the table
-- grant, so it is masked with it. Temp, because it exists only for this file.
CREATE OR REPLACE FUNCTION pg_temp._906_surface(p_oid oid, p_mask boolean)
RETURNS text[] LANGUAGE sql STABLE AS $q$
  SELECT array_agg(x ORDER BY x) FROM (
    SELECT 'priv:' || r || '.' || p || '=' ||
           (CASE WHEN p_mask AND p IN ('REFERENCES', 'TRIGGER') THEN false
                 ELSE has_table_privilege(r, p_oid, p) END)::text AS x
      FROM unnest(ARRAY['anon', 'authenticated']) AS r,
           unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) AS p
    UNION ALL
    SELECT 'col:' || r || '.' || a.attname || '.' || p || '=' ||
           (CASE WHEN p_mask AND p = 'REFERENCES' THEN false
                 ELSE has_column_privilege(r, p_oid, a.attnum, p) END)::text
      FROM unnest(ARRAY['anon', 'authenticated']) AS r, pg_attribute a,
           unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) AS p
     WHERE a.attrelid = p_oid AND a.attnum > 0 AND NOT a.attisdropped
    UNION ALL
    SELECT 'pol:' || policyname || ':' || cmd || ':' || permissive || ':' || roles::text || ':' ||
           coalesce(qual, '<null>') || ':' || coalesce(with_check, '<null>')
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = (SELECT c.relname FROM pg_class c WHERE c.oid = p_oid)
    UNION ALL
    SELECT 'rls:' || relrowsecurity::text || ':' || relforcerowsecurity::text
      FROM pg_class WHERE oid = p_oid
  ) AS s
$q$;

-- ─── 0. record exactly what this migration is about to change ──────────────
-- Three small tables, readable by nobody but the applier. They are what makes
-- the rollback an exact restore instead of a re-grant of everything that looks
-- plausible, and what lets the re-pin below prove that every pin it writes is
-- one its own revoke moved.
-- Created IF NOT EXISTS, never dropped: a replay must not be able to replace the
-- record a rollback restores from, and the guard above plus these two clauses are
-- what makes that true even when a hand-run carries on past the raise.

CREATE TABLE IF NOT EXISTS public._906_revoked (
  schema_name text  NOT NULL,
  relname     text  NOT NULL,
  grantee     text  NOT NULL,
  -- The privilege, not just the pair: a role can hold REFERENCES without TRIGGER,
  -- and a rollback that granted both would commit a grant this migration never
  -- removed (591 took TRIGGER from authenticated on driver_earnings, for one).
  privilege   text  NOT NULL,
  -- The relation as it was. A rollback that finds a different relation under the
  -- same name is looking at a replacement and must not hand it the old grants.
  rel_oid     oid   NOT NULL,
  -- '' for a table-wide grant. REVOKE REFERENCES ON TABLE also drops the
  -- column-level REFERENCES grants on that table, so those are recorded as their
  -- own rows; without them the rollback re-grants the table and silently leaves
  -- the column grant gone.
  column_name text  NOT NULL DEFAULT '',
  -- The column's number, not just its name: a rollback that granted REFERENCES on a
  -- column that happens to carry the recorded name now would grant the wrong thing.
  attnum      int   NOT NULL DEFAULT 0,
  -- Whether the grant carried WITH GRANT OPTION. Part of the record because the
  -- rollback has to put back the grant that was there, not a weaker one.
  is_grantable boolean NOT NULL DEFAULT false,
  PRIMARY KEY (schema_name, relname, grantee, privilege, column_name)
);

CREATE TABLE IF NOT EXISTS public._906_pin_before (
  table_name text PRIMARY KEY,
  pin        text NOT NULL,
  pinned_at  timestamptz
);

CREATE TABLE IF NOT EXISTS public._906_default_before (
  grantee    text PRIMARY KEY,
  privileges text[] NOT NULL,
  -- The privileges that were granted WITH GRANT OPTION. A default ACL can hand out the
  -- authority to delegate as well as the privilege, and a rollback that restored only
  -- the privilege would leave the applier's defaults weaker than 906 found them.
  grantable  text[] NOT NULL DEFAULT '{}'
);

-- What each pinned table's access surface must read like once this file's revoke
-- is the only thing that happened. Filled before the first revoke; the re-pin
-- below refuses a pin whose live surface differs from it.
CREATE TABLE IF NOT EXISTS public._906_surface_before (
  table_name text PRIMARY KEY,
  surface    text[] NOT NULL
);

-- _906_revoked is filled by the revoke block below, with the difference between
-- what the grants read like immediately before that revoke and immediately after
-- it. Nothing is written here: a row in this table means "the revoke removed this",
-- and only the revoke can say that.

CREATE TABLE IF NOT EXISTS public._906_applier (
  role_name    text PRIMARY KEY,
  -- Written by the last block of the file, which is the postcheck: a run that refused
  -- anywhere above leaves it NULL, and that is how the guard below tells an applied
  -- migration from one that stopped part-way. A separate marker table would be one
  -- more thing a half-dropped record could leave behind.
  completed_at timestamptz
);

INSERT INTO public._906_applier (role_name)
SELECT current_user WHERE coalesce(current_setting('delwaqty.m1236_noop', true), 'off') <> 'on'
ON CONFLICT (role_name) DO NOTHING;

INSERT INTO public._906_pin_before (table_name, pin, pinned_at)
SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins
 WHERE coalesce(current_setting('delwaqty.m1236_noop', true), 'off') <> 'on';

-- _906_default_before is filled by the defaults block, immediately before the ALTER
-- DEFAULT PRIVILEGES it describes, and trimmed afterwards to the rows that ALTER actually
-- removed. A snapshot taken here would be a picture of an earlier instant: a privilege an
-- administrator withdrew in between would be gone from the live ACL by the time the
-- rollback looked, recorded as this file's removal, and handed back by the rollback.

-- RLS as well as the revokes: "nobody can reach it" should not rest on a single
-- GRANT statement being right in every environment, and the repo's own public-table
-- policy check requires it of every table in public.
ALTER TABLE public._906_revoked        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._906_pin_before     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._906_default_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._906_surface_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._906_applier        ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public._906_revoked FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_pin_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_default_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_surface_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_applier FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO public._906_surface_before (table_name, surface)
SELECT p.table_name, pg_temp._906_surface(to_regclass(format('public.%I', p.table_name)), true)
  FROM public.cashier_policy_pins p
 WHERE coalesce(current_setting('delwaqty.m1236_noop', true), 'off') <> 'on';

-- The drift assertion again, now that the expected surfaces are captured. Under
-- READ COMMITTED a change that commits between the first assertion and this
-- capture would otherwise be captured as expected, and the re-pin would adopt it.
-- A change before the capture stops the migration here; a change after it fails
-- the surface comparison in step 3.
DO $pre2$
DECLARE
  v_drift text;
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '906: a cashier policy pin drifted between the first check and the surface capture ('
    || v_drift || '); the captured surface would have adopted that change';
END
$pre2$;

-- ─── 1. the relations a migration can reach ────────────────────────────────
-- public (owned by the applier) and supabase_functions (owned by
-- supabase_functions_admin, which the applier is a member of). The membership
-- test is what keeps supabase_admin's extension relations and the net schema
-- out of the loop instead of relying on a hardcoded exclusion list.
DO $revoke$
DECLARE
  r        record;
  v_rel    int := 0;
  v_held   int := 0;
  v_new    int := 0;
  v_ins    int;
  v_oid    oid;
  v_again  oid;
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  -- One relation at a time: read its client grants, revoke, read again, and record
  -- the difference between the two reads. The record is the delta of the statement
  -- it sits next to, not a snapshot of some earlier instant, so a grant that commits
  -- between an earlier read and this one is still recorded if this revoke removed it.
  FOR r IN
    SELECT DISTINCT g.schema_name, g.relname FROM public._906_live_grants() g ORDER BY 1, 2
  LOOP
    -- Resolve the name to the relation that exists now: if it was replaced between
    -- the outer read and here, the record has to describe the one being revoked.
    SELECT c.oid INTO v_oid
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = r.schema_name AND c.relname = r.relname;
    CONTINUE WHEN v_oid IS NULL;

    -- And it has to still be that relation when the REVOKE is made. A DROP and a CREATE
    -- under the same name between the read below and the revoke would take the privileges
    -- off a relation no snapshot ever saw, and nothing would record what was taken from
    -- it, so the rollback could not put it back. So: take ACCESS SHARE on the name,
    -- resolve it again under that lock, and act only if it is unchanged. ACCESS SHARE is
    -- what a SELECT takes and it conflicts with the ACCESS EXCLUSIVE that a DROP or an
    -- ALTER needs, so the name cannot be swapped between the second resolve and the
    -- REVOKE. A relation that changed is skipped here and left to the postcheck, which
    -- refuses if it carries the grants this file exists to remove.
    EXECUTE format('SELECT 1 FROM %I.%I LIMIT 0', r.schema_name, r.relname);
    SELECT c.oid INTO v_again
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = r.schema_name AND c.relname = r.relname;
    IF v_again IS DISTINCT FROM v_oid THEN
      RAISE NOTICE '906: %.% was replaced while this revoke was running, so nothing is revoked or recorded for it here; the postcheck refuses if it still carries REFERENCES/TRIGGER for a client role',
        r.schema_name, r.relname;
      CONTINUE;
    END IF;

    DROP TABLE IF EXISTS pg_temp._906_b;
    CREATE TEMP TABLE _906_b AS SELECT * FROM public._906_live_grants(v_oid);
    SELECT v_held + count(*) INTO v_held FROM pg_temp._906_b;

    -- Both levels, so a relation whose only client grant is column-level is closed
    -- too. Leaving the column grant behind is what made the rollback's exact-delta
    -- check abort for a reason the revoke did not cause.
    EXECUTE format('REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated',
                   r.schema_name, r.relname);
    v_rel := v_rel + 1;

    DROP TABLE IF EXISTS pg_temp._906_a;
    CREATE TEMP TABLE _906_a AS SELECT * FROM public._906_live_grants(v_oid);

    INSERT INTO public._906_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable)
    SELECT schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable
      FROM (SELECT * FROM pg_temp._906_b EXCEPT SELECT * FROM pg_temp._906_a) d
    ON CONFLICT (schema_name, relname, grantee, privilege, column_name) DO NOTHING;
    GET DIAGNOSTICS v_ins = ROW_COUNT;
    v_new := v_new + v_ins;
  END LOOP;

  -- Counts a reader can act on: what the revoke touched, what was newly recorded,
  -- and what the record holds in total. A second run records nothing and says so
  -- instead of reporting its own previous rows as new work.
  RAISE NOTICE '906: revoked REFERENCES/TRIGGER on % relation(s); % of the % grant row(s) held before it were newly recorded (% on record)',
    v_rel, v_new, v_held, (SELECT count(*) FROM public._906_revoked);

  DROP TABLE IF EXISTS pg_temp._906_b;
  DROP TABLE IF EXISTS pg_temp._906_a;
END
$revoke$;

-- ─── 2. the default privilege that hands them out again ────────────────────
-- Only the applier's own default ACL is reachable. supabase_admin's is not, and
-- is asserted as residue below.
DO $defaults$
DECLARE
  v_before int;
  v_after  int;
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  -- the snapshot, immediately before the statement it describes
  DELETE FROM public._906_default_before;
  INSERT INTO public._906_default_before (grantee, privileges, grantable)
  SELECT g.rolname,
         array_agg(DISTINCT p.privilege_type ORDER BY p.privilege_type),
         coalesce(array_agg(DISTINCT p.privilege_type ORDER BY p.privilege_type)
                    FILTER (WHERE p.is_grantable), '{}')
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
   GROUP BY 1;
  SELECT coalesce(sum(cardinality(privileges)), 0) INTO v_before FROM public._906_default_before;

  EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public '
                 'REVOKE REFERENCES, TRIGGER ON TABLES FROM anon, authenticated', current_user);

  -- Only what that statement removed stays recorded. Anything else that left the ACL in
  -- the meantime was somebody else's withdrawal, and a rollback that put it back would
  -- undo an administrator's action months after the fact.
  WITH live AS (
    SELECT g.rolname AS grantee, p.privilege_type AS privilege, p.is_grantable AS grantable
      FROM pg_default_acl d
      LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) p
      JOIN pg_roles g ON g.oid = p.grantee
     WHERE pg_get_userbyid(d.defaclrole) = current_user
       AND n.nspname = 'public'
       AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
       AND g.rolname IN ('anon', 'authenticated'))
  UPDATE public._906_default_before b
     SET privileges = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.privileges) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x)), '{}'),
         grantable  = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.grantable) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x
                                                      AND l.grantable)), '{}');
  DELETE FROM public._906_default_before WHERE cardinality(privileges) = 0 AND cardinality(grantable) = 0;

  SELECT count(*) INTO v_after
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');

  RAISE NOTICE '906: default privileges in public went from % to % grant rows', v_before, v_after;
  ASSERT v_after = 0, '906: the default ACL still grants REFERENCES/TRIGGER in public';
END
$defaults$;

-- What this cannot close, and what a later run has to do about it. A default ACL is
-- applied at creation time, so a table whose CREATE committed in another session between
-- the revoke above and this ALTER keeps the old defaults, and it was not in the set this
-- file measured. No lock available to this applier covers that window: the default ACL is
-- not a lockable object, and the in-flight CREATE holds its own relation lock until it
-- commits. So the file does not claim to have closed it. It measures the live surface
-- after the change instead and refuses if any relation still carries the two privileges
-- (the postcheck below), which means a run in that window fails with the relation named
-- rather than reporting success over it. Recovery is deliberate, not automatic: the guard
-- refuses both a replay of a finished run and a retry of one that stopped part-way, so the
-- operator revokes the named relation by hand and reconciles, or drops public._906_*
-- deliberately and runs this file again, which measures the surface as it then is and
-- records what it revokes.

-- ─── 3. re-take only the pins this migration moved, and prove it ───────────
-- Being in _906_revoked is not evidence that what the database says now is what
-- this file meant to leave: it only proves the relation was touched. So a pin
-- that moved is re-taken only when the live surface equals the surface recorded
-- before the revoke with REFERENCES and TRIGGER masked off - that is, when the
-- revoke is the only difference. Anything else refuses, and prints the entries
-- that differ so whoever reads it at 3am can see what changed without opening
-- this diff.
DO $pin$
DECLARE
  r       record;
  v_live  text;
  v_surf  text[];
  v_delta text[];
  v_moved text[] := '{}';
  v_other text[] := '{}';
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  FOR r IN SELECT p.table_name, p.pin, b.surface AS expected
             FROM public.cashier_policy_pins p
             LEFT JOIN public._906_surface_before b ON b.table_name = p.table_name
            ORDER BY p.table_name
  LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      IF r.expected IS NULL THEN
        -- pinned after this file recorded the surfaces: not this migration's move
        v_other := v_other || r.table_name;
      ELSE
        v_surf := pg_temp._906_surface(to_regclass(format('public.%I', r.table_name)), false);
        IF v_surf IS DISTINCT FROM r.expected THEN
          -- Entries read key=value, except a policy or RLS line, which carries no
          -- '=': those are compared whole and reported as present or absent.
          WITH e AS (SELECT CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 1) ELSE x END AS k,
                            CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 2) ELSE '(present)' END AS v
                       FROM unnest(r.expected) AS x),
               l AS (SELECT CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 1) ELSE x END AS k,
                            CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 2) ELSE '(present)' END AS v
                       FROM unnest(v_surf) AS x)
          SELECT array_agg(format('%s: expected %s, live %s',
                                  coalesce(e.k, l.k), coalesce(e.v, '(absent)'), coalesce(l.v, '(absent)'))
                           ORDER BY coalesce(e.k, l.k))
            INTO v_delta
            FROM e FULL JOIN l USING (k)
           WHERE e.v IS DISTINCT FROM l.v;

          RAISE EXCEPTION E'906: the access surface of public.% moved in a way this revoke does not explain, so its pin is not re-taken.\n'
            'recorded pin: %\nlive pin:     %\nwhat changed:\n  %',
            r.table_name, r.pin, v_live, array_to_string(v_delta, E'\n  ');
        END IF;

        UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '906: re-pinned % from % to % (surface delta proven to be the revoke)',
          r.table_name, r.pin, v_live;
      END IF;
    END IF;
  END LOOP;

  ASSERT v_other = '{}',
    '906: these pins moved for a reason this migration did not cause, and writing them '
    || 'would hide it: ' || array_to_string(v_other, ', ');
  RAISE NOTICE '906: re-pinned % of % pinned tables',
    cardinality(v_moved), (SELECT count(*) FROM public.cashier_policy_pins);
END
$pin$;

-- ─── postcheck ─────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_left    text;
  v_leftcol text;
  v_res    text[];
  v_want   text[];
  v_def    int;
  v_moved  text[];
  v_should text[];
  v_extra  text[];
BEGIN
  IF current_setting('delwaqty.m1236_noop', true) = 'on' THEN RETURN; END IF;
  -- nothing a migration can reach still carries the two privileges
  SELECT string_agg(n.nspname || '.' || c.relname, ', ' ORDER BY n.nspname, c.relname)
    INTO v_left
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND pg_has_role(c.relowner, 'MEMBER')
     AND EXISTS (
           SELECT 1 FROM aclexplode(c.relacl) p
             LEFT JOIN pg_roles g ON g.oid = p.grantee
            WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
              AND g.rolname IN ('anon', 'authenticated'));
  -- Column-level grants too: the table-level sweep above cannot see them, and a
  -- column-only grant is exactly the case that used to survive this file.
  SELECT string_agg(DISTINCT n.nspname || '.' || c.relname || '.' || a.attname, ', ')
    INTO v_leftcol
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type = 'REFERENCES'
     AND g.rolname IN ('anon', 'authenticated');
  ASSERT v_leftcol IS NULL,
    '906: these column-level REFERENCES grants survived the revoke: ' || coalesce(v_leftcol, '');

  ASSERT v_left IS NULL,
    '906: these relations still grant REFERENCES/TRIGGER to a client role: ' || coalesce(v_left, '');

  -- the residue is exactly what the header names, in both directions: a sixth
  -- name appearing fails, and one of these dropping off fails too, because a
  -- shrinking residue is also a change somebody should read.
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname ORDER BY n.nspname || '.' || c.relname)
    INTO v_res
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE EXISTS (
         SELECT 1 FROM aclexplode(c.relacl) p
           LEFT JOIN pg_roles g ON g.oid = p.grantee
          WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
            AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema');
  v_want := ARRAY['net._http_response', 'net.http_request_queue',
                  'public.geography_columns', 'public.geometry_columns',
                  'public.spatial_ref_sys'];

  -- pgTAP creates two relations in public, and this database has it installed
  -- whenever the pgTAP suite runs. If their owner is not a role this migration can
  -- act as, they are measured residue like the five above and have to be in the
  -- expected set; if they are applier-owned the revoke above closed them and they
  -- never appear. Matched by extension membership, never by name, so a relation
  -- that merely shares one of those names is still a failure.
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname)
    INTO v_extra
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_depend d ON d.objid = c.oid AND d.deptype = 'e'
    JOIN pg_extension e ON e.oid = d.refobjid
   WHERE e.extname = 'pgtap' AND n.nspname = 'public'
     -- Only the members this file could not act on. If the applier owns them, the
     -- revoke above closed them and they are not residue, so adding them here would
     -- make the expected set disagree with what was measured.
     AND NOT pg_has_role(c.relowner, 'MEMBER');
  IF v_extra IS NOT NULL THEN
    SELECT array_agg(DISTINCT x ORDER BY x) INTO v_want FROM unnest(v_want || v_extra) AS x;
  END IF;

  ASSERT v_res IS NOT DISTINCT FROM v_want,
    '906: the measured residue changed: expected ' || v_want::text || ', found ' || coalesce(v_res::text, '{}');

  -- supabase_admin's default ACLs are the reason this can come back: 4 rows
  -- (anon and authenticated x 2 privileges) in each of four schemas, unchanged.
  SELECT count(*) INTO v_def
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND n.nspname IN ('public', 'graphql', 'graphql_public', 'supabase_functions')
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');
  ASSERT v_def = 16,
    '906: supabase_admin default ACL rows for REFERENCES/TRIGGER changed, expected 16, found ' || v_def;

  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '906: a cashier policy pin drifted after the re-pin';

  -- the pins that moved are exactly the pinned tables this migration revoked on
  SELECT array_agg(table_name ORDER BY table_name) INTO v_moved
    FROM public._906_pin_before b
   WHERE EXISTS (SELECT 1 FROM public.cashier_policy_pins p
                  WHERE p.table_name = b.table_name AND p.pin <> b.pin);
  SELECT array_agg(DISTINCT r.relname ORDER BY r.relname) INTO v_should
    FROM public._906_revoked r
    JOIN public._906_pin_before b ON b.table_name = r.relname
   WHERE r.schema_name = 'public';
  ASSERT v_moved IS NOT DISTINCT FROM v_should,
    '906: the pins that moved are not the pinned tables this migration revoked on: moved '
    || coalesce(v_moved::text, '{}') || ', revoked ' || coalesce(v_should::text, '{}');

  -- The completion marker, written by this block rather than by a statement of its own:
  -- every assertion above has to pass first, and a refusal anywhere in the file leaves
  -- this block unrun. As a separate statement at the end it survived a refusal in a
  -- hand-run, and the next attempt read a half-finished migration as finished.
  UPDATE public._906_applier SET completed_at = now();
END
$post$;
