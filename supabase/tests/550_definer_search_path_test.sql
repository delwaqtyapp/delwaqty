-- pgTAP: every SECURITY DEFINER function in public (extension-owned excluded) has a
-- search_path that ends in pg_temp. Added with migration 550.
BEGIN;
SELECT plan(1);
SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prosecdef
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
      AND NOT EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%pg_temp')),
  0,
  'every SECURITY DEFINER function in public has search_path ending in pg_temp'
);
SELECT * FROM finish();
ROLLBACK;
