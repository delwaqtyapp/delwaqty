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
-- it. The recorded rows are what the rollback restores, exactly.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── precheck: nothing has drifted, so any pin that moves below is ours ────
DO $pre$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(table_name, ', ' ORDER BY table_name) INTO v_drift
    FROM public.cashier_policy_pin_drift();
  ASSERT v_drift IS NULL,
    '906: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
END
$pre$;

-- ─── 0. record exactly what this migration is about to change ──────────────
-- Three small tables, readable by nobody but the applier. They are what makes
-- the rollback an exact restore instead of a re-grant of everything that looks
-- plausible, and what lets the re-pin below prove that every pin it writes is
-- one its own revoke moved.
DROP TABLE IF EXISTS public._906_revoked;
DROP TABLE IF EXISTS public._906_pin_before;
DROP TABLE IF EXISTS public._906_default_before;

CREATE TABLE public._906_revoked (
  schema_name text NOT NULL,
  relname     text NOT NULL,
  grantee     text NOT NULL,
  PRIMARY KEY (schema_name, relname, grantee)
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

INSERT INTO public._906_revoked (schema_name, relname, grantee)
SELECT n.nspname, c.relname, g.rolname
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) p
  JOIN pg_roles g ON g.oid = p.grantee
 WHERE n.nspname IN ('public', 'supabase_functions')
   AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
   AND pg_has_role(c.relowner, 'MEMBER')
   AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
   AND g.rolname IN ('anon', 'authenticated')
 GROUP BY 1, 2, 3;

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

REVOKE ALL ON public._906_revoked FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_pin_before FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public._906_default_before FROM PUBLIC, anon, authenticated, service_role;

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
DO $pin$
DECLARE
  r       record;
  v_live  text;
  v_moved text[] := '{}';
  v_other text[] := '{}';
BEGIN
  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      IF NOT EXISTS (SELECT 1 FROM public._906_revoked
                      WHERE schema_name = 'public' AND relname = r.table_name) THEN
        v_other := v_other || r.table_name;
      ELSE
        UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '906: re-pinned % from % to %', r.table_name, r.pin, v_live;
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
