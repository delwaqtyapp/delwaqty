-- Rollback for 909. 909 creates nothing: it splices one block into the body of
-- public._trg_order_driver_insurance_reserve(), the orders trigger 907 rewrites,
-- and asserts the block's presence in its postcheck. So this removes the block
-- and proves the body is byte for byte the one 907 left.
--
-- The reverse is exact, not approximate. 909 replaced the marker line
-- `  -- 907:END` with that same line followed by its block, so removing the
-- block and the newline in front of it restores the 907 text character for
-- character. The postcheck asserts the md5 of the 907 body, so "restored" is a
-- measurement: 3cffff2c82eb222d6c2137342b533e6f, measured by applying 907 to a
-- database carrying 749 and 894 and reading the catalogue back, then applying 909
-- to that same database and reversing it here.
--
-- Read this before running it. Rolling 909 back re-opens the case it closes: a
-- direct order carries a handoff and no goods obligation, so on a reassign 907's
-- block has nothing to key, the handoff keeps the captain who was reassigned
-- away, and the captain now holding the order gets NOT_FOUND from confirm_handoff
-- on his own handover. The handover is stranded.
--
-- It refuses rather than half-applying. The installed body must carry the 909
-- block exactly once (md5 7f89c19ad8526eaa96af5d7807fdc6a3 with it in place,
-- 10676 bytes). If the block is absent this database is not carrying 909; if
-- either marker appears more than once the file cannot tell which block is 909's.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner.
--
-- Postcheck at the end: the body reads back at the pinned 907 md5, the 909 marker
-- is gone, the 907 marker is still there once, and the re-key still exempts a
-- handover that already happened.

DO $r909_guard$
DECLARE
  v_def text;
  v_md5 text;
  v_n   integer;
BEGIN
  IF to_regprocedure('public._trg_order_driver_insurance_reserve()') IS NULL THEN
    RAISE EXCEPTION '909 rollback refused: the orders trigger function does not exist. Nothing was rewritten.';
  END IF;
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  v_md5 := md5(v_def);
  IF position('909:START' in v_def) = 0 THEN
    RAISE EXCEPTION '909 rollback refused: the orders trigger carries no 909 block, so this database is not carrying 909. Nothing was rewritten.';
  END IF;
  IF v_md5 <> '7f89c19ad8526eaa96af5d7807fdc6a3' THEN
    RAISE EXCEPTION '909 rollback refused: the orders trigger is not 909''s body (md5 %, % bytes). Nothing was rewritten.', v_md5, length(v_def);
  END IF;
  v_n := (length(v_def) - length(replace(v_def, '  -- 909:START', ''))) / length('  -- 909:START');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '909 rollback refused: the 909 start marker appears % times, expected once. Nothing was rewritten.', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, '  -- 909:END', ''))) / length('  -- 909:END');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '909 rollback refused: the 909 end marker appears % times, expected once. Nothing was rewritten.', v_n;
  END IF;
  IF position('  -- 907:END' in v_def) = 0 THEN
    RAISE EXCEPTION '909 rollback refused: the 907 marker the block was spliced onto is not in the body. Nothing was rewritten.';
  END IF;
END $r909_guard$;

DO $r909_restore$
DECLARE
  v_def text;
  v_new text;
  v_i   integer;
  v_j   integer;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  v_i := position('  -- 909:START' in v_def);
  v_j := position('  -- 909:END' in v_def);
  -- Remove the block and the newline that 909 put in front of it, leaving the
  -- 907 marker line exactly as 907 wrote it.
  v_new := left(v_def, v_i - 2) || substr(v_def, v_j + length('  -- 909:END'));
  EXECUTE v_new;
END $r909_restore$;

DO $r909_post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF md5(v_def) <> '3cffff2c82eb222d6c2137342b533e6f' THEN
    RAISE EXCEPTION '909 rollback postcheck: the orders trigger reads back at md5 % (% bytes), not the pinned 907 body', md5(v_def), length(v_def);
  END IF;
  IF position('909:START' in v_def) > 0 THEN
    RAISE EXCEPTION '909 rollback postcheck: the 909 block survived the removal';
  END IF;
  IF position('direct_handoffs' in v_def) > 0 AND position('both_confirmed' in v_def) > 0 THEN
    RAISE NOTICE '909 rollback: the 907 body still mentions direct_handoffs and both_confirmed; that is 907''s own text, left alone';
  END IF;
END $r909_post$;
