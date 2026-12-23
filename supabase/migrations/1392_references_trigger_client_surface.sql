-- 1392: the client REFERENCES/TRIGGER surface, re-swept. Re-cut of 1348 (PR #1787) on
-- master cd19c6d5, after 1287 and 1294.
--
-- WHY THIS FILE IS NOT 1348'S BODY. 1348 carried 1236 verbatim, and 1236 carries 906.
-- That body already refused on production once, at its own postcheck: its default-ACL
-- pre-image asserted a fixed sixteen rows across four schemas, production holds twelve
-- because supabase_functions does not exist there, and the revoke never landed. 1287
-- replaced that pre-image with a measured one - the set of schemas carrying client rows,
-- every member asserted to carry its four, the set re-measured identical at the end - and
-- 1287 applied on production on 2026-12-15 (client grants 225 -> 4, the four remaining on
-- spatial_ref_sys, which no applier role can act on). Carrying 1236 again would carry the
-- refusal again. This file therefore carries 1287's machinery, not 906's: the same
-- measured pre-image, the same exact-delta recording (each revoke bracketed by reads of
-- the grants it sits next to), the same pin re-take proof, and the same owner-defined
-- residue assertion. What is new is only the occasion: a re-sweep of the surface as it
-- stands after 1287, because the surface is not frozen by a revoke - every table created
-- since inherits the defaults that are still there.
--
-- WHAT A RE-SWEEP CAN FIND. Tables created after 1287 ran inherit supabase_admin's and
-- postgres's table defaults at CREATE time. The tables 1355, 1381, 1383 and 1387 created
-- all revoke explicitly, so the expected finding is zero - but expected is not measured,
-- and this file measures: it revokes whatever client REFERENCES/TRIGGER grants reachable
-- relations carry now, records exactly what it removed, re-takes only the cashier pins
-- its own revoke moved (proving the surface delta is the revoke and nothing else), drops
-- the applier's own public table defaults again if they came back, and asserts the
-- residue is still exactly the relations no applier role can act on (net._http_response,
-- net.http_request_queue, public.geography_columns, public.geometry_columns,
-- public.spatial_ref_sys, plus any pgTAP extension relations the applier does not own).
-- A sixth residue name, or one of the five dropping off, refuses: a shrinking residue is
-- also a change somebody should read.
--
-- THE RECORDS ARE THIS FILE'S OWN (_1392_*), for 1287's reason: on a database where 1287
-- ran, overwriting its record would destroy what its rollback restores from. This file
-- requires 1287's completed record as its precondition and refuses without it - a surface
-- with no 1287 record is 1287's to close first, in order. Its rollback restores exactly
-- the delta recorded here and nothing 1287 removed.
--
-- WHAT THIS FILE DOES NOT DO. It does not revoke supabase_admin's defaults (no connection
-- this repository holds can act as that role - measured in 1294) and it does not wire
-- 1294's guard: assert_table_default_clean still has no caller, and an event trigger
-- needs superuser. The durable detector for a future table inheriting client grants is
-- this file's test in CI, which fails on the chain the moment a reachable relation
-- carries them. Wiring the guard into the applier is a separate change with its own
-- rollback, and this header does not claim it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1392_references_trigger_client_surface_rollback.sql
-- Depends on 1287 (the completed sweep this file re-measures from, and the pin baseline
-- its re-take proof reads) and 471 (cashier_policy_pins and its drift reader).

-- ─── precondition: 1287 completed here ─────────────────────────────────────
-- This file re-measures a surface 1287 closed. Without 1287's completed record there is
-- no baseline to re-measure from and no pin state its proof can trust, so it refuses and
-- names the missing predecessor instead of sweeping a surface nobody recorded.
DO $precond$
DECLARE
  v_done int := 0;
BEGIN
  IF to_regclass('public._1287_revoked') IS NULL OR to_regclass('public._1287_applier') IS NULL THEN
    RAISE EXCEPTION '1392: the 1287 records are missing, so the surface this file re-sweeps was never closed and recorded. Apply 1287 first; nothing has been changed';
  END IF;
  EXECUTE 'SELECT count(*) FILTER (WHERE completed_at IS NOT NULL) FROM public._1287_applier' INTO v_done;
  IF v_done = 0 THEN
    RAISE EXCEPTION '1392: 1287 started here and did not finish (no completion marker), so its record cannot be trusted as a baseline. Reconcile public._1287_* by hand before this file runs; nothing has been changed';
  END IF;
  RAISE NOTICE '1392: 1287 completed here; re-sweeping the surface as it stands now';
