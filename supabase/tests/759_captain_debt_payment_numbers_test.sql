-- Run after 759. Fixtures rolled back.
-- Verifies (R4-CAP-04):
--   A. a driver WITH an open driver_obligations row sees the full receiving
--      rows (account_identifier present) — he owes money and needs a number
--      to pay it on;
--   B. a driver with NO open obligation (settled only, or none at all) still
--      sees masked rows — the 601 anti-harvesting rule is unchanged for him;
--   C. a plain customer still sees masked rows (601 H2, unchanged);
--   D. a merchant owner still sees full rows (601 H2, unchanged);
--   E. anonymous is still refused with UNAUTHENTICATED.
--
-- The fixture identifier is fake test data (01000000001), never a real
-- receiving number.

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
  v_debtor uuid := gen_random_uuid();
  v_clean  uuid := gen_random_uuid();
  v_cust   uuid := gen_random_uuid();
  v_merch  uuid := gen_random_uuid();
  v_drv_debtor uuid := gen_random_uuid();
  v_drv_clean  uuid := gen_random_uuid();
  v_merch_id   uuid := gen_random_uuid();
  j jsonb;
  v_masked boolean;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[v_debtor, v_clean, v_cust, v_merch]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (v_debtor, v_debtor::text||'@x.invalid', 'driver', 'active'),
    (v_clean,  v_clean::text||'@x.invalid',  'driver', 'active'),
    (v_cust,   v_cust::text||'@x.invalid',   'customer', 'active'),
    (v_merch,  v_merch::text||'@x.invalid',  'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES
    (v_drv_debtor, v_debtor, '759 debtor', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
    (v_drv_clean, v_clean, '759 clean', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  INSERT INTO public.merchants(id,owner_user_id,name,type)
    VALUES (v_merch_id, v_merch, '759 shop', 'grocery');

  DELETE FROM public.financial_receiving_accounts WHERE method = 'other';
  INSERT INTO public.financial_receiving_accounts(method, display_name, account_identifier, is_active)
    VALUES ('other','zz759 active','01000000001',true);

  -- A: the debtor owes 51.05 (open) and has one settled row too: any open
  -- row is enough to see the numbers.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, owed_to, status, due_at)
    VALUES (v_drv_debtor, 'goods', 51.05, 'platform', 'open', now() + interval '12 hours'),
           (v_drv_debtor, 'commission', 1.05, 'platform', 'settled', now() + interval '12 hours');
  -- B: the clean driver has only a settled row: no open debt, stays masked.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, owed_to, status, due_at)
    VALUES (v_drv_clean, 'goods', 51.05, 'platform', 'settled', now() + interval '12 hours');

  PERFORM set_config('role','authenticated',true);

  -- A: indebted driver sees the identifier.
  PERFORM pg_temp.as_user(v_debtor);
  j := public.get_active_receiving_accounts();
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '759 A: indebted driver RPC failed: %', j; END IF;
  IF NOT (j::text LIKE '%01000000001%') THEN RAISE EXCEPTION '759 A: indebted driver must see the payment number'; END IF;

  -- B: debt-free driver stays masked.
  PERFORM pg_temp.as_user(v_clean);
  j := public.get_active_receiving_accounts();
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '759 B: clean driver RPC failed: %', j; END IF;
  IF (j::text LIKE '%01000000001%') THEN RAISE EXCEPTION '759 B: debt-free driver must not see the identifier'; END IF;
  SELECT bool_and(NOT (elem ? 'account_identifier')) INTO v_masked
    FROM jsonb_array_elements(j->'accounts') elem;
  IF v_masked IS NOT TRUE THEN RAISE EXCEPTION '759 B: clean driver row carries account_identifier'; END IF;

  -- C: plain customer stays masked.
  PERFORM pg_temp.as_user(v_cust);
  j := public.get_active_receiving_accounts();
  IF (j::text LIKE '%01000000001%') THEN RAISE EXCEPTION '759 C: customer must not see the identifier'; END IF;

  -- D: merchant owner still sees the full rows.
  PERFORM pg_temp.as_user(v_merch);
  j := public.get_active_receiving_accounts();
  IF NOT (j::text LIKE '%01000000001%') THEN RAISE EXCEPTION '759 D: merchant owner must see identifiers'; END IF;

  -- E: anonymous is refused.
  PERFORM pg_temp.as_user(NULL);
  j := public.get_active_receiving_accounts();
  IF j->>'code' <> 'UNAUTHENTICATED' THEN RAISE EXCEPTION '759 E: anonymous must be refused, got %', j; END IF;

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
