-- Asserts about a body nothing in this tree ever emitted, so the check cannot
-- answer. It must report OUT OF REACH and exit 2, never pass.
DO $do$
BEGIN
  IF position('DELTA' IN pg_get_functiondef('public.h_missing()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: DELTA missing';
  END IF;
END $do$;
