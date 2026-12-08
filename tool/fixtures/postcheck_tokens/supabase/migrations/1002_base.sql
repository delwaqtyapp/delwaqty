CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 1; -- ALPHA
$fn$;

CREATE OR REPLACE FUNCTION public.k_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 1; -- ALPHA
$fn$;

CREATE OR REPLACE FUNCTION public.f_subquery_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 1; -- BETA
$fn$;
