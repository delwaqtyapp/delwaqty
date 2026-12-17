-- 1284: close the client REFERENCES/TRIGGER surface, with a pre-image that is true on a fresh
-- install and on production. Supersedes 1236 and 906, both of which stay unapplied there.
--
-- WITHOUT THIS FILE THE REFERENCES/TRIGGER REVOKE NEVER LANDS ON PRODUCTION, and that is the
-- fact this header exists to carry. The deploy lane applied 57 files on the night of 2026-12-09:
-- the registry went from 585 to 654 rows with its high-water at 1273. 1236 and 906 are both
-- below that line, so the applier refuses them for good - a number below the registry's mark is
-- a claim that the file will never run, and for these two the claim has come true. 1284 is
-- above the line and is the only file in the tree that can deliver the revoke.
--
-- 1236 IS THE FILE THAT REFUSED, AND IT IS 906 RENUMBERED. It carries 906's body with three
-- changes and no others: a new header, a replay guard that no-ops where 906 completed instead
-- of refusing, and a flag threaded through its later statements so that no-op reaches them.
-- Every revoke, every relation, the pin rules, the residue assertion and the 16-row default-ACL
-- assertion are 906's, byte for byte - diffed on 2026-12-09, eleven hunks, all of them in the
-- header, the guard or the flag. It refused on production with 906's own message,
-- "supabase_admin default ACL rows for REFERENCES/TRIGGER changed, expected 16, found 12". So
-- the four-schema list did not die with the file that was rejected: it is in the file that
-- replaced it on master, and that is what the tree says today.
--
-- WHY THIS IS A SIBLING AND NOT AN EDIT. 906's body stopped the production batch cleanly at its
-- own postcheck, twice: as 906, which never ran there, and as 1236, which did and refused. The
-- assertion counts supabase_admin's default ACL rows for REFERENCES and TRIGGER across four
-- schemas - public, graphql, graphql_public, supabase_functions - and asserts 16, which is 4 rows
-- per schema times 4. Production has 12, and the four that are missing are missing because
-- supabase_functions does not exist there at all: it is the schema Supabase provisions for
-- database webhooks, and no webhook was ever configured on that project. The privileges on the
-- three schemas that do exist are exactly what 906 expects. So the pin was wrong and the
-- privileges were not, and a file that changes after it is applied is the class this lane spent
-- the night removing. 906 and 1236 are both untouched and stay unapplied on production; this
-- file carries their work with a pre-image that holds in both worlds.
--
-- WHAT CHANGES AND WHAT DOES NOT. The body is 906's, taken from the file on master, with four
-- changes and no others: the default-ACL pre-image is asserted per schema over the schemas that
-- exist rather than as one total across a fixed list; the record tables and the access-surface
-- function carry 1284's names (`_1284_revoked`, `_1284_pin_before`, `_1284_default_before`,
-- `_1284_surface_before`, `_1284_applier`, `_1284_live_grants`) so that on a fresh install, where
-- 906 has already run, the two files keep separate records instead of one overwriting the other;
-- the messages speak as 1284; and this header replaces 906's. Every revoke, every pin rule, every
-- residue assertion and the replay guard are 906's logic, unchanged.
--
-- TWO MEASUREMENTS FROM PRODUCTION, because they are what the next reader needs and neither is in
-- the body. The full supabase_admin REFERENCES/TRIGGER census there is 32 rows across seven
-- schemas, measured by the lane that holds the credential; that list is not written down here and
-- this file does not need it, because the loop below asserts every schema in which supabase_admin
-- holds a default ACL rather than a list copied from an image. And postgres is itself a grantee of
-- those default ACLs in public, graphql and graphql_public, which is why 906 also revokes
-- postgres's own default ACL in public - the row that keeps the grants coming back when a later
-- migration creates a table as postgres.
--
-- THE HOLE THIS FILE DOES NOT CLOSE, stated because a header that says "closed" over an open door
-- is worse than the door. ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin fails with 42501 for
-- the applier, so neither 906, 1236 nor 1284 removes supabase_admin's own default ACLs in any schema.
-- What they do is assert those rows are exactly as measured, so a change to them is loud. A table
-- created tomorrow by supabase_admin in public, graphql, graphql_public or any other schema in
-- that census still inherits REFERENCES and TRIGGER for anon and authenticated, and closing that
-- needs a role that can alter supabase_admin's defaults, which this migration is not.
--
-- WHAT THIS FILE DOES ON EACH DATABASE. On production it does the whole of 906's work, which is
-- also the whole of 1236's: the revokes, the pin re-pin, the record of what moved, and the
-- postcheck that proves the revokes took effect on the schemas that are there. On a fresh
-- install 906 has already run and 1236 no-ops there, so there is
-- nothing left to revoke, `_1284_revoked` is empty and no pin moves; the per-schema pre-image
-- still holds because 906's revokes of supabase_admin's default ACLs fail with 42501 and leave
-- those 4 rows per schema in place. The consequence for recovery is stated rather than hidden:
-- on a fresh install 1284's rollback restores nothing, because 1284 changed nothing there, and
-- 906's own rollback is what reverses that database.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── replay guard ──────────────────────────────────────────────────────────
-- This file's records are what the rollback restores from. Running it a second
-- time would overwrite them with a snapshot of the already-hardened state, and
-- the rollback would then have nothing to restore and would refuse - a recovery
-- record destroyed by a harmless-looking re-run. So a replay stops here.
DO $guard$
DECLARE
  v_rec int := 0;
  v_open int := 0;
  v_done int := 0;
