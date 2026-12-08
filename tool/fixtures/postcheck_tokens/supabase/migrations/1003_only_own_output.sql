CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 2; -- ALPHA (carried forward) and BETA (new)
$fn$;
DO $do$
BEGIN
  -- BETA is new, so this one can fail: it detects the change.
  IF position('BETA' IN pg_get_functiondef('public.f_demo()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: BETA missing';
  END IF;
END $do$;
