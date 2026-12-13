-- Run after 1029. No fixtures: this asserts the shape of the function body, because the behaviour
-- it changes needs a payout run to observe and the payout run needs a caller the function can
-- authenticate (auth.uid() is NULL for a system caller and platform_settlements.admin_id is NOT
-- NULL, which is a separate open item). What this test pins is that the grouping and the settlement
-- scoping are in the body, and that the baseline body is not.
--
-- The body is compared with whitespace normalised, so reformatting the function does not fail this
-- test while a change to the grouping does.
BEGIN;
DO $$
DECLARE
  v_src text;
  v_flat text;
  v_def boolean;
  v_cfg text[];
BEGIN
  SELECT prosrc, prosecdef, proconfig INTO v_src, v_def, v_cfg
    FROM pg_proc WHERE oid = 'public.finalize_driver_earnings(timestamp with time zone)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1029 test: finalize_driver_earnings is missing';
  END IF;
  v_flat := regexp_replace(v_src, '\s+', ' ', 'g');

  IF v_flat NOT LIKE '%GROUP BY pc.member_id, d.id, d.user_id, pc.currency%' THEN
    RAISE EXCEPTION '1029 test: the payout is not grouped by currency, so a member with two currencies gets one payout in one of them';
  END IF;
  IF v_flat LIKE '%min(pc.currency)%' THEN
    RAISE EXCEPTION '1029 test: the payout currency is still min(pc.currency), which picks one currency for rows in several';
  END IF;
  IF v_flat NOT LIKE '%pc.currency AS currency%' THEN
    RAISE EXCEPTION '1029 test: the payout currency is not taken from the row group it belongs to';
  END IF;
  IF v_flat NOT LIKE '%AND currency = v_rec.currency%' THEN
    RAISE EXCEPTION '1029 test: the rows marked settled are not scoped to the settlement''s currency, so one currency''s payout would swallow the others';
  END IF;
  IF NOT v_def THEN
    RAISE EXCEPTION '1029 test: the function is no longer SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT ('search_path=public, pg_temp' = ANY (v_cfg)) THEN
    RAISE EXCEPTION '1029 test: the search_path pin is gone';
  END IF;
  IF has_function_privilege('authenticated', 'public.finalize_driver_earnings(timestamp with time zone)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION '1029 test: authenticated cannot execute the function';
  END IF;
  RAISE NOTICE '1029 test: passed';
END
$$;
ROLLBACK;