END
$precond$;

-- ─── replay guard ──────────────────────────────────────────────────────────
-- This file's records are what its rollback restores from. Running it a second time
-- would overwrite them with a snapshot of the already-swept state, and the rollback
-- would then have nothing to restore and would refuse - a recovery record destroyed by
-- a harmless-looking re-run. So a replay stops here. (1287's guard, on this file's
-- records, for 1287's reason.)
DO $guard$
DECLARE
  v_rec int := 0;
  v_open int := 0;
  v_done int := 0;
BEGIN
  IF to_regclass('public._1392_revoked') IS NULL AND to_regclass('public._1392_applier') IS NULL THEN
    RETURN;
  END IF;
  IF to_regclass('public._1392_applier') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FILTER (WHERE completed_at IS NOT NULL),
                    count(*) FILTER (WHERE completed_at IS NULL)
               FROM public._1392_applier' INTO v_done, v_open;
  END IF;
  IF to_regclass('public._1392_revoked') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public._1392_revoked' INTO v_rec;
  END IF;

  IF v_done > 0 THEN
    RAISE EXCEPTION '1392: this migration has already been applied here - its record of what it '
      'changed and the completion marker it writes at the end are both present. Refusing to replay, '
      'because a replay would overwrite the record the rollback restores from.';
  END IF;

  IF v_rec > 0 OR v_open > 0 THEN
    RAISE EXCEPTION '1392: a previous attempt stopped part-way here - % applier marker row(s) without a '
      'completion marker and % recorded grant row(s) are present, but the completion marker this file writes '
      'at the end is not, so the change did not finish. Nothing is re-recorded, revoked or re-pinned by this '
      'run. Reconcile the live grants, the cashier pins and public._1392_* by hand; dropping public._1392_* '
      'deliberately is the way to start over.', v_open, v_rec;
  END IF;
END
$guard$;

-- ─── the grants as they stand, read the same way on both sides of the revoke ──
-- 1287's reader, re-stated under this file's name so the two sweeps keep separate
-- records: the delta a revoke produced is read immediately before and after it.
CREATE OR REPLACE FUNCTION public._1392_live_grants(p_rel oid DEFAULT NULL)
RETURNS TABLE (schema_name text, relname text, grantee text, privilege text,
               column_name text, attnum int, is_grantable boolean, rel_oid oid)
LANGUAGE sql
STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $live$
  SELECT DISTINCT n.nspname, c.relname, coalesce(g.rolname, 'PUBLIC'), p.privilege_type, ''::text, 0, p.is_grantable, c.oid
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND (p_rel IS NULL OR c.oid = p_rel)
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     -- PUBLIC included as a grantee, named so the caller can see it. The revoke below does
     -- not take PUBLIC grants away, so a reachable relation that has one is refused by the
     -- postcheck by name rather than reported as clean.
     AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0)
  UNION
  SELECT DISTINCT n.nspname, c.relname, coalesce(g.rolname, 'PUBLIC'), p.privilege_type, a.attname, a.attnum, p.is_grantable, c.oid
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND (p_rel IS NULL OR c.oid = p_rel)
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type = 'REFERENCES'
     AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0)
$live$;
REVOKE ALL ON FUNCTION public._1392_live_grants(oid) FROM PUBLIC, anon, authenticated, service_role;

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
    '1392: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
END
$pre$;

