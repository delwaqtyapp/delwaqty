-- The same ASSERT form, on a token no earlier body carries: it requires ZETA to
-- be present, and ZETA arrives with this file. Inverting ASSERT the other way
-- would refuse a postcheck that is doing its job, so this file has to stay clean.
CREATE OR REPLACE FUNCTION public.f_demo() RETURNS int LANGUAGE sql AS $fn$
  SELECT 5; -- ALPHA and ZETA (new)
$fn$;
DO $do$
BEGIN
  ASSERT position('ZETA' IN pg_get_functiondef('public.f_demo()'::regprocedure)) > 0,
    'postcheck: ZETA missing';
END $do$;
