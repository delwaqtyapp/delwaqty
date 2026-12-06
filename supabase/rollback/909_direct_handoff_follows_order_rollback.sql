-- 909 rollback: a reassigned direct order's handoff stops following the order.
--
-- Restore only: 909 creates no object, so there is nothing to drop. It cuts the
-- span it marked in the orders trigger rather than carrying a copy of it, so
-- there is nothing here to drift against the migration. One DO block, no
-- BEGIN/COMMIT: the runner applies this with --single-transaction and a COMMIT
-- here would end its transaction early.
--
-- The postcheck reads the trigger back and proves two things: the 909 block is
-- gone, and the block 907 installs is still there. This file removes only its
-- own.
DO $rollback909$
DECLARE
  v_def text;
  v_from int;
  v_to int;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('909:START' in v_def) = 0 THEN
    RAISE NOTICE '909 rollback: the orders trigger does not move a direct order''s handoff';
    RETURN;
  END IF;
  -- the marker is searched with its indentation: cutting from the bare dashes
  -- would leave the line's own two spaces behind and the body would differ from
  -- the one 907 leaves by whitespace
  v_from := position(E'\n  -- 909:START' in v_def);
  v_to   := position('  -- 909:END' in v_def);
  IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
    RAISE EXCEPTION '909 rollback: the marked span is not in the orders trigger (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
  END IF;
  v_def := substr(v_def, 1, v_from - 1) || substr(v_def, v_to + length('  -- 909:END'));
  EXECUTE v_def;

  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('909:START' in v_def) > 0 THEN
    RAISE EXCEPTION '909 rollback postcheck: the block is still in the orders trigger';
  END IF;
  IF position('907:END' in v_def) = 0 THEN
    RAISE EXCEPTION '909 rollback postcheck: the 907 block is gone too, and this file only removes its own';
  END IF;
END $rollback909$;
