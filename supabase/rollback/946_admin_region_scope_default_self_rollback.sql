-- 946 rollback: put admin_region_assignments.scope back to defaulting to
-- 'descendants', and nothing else.
--
-- 946 changed one thing, a column default, so the rollback changes one thing
-- back. Stored rows are untouched either way: SET DEFAULT never rewrites data,
-- so no assignment changes scope by this file or its revert.
--
-- Re-runnable. A second run finds 'descendants' already in place and re-sets it.
-- If the default is neither 'self' nor 'descendants', something else has edited
-- the column and this file refuses instead of guessing.
--
-- No BEGIN/COMMIT and no psql meta-commands: the runner owns the transaction
-- (tool/check_rollback_file.py).

DO $gate$
DECLARE
  v_default text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_default
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public.admin_region_assignments'::regclass
     AND a.attname = 'scope';
  IF v_default IS DISTINCT FROM '''self''::text'
     AND v_default IS DISTINCT FROM '''descendants''::text' THEN
    RAISE EXCEPTION '946 rollback: scope default is %, which is neither the 946 default nor the one it replaced', coalesce(v_default, 'MISSING');
  END IF;
END
$gate$;

ALTER TABLE public.admin_region_assignments ALTER COLUMN scope SET DEFAULT 'descendants';

DO $verify$
DECLARE
  v_default text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_default
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public.admin_region_assignments'::regclass
     AND a.attname = 'scope';
  IF v_default IS DISTINCT FROM '''descendants''::text' THEN
    RAISE EXCEPTION '946 rollback: scope default is % after the revert, expected ''descendants''', coalesce(v_default, 'MISSING');
  END IF;
END
$verify$;
