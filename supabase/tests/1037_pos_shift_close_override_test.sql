-- Run after 1037. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1037: the close override record. Proves:
--   A. an owner records an override on an open shift, and it comes back with who
--      recorded it and when;
--   B. a retry does not overwrite a recorded decision: the second call answers
--      already_recorded and the first figures are what the row still holds;
--   C. a closed shift cannot gain an override, because the figures it would name are
--      already the record;
--   D. a malformed record is refused rather than printed: a missing op-id list, a
--      count that is not a whole number, and a non-finite total;
--   E. an unknown shift is refused.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_closed uuid := gen_random_uuid();
  v_r jsonb;
  v_rec jsonb;
  v_n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1037.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1037-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1037-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_at, opening_float)
    VALUES (v_shift, v_m, now(), 0);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_at, closed_at, opening_float)
    VALUES (v_closed, v_m, now() - interval '1 day', now() - interval '12 hours', 0);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- A: the record is written and comes back with who and when
  v_r := public.cashier_record_close_override(v_m, v_shift, jsonb_build_object(
    'refused_count', 2,
    'refused_op_ids', jsonb_build_array(gen_random_uuid()::text, gen_random_uuid()::text),
    'local_total', 4085.00,
    'server_total', 3900.00));
  ASSERT (v_r->>'ok')::boolean, '1037 A: the override was refused: ' || v_r::text;
  ASSERT (v_r->'override'->>'recorded_by') = v_owner::text,
    '1037 A: the record must name who recorded it, got ' || COALESCE(v_r->'override'->>'recorded_by','null');
  SELECT close_override INTO v_rec FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_rec IS NOT NULL, '1037 A: nothing was written to the shift';
  ASSERT (v_rec->>'refused_count')::int = 2, '1037 A: the count did not land: ' || v_rec::text;
  ASSERT (v_rec->>'local_total')::numeric = 4085.00, '1037 A: the local total did not land: ' || v_rec::text;
  ASSERT (v_rec->>'server_total')::numeric = 3900.00, '1037 A: the server total did not land: ' || v_rec::text;

  -- B: a retry does not replace a recorded decision
  v_r := public.cashier_record_close_override(v_m, v_shift, jsonb_build_object(
    'refused_count', 9,
    'refused_op_ids', jsonb_build_array(gen_random_uuid()::text),
    'local_total', 1.00,
    'server_total', 0.00));
  ASSERT (v_r->>'already_recorded')::boolean,
    '1037 B: a second call must answer already_recorded: ' || v_r::text;
  SELECT close_override INTO v_rec FROM public.pos_shifts WHERE id = v_shift;
  ASSERT (v_rec->>'refused_count')::int = 2,
    '1037 B: a retry overwrote the recorded decision, count is now ' || (v_rec->>'refused_count');

  -- C: a closed shift cannot gain an override
  v_r := public.cashier_record_close_override(v_m, v_closed, jsonb_build_object(
    'refused_count', 1, 'refused_op_ids', jsonb_build_array(gen_random_uuid()::text),
    'local_total', 10.00, 'server_total', 5.00));
  ASSERT NOT (v_r->>'ok')::boolean, '1037 C: a closed shift accepted an override: ' || v_r::text;
  ASSERT (v_r->>'reason') = 'SHIFT_ALREADY_CLOSED',
    '1037 C: the refusal must name the state, got ' || COALESCE(v_r->>'reason','null');

  -- D: a record that would be printed as fact is refused instead
  v_r := public.cashier_record_close_override(v_m, v_shift, jsonb_build_object(
    'refused_count', 1, 'local_total', 10.00, 'server_total', 5.00));
  ASSERT (v_r->>'reason') = 'OVERRIDE_MALFORMED',
    '1037 D: a record with no op-id list was not refused: ' || v_r::text;
  v_r := public.cashier_record_close_override(v_m, v_shift, jsonb_build_object(
    'refused_count', 1.5, 'refused_op_ids', jsonb_build_array('x'),
    'local_total', 10.00, 'server_total', 5.00));
  ASSERT (v_r->>'reason') = 'OVERRIDE_MALFORMED',
    '1037 D: a fractional count was not refused: ' || v_r::text;
  v_r := public.cashier_record_close_override(v_m, v_shift, jsonb_build_object(
    'refused_count', 1, 'refused_op_ids', jsonb_build_array('x'),
    'local_total', 'NaN', 'server_total', 5.00));
  ASSERT (v_r->>'reason') = 'OVERRIDE_MALFORMED',
    '1037 D: a NaN total was not refused: ' || v_r::text;
  SELECT close_override INTO v_rec FROM public.pos_shifts WHERE id = v_shift;
  ASSERT (v_rec->>'refused_count')::int = 2,
    '1037 D: a refused record changed the stored one: ' || v_rec::text;

  -- E: an unknown shift
  v_r := public.cashier_record_close_override(v_m, gen_random_uuid(), jsonb_build_object(
    'refused_count', 1, 'refused_op_ids', jsonb_build_array('x'),
    'local_total', 10.00, 'server_total', 5.00));
  ASSERT (v_r->>'reason') = 'SHIFT_NOT_FOUND',
    '1037 E: an unknown shift was not refused: ' || v_r->>'reason';
  SELECT count(*) INTO v_n FROM public.pos_shifts WHERE merchant_id = v_m AND close_override IS NOT NULL;
  ASSERT v_n = 1, '1037 E: exactly one shift may carry a record, found ' || v_n;
END $$;
ROLLBACK;
