-- Run after 678. Fixtures rolled back.
-- Verifies (R4-CAP-05):
--   A. a driver sees his own open obligations, soonest due first, with
--      amount/kind/due date and the open total;
--   B. the status filter works (settled rows are excluded from 'open' and
--      returned by 'settled');
--   C. another driver sees none of the first driver's rows (caller-scoped);
--   D. a non-driver (plain customer) gets an empty list, not an error;
--   E. anonymous is refused with UNAUTHENTICATED.
--
-- Amounts are fake test data, never real money.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void
LANGUAGE plpgsql AS $f$
BEGIN
PERFORM set_config('request.jwt.claim.sub', COALESCE(u::text, ''), true);
PERFORM set_config('request.jwt.claims',
CASE WHEN u IS NULL THEN '{"role":"authenticated"}'
ELSE json_build_object('sub', u, 'role', 'authenticated')::text END, true);
PERFORM set_config('role', 'authenticated', true);
END $f$;

DO $$
DECLARE
  v_d1 uuid := gen_random_uuid();
  v_d2 uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_drv1 uuid := gen_random_uuid();
  v_drv2 uuid := gen_random_uuid();
  j jsonb;
  v_total numeric;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[v_d1, v_d2, v_cust]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (v_d1, v_d1::text||'@x.invalid', 'driver', 'active'),
    (v_d2, v_d2::text||'@x.invalid', 'driver', 'active'),
    (v_cust, v_cust::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES
    (v_drv1, v_d1, '678 d1', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
    (v_drv2, v_d2, '678 d2', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  INSERT INTO public.driver_obligations(driver_id, kind, amount, owed_to, status, due_at)
    VALUES (v_drv1, 'goods', 50.00, 'platform', 'open', now() + interval '6 hours'),
           (v_drv1, 'commission', 1.05, 'platform', 'open', now() + interval '12 hours'),
           (v_drv1, 'goods', 50.00, 'platform', 'settled', now() - interval '1 day'),
           (v_drv2, 'goods', 99.00, 'platform', 'open', now() + interval '3 hours');

  PERFORM set_config('role','authenticated',true);

  -- A: d1 sees his two open rows, soonest due first, with the open total.
  PERFORM pg_temp.as_user(v_d1);
  j := public.get_my_driver_obligations('open');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '678 A: RPC failed: %', j; END IF;
  IF jsonb_array_length(j->'obligations') <> 2 THEN RAISE EXCEPTION '678 A: expected 2 open rows, got %', j; END IF;
  IF (j->'obligations'->0->>'amount')::numeric <> 50.00 THEN RAISE EXCEPTION '678 A: soonest due must come first, got %', j; END IF;
  IF (j->'obligations'->1->>'kind') <> 'commission' THEN RAISE EXCEPTION '678 A: second row must be the commission, got %', j; END IF;
  v_total := (j->>'total_open')::numeric;
  IF v_total <> 51.05 THEN RAISE EXCEPTION '678 A: total_open must be 51.05, got %', v_total; END IF;
  IF (j->'obligations'->0->>'due_at') IS NULL THEN RAISE EXCEPTION '678 A: due_at missing'; END IF;

  -- B: the status filter works both ways.
  j := public.get_my_driver_obligations('settled');
  IF jsonb_array_length(j->'obligations') <> 1 THEN RAISE EXCEPTION '678 B: expected 1 settled row, got %', j; END IF;
  IF (j->'obligations'->0->>'status') <> 'settled' THEN RAISE EXCEPTION '678 B: settled filter leaked an open row'; END IF;

  -- C: d2 sees only his own row — never d1's amounts.
  PERFORM pg_temp.as_user(v_d2);
  j := public.get_my_driver_obligations('open');
  IF jsonb_array_length(j->'obligations') <> 1 THEN RAISE EXCEPTION '678 C: d2 must see exactly his own row, got %', j; END IF;
  IF (j->'obligations'->0->>'amount')::numeric <> 99.00 THEN RAISE EXCEPTION '678 C: d2 saw the wrong amount: %', j; END IF;
  IF (j->>'total_open')::numeric <> 99.00 THEN RAISE EXCEPTION '678 C: d2 total_open wrong: %', j; END IF;

  -- D: a non-driver gets an empty list, not an error.
  PERFORM pg_temp.as_user(v_cust);
  j := public.get_my_driver_obligations('open');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '678 D: non-driver RPC failed: %', j; END IF;
  IF jsonb_array_length(j->'obligations') <> 0 THEN RAISE EXCEPTION '678 D: non-driver must see no rows'; END IF;

  -- E: anonymous is refused.
  PERFORM pg_temp.as_user(NULL);
  j := public.get_my_driver_obligations('open');
  IF j->>'code' <> 'UNAUTHENTICATED' THEN RAISE EXCEPTION '678 E: anonymous must be refused, got %', j; END IF;

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
