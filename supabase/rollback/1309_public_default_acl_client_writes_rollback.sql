-- Rollback of 1309: both guard functions are dropped.
--
-- This file restores no body, because 1309 defines no object that existed before it: the two
-- functions are its own, and the defaults it reports on are not its to change. Dropping them
-- puts the database back to having no guard, which is the state 1309 found.
--
-- It refuses when a client role still holds EXECUTE on either function, because that would
-- mean something granted it after 1309 ran, and a rollback that silently dropped a grant
-- somebody made on purpose would hide the next one.

DO $guard$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(f, ', ') INTO v_bad
    FROM unnest(ARRAY['public._1309_unexpected_default_writes()',
                      'public._1309_assert_no_unexpected_default_writes()']) f
   WHERE to_regprocedure(f) IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) r
        WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r)
          AND has_function_privilege(r, f, 'EXECUTE'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1309_REFUSED: a client role holds EXECUTE on % - something granted it after 1309 ran, and dropping the function would hide that', v_bad;
  END IF;
END
$guard$;

DROP FUNCTION IF EXISTS public._1309_assert_no_unexpected_default_writes();
DROP FUNCTION IF EXISTS public._1309_unexpected_default_writes();

DO $post$
BEGIN
  IF to_regprocedure('public._1309_unexpected_default_writes()') IS NOT NULL
     OR to_regprocedure('public._1309_assert_no_unexpected_default_writes()') IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1309_FAILED: a guard function is still installed after the drop';
  END IF;
END
$post$;

DO $notice$
BEGIN
  RAISE NOTICE '1309 rolled back: both guard functions dropped. Public''s default privileges are unchanged by 1309 and by this rollback - they are still the ones the 2026-12-09 census recorded, including the write grants to anon on new tables created by supabase_admin. Dropping the guard means nothing reports them again.';
END
$notice$;