-- ─── the surface this file proves, defined once ────────────────────────────
CREATE OR REPLACE FUNCTION pg_temp._1392_surface(p_oid oid, p_mask boolean)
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
CREATE TABLE IF NOT EXISTS public._1392_revoked (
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

CREATE TABLE IF NOT EXISTS public._1392_pin_before (
  table_name text PRIMARY KEY,
  pin        text NOT NULL,
  pinned_at  timestamptz
);

CREATE TABLE IF NOT EXISTS public._1392_default_before (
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
CREATE TABLE IF NOT EXISTS public._1392_surface_before (
  table_name text PRIMARY KEY,
  surface    text[] NOT NULL
);

-- _1392_revoked is filled by the revoke block below, with the difference between
-- what the grants read like immediately before that revoke and immediately after
-- it. Nothing is written here: a row in this table means "the revoke removed this",
-- and only the revoke can say that.

CREATE TABLE IF NOT EXISTS public._1392_applier (
  role_name    text PRIMARY KEY,
  -- Written by the last block of the file, which is the postcheck: a run that refused
  -- anywhere above leaves it NULL, and that is how the guard below tells an applied
  -- migration from one that stopped part-way. A separate marker table would be one
  -- more thing a half-dropped record could leave behind.
  completed_at timestamptz
);

-- The default-ACL set this run measured, one row per schema, and the only thing that lets the
-- postcheck prove the set did not change while the file ran. An empty table is not a missing
-- record: it says the run measured no schema in which supabase_admin holds a client REFERENCES or
-- TRIGGER default ACL, which is the shape a restore of production has and a fact the postcheck
-- compares against rather than assumes.
CREATE TABLE IF NOT EXISTS public._1392_acl_set_before (
  schema_name text PRIMARY KEY
);


INSERT INTO public._1392_applier (role_name) VALUES (current_user)
ON CONFLICT (role_name) DO NOTHING;

INSERT INTO public._1392_pin_before (table_name, pin, pinned_at)
SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins;

-- _1392_default_before is filled by the defaults block, immediately before the ALTER
-- DEFAULT PRIVILEGES it describes, and trimmed afterwards to the rows that ALTER actually
-- removed. A snapshot taken here would be a picture of an earlier instant: a privilege an
-- administrator withdrew in between would be gone from the live ACL by the time the
-- rollback looked, recorded as this file's removal, and handed back by the rollback.

-- RLS as well as the revokes: "nobody can reach it" should not rest on a single
-- GRANT statement being right in every environment, and the repo's own public-table
-- policy check requires it of every table in public.
ALTER TABLE public._1392_revoked        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1392_pin_before     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1392_default_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1392_surface_before ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1392_applier        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._1392_acl_set_before ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public._1392_revoked FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1392_pin_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1392_default_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1392_surface_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1392_applier FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._1392_acl_set_before FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO public._1392_surface_before (table_name, surface)
SELECT p.table_name, pg_temp._1392_surface(to_regclass(format('public.%I', p.table_name)), true)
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
    '1392: a cashier policy pin drifted between the first check and the surface capture ('
    || v_drift || '); the captured surface would have adopted that change';
END
$pre2$;

-- ─── 0a. the default-ACL pre-image: the shape, not the list ────────────────
DO $preacl$
DECLARE
  v_set     text[];
  v_public  text[];
  v_schema  text;
  v_def     int;
  v_counts  text;
  v_bad     text;
  v_unknown text;
  -- The schemas the platform provisions, and the only ones a client-facing REFERENCES/TRIGGER
  -- default ACL may live in. A fifth arriving is refused below rather than counted.
  v_allowed constant text[] := ARRAY['graphql', 'graphql_public', 'public', 'supabase_functions'];
BEGIN
  SELECT coalesce(array_agg(DISTINCT n.nspname ORDER BY n.nspname), ARRAY[]::text[])
    INTO v_set
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
     AND n.nspname NOT IN ('pg_catalog', 'information_schema');

  -- A schema outside the platform's provisioned four, carrying client-facing rows, is the case a
  -- shape alone cannot catch: it would be measured, counted at four and pass. This is the
  -- assertion that makes a schema added later a decision rather than a default.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_unknown
    FROM unnest(v_set) s
   WHERE s <> ALL (v_allowed);
  ASSERT v_unknown IS NULL,
    '1392: these schemas carry a supabase_admin REFERENCES/TRIGGER default ACL for a client role '
    || 'and are not among the platform''s provisioned four (' || array_to_string(v_allowed, ', ')
    || '): ' || v_unknown || '. Measured set ' || coalesce(v_set::text, '{}') || '. A schema '
    || 'entering with client-facing rows is a change to read before this file runs, not something '
    || 'to count and pass; if the platform has genuinely provisioned a fifth, the four above are '
    || 'the line to move, deliberately.';

  INSERT INTO public._1392_acl_set_before (schema_name)
  SELECT unnest(v_set) ON CONFLICT DO NOTHING;

  -- Every member carries its four: REFERENCES and TRIGGER, for anon and for authenticated. The
  -- counts are collected for every member before the refusal, so the message names all of them
  -- rather than stopping at the first one that is wrong.
  FOREACH v_schema IN ARRAY v_set LOOP
    SELECT count(*) INTO v_def
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) p
      LEFT JOIN pg_roles g ON g.oid = p.grantee
     WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
       AND n.nspname = v_schema
       AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
       AND g.rolname IN ('anon', 'authenticated');
    v_counts := coalesce(v_counts || ', ', '') || v_schema || '=' || v_def;
    IF v_def <> 4 THEN
      v_bad := coalesce(v_bad || ', ', '') || v_schema;
    END IF;
  END LOOP;
  IF v_counts IS NULL THEN
    v_counts := '(no schema carries one, so there is no member to fail)';
  END IF;

  ASSERT v_bad IS NULL,
    '1392: supabase_admin does not hold the four REFERENCES/TRIGGER rows for anon and '
    || 'authenticated in every schema where it holds any: ' || v_bad || '. Measured set '
    || coalesce(v_set::text, '{}') || ', counts ' || v_counts || '. Every member of the set '
    || 'carries its four; a member that carries fewer is a change to read before this file runs, '
    || 'not something to re-pin.';

  -- PUBLIC is grantee 0 and there is no role with oid 0, so the join above cannot see it: the
  -- form that looks stricter is the one that sees less. A default ACL granting REFERENCES or
  -- TRIGGER to PUBLIC would be inherited by both client roles without appearing as a grant to
  -- either, and no statement in this file revokes from PUBLIC, so it refuses rather than leaving
  -- the wider audience unnamed.
  SELECT array_agg(DISTINCT n.nspname ORDER BY n.nspname) INTO v_public
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND p.grantee = 0;
  ASSERT v_public IS NULL,
    '1392: supabase_admin default ACLs grant REFERENCES/TRIGGER to PUBLIC in '
    || coalesce(v_public::text, '{}') || '; measured set ' || coalesce(v_set::text, '{}')
    || ', counts ' || v_counts || '. PUBLIC is the wider audience and no statement in this file '
    || 'revokes from it, so this refuses rather than leaving it unnamed';

  RAISE NOTICE '1392: default-ACL pre-image measured - set %, counts %', v_set, v_counts;
END
$preacl$;

-- ─── 1. the relations a migration can reach ────────────────────────────────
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
    SELECT DISTINCT g.schema_name, g.relname FROM public._1392_live_grants() g ORDER BY 1, 2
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
      RAISE NOTICE '1392: %.% was replaced while this revoke was running, so nothing is revoked or recorded for it here; the postcheck refuses if it still carries REFERENCES/TRIGGER for a client role',
        r.schema_name, r.relname;
      CONTINUE;
    END IF;

    DROP TABLE IF EXISTS pg_temp._1392_b;
    CREATE TEMP TABLE _1392_b AS SELECT * FROM public._1392_live_grants(v_oid);
    SELECT v_held + count(*) INTO v_held FROM pg_temp._1392_b;

    -- Both levels, so a relation whose only client grant is column-level is closed
    -- too. Leaving the column grant behind is what made the rollback's exact-delta
    -- check abort for a reason the revoke did not cause.
    EXECUTE format('REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated',
                   r.schema_name, r.relname);
    v_rel := v_rel + 1;

    DROP TABLE IF EXISTS pg_temp._1392_a;
    CREATE TEMP TABLE _1392_a AS SELECT * FROM public._1392_live_grants(v_oid);

    INSERT INTO public._1392_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable)
    SELECT schema_name, relname, grantee, privilege, rel_oid, column_name, attnum, is_grantable
      FROM (SELECT * FROM pg_temp._1392_b EXCEPT SELECT * FROM pg_temp._1392_a) d
    ON CONFLICT (schema_name, relname, grantee, privilege, column_name) DO NOTHING;
    GET DIAGNOSTICS v_ins = ROW_COUNT;
    v_new := v_new + v_ins;
  END LOOP;

  -- Counts a reader can act on: what the revoke touched, what was newly recorded,
  -- and what the record holds in total. A second run records nothing and says so
  -- instead of reporting its own previous rows as new work.
  RAISE NOTICE '1392: revoked REFERENCES/TRIGGER on % relation(s); % of the % grant row(s) held before it were newly recorded (% on record)',
    v_rel, v_new, v_held, (SELECT count(*) FROM public._1392_revoked);

  DROP TABLE IF EXISTS pg_temp._1392_b;
  DROP TABLE IF EXISTS pg_temp._1392_a;
