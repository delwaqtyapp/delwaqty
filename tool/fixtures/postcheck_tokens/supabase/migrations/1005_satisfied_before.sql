-- This file does its own work on f_demo (EPSILON is new, so that assertion can
-- fail) and then guards k_demo, a body it never emits or patches. The k_demo
-- assertion is already true before this file runs, so it cannot see whether
-- this file did anything. That is the 925 shape.
CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 4; -- ALPHA and EPSILON (new)
$fn$;
DO $do$
BEGIN
  IF position('EPSILON' IN pg_get_functiondef('public.f_demo()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: EPSILON missing';        -- can fail: EPSILON is new
  END IF;
  IF position('ALPHA' IN pg_get_functiondef('public.k_demo()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: k_demo lost ALPHA';      -- cannot fail: true before, untouched here
  END IF;
END $do$;