BEGIN
  IF to_regclass('public._1284_revoked') IS NULL AND to_regclass('public._1284_applier') IS NULL THEN
    RETURN;
  END IF;
  -- Each count only over a table that is actually there: a half-dropped record is a
  -- state an operator can leave behind, and it should get a message about the state
  -- rather than a raw "relation does not exist" from inside the guard.
  IF to_regclass('public._1284_applier') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FILTER (WHERE completed_at IS NOT NULL),
                    count(*) FILTER (WHERE completed_at IS NULL)
               FROM public._1284_applier' INTO v_done, v_open;
  END IF;
  IF to_regclass('public._1284_revoked') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public._1284_revoked' INTO v_rec;
  END IF;

  -- Finished: the applier marker and the completion marker are the same row.
  IF v_done > 0 THEN
    RAISE EXCEPTION '1284: this migration has already been applied here - its record of what it '
      'changed and the completion marker it writes at the end are both present. Refusing to replay, '
      'because a replay would overwrite the record the rollback restores from.';
  END IF;

  -- Started and did not finish. This is not "already applied", and saying so would send
  -- an operator looking for a migration that never completed: it is a live ACL that may
  -- or may not carry the revoke, plus a record of what the file intended to change.
  IF v_rec > 0 OR v_open > 0 THEN
    RAISE EXCEPTION '1284: a previous attempt stopped part-way here - % applier marker row(s) without a '
      'completion marker and % recorded grant row(s) are present, but the completion marker this file writes '
      'at the end is not, so the change did not finish. Nothing is re-recorded, revoked or re-pinned by this '
      'run. Reconcile the live grants, the cashier pins and public._1284_* by hand; dropping public._1284_* '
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
CREATE OR REPLACE FUNCTION public._1284_live_grants(p_rel oid DEFAULT NULL)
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
REVOKE ALL ON FUNCTION public._1284_live_grants(oid) FROM PUBLIC, anon, authenticated, service_role;

-- ─── precheck: nothing has drifted, so any pin that moves below is ours ────
DO $pre$
DECLARE
  v_drift text;
BEGIN
  -- cashier_policy_pin_drift() returns SETOF text, so its output column is named
  -- after the function: it has to be aliased before it can be aggregated.
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '1284: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
END
$pre$;

-- ─── the surface this file proves, defined once ────────────────────────────
-- The facts the 471 pin hash covers for a public table: every policy row, the
-- RLS and force-RLS flags, and the anon/authenticated table and column
-- privileges. $2 asks for the surface as it must read once REFERENCES and
-- TRIGGER are gone for those two roles; column REFERENCES follows the table
-- grant, so it is masked with it. Temp, because it exists only for this file.
CREATE OR REPLACE FUNCTION pg_temp._1284_surface(p_oid oid, p_mask boolean)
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

