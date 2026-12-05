-- Test for migration 864: no write-class grants for anon on any relation in
-- public (views included), and none for authenticated or PUBLIC on the PostGIS
-- catalog relations.
--
-- This is the assertion 448 §6 was making when it caught geography_columns:
-- the hole came from a baseline dump capturing Supabase's default privileges.
-- Here the sweep is catalog-driven rather than a hand-written table list, so a
-- view is covered the same way a table is, and the next dump artifact fails
-- this file instead of waiting for a person to read a grant listing.
--
-- Read-only.
BEGIN;
DO $t$
DECLARE
  v_bad text;
BEGIN
  -- 1. anon holds no write-class privilege on any relation in public.
  SELECT string_agg(DISTINCT c.relname || ':' || a.privilege_type, ',') INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) a
    JOIN pg_roles ro ON ro.oid = a.grantee
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r','v','m','f','p')
     AND ro.rolname = 'anon'
     AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER');
  ASSERT v_bad IS NULL, '864: anon still holds write-class grants: ' || v_bad;

  -- 2. authenticated and PUBLIC hold none on the PostGIS catalog relations.
  SELECT string_agg(DISTINCT c.relname || ':' || a.privilege_type ||
                    ':' || CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE ro.rolname END, ',') INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) a
    LEFT JOIN pg_roles ro ON ro.oid = a.grantee
   WHERE n.nspname = 'public'
     AND c.relname IN ('geography_columns','geometry_columns','raster_columns',
                       'raster_overviews','spatial_ref_sys')
     AND (a.grantee = 0 OR ro.rolname = 'authenticated')
     AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER');
  ASSERT v_bad IS NULL, '864: client or PUBLIC write-class grants remain on the PostGIS catalog: ' || v_bad;

  -- 3. Read access is untouched: the catalog is still readable where it was.
  ASSERT has_table_privilege('anon', 'public.geography_columns', 'SELECT'),
    '864: anon lost SELECT on geography_columns; this migration removes writes only';
END
$t$;
ROLLBACK;