END
$revoke$;

-- ─── 2. the default privilege that hands them out again ────────────────────
DO $defaults$
DECLARE
  v_before int;
  v_after  int;
BEGIN
  -- the snapshot, immediately before the statement it describes
  DELETE FROM public._1392_default_before;
  INSERT INTO public._1392_default_before (grantee, privileges, grantable)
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
  SELECT coalesce(sum(cardinality(privileges)), 0) INTO v_before FROM public._1392_default_before;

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
  UPDATE public._1392_default_before b
     SET privileges = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.privileges) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x)), '{}'),
         grantable  = coalesce((SELECT array_agg(x ORDER BY x) FROM unnest(b.grantable) x
                                 WHERE NOT EXISTS (SELECT 1 FROM live l
                                                    WHERE l.grantee = b.grantee AND l.privilege = x
                                                      AND l.grantable)), '{}');
  DELETE FROM public._1392_default_before WHERE cardinality(privileges) = 0 AND cardinality(grantable) = 0;

  SELECT count(*) INTO v_after
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     -- PUBLIC included: the ALTER above revokes from anon and authenticated only, so a
     -- PUBLIC row surviving it must make this fail rather than pass unseen.
     AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0);

  RAISE NOTICE '1392: default privileges in public went from % to % grant rows', v_before, v_after;
  ASSERT v_after = 0, '1392: the default ACL still grants REFERENCES/TRIGGER in public';
