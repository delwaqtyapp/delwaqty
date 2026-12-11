-- Rollback for 1294_table_default_acl_guard.sql.
--
-- Removes the detectors and the guard. Nothing else was created and no grant was changed, so nothing
-- else is restored.
--
-- IT REFUSES while anything still calls them. A function body or a view that names
-- assert_table_default_clean, client_granting_table_defaults or client_granting_default_privileges
-- would otherwise be left pointing at a routine that no longer exists, and the failure would arrive
-- later, at the caller's first run, far from this file. The scan reads pg_proc.prosrc and
-- pg_views.definition in every schema outside pg_catalog and information_schema, skips the three
-- routines themselves, and names each survivor. A DO block calling them is not stored anywhere and
-- cannot be seen; migrations that call the guard inline are rolled back by their own rollback files,
-- so the order of rollbacks (1348's first, then this one) is the operator's, and this scan is what catches a mistake in it.
--
-- DROP ... IF EXISTS on all three, so a rollback after a partial apply still leaves the database without
-- them rather than stopping halfway.

DO $scan$
DECLARE
  v_callers text;
BEGIN
  SELECT string_agg(c.what, E'\n  ' ORDER BY c.what) INTO v_callers
    FROM (
      SELECT format('function %s.%s(%s) calls %s', n.nspname, p.proname,
                    pg_catalog.pg_get_function_identity_arguments(p.oid), m.hit) AS what
        FROM pg_catalog.pg_proc p
        JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
        CROSS JOIN LATERAL (
          SELECT x AS hit FROM unnest(ARRAY['assert_table_default_clean', 'client_granting_table_defaults',
                                           'client_granting_default_privileges']) x
           WHERE p.prosrc LIKE '%' || x || '%'
           LIMIT 1) m
       WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
         AND p.prokind IN ('f', 'p')
         AND NOT (n.nspname = 'public' AND p.proname IN
                  ('assert_table_default_clean', 'client_granting_table_defaults', 'client_granting_default_privileges'))
      UNION ALL
      SELECT format('view %s.%s calls %s', v.schemaname, v.viewname, m.hit)
        FROM pg_catalog.pg_views v
        CROSS JOIN LATERAL (
          SELECT x AS hit FROM unnest(ARRAY['assert_table_default_clean', 'client_granting_table_defaults',
                                           'client_granting_default_privileges']) x
           WHERE v.definition LIKE '%' || x || '%'
           LIMIT 1) m
       WHERE v.schemaname NOT IN ('pg_catalog', 'information_schema')
    ) c;

  IF v_callers IS NOT NULL THEN
    RAISE EXCEPTION E'1294 rollback: refusing to drop the guard and the detectors while something still calls them:\n  %', v_callers
      USING ERRCODE = '2BP01',
            HINT = 'Roll back the caller first (1348 calls the detector from its rollback, so 1348''s rollback runs before this one), then run this file again. Nothing has been dropped.';
  END IF;
END
$scan$;

DROP FUNCTION IF EXISTS public.assert_table_default_clean(text, name);
DROP FUNCTION IF EXISTS public.client_granting_table_defaults();
DROP FUNCTION IF EXISTS public.client_granting_default_privileges();

DO $r$
BEGIN
  IF to_regprocedure('public.assert_table_default_clean(text, name)') IS NOT NULL
     OR to_regprocedure('public.client_granting_table_defaults()') IS NOT NULL
     OR to_regprocedure('public.client_granting_default_privileges()') IS NOT NULL THEN
    RAISE EXCEPTION '1294 rollback: a function survived the drop, so the rollback did not do its job';
  END IF;
  RAISE NOTICE '1294 rollback: the detectors and the guard are gone and nothing called them; no grant or table was changed by 1294, so none is restored';
END
$r$;
