-- QA r21 test section for supabase/fixes/qa_batch_gaps_r21.sql.
-- NOT executed here (no local Postgres / no production writes): run inside
-- the 749 test harness, where _749_fx carries c, mu (merchant owner), m1,
-- after applying the fix. Produced by: qa-testing-r21 lane.
BEGIN;
SELECT plan(1);
-- Standalone pgTAP run (ci.yml runs every supabase/tests/*.sql): the _749_fx
-- fixtures exist only inside 749's transaction and this fix is not a numbered
-- migration yet (DB keeper owns numbers), so skip by name instead of dying
-- without a plan; inside the 749 harness the lives_ok below runs for real.
SELECT CASE WHEN to_regclass('pg_temp._749_fx') IS NULL
  THEN skip('qa r21: needs 749 harness fixtures + fix applied as migration', 1)
  ELSE lives_ok($qa_batch_gaps_r21$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  ids uuid[] := '{}';
  o_ready uuid := gen_random_uuid();
  o_pending uuid := gen_random_uuid();
  o_cancelled uuid := gen_random_uuid();
  v jsonb; v_cnt int; i int; x uuid;
BEGIN
  -- 11 distinct ready orders: over the owner's 10 ceiling
  FOR i IN 1..11 LOOP
    x := gen_random_uuid(); ids := ids || x;
    INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
      payment_method,subtotal,delivery_fee,total_amount)
    VALUES (x,c,m1,NULL,'ready','pending','cash',50,15,65);
  END LOOP;
  v_cnt := (SELECT count(*) FROM public.delivery_batches);
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_delivery_batch(ids, NULL);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'BATCH_TOO_LARGE' THEN
    RAISE EXCEPTION 'qa-batch-r21: 11 orders must be BATCH_TOO_LARGE, got %', v::text;
  END IF;
  IF (SELECT count(*) FROM public.delivery_batches) <> v_cnt THEN
    RAISE EXCEPTION 'qa-batch-r21: refused oversized batch created a batch row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders WHERE id = ANY(ids) AND batch_id IS NOT NULL) THEN
    RAISE EXCEPTION 'qa-batch-r21: refused oversized batch linked an order';
  END IF;

  -- exactly 10 is the owner's largest batch and must pass
  v := public.merchant_create_delivery_batch(ids[1:10], NULL);
  IF NOT COALESCE((v->>'ok')::boolean, false) OR (v->>'orders')::int <> 10 THEN
    RAISE EXCEPTION 'qa-batch-r21: 10 ready orders must batch, got %', v::text;
  END IF;

  -- non-ready orders are skipped and reported, never linked
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o_ready,c,m1,NULL,'ready','pending','cash',50,15,65),
         (o_pending,c,m1,NULL,'pending','pending','cash',50,15,65),
         (o_cancelled,c,m1,NULL,'cancelled','pending','cash',50,15,65);
  v := public.merchant_create_delivery_batch(ARRAY[o_ready,o_pending,o_cancelled], NULL);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean, false)
     OR (v->>'orders')::int <> 1 OR (v->>'skipped')::int <> 2 THEN
    RAISE EXCEPTION 'qa-batch-r21: mixed batch must link 1 / skip 2, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE id IN (o_pending, o_cancelled) AND batch_id IS NOT NULL) THEN
    RAISE EXCEPTION 'qa-batch-r21: a non-ready order was linked into a batch';
  END IF;
END
$do$;
$qa_batch_gaps_r21$, 'qa r21: batch capped at 10, only ready orders linked') END;
SELECT * FROM finish();
ROLLBACK;
