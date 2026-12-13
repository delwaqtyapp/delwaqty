-- QA r21 test section for supabase/fixes/qa_delete_limits_r21.sql.
-- NOT executed here (no local Postgres / no production writes): run inside
-- the 749 test harness, where _749_fx carries ow (owner), rg_cairo, after
-- applying the fix. Produced by: qa-testing-r21 lane.
BEGIN;
SELECT plan(1);
SELECT CASE WHEN to_regclass('pg_temp._749_fx') IS NULL
  THEN skip('qa r21: needs 749 harness fixtures + fix applied as migration', 1)
  ELSE lives_ok($qa_delete_limits_r21$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  rg uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_cairo');
  ghost uuid := gen_random_uuid();
  v jsonb; v_n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);

  -- unknown region: NO_REGION, no false limits_removed audit
  SELECT count(*) INTO v_n FROM public.merchant_wallet_changes
   WHERE area = 'limits_removed' AND region_id = ghost;
  v := public.owner_delete_wallet_limits(ghost);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'NO_REGION' THEN
    RAISE EXCEPTION 'qa-delete-r21: ghost must be NO_REGION, got %', v::text;
  END IF;
  IF (SELECT count(*) FROM public.merchant_wallet_changes
       WHERE area = 'limits_removed' AND region_id = ghost) <> v_n THEN
    RAISE EXCEPTION 'qa-delete-r21: ghost wrote a false audit row';
  END IF;

  -- known region, no limits row: NOT_FOUND, no audit
  DELETE FROM public.merchant_wallet_limits WHERE region_id = rg;
  v := public.owner_delete_wallet_limits(rg);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'NOT_FOUND' THEN
    RAISE EXCEPTION 'qa-delete-r21: no-row must be NOT_FOUND, got %', v::text;
  END IF;

  -- real row: ok, then repeat delete NOT_FOUND
  v := public.owner_set_wallet_limits(rg, 24, 100);
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'qa-delete-r21: set limits failed, got %', v::text;
  END IF;
  v := public.owner_delete_wallet_limits(rg);
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'qa-delete-r21: real delete must be ok, got %', v::text;
  END IF;
  v := public.owner_delete_wallet_limits(rg);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'NOT_FOUND' THEN
    RAISE EXCEPTION 'qa-delete-r21: repeat delete must be NOT_FOUND, got %', v::text;
  END IF;

  -- NULL region unchanged
  v := public.owner_delete_wallet_limits(NULL);
  IF COALESCE((v->>'ok')::boolean, true) OR v->>'code' IS DISTINCT FROM 'GLOBAL_REQUIRED' THEN
    RAISE EXCEPTION 'qa-delete-r21: NULL must be GLOBAL_REQUIRED, got %', v::text;
  END IF;
END;
$do$;
$qa_delete_limits_r21$, 'qa r21 delete-limits guards')
END;
ROLLBACK;
