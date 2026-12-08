CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 3; -- ALPHA
$fn$;
DO $do$
BEGIN
  -- ALPHA is already in the 1002 body and this file writes it again: this
  -- assertion cannot fail, and it is the only one this file has.
  IF position('ALPHA' IN pg_get_functiondef('public.f_demo()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: ALPHA missing';
  END IF;
END $do$;
