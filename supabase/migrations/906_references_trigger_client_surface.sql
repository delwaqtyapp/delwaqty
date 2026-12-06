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
DO $guard$
DECLARE
  v_rows int;
BEGIN
  IF to_regclass('public._906_revoked') IS NULL THEN
    RETURN;
  END IF;
  -- Dynamic, because a plain reference to the table in this block would be parsed
  -- even on the first run, when the table does not exist yet.
  EXECUTE 'SELECT count(*) FROM public._906_revoked' INTO v_rows;
  IF v_rows > 0 THEN
    RAISE EXCEPTION '906: this migration has already been applied here - its record of what it '
      'changed is present. Refusing to replay, because a replay would overwrite the record the '
      'rollback restores from. Drop public._906_* deliberately if you mean to run it again.';
  END IF;
END
$guard$;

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
DROP TABLE IF EXISTS public._906_revoked;
DROP TABLE IF EXISTS public._906_pin_before;
DROP TABLE IF EXISTS public._906_default_before;
DROP TABLE IF EXISTS public._906_surface_before;
DROP TABLE IF EXISTS public._906_applier;

CREATE TABLE public._906_revoked (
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
  PRIMARY KEY (schema_name, relname, grantee, privilege, column_name)
);

CREATE TABLE public._906_pin_before (
  table_name text PRIMARY KEY,
  pin        text NOT NULL,
  pinned_at  timestamptz
);

CREATE TABLE public._906_default_before (
  grantee    text PRIMARY KEY,
  privileges text[] NOT NULL
);

-- What each pinned table's access surface must read like once this file's revoke
-- is the only thing that happened. Filled before the first revoke; the re-pin
-- below refuses a pin whose live surface differs from it.
CREATE TABLE public._906_surface_before (
  table_name text PRIMARY KEY,
  surface    text[] NOT NULL
);

INSERT INTO public._906_revoked (schema_name, relname, grantee, privilege, rel_oid)
SELECT n.nspname, c.relname, g.rolname, p.privilege_type, c.oid
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) p
  JOIN pg_roles g ON g.oid = p.grantee
 WHERE n.nspname IN ('public', 'supabase_functions')
   AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
   AND pg_has_role(c.relowner, 'MEMBER')
   AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
   AND g.rolname IN ('anon', 'authenticated')
 GROUP BY 1, 2, 3, 4, 5;

-- Column-level REFERENCES grants on the same relations. aclexplode(relacl) above
-- cannot see these; attacl can.
INSERT INTO public._906_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name)
SELECT DISTINCT n.nspname, c.relname, g.rolname, p.privilege_type, c.oid, a.attname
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

CREATE TABLE public._906_applier (
  role_name text PRIMARY KEY
);

INSERT INTO public._906_applier (role_name) VALUES (current_user);

INSERT INTO public._906_pin_before (table_name, pin, pinned_at)
SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins;

INSERT INTO public._906_default_before (grantee, privileges)
SELECT g.rolname, array_agg(DISTINCT p.privilege_type ORDER BY p.privilege_type)
  FROM pg_default_acl d
  LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
  CROSS JOIN LATERAL aclexplode(d.defaclacl) p
  JOIN pg_roles g ON g.oid = p.grantee
 WHERE pg_get_userbyid(d.defaclrole) = current_user
   AND n.nspname = 'public'
   AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
   AND g.rolname IN ('anon', 'authenticated')
 GROUP BY 1;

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
  r       record;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT n.nspname AS schema, c.relname
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname IN ('public', 'supabase_functions')
       AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
       AND pg_has_role(c.relowner, 'MEMBER')
       AND EXISTS (
             SELECT 1
               FROM aclexplode(c.relacl) p
               LEFT JOIN pg_roles g ON g.oid = p.grantee
              WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
                AND g.rolname IN ('anon', 'authenticated'))
     ORDER BY 1, 2
  LOOP
    EXECUTE format('REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated',
                   r.schema, r.relname);
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '906: revoked REFERENCES/TRIGGER on % relations', v_count;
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
  SELECT count(*) INTO v_before
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');

  EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public '
                 'REVOKE REFERENCES, TRIGGER ON TABLES FROM anon, authenticated', current_user);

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
  v_left   text;
  v_res    text[];
  v_want   text[];
  v_def    int;
  v_moved  text[];
  v_should text[];
  v_extra  text[];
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
   WHERE e.extname = 'pgtap' AND n.nspname = 'public';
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
END
$post$;
