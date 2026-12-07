-- Rollback for 1057: drop the shop's receipts read.
--
-- It creates one function and nothing else - no table, no column, no grant on a table,
-- no job, no trigger - so dropping it cannot lose a row. The tables it reads are
-- untouched, and the open-obligations list it sits beside (854) is not this file's to
-- remove.
--
-- WHO IS STILL CALLING IT. The consumer is the wallet screen in the Flutter app, which
-- reaches the function through the RPC name, so nothing in the database names it and the
-- caller scan below normally finds nothing. That scan cannot see a deployed client: a
-- build that still calls it fails closed on the screen's unavailable line rather than
-- showing a zero, but retire or revert that build if you are rolling this back for good.
--
-- THE PIN. A rollback that drops by name would also drop a body a LATER migration had
-- put there and report success while doing it. The guard holds the body 1057 installs
-- (md5 a935de9f2e475f4c73ce98316459c96c, length 10235) and refuses anything else. If you
-- edit the migration's function body, update this pin in the same commit - a pin that
-- names a body nobody installs refuses on every database.
--
-- ONE BLOCK, deliberately. The guard and the drop are inside the same DO, so a refusal
-- stops the drop even when psql is not running with ON_ERROR_STOP: a guard in a separate
-- statement would print its abort and then the next statement would drop the function
-- anyway.
--
-- Idempotent: a database without the function gets a NOTICE and nothing else.
-- No top-level BEGIN/COMMIT.

DO $rb_1057$
DECLARE
  v_src text;
  v_count int;
  v_callers text;
BEGIN
  IF to_regprocedure('public.merchant_receipts(uuid,date,date)') IS NULL THEN
    RAISE NOTICE '1057 rollback: public.merchant_receipts is absent here, nothing to drop';
    RETURN;
  END IF;

  SELECT prosrc INTO v_src
    FROM pg_proc
   WHERE oid = to_regprocedure('public.merchant_receipts(uuid,date,date)');

  IF md5(v_src) <> 'a935de9f2e475f4c73ce98316459c96c' OR length(v_src) <> 10235 THEN
    RAISE EXCEPTION E'rollback 1057 abort: public.merchant_receipts is not the body 1057 installs.\nFound md5 %, length %.\nA later migration has replaced it; rolling this back would drop that work. Revert the later migration first.',
      md5(v_src), length(v_src);
  END IF;

  -- House rule: before dropping a function, look for anything whose body still names it.
  -- DROP FUNCTION succeeds silently when a caller remains, because pg_proc.prosrc
  -- records no dependency.
  SELECT count(*),
         string_agg(format('%I.%I(%s)', n.nspname, p.proname,
                           pg_get_function_identity_arguments(p.oid)), E'\n  ')
    INTO v_count, v_callers
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE p.prosrc ILIKE '%merchant_receipts%'
     AND NOT (n.nspname = 'public' AND p.proname = 'merchant_receipts');
  IF v_count > 0 THEN
    RAISE EXCEPTION E'rollback 1057 abort: % function(s) still reference merchant_receipts; not dropping.\nCallers found:\n  %\nRevert those callers first, then re-run this rollback.',
      v_count, v_callers;
  END IF;

  DROP FUNCTION public.merchant_receipts(uuid, date, date);
END
$rb_1057$;
