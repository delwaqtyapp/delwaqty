-- Two assertions: one about the body this file writes, one about a function no
-- migration in this tree ever emits. Nothing here can fail, and one of them
-- cannot be answered either. "Not one of them can fail" would be a claim about an
-- assertion the check never read, so the honest answer is unresolved.
CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 6; -- ALPHA
$fn$;
DO $do$
BEGIN
  IF position('ALPHA' IN pg_get_functiondef('public.f_demo()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: f_demo lost ALPHA';
  END IF;
  IF position('OMEGA' IN pg_get_functiondef('public.h_missing()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: OMEGA missing';
  END IF;
END $do$;
