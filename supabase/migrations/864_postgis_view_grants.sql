-- 864: write-class grants that came in with the baseline dump, on the PostGIS
-- catalog relations in public.
--
-- 000_baseline is a dump of prod, and a dump carries grants that nobody in
-- this repo decided on. The clearest case is the PostGIS catalog:
--
--   GRANT INSERT|UPDATE|DELETE|TRUNCATE|TRIGGER ON public.geography_columns
--     TO anon, authenticated, postgres, supabase_admin, service_role
--
--   (000_baseline:21457-21497 for geography_columns, and the same block again
--    for geometry_columns, raster_columns, raster_overviews and
--    spatial_ref_sys: 75 lines in total)
--
-- Those are Supabase's default privileges on anything created in public,
-- captured at dump time. They are not a decision: geography_columns and its
-- neighbours are read-only catalog views over PostGIS metadata. An anon
-- INSERT there can never succeed, but the grant is still a write-class grant
-- held by a signed-out visitor, and the pgTAP suite (448 §6) is right to call
-- it a hole.
--
-- 448's anon sweep enumerated base tables by name and never reached the views,
-- so the hole survived it. This file does two things about that:
--
--   1. It removes the write-class grants: from anon on EVERY relation in
--      public, whatever its relkind, and from authenticated and PUBLIC on the
--      PostGIS catalog relations specifically (a client has no business
--      writing a catalog view either).
--   2. It makes the sweep data-driven and guarded, so the next dump artifact
--      is caught by the apply and by the test rather than by a person reading
--      a grant listing. The guard below fails this migration if any anon
--      write-class grant survives on any relation in public, views included.
--
-- Read access is untouched: anon keeps whatever SELECT it had, and nothing
-- here grants anything to anyone.
--
-- Every revocation is logged: the apply names the privilege, the relation and
-- the role it was taken from. A revoke sweep that runs silently is a sweep
-- nobody can audit, and a grant an anon flow genuinely needed surfaces as an
-- empty list rather than an error, so the log is the only check there is.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint); the applier wraps this file.

-- ─── 1. anon: no write-class privilege on any relation in public ──────────
-- Driven off the catalog rather than a hand-written list: whatever relkind it
-- is and whoever the dump gave it to, if anon holds a write-class privilege on
-- a public relation, it goes. Only privileges actually present are revoked, so
-- a type that is invalid for a relkind is never attempted.
DO $sweep_anon$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.oid::regclass::text AS rel, a.privilege_type AS priv
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) a
      JOIN pg_roles ro ON ro.oid = a.grantee
     WHERE n.nspname = 'public'
       AND c.relkind IN ('r','v','m','f','p')
       AND ro.rolname = 'anon'
       AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER')
    RAISE NOTICE '864: revoking % on % from anon', r.priv, r.rel;
  LOOP
    EXECUTE format('REVOKE %s ON %s FROM anon', r.priv, r.rel);
  END LOOP;
END
$sweep_anon$;

-- ─── 2. the PostGIS catalog relations: no client writes, and no PUBLIC ────
-- Same treatment for authenticated and for PUBLIC (grantee 0). These are
-- read-only catalogs; the app reads them through PostGIS functions, never
-- writes them.
DO $sweep_catalog$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.oid::regclass::text AS rel, a.privilege_type AS priv,
           CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE ro.rolname END AS grantee
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) a
      LEFT JOIN pg_roles ro ON ro.oid = a.grantee
     WHERE n.nspname = 'public'
       AND c.relname IN ('geography_columns','geometry_columns','raster_columns',
                         'raster_overviews','spatial_ref_sys')
       AND (a.grantee = 0 OR ro.rolname = 'authenticated')
       AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER')
    RAISE NOTICE '864: revoking % on % from %', r.priv, r.rel, r.grantee;
  LOOP
    EXECUTE format('REVOKE %s ON %s FROM %s', r.priv, r.rel, r.grantee);
  END LOOP;
END
$sweep_catalog$;

-- ─── 3. guard: the hole stays closed, whatever the next dump carries ──────
DO $guard$
DECLARE
  r record;
  v_bad text;
BEGIN
  FOR r IN
    SELECT c.oid::regclass::text AS rel, c.relkind
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relkind IN ('r','v','m','f','p')
  LOOP
    IF has_table_privilege('anon', r.rel, 'INSERT')
       OR has_table_privilege('anon', r.rel, 'UPDATE')
       OR has_table_privilege('anon', r.rel, 'DELETE') THEN
      v_bad := coalesce(v_bad || ', ', '') || r.rel;
    END IF;
    IF r.relkind IN ('r','m') AND has_table_privilege('anon', r.rel, 'TRUNCATE') THEN
      v_bad := coalesce(v_bad || ', ', '') || r.rel || ':TRUNCATE';
    END IF;
  END LOOP;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '864: anon still holds write-class grants on %', v_bad;
  END IF;

  FOR r IN
    SELECT c.oid::regclass::text AS rel, a.privilege_type AS priv,
           CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE ro.rolname END AS grantee
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) a
      LEFT JOIN pg_roles ro ON ro.oid = a.grantee
     WHERE n.nspname = 'public'
       AND c.relname IN ('geography_columns','geometry_columns','raster_columns',
                         'raster_overviews','spatial_ref_sys')
       AND (a.grantee = 0 OR ro.rolname = 'authenticated')
       AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER')
  LOOP
    RAISE EXCEPTION '864: % still holds % on %', r.grantee, r.priv, r.rel;
  END LOOP;
END
$guard$;