END
$defaults$;

-- ─── 3. re-take only the pins this migration moved, and prove it ───────────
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
             LEFT JOIN public._1392_surface_before b ON b.table_name = p.table_name
            ORDER BY p.table_name
  LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      IF r.expected IS NULL THEN
        -- pinned after this file recorded the surfaces: not this migration's move
        v_other := v_other || r.table_name;
      ELSE
        v_surf := pg_temp._1392_surface(to_regclass(format('public.%I', r.table_name)), false);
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

          RAISE EXCEPTION E'1392: the access surface of public.% moved in a way this revoke does not explain, so its pin is not re-taken.\n'
            'recorded pin: %\nlive pin:     %\nwhat changed:\n  %',
            r.table_name, r.pin, v_live, array_to_string(v_delta, E'\n  ');
        END IF;

        UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '1392: re-pinned % from % to % (surface delta proven to be the revoke)',
          r.table_name, r.pin, v_live;
      END IF;
    END IF;
  END LOOP;

  ASSERT v_other = '{}',
    '1392: these pins moved for a reason this migration did not cause, and writing them '
    || 'would hide it: ' || array_to_string(v_other, ', ');
  RAISE NOTICE '1392: re-pinned % of % pinned tables',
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
  v_schemas text[];
  v_set_before text[];
  v_public text[];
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
              -- grantee 0 is PUBLIC, and there is no role with oid 0, so a join to
              -- pg_roles drops it. PUBLIC is the wider audience: the form that looks
              -- stricter is the one that sees less. Measured on production, four real
              -- grants are to PUBLIC on net._http_response and net.http_request_queue.
              AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0));
  -- Column-level grants too: the table-level sweep above cannot see them, and a
  -- column-only grant is exactly the case that used to survive this file.
  SELECT string_agg(DISTINCT n.nspname || '.' || c.relname || '.' || a.attname, ', ')
    INTO v_leftcol
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND pg_has_role(c.relowner, 'MEMBER')
     AND p.privilege_type = 'REFERENCES'
     AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0);
  ASSERT v_leftcol IS NULL,
    '1392: these column-level REFERENCES grants survived the revoke: ' || coalesce(v_leftcol, '');

  ASSERT v_left IS NULL,
    '1392: these relations still grant REFERENCES/TRIGGER to a client role: ' || coalesce(v_left, '');

  -- the residue is exactly what the header names, in both directions: a sixth
  -- name appearing fails, and one of these dropping off fails too, because a
  -- shrinking residue is also a change somebody should read.
  -- The residue is defined by OWNER, not by a count. Measured on production before the
  -- revoke: 235 privilege rows over 115 distinct relations in public, of which 112 are owned
  -- by postgres and are exactly what this file's revoke takes away. A postcheck that pinned
  -- 235, or 115, would be pinned to the state the revoke destroys and would refuse the moment
  -- the revoke worked - the constant-pinning failure for the fourth time tonight. What cannot
  -- be revoked is what the applier cannot act as: every relation whose owner is not postgres.
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname ORDER BY n.nspname || '.' || c.relname)
    INTO v_res
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE EXISTS (
         SELECT 1 FROM aclexplode(c.relacl) p
           LEFT JOIN pg_roles g ON g.oid = p.grantee
          WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
            AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema')
     AND pg_get_userbyid(c.relowner) <> 'postgres';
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
    '1392: the measured residue changed: expected ' || v_want::text || ', found ' || coalesce(v_res::text, '{}');

  -- THE DEFAULT-ACL CENSUS, as three assertions rather than one total, because one total is
  -- what got 906 wrong three times. Measured on production 2026-12-09 from the catalogue:
  -- 18 pg_default_acl entries across six schemas (public, graphql, graphql_public, realtime,
  -- cron, extensions); 12 exploded REFERENCES/TRIGGER privileges for anon and authenticated,
  -- exactly 4 in each of public, graphql and graphql_public and 0 in the other three; and 32
  -- exploded privileges for every grantee, the other 20 belonging to postgres, realtime and
  -- the service roles. Three units, three different sets - the ambiguity between them is what
  -- made a correct census read as a contradiction.
  --
  -- So the pre-image is the SET of schemas that carry a client grant, not a constant per
  -- schema over every schema that holds a default ACL. A constant 4 cannot be true on this
  -- database, and a pre-image that cannot be true refuses forever: that is 906's fixed
  -- four-schema list arrived at from the other side. A schema entering or leaving the set is
  -- a change somebody has to read, not something to re-pin.
  SELECT array_agg(DISTINCT n.nspname ORDER BY n.nspname) INTO v_schemas
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
     AND n.nspname NOT IN ('pg_catalog', 'information_schema');
  -- The set this file measured, re-read. Identical or nothing: block 0a is the only thing that
  -- can say what the world looked like when the run began, and this is the only thing that can
  -- say it did not change while the run went on. Nothing in this file can alter another role's
  -- default ACLs, so a difference here is something else running at the same time, and it has to
  -- be read before this file is trusted.
  SELECT coalesce(array_agg(DISTINCT n.nspname ORDER BY n.nspname), ARRAY[]::text[])
    INTO v_schemas
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
     AND n.nspname NOT IN ('pg_catalog', 'information_schema');
  SELECT coalesce(array_agg(schema_name ORDER BY schema_name), ARRAY[]::text[])
    INTO v_set_before
    FROM public._1392_acl_set_before;
  ASSERT v_schemas IS NOT DISTINCT FROM v_set_before,
    '1392: the supabase_admin default-ACL set changed while this file ran. Measured when the run '
    || 'began: ' || coalesce(v_set_before::text, '{}') || '; now: '
    || coalesce(v_schemas::text, '{}') || '. A member entering or leaving this set during the run '
    || 'is not something this file can have caused, and it has to be read before the run is '
    || 'trusted.';

  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '1392: a cashier policy pin drifted after the re-pin';

  -- the pins that moved are exactly the pinned tables this migration revoked on
  SELECT array_agg(table_name ORDER BY table_name) INTO v_moved
    FROM public._1392_pin_before b
   WHERE EXISTS (SELECT 1 FROM public.cashier_policy_pins p
                  WHERE p.table_name = b.table_name AND p.pin <> b.pin);
  SELECT array_agg(DISTINCT r.relname ORDER BY r.relname) INTO v_should
    FROM public._1392_revoked r
    JOIN public._1392_pin_before b ON b.table_name = r.relname
   WHERE r.schema_name = 'public';
  ASSERT v_moved IS NOT DISTINCT FROM v_should,
    '1392: the pins that moved are not the pinned tables this migration revoked on: moved '
    || coalesce(v_moved::text, '{}') || ', revoked ' || coalesce(v_should::text, '{}');

  -- The completion marker, written by this block rather than by a statement of its own:
  -- every assertion above has to pass first, and a refusal anywhere in the file leaves
  -- this block unrun. As a separate statement at the end it survived a refusal in a
  -- hand-run, and the next attempt read a half-finished migration as finished.
  UPDATE public._1392_applier SET completed_at = now();
END
$post$;
