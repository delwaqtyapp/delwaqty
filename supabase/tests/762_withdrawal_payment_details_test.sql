-- Run after 762. Fixtures rolled back.
-- Verifies (R4-CAP-07):
--   A. a withdrawal with method + payment details stores both on the row;
--   B. a request without details (old client, 4 args) still works and
--      stores NULL details — the RPC stays permissive;
--   C. details over 500 chars are refused with invalid_payment_details
--      and create no row;
--   D. one pending request per driver still holds (pending_exists);
--   E. an idempotent retry with the same key + amount returns the original
--      request (duplicate=true) instead of a second row.
--
-- Amounts and account numbers are fake test data, never real money.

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
  v_d3 uuid := gen_random_uuid();
  v_drv1 uuid := gen_random_uuid();
  v_drv2 uuid := gen_random_uuid();
  v_drv3 uuid := gen_random_uuid();
  j jsonb;
  v_id uuid;
  v_row record;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[v_d1, v_d2, v_d3]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (v_d1, v_d1::text||'@x.invalid', 'driver', 'active'),
    (v_d2, v_d2::text||'@x.invalid', 'driver', 'active'),
    (v_d3, v_d3::text||'@x.invalid', 'driver', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES
    (v_drv1, v_d1, '762 d1', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
    (v_drv2, v_d2, '762 d2', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
    (v_drv3, v_d3, '762 d3', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.driver_earnings(driver_id,type,amount,description) VALUES
    (v_drv1,'trip',500,'762 fixture'),
    (v_drv2,'trip',500,'762 fixture'),
    (v_drv3,'trip',500,'762 fixture');

  PERFORM set_config('role','authenticated',true);

  -- A: method + details are stored.
  PERFORM pg_temp.as_user(v_d1);
  j := public.request_withdrawal(v_drv1, 50, 'instapay', 'k762a', 'INSTAPAY 01000000001');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '762 A: request failed: %', j; END IF;
  v_id := (j->>'withdrawal_id')::uuid;
  SELECT method, payment_details INTO v_row FROM public.withdrawal_requests WHERE id = v_id;
  IF v_row.method <> 'instapay' THEN RAISE EXCEPTION '762 A: method not stored, got %', v_row.method; END IF;
  IF v_row.payment_details <> 'INSTAPAY 01000000001' THEN RAISE EXCEPTION '762 A: payment details not stored, got %', v_row.payment_details; END IF;

  -- B: old client without details still works, details NULL.
  PERFORM pg_temp.as_user(v_d2);
  j := public.request_withdrawal(v_drv2, 50, 'bank', 'k762b');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '762 B: request failed: %', j; END IF;
  v_id := (j->>'withdrawal_id')::uuid;
  SELECT payment_details INTO v_row FROM public.withdrawal_requests WHERE id = v_id;
  IF v_row.payment_details IS NOT NULL THEN RAISE EXCEPTION '762 B: details must be NULL when omitted'; END IF;

  -- C: details over 500 chars are refused, no row created.
  PERFORM pg_temp.as_user(v_d3);
  j := public.request_withdrawal(v_drv3, 50, 'bank', 'k762c', repeat('x', 501));
  IF j->>'reason' <> 'invalid_payment_details' THEN RAISE EXCEPTION '762 C: long details must be refused, got %', j; END IF;
  IF EXISTS (SELECT 1 FROM public.withdrawal_requests WHERE driver_id = v_drv3) THEN
    RAISE EXCEPTION '762 C: refused request must not create a row';
  END IF;

  -- D: a second pending request for d1 is refused.
  PERFORM pg_temp.as_user(v_d1);
  j := public.request_withdrawal(v_drv1, 10, 'bank', 'k762d', 'BANK 123');
  IF j->>'reason' <> 'pending_exists' THEN RAISE EXCEPTION '762 D: second pending must be refused, got %', j; END IF;

  -- E: same key + amount replays the original (duplicate=true).
  j := public.request_withdrawal(v_drv1, 50, 'instapay', 'k762a', 'INSTAPAY 01000000001');
  IF (j->>'success')::boolean IS NOT TRUE OR (j->>'duplicate')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '762 E: replay must return duplicate=true, got %', j;
  END IF;

  PERFORM set_config('role','none',true);

  -- F: the finance queue RPC returns the stored destination.
  IF position('r.payment_details' IN pg_get_functiondef('public.admin_list_withdrawal_requests(text,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '762 F: admin_list_withdrawal_requests must select payment_details';
  END IF;
END $$;

ROLLBACK;