CREATE TABLE IF NOT EXISTS public._1284_revoked (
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

CREATE TABLE IF NOT EXISTS public._1284_pin_before (
  table_name text PRIMARY KEY,
  pin        text NOT NULL,
  pinned_at  timestamptz
);

CREATE TABLE IF NOT EXISTS public._1284_default_before (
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
CREATE TABLE IF NOT EXISTS public._1284_surface_before (
  table_name text PRIMARY KEY,
  surface    text[] NOT NULL
);

-- _1284_revoked is filled by the revoke block below, with the difference between
-- what the grants read like immediately before that revoke and immediately after
-- it. Nothing is written here: a row in this table means "the revoke removed this",
-- and only the revoke can say that.

CREATE TABLE IF NOT EXISTS public._1284_applier (
  role_name    text PRIMARY KEY,
  -- Written by the last block of the file, which is the postcheck: a run that refused
  -- anywhere above leaves it NULL, and that is how the guard below tells an applied
  -- migration from one that stopped part-way. A separate marker table would be one
  -- more thing a half-dropped record could leave behind.
  completed_at timestamptz
);

INSERT INTO public._1284_applier (role_name) VALUES (current_user)
ON CONFLICT (role_name) DO NOTHING;

INSERT INTO public._1284_pin_before (table_name, pin, pinned_at)
SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins;

-- _1284_default_before is filled by the defaults block, immediately before the ALTER
-- DEFAULT PRIVILEGES it describes, and trimmed afterwards to the rows that ALTER actually
-- removed. A snapshot taken here would be a picture of an earlier instant: a privilege an
-- administrator withdrew in between would be gone from the live ACL by the time the
-- rollback looked, recorded as this file's removal, and handed back by the rollback.

-- RLS as well as the revokes: "nobody can reach it" should not rest on a single
-- GRANT statement being right in every environment, and the repo's own public-table
-- policy check requires it of every table in public.
ALTER TABLE public._1284_revoked        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1284_pin_before     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1284_default_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1284_surface_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1284_applier        ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public._1284_revoked FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1284_pin_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1284_default_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1284_surface_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1284_applier FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO public._1284_surface_before (table_name, surface)
SELECT p.table_name, pg_temp._1284_surface(to_regclass(format('public.%I', p.table_name)), true)
  FROM public.cashier_policy_pins p;

-- The drift assertion again, now that the expected surfaces are captured. Under
-- READ COMMITTED a change that commits between the first assertion and this
-- capture would otherwise be captured as expected, and the re-pin would adopt it.
-- A change before the capture stops the migration here; a change after it fails
-- the surface comparison in step 3.
DO $pre2$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '1284: a cashier policy pin drifted between the first check and the surface capture ('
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
  -- One relation at a time: read its client grants, revoke, read again, and record
  -- the difference between the two reads. The record is the delta of the statement
  -- it sits next to, not a snapshot of some earlier instant, so a grant that commits
  -- between an earlier read and this one is still recorded if this revoke removed it.
  FOR r IN
    SELECT DISTINCT g.schema_name, g.relname FROM public._1284_live_grants() g ORDER BY 1, 2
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
      RAISE NOTICE '1284: %.% was replaced while this revoke was running, so nothing is revoked or recorded for it here; the postcheck refuses if it still carries REFERENCES/TRIGGER for a client role',
        r.schema_name, r.relname;
      CONTINUE;
    END IF;

    DROP TABLE IF EXISTS pg_temp._1284_b;
    CREATE TEMP TABLE _1284_b AS SELECT * FROM public._1284_live_grants(v_oid);
    SELECT v_held + count(*) INTO v_held FROM pg_temp._1284_b;

    -- Both levels, so a relation whose only client grant is column-level is closed
    -- too. Leaving the column grant behind is what made the rollback's exact-delta
    -- check abort for a reason the revoke did not cause.
    EXECUTE format('REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated',
                   r.schema_name, r.relname);
    v_rel := v_rel + 1;

    DROP TABLE IF EXISTS pg_temp._1284_a;
    CREATE TEMP TABLE _1284_a AS SELECT * FROM public._1284_live_grants(v_oid);

    INSERT INTO public._1284_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable)
    SELECT schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable
      FROM (SELECT * FROM pg_temp._1284_b EXCEPT SELECT * FROM pg_temp._1284_a) d
    ON CONFLICT (schema_name, relname, grantee, privilege, column_name) DO NOTHING;
    GET DIAGNOSTICS v_ins = ROW_COUNT;
    v_new := v_new + v_ins;
  END LOOP;

  -- Counts a reader can act on: what the revoke touched, what was newly recorded,
  -- and what the record holds in total. A second run records nothing and says so
  -- instead of reporting its own previous rows as new work.
  RAISE NOTICE '1284: revoked REFERENCES/TRIGGER on % relation(s); % of the % grant row(s) held before it were newly recorded (% on record)',
    v_rel, v_new, v_held, (SELECT count(*) FROM public._1284_revoked);

  DROP TABLE IF EXISTS pg_temp._1284_b;
  DROP TABLE IF EXISTS pg_temp._1284_a;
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
  -- the snapshot, immediately before the statement it describes
  DELETE FROM public._1284_default_before;
  INSERT INTO public._1284_default_before (grantee, privileges, grantable)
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
  SELECT coalesce(sum(cardinality(privileges)), 0) INTO v_before FROM public._1284_default_before;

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
  UPDATE public._1284_default_before b
     SET privileges = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.privileges) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x)), '{}'),
         grantable  = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.grantable) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x
                                                      AND l.grantable)), '{}');
  DELETE FROM public._1284_default_before WHERE cardinality(privileges) = 0 AND cardinality(grantable) = 0;

  SELECT count(*) INTO v_after
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');

  RAISE NOTICE '1284: default privileges in public went from % to % grant rows', v_before, v_after;
  ASSERT v_after = 0, '1284: the default ACL still grants REFERENCES/TRIGGER in public';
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
-- operator revokes the named relation by hand and reconciles, or drops public._1284_*
-- deliberately and runs this file again, which measures the surface as it then is and
-- records what it revokes.

