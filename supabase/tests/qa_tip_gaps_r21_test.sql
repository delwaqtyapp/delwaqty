-- QA r21 test section for supabase/fixes/qa_tip_gaps_r21.sql.
-- NOT executed here (no local Postgres / no production writes): run inside
-- the 749 test harness, where _749_fx carries c (customer), m1, d1, after
-- applying the fix. Produced by: qa-testing-r21 lane.
BEGIN;
SELECT plan(1);
-- Standalone pgTAP run (ci.yml runs every supabase/tests/*.sql): the _749_fx
-- fixtures exist only inside 749's transaction and this fix is not a numbered
-- migration yet (DB keeper owns numbers), so skip by name instead of dying
-- without a plan; inside the 749 harness the lives_ok below runs for real.
SELECT CASE WHEN to_regclass('pg_temp._749_fx') IS NULL
  THEN skip('qa r21: needs 749 harness fixtures + fix applied as migration', 1)
  ELSE lives_ok($qa_tip_gaps_r21$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid := gen_random_uuid();
  oc uuid := gen_random_uuid();
  v jsonb; v_n int;
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',100,15,115),
         (oc,c,m1,d1,'cancelled','pending','cash',100,15,115);

  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);

  -- gap 1: amounts that round to 0.00 are refused cleanly, no raw CHECK error
  v := public.driver_record_tip(o, 0.001, 'customer');
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION 'qa-tip-r21: 0.001 must be INVALID_AMOUNT, got %', v::text;
  END IF;
  v := public.driver_record_tip(o, 0.004, 'customer');
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION 'qa-tip-r21: 0.004 must be INVALID_AMOUNT, got %', v::text;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_tips_ledger WHERE order_id = o;
  IF v_n <> 0 THEN RAISE EXCEPTION 'qa-tip-r21: refused sub-cent tip wrote % rows', v_n; END IF;

  -- boundary: 0.005 rounds to 0.01 and is a real, storable tip
  v := public.driver_record_tip(o, 0.005, 'customer');
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'qa-tip-r21: 0.005 (rounds to 0.01) must be accepted, got %', v::text;
  END IF;
  IF (SELECT amount FROM public.driver_tips_ledger
       WHERE order_id = o AND source = 'customer') <> 0.01 THEN
    RAISE EXCEPTION 'qa-tip-r21: 0.005 must be stored as 0.01';
  END IF;

  -- gap 3: NULL source is INVALID_SOURCE, not a raw NOT NULL error
  v := public.driver_record_tip(o, 10, NULL);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'INVALID_SOURCE' THEN
    RAISE EXCEPTION 'qa-tip-r21: NULL source must be INVALID_SOURCE, got %', v::text;
  END IF;

  -- gap 2: a cancelled order refuses the tip, nothing is written
  v := public.driver_record_tip(oc, 10, 'customer');
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION 'qa-tip-r21: cancelled order must be INVALID_STATE, got %', v::text;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_tips_ledger WHERE order_id = oc;
  IF v_n <> 0 THEN RAISE EXCEPTION 'qa-tip-r21: cancelled-order tip wrote % rows', v_n; END IF;

  PERFORM set_config('role','none',true);
END
$do$;
$qa_tip_gaps_r21$, 'qa r21: sub-cent tip refused cleanly, cancelled order refused') END;
SELECT * FROM finish();
ROLLBACK;
