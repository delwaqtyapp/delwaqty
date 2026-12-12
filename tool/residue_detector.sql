-- 1284 residue detector, and the two properties that must never hold.
--
-- Read-only. Run as the applier (not superuser), on a schedule, against production.
-- Any row returned is an alarm. No rows is the clean state.
--
-- This file is the alarm path only. Non-empty output is an alarm. The per-schema census is a
-- separate statement in residue_census.sql, so that a scheduled run can log the census without
-- the census itself tripping the alarm.
--
-- Two questions:
--   1. the invariant:   nothing outside the five measured residue relations grants
--                       REFERENCES/TRIGGER to anon, authenticated or PUBLIC, and the
--                       supabase_admin default-ACL set is exactly the measured set
--   2. must-never-hold: a client role that can create an object, and a client-reachable
--                       table without row level security
--
-- Why 1 and 2 exist: the migration revokes REFERENCES/TRIGGER on the relations it can reach,
-- cannot touch five extension relations owned by supabase_admin, and cannot change
-- supabase_admin's default ACLs (ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin fails with
-- 42501 for the applier). A table created later by supabase_admin inherits those grants
-- silently and the migration's own postcheck never runs again, so this is the only thing that
-- sees it.
--
-- Why 3 exists: the two privileges are only reachable by a role that can create an object, so
-- "no client role can create" is the property that keeps the residue inert, and a table with
-- client grants and RLS off is the shape that makes every other control here decorative.
--
-- PUBLIC is handled explicitly everywhere. aclexplode reports grantee = 0 for PUBLIC, there is
-- no role with oid 0, and an inner join to pg_roles therefore drops exactly the grants that
-- reach the widest audience. On production that join hides four real grants: REFERENCES and
-- TRIGGER, both to PUBLIC, on the two net relations.
--
-- Wrapper for a scheduled job:
--   out=$(psql -X -q -A -t -v ON_ERROR_STOP=1 -f residue_detector.sql)
--   [ -n "$out" ] && alarm "$out"
--
-- Expected values are the set measured read-only on production on 2026-12-09. A change to
-- either set is an alarm in both directions: a relation leaving the residue list, or a schema
-- leaving the default-ACL set, is a change a person has to read rather than a silent pass.

