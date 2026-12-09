-- 1271: the insurance release survives a zero-amount hold.
--
-- This function's body is composed: 749 wrote _driver_insurance_release, 877 rewrote it and 907
-- rewrote it again. A test that only exercises the behaviour can pass against a body that a later
-- file overwrites, which is the class that has cost this repo the most this week. So this file
-- asserts the installed body by md5 as well as what the body does: the md5 is the point, because
-- the defect being guarded against is a later migration replacing the function and quietly dropping
-- the zero-amount branch. R13 normally refuses that shape - this file is listed in
-- tool/check_test_source_assertions_baseline.txt with that reason.
--
-- The repair half of 1271 is deliberately not tested here. There are no zero-amount held rows in
-- any environment we can see, and a test that manufactures them would prove the repair rather than
-- the guard. The guard is what makes the insurance switch safe to turn on.
BEGIN;

DO $$
DECLARE
  v_md5 text; v_len integer;
  d uuid; d2 uuid; o uuid; o2 uuid;
  v boolean; v_n integer; v_res numeric;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bd24be65212e3ed8b8cd7d22fe251479' OR v_len IS DISTINCT FROM 2756 THEN
    RAISE EXCEPTION '1271: the installed _driver_insurance_release body is md5 % length %, not the body 1271 installs (bd24be65212e3ed8b8cd7d22fe251479 / 2756). A later migration has replaced it, and the zero-amount guard may be gone with it.', v_md5, v_len;
  END IF;

  -- The guard: a held row worth zero releases, and writes no journal row. Before 1271 this raised
  -- 23514 from driver_insurance_ledger's CHECK (amount <> 0) and took the caller's whole
  -- transaction with it.
  d := gen_random_uuid(); o := gen_random_uuid();
  INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved) VALUES (d, 0, 0);
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (d, o, 0, 'held');
  v := public._driver_insurance_release(d, o);
  IF v IS NOT TRUE THEN
    RAISE EXCEPTION '1271: releasing a zero-amount hold must report true, got %', v;
  END IF;
  IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o) <> 'released' THEN
    RAISE EXCEPTION '1271: the zero-amount hold must be released, not left held';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id = o) THEN
    RAISE EXCEPTION '1271: a zero-amount release must write no journal row - a zero movement is not a movement';
  END IF;
  IF (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id = d) <> 0 THEN
    RAISE EXCEPTION '1271: a zero-amount release must leave reserved at 0';
  END IF;

  -- The other direction: a real hold still journals its movement and still returns the cover.
  d2 := gen_random_uuid(); o2 := gen_random_uuid();
  INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved) VALUES (d2, 500, 100);
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (d2, o2, 100, 'held');
  v := public._driver_insurance_release(d2, o2);
  IF v IS NOT TRUE THEN
    RAISE EXCEPTION '1271: releasing a 100 hold must report true, got %', v;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_ledger
                  WHERE order_id = o2 AND kind = 'release' AND amount = -100) THEN
    RAISE EXCEPTION '1271: a 100 hold must journal a -100 release row; the guard must not have silenced it';
  END IF;
  SELECT reserved INTO v_res FROM public.driver_insurance_accounts WHERE driver_id = d2;
  IF v_res <> 0 THEN
    RAISE EXCEPTION '1271: releasing the 100 hold must return reserved to 0, got %', v_res;
  END IF;
  IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o2) <> 'released' THEN
    RAISE EXCEPTION '1271: the 100 hold must be released';
  END IF;

  -- A replay is still a no-op that reports false: the guard must not turn a released hold into
  -- something that releases twice.
  v := public._driver_insurance_release(d2, o2);
  IF v IS NOT FALSE THEN
    RAISE EXCEPTION '1271: releasing an already-released hold must report false, got %', v;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_insurance_ledger WHERE order_id = o2;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1271: a replay must not journal a second row, got %', v_n;
  END IF;

  RAISE NOTICE '1271: a zero hold released without a journal row, a 100 hold journaled -100, and a replay did neither';
END $$;

ROLLBACK;
