-- ASSERT passes when its condition is TRUE, the opposite of IF ... THEN RAISE.
-- This one requires ALPHA to be present in k_demo, and 1002's k_demo already has
-- it. The file never touches k_demo, so the assertion is satisfied before this
-- file runs and cannot see whether it did anything: that is the refusal. Read
-- with IF polarity it looks like it detects a change, which is the false clean
-- this guard exists to catch.
DO $do$
BEGIN
  ASSERT position('ALPHA' IN pg_get_functiondef('public.k_demo()'::regprocedure)) > 0,
    'postcheck: k_demo lost ALPHA';
END $do$;