WITH
-- relations the migration cannot reach, by name
residue(schema_name, relname) AS (
  VALUES ('net',    '_http_response'),
         ('net',    'http_request_queue'),
         ('public', 'geography_columns'),
         ('public', 'geometry_columns'),
         ('public', 'spatial_ref_sys')
),
-- schemas in which supabase_admin holds any default ACL
dacl_schema_set(schema_name) AS (
  VALUES ('cron'), ('extensions'), ('graphql'), ('graphql_public'), ('public'), ('realtime')
),
-- expected REFERENCES/TRIGGER rows for anon and authenticated, per schema
dacl_expected(schema_name, rows_expected) AS (
  VALUES ('public', 4), ('graphql', 4), ('graphql_public', 4),
         ('realtime', 0), ('cron', 0), ('extensions', 0)
),
client_role(rolname) AS (VALUES ('anon'), ('authenticated')),
-- table-level grants of the two privileges to a client role or to PUBLIC
tbl AS (
  SELECT n.nspname AS schema_name,
         c.relname,
         c.oid     AS rel_oid,
         pg_get_userbyid(c.relowner) AS relowner,
         CASE WHEN p.grantee = 0 THEN 'PUBLIC'
              ELSE coalesce(g.rolname, 'role-oid-' || p.grantee::text) END AS grantee,
         p.privilege_type AS privilege,
         NULL::text       AS column_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
),
-- column-level REFERENCES, which the table sweep cannot see
col AS (
  SELECT n.nspname AS schema_name,
         c.relname,
         c.oid     AS rel_oid,
         pg_get_userbyid(c.relowner) AS relowner,
         CASE WHEN p.grantee = 0 THEN 'PUBLIC'
              ELSE coalesce(g.rolname, 'role-oid-' || p.grantee::text) END AS grantee,
         p.privilege_type AS privilege,
         a.attname        AS column_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE p.privilege_type = 'REFERENCES'
     AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
),
live AS (
  SELECT schema_name, relname, rel_oid, relowner, grantee, privilege, column_name FROM tbl
  UNION ALL
  SELECT schema_name, relname, rel_oid, relowner, grantee, privilege, column_name FROM col
),
-- the revocable population: relations whose owner 1284's revoke reaches. On production that is
-- the postgres-owned set (112 relations, 235 grant rows measured 2026-12-09); on a fresh install
-- the applier owns them and 906 has already revoked, so this is empty there. Reported as a count
-- and not as an alarm: these are the grants 1284 exists to take away, and a job that pages 223
-- rows every hour is a job people stop reading.
pending AS (
  SELECT l.schema_name, l.relname, l.grantee, l.privilege, l.column_name
    FROM live l
    LEFT JOIN residue r ON r.schema_name = l.schema_name AND r.relname = l.relname
   WHERE r.relname IS NULL
     AND l.relowner IN ('postgres', current_user)
),
-- every schema in which supabase_admin holds a default ACL of any kind
dacl_any AS (
  SELECT DISTINCT n.nspname AS schema_name
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND n.nspname NOT IN ('pg_catalog', 'information_schema')
),
-- supabase_admin's REFERENCES/TRIGGER rows for a client role or PUBLIC, per schema
dacl AS (
  SELECT n.nspname AS schema_name, count(*) AS rows_found
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema')
   GROUP BY 1
),
dacl_census AS (
  SELECT e.schema_name, e.rows_expected, coalesce(d.rows_found, 0) AS rows_found
    FROM dacl_expected e
    LEFT JOIN dacl d USING (schema_name)
),
-- the applier's own default ACL in public, which the migration does change
applier_dacl AS (
  SELECT count(*) AS rows_found
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
),
-- must never hold: a client role that can create an object
client_create AS (
  SELECT n.nspname AS schema_name, r.rolname AS grantee
    FROM pg_namespace n
    CROSS JOIN client_role r
   WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
     AND has_schema_privilege(r.rolname, n.oid, 'CREATE')
),
-- must never hold: a table a client role can read or write with RLS off
-- (tables and partitioned tables only; a view's grants are governed by its own definition)
rls_off AS (
  SELECT n.nspname AS schema_name,
         c.relname,
         string_agg(DISTINCT coalesce(g.rolname, 'PUBLIC') || ':' || p.privilege_type,
                    ', ' ORDER BY coalesce(g.rolname, 'PUBLIC') || ':' || p.privilege_type) AS client_grants
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE c.relkind IN ('r', 'p')
     AND NOT c.relrowsecurity
     AND p.privilege_type IN ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
     AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema')
   GROUP BY 1, 2
)
-- 1. the invariant. Two kinds, because they mean opposite things: a grant on a relation 1284 can
-- revoke is expected until it lands, and a grant on a relation nobody can revoke is the alarm.
SELECT 'unexpected_grant', l.schema_name, l.relname, l.grantee, l.privilege, l.column_name,
       'owned by ' || l.relowner || ', outside the five measured residue relations and not revocable by 1284'
  FROM live l
  LEFT JOIN residue r ON r.schema_name = l.schema_name AND r.relname = l.relname
 WHERE r.relname IS NULL
   AND l.relowner NOT IN ('postgres', current_user)

UNION ALL
SELECT 'pending_revoke', NULL, NULL, NULL, NULL, NULL,
       count(DISTINCT schema_name || '.' || relname)::text || ' relation(s), ' || count(*)::text
       || ' grant row(s) on relations 1284 revokes; expected to fall to zero when it lands'
  FROM pending
 HAVING count(*) > 0

UNION ALL
SELECT 'residue_lost', r.schema_name, r.relname, NULL, NULL, NULL,
       'named residue relation no longer carries the grant; a shrinking residue needs a read'
  FROM residue r
 WHERE NOT EXISTS (SELECT 1 FROM live l
                    WHERE l.schema_name = r.schema_name AND l.relname = r.relname)

UNION ALL
SELECT 'default_acl_changed', c.schema_name, NULL, 'anon, authenticated', 'REFERENCES, TRIGGER', NULL,
       'expected ' || c.rows_expected || ' rows, found ' || c.rows_found
  FROM dacl_census c
 WHERE c.rows_found <> c.rows_expected

UNION ALL
SELECT 'default_acl_schema_entered', x.schema_name, NULL, NULL, NULL, NULL,
       'supabase_admin holds a default ACL here and it is not in the measured set'
  FROM (SELECT schema_name FROM dacl_any
        EXCEPT SELECT schema_name FROM dacl_schema_set) x

UNION ALL
SELECT 'default_acl_schema_left', y.schema_name, NULL, NULL, NULL, NULL,
       'measured set names this schema and supabase_admin no longer holds a default ACL in it'
  FROM (SELECT schema_name FROM dacl_schema_set
        EXCEPT SELECT schema_name FROM dacl_any) y

UNION ALL
SELECT 'applier_default_acl_not_clean', 'public', NULL, 'anon, authenticated', 'REFERENCES, TRIGGER', NULL,
       'the applier still hands the two privileges to a client role on new tables'
  FROM applier_dacl
 WHERE rows_found > 0

UNION ALL
-- 3. the two properties that must never hold
SELECT 'client_can_create', c.schema_name, NULL, c.grantee, 'CREATE', NULL,
       'this role can create an object, which is what makes REFERENCES and TRIGGER reachable'
  FROM client_create c

UNION ALL
-- the same property from the catalog alone, so it is visible even if has_schema_privilege
-- cannot be evaluated for another role
SELECT 'explicit_schema_create_grant', n.nspname, NULL,
       CASE WHEN p.grantee = 0 THEN 'PUBLIC' ELSE coalesce(g.rolname, 'role-oid-' || p.grantee::text) END,
       'CREATE', NULL,
       'CREATE is granted on this schema by its ACL, not inherited'
  FROM pg_namespace n
  CROSS JOIN LATERAL aclexplode(n.nspacl) p
  LEFT JOIN pg_roles g ON g.oid = p.grantee
 WHERE p.privilege_type = 'CREATE'
   AND (p.grantee = 0 OR g.rolname IN ('anon', 'authenticated'))
   AND n.nspname NOT IN ('pg_catalog', 'information_schema')

UNION ALL
SELECT 'client_reachable_without_rls', t.schema_name, t.relname, NULL, NULL, NULL,
       'RLS is off and a client role holds ' || t.client_grants
  FROM rls_off t

ORDER BY 1, 2, 3, 4, 5, 6;
