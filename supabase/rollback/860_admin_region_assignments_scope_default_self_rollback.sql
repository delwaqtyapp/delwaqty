-- 860_admin_region_assignments_scope_default_self_rollback.sql
--
-- Restores the old default, 'descendants'. That default turns an assignment that
-- names a parentless region and no scope into a country admin; see 860.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_default text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_default
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public.admin_region_assignments'::regclass AND a.attname = 'scope';
  IF v_default IS DISTINCT FROM '''self''::text' THEN
    RAISE EXCEPTION '860 rollback aborted: scope default is not the 860 state: %', v_default;
  END IF;
END $guard$;

ALTER TABLE public.admin_region_assignments ALTER COLUMN scope SET DEFAULT 'descendants';
