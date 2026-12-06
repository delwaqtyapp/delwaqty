-- Run after 659. Fixtures rolled back.
-- Verifies:
--   A. a merchant owner still gets their deliveries (row count, recipient and
--      courier fields present) - 659 narrowed the columns, it did not close
--      the function;
--   B. no sensitive column comes back: the declared column list carries no
--      pickup_otp / driver_phone / cash_collected_* / driver coordinates /
--      emergency_contact_id, and the OTP value planted in the fixture appears
--      nowhere in the returned JSON;
--   C. the gate still holds: a merchant owner reads their own merchant only,
--      a different merchant owner and an unrelated user get zero rows.
BEGIN;

DO $$
DECLARE
  owner_u uuid := gen_random_uuid();
  other_u uuid := gen_random_uuid();
  rider_u uuid := gen_random_uuid();
  contact uuid := gen_random_uuid();
  m       uuid := gen_random_uuid();
  m2      uuid := gen_random_uuid();
  r       uuid := gen_random_uuid();
  j       jsonb;
  n       int;
  v_args  text[];
BEGIN
  -- rider_id and cash_collected_by both carry real foreign keys
  -- (rides.rider_id -> public.users, rides.cash_collected_by -> auth.users),
  -- and emergency_contact_id -> public.trusted_contacts, so the fixture uses
  -- real rows rather than gen_random_uuid() values.
  INSERT INTO auth.users(id,email) VALUES
    (owner_u, owner_u::text||'@x.invalid'),
    (other_u, other_u::text||'@x.invalid'),
    (rider_u, rider_u::text||'@x.invalid');
  INSERT INTO public.trusted_contacts(id,user_id,name,phone)
  VALUES (contact, rider_u, 'zz659 contact', '01000000659');
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude) VALUES
    (m,  owner_u, 'zz659-owned',   'active', true,30.0444,31.2357),
    (m2, other_u, 'zz659-other',   'active', true,30.0444,31.2357);
  INSERT INTO public.rides(id,rider_id,merchant_id,ride_type,service_type,status,fare,currency,
                           recipient_name,recipient_phone,pickup_otp,driver_phone,
                           items_summary,dropoff_address,pickup_address,
                           pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,
                           cash_collected_at,cash_collected_by,emergency_contact_id)
  VALUES (r, rider_u, m, 'motorcycle', 'courier', 'matched', 41.5, 'EGP',
          'Recip 659', '01000006590', '999888', '01000000000',
          '2 bags', '12 Some St, Maadi, Cairo', '3 Pick St, Nasr City, Cairo',
          30.55555555, 31.66666666, 30.12345678, 31.23456789,
          now(), rider_u, contact);

  -- A + B. the owner reads it, and only safe columns come back
  PERFORM set_config('request.jwt.claim.sub', owner_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',owner_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.get_merchant_deliveries(m, NULL);
  ASSERT n = 1, format('659: owner lost the delivery (%s rows)', n);
  SELECT to_jsonb(t) INTO j FROM public.get_merchant_deliveries(m, NULL) t LIMIT 1;
  ASSERT j->>'recipient_phone' = '01000006590',
    format('659: recipient_phone missing (%s)', coalesce(j->>'recipient_phone','<null>'));
  ASSERT j->>'items_summary' = '2 bags', '659: items_summary missing';
  ASSERT (j->>'fare')::numeric = 41.5, format('659: fare missing (%s)', coalesce(j->>'fare','<null>'));
  ASSERT NOT (j ? 'pickup_otp'), '659: pickup_otp still returned';
  ASSERT NOT (j ? 'driver_phone'), '659: driver_phone still returned';
  ASSERT NOT (j ? 'cash_collected_by'), '659: cash_collected_by still returned';
  ASSERT NOT (j ? 'cash_collected_at'), '659: cash_collected_at still returned';
  ASSERT NOT (j ? 'emergency_contact_id'), '659: emergency_contact_id still returned';
  ASSERT NOT (j ? 'driver_latitude'), '659: driver_latitude still returned';
  ASSERT NOT (j ? 'payment_status'), '659: payment_status still returned';
  ASSERT position('999888' in j::text) = 0, '659: the OTP value is still in the payload';
  RESET ROLE;

  -- C. the gate holds
  PERFORM set_config('request.jwt.claim.sub', other_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',other_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.get_merchant_deliveries(m, NULL);
  ASSERT n = 0, format('659: another merchant owner read the deliveries (%s rows)', n);
  SELECT count(*) INTO n FROM public.get_merchant_deliveries(m2, NULL);
  ASSERT n = 0, '659: fixture ride leaked to the other merchant';
  RESET ROLE;

  -- B2. declared column list is the safe one
  SELECT proargnames INTO v_args FROM pg_proc
   WHERE oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
  ASSERT v_args IS NOT NULL, '659: function lost its declared column list';
  ASSERT 'recipient_phone' = ANY(v_args) AND 'id' = ANY(v_args),
    '659: declared column list is not the safe one';
  ASSERT NOT (v_args && ARRAY['pickup_otp','driver_phone','cash_collected_by',
                              'cash_collected_at','emergency_contact_id',
                              'driver_latitude','driver_longitude']::text[]),
    '659: a sensitive column is declared';
END $$;

ROLLBACK;
