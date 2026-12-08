-- A body read through a subquery rather than through `SELECT prosrc INTO` or
-- `pg_get_functiondef`. 674 in the real tree reads it this way, and a census that
-- only recognised the INTO form counted 674 as a block that fetches nothing - so
-- the whole-tree guarantee ("no block that compares a token against a body goes
-- unexamined") was false of a file that was there the whole time. This fixture
-- holds that shape inside the population so the census cannot quietly lose it again.
CREATE OR REPLACE FUNCTION public.f_subquery_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 11; -- BETA and OMEGA (new)
$fn$;
DO $do$
DECLARE
  v_src text;
BEGIN
  v_src := (SELECT prosrc FROM pg_proc
             WHERE oid = 'public.f_subquery_demo()'::regprocedure);
  ASSERT position('OMEGA' IN v_src) > 0, 'postcheck: OMEGA missing';
END $do$;