-- ─── 3. re-take only the pins this migration moved, and prove it ───────────
-- Being in _1284_revoked is not evidence that what the database says now is what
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
  FOR r IN SELECT p.table_name, p.pin, b.surface AS expected
             FROM public.cashier_policy_pins p
             LEFT JOIN public._1284_surface_before b ON b.table_name = p.table_name
            ORDER BY p.table_name
  LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      IF r.expected IS NULL THEN
        -- pinned after this file recorded the surfaces: not this migration's move
        v_other := v_other || r.table_name;
      ELSE
        v_surf := pg_temp._1284_surface(to_regclass(format('public.%I', r.table_name)), false);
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

          RAISE EXCEPTION E'1284: the access surface of public.% moved in a way this revoke does not explain, so its pin is not re-taken.\n'
            'recorded pin: %\nlive pin:     %\nwhat changed:\n  %',
            r.table_name, r.pin, v_live, array_to_string(v_delta, E'\n  ');
        END IF;

        UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '1284: re-pinned % from % to % (surface delta proven to be the revoke)',
          r.table_name, r.pin, v_live;
      END IF;
    END IF;
  END LOOP;

  ASSERT v_other = '{}',
    '1284: these pins moved for a reason this migration did not cause, and writing them '
    || 'would hide it: ' || array_to_string(v_other, ', ');
  RAISE NOTICE '1284: re-pinned % of % pinned tables',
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
  v_schema text;
BEGIN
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
    '1284: these column-level REFERENCES grants survived the revoke: ' || coalesce(v_leftcol, '');

  ASSERT v_left IS NULL,
    '1284: these relations still grant REFERENCES/TRIGGER to a client role: ' || coalesce(v_left, '');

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
    '1284: the measured residue changed: expected ' || v_want::text || ', found ' || coalesce(v_res::text, '{}');

  -- supabase_admin's default ACLs are the reason this can come back: 4 rows (anon and
  -- authenticated x 2 privileges) in each schema it holds one in. Asserted per schema, over
  -- the schemas this database actually has, and never as one total across a fixed list:
  -- supabase_functions is provisioned for database webhooks and a project that never
  -- configured one does not have it, which is why 906's total of 16 is 12 on production while
  -- the schemas that do exist there match exactly. A total would call that a privilege gap;
  -- it is a missing schema.
  -- The list is measured, not written down: every schema in which supabase_admin holds a
  -- default ACL is asserted, so a database that has seven of them is checked on all seven
  -- rather than on whichever four this file happened to name. 906's list was four because
  -- four is what the image it was written against had; production has more, and a fixed list
  -- can only ever be a statement about the database it was copied from.
  FOR v_schema IN
    SELECT DISTINCT n.nspname
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
     WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
       AND n.nspname NOT IN ('pg_catalog', 'information_schema')
     ORDER BY n.nspname
  LOOP
    SELECT count(*) INTO v_def
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) p
      LEFT JOIN pg_roles g ON g.oid = p.grantee
     WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
       AND n.nspname = v_schema
       AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
       AND g.rolname IN ('anon', 'authenticated');
    ASSERT v_def = 4,
      '1284: supabase_admin default ACL rows for REFERENCES/TRIGGER in schema ' || v_schema
      || ' changed, expected 4, found ' || v_def;
  END LOOP;

  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '1284: a cashier policy pin drifted after the re-pin';

  -- the pins that moved are exactly the pinned tables this migration revoked on
  SELECT array_agg(table_name ORDER BY table_name) INTO v_moved
    FROM public._1284_pin_before b
   WHERE EXISTS (SELECT 1 FROM public.cashier_policy_pins p
                  WHERE p.table_name = b.table_name AND p.pin <> b.pin);
  SELECT array_agg(DISTINCT r.relname ORDER BY r.relname) INTO v_should
    FROM public._1284_revoked r
    JOIN public._1284_pin_before b ON b.table_name = r.relname
   WHERE r.schema_name = 'public';
  ASSERT v_moved IS NOT DISTINCT FROM v_should,
    '1284: the pins that moved are not the pinned tables this migration revoked on: moved '
    || coalesce(v_moved::text, '{}') || ', revoked ' || coalesce(v_should::text, '{}');

  -- The completion marker, written by this block rather than by a statement of its own:
  -- every assertion above has to pass first, and a refusal anywhere in the file leaves
  -- this block unrun. As a separate statement at the end it survived a refusal in a
  -- hand-run, and the next attempt read a half-finished migration as finished.
  UPDATE public._1284_applier SET completed_at = now();
END
$post$;
