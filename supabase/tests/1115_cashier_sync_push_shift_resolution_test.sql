-- 1115: cashier_sync_push resolves the sale's shift from the sale, and refuses when the
-- derivation is an ambiguity rather than a derivation.
--
-- Six cases, one per line of the rule:
--   A  payload id, open            -> the sale lands on it
--   B  payload id, closed          -> SHIFT_CLOSED, no sale row
--   C  payload id names nothing    -> resolved from cashier + created_offline_at
--   D  no shift open at that time  -> SHIFT_UNKNOWN, no sale row
--   E  two open for that cashier   -> SHIFT_UNKNOWN, and the message names the count
--   F  another merchant's shift id -> not this merchant's shift; derived, not trusted
--   G  a shift_open dated 30 days back -> SHIFT_TIME_INVALID, no shift row
--   H  a shift_open dated 2 hours back -> accepted, both clocks recorded
--   I  the seven-day boundary, from both sides: 604799s accepted, 604860s refused
--
-- Nothing here is stubbed: the function runs against real pos_shifts rows and the real
-- pos_sales table. What the assertions can still miss is stated where it applies.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_p2 uuid := gen_random_uuid();
  v_s1 uuid := gen_random_uuid();   -- open
  v_s2 uuid := gen_random_uuid();   -- closed before the sale
  v_s3 uuid := gen_random_uuid();   -- one of two open at t2
  v_s4 uuid := gen_random_uuid();   -- the other
  v_foreign uuid := gen_random_uuid();
  -- The fixture clock is anchored to the run, not to a date on the calendar. These were
  -- absolute ('2026-12-01 10:00:00+00', '2026-12-03 09:00:00+00') and that is what made
  -- this file fail on 2026-12-08 with no change to any code: the shift opened at v_t0 - 5
  -- hours crossed the function's seven-day guard at 07:00 EET that morning, and case G
  -- counts shift rows older than seven days. now() is the transaction timestamp, so it is
  -- constant for the whole file - these values are exact, not a race, and they stay inside
  -- the seven-day window however long from now this runs. The layout is unchanged:
  -- v_t2 - v_t0 is still 1 day 23 hours.
  v_t0 timestamptz := now() - interval '5 days';
  v_t2 timestamptz := now() - interval '3 days 1 hour';
  v_r jsonb;
  v_reason text;
  v_shift uuid;
  v_n int;
  v_n2 int;
  v_opened timestamptz;
  v_pushed timestamptz;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1115.cashier@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1115-shop', v_owner, 'food', 'active');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m2, 'z1115-other', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1115-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 10);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p2, v_m2, 'foreign-widget', 100, 10);

  -- opened_by is the cashier (users.id); opened_by_staff stays NULL, which is what leaves
  -- these rows outside pos_shifts_one_open_per_staff_uq and makes case E reachable at all.
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s1, v_m, v_owner, v_t0 - interval '1 hour', 0);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, closed_at, opening_float)
    VALUES (v_s2, v_m, v_owner, v_t0 - interval '5 hours', v_t0 - interval '4 hours', 0);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s3, v_m, v_owner, v_t2 - interval '1 hour', 0);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s4, v_m, v_owner, v_t2 - interval '2 hours', 0);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_foreign, v_m2, v_owner, v_t0 - interval '1 hour', 0);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- A: the payload names an open shift of this merchant.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s1,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1115 A: a sale on an open shift must be accepted: ' || v_r::text;
  -- Tie-broken on id, not rewritten: every sale this file pushes in one transaction shares
  -- created_at, because now() is transaction-constant, so the ORDER BY alone picks an arbitrary
  -- row. It has never flaked because every accepted sale lands on the same shift and the
  -- assertion holds whichever row wins - and it would start flaking the day a case writes a sale
  -- on another shift. The tie-break makes the pick deterministic before that day arrives.
  SELECT shift_id INTO v_shift FROM public.pos_sales
   WHERE merchant_id = v_m ORDER BY created_at DESC, id DESC LIMIT 1;
  ASSERT v_shift = v_s1,
    '1115 A: the sale must land on the shift the payload named, got ' || COALESCE(v_shift::text,'null');

  -- B: the payload names a shift that is already closed.
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_s2,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1115 B: a sale naming a closed shift was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'SHIFT_CLOSED',
    '1115 B: the refusal must be named SHIFT_CLOSED, got ' || COALESCE(v_reason,'null');
  ASSERT split_part(v_reason, ':', 2) = v_s2::text,
    '1115 B: the refusal must name the closed shift after the colon, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 1, '1115 B: a refused sale wrote a row; expected 1 sale, found ' || v_n;

  -- C: the payload names nothing; exactly one shift is open for this cashier at v_t0.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1115 C: a sale with no shift claim must be resolved, not refused: ' || v_r::text;
  -- Tie-broken on id, not rewritten: every sale this file pushes in one transaction shares
  -- created_at, because now() is transaction-constant, so the ORDER BY alone picks an arbitrary
  -- row. It has never flaked because every accepted sale lands on the same shift and the
  -- assertion holds whichever row wins - and it would start flaking the day a case writes a sale
  -- on another shift. The tie-break makes the pick deterministic before that day arrives.
  SELECT shift_id INTO v_shift FROM public.pos_sales
   WHERE merchant_id = v_m ORDER BY created_at DESC, id DESC LIMIT 1;
  ASSERT v_shift = v_s1,
    '1115 C: the sale must resolve to the one shift open at that time, got ' || COALESCE(v_shift::text,'null');

  -- F: the payload names another merchant's shift. It is not this merchant's shift, so it
  -- is a claim that names nothing here and is derived like case C - not trusted across shops.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t0,
    'payload', jsonb_build_object(
      'shift_id', v_foreign,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1115 F: a sale naming another shop''s shift must be derived, not refused: ' || v_r::text;
  -- Tie-broken on id, not rewritten: every sale this file pushes in one transaction shares
  -- created_at, because now() is transaction-constant, so the ORDER BY alone picks an arbitrary
  -- row. It has never flaked because every accepted sale lands on the same shift and the
  -- assertion holds whichever row wins - and it would start flaking the day a case writes a sale
  -- on another shift. The tie-break makes the pick deterministic before that day arrives.
  SELECT shift_id INTO v_shift FROM public.pos_sales
   WHERE merchant_id = v_m ORDER BY created_at DESC, id DESC LIMIT 1;
  ASSERT v_shift = v_s1,
    '1115 F: a foreign shift id must never be written, got ' || COALESCE(v_shift::text,'null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE shift_id = v_foreign;
  ASSERT v_n = 0, '1115 F: a sale was written against another merchant''s shift';

  -- D: nothing is open for this cashier at v_t2 minus the two shifts created for E.
  -- Close v_s1 so the only open ones are v_s3 and v_s4, then close those for D and reopen
  -- for E - explicit, so D and E cannot silently depend on each other's fixture state.
  UPDATE public.pos_shifts SET closed_at = v_t0 + interval '1 hour' WHERE id = v_s1;
  UPDATE public.pos_shifts SET closed_at = v_t2 - interval '30 minutes' WHERE id IN (v_s3, v_s4);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t2,
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1115 D: a sale with no shift open at its time was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'SHIFT_UNKNOWN',
    '1115 D: the refusal must be named SHIFT_UNKNOWN, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason NOT LIKE 'SHIFT_CLOSED%',
    '1115 D: "nobody opened a till" must not read as "the till was closed", got ' || v_reason;
  ASSERT v_reason LIKE '%open a shift%',
    '1115 D: the refusal must name the action that clears it, got ' || v_reason;

  -- E: two shifts open for the same cashier at the same instant.
  UPDATE public.pos_shifts SET closed_at = NULL WHERE id IN (v_s3, v_s4);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',v_t2,
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',1,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1115 E: an ambiguous shift was picked instead of refused: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'SHIFT_UNKNOWN',
    '1115 E: an ambiguity must be SHIFT_UNKNOWN, got ' || COALESCE(v_reason,'null');
  ASSERT split_part(v_reason, ':', 2) LIKE '2 shifts%',
    '1115 E: the ambiguity must name how many shifts answered, got ' || v_reason;
  ASSERT v_reason LIKE '%push the batch again%',
    '1115 E: the refusal must name the action that clears it, got ' || v_reason;
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = 3, '1115 E: an ambiguous sale wrote a row; expected 3 sales, found ' || v_n;

  -- G: a shift_open whose date is not skew but a wrong device date.
  -- Counted as a delta around the push, not as "this merchant has no shift older than
  -- seven days": the second form is an assertion about the whole fixture history, so it
  -- answers a different question from the one the case asks and it changes its answer as
  -- the calendar moves. What the case is about is one thing - the refused op wrote no row.
  SELECT count(*) INTO v_n FROM public.pos_shifts WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',gen_random_uuid(),
    'created_offline_at', now() - interval '30 days',
    'payload', jsonb_build_object('opening_float', 0))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1115 G: a shift dated 30 days back was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'SHIFT_TIME_INVALID',
    '1115 G: the refusal must be named SHIFT_TIME_INVALID, got ' || COALESCE(v_reason,'null');
  ASSERT v_reason LIKE '%set the till''s date and time%',
    '1115 G: the refusal must name the action, got ' || v_reason;
  SELECT count(*) INTO v_n2 FROM public.pos_shifts WHERE merchant_id = v_m;
  ASSERT v_n2 = v_n,
    '1115 G: a refused shift was written; expected ' || v_n || ' shift rows, found ' || v_n2;

  -- H: two hours of drift is skew, not a wrong date, and must be tolerated.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',gen_random_uuid(),
    'created_offline_at', now() - interval '2 hours',
    'payload', jsonb_build_object('opening_float', 0))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1115 H: two hours of drift was refused, which is the defect coming back: ' || v_r::text;
  SELECT s.opened_at, s.pushed_at INTO v_opened, v_pushed FROM public.pos_shifts s
   WHERE s.id = (v_r->'results'->0->>'shift_id')::uuid;
  ASSERT v_opened BETWEEN now() - interval '2 hours 1 minute' AND now() - interval '1 hour 59 minutes',
    '1115 H: opened_at must be the till''s claimed time, got ' || COALESCE(v_opened::text,'null');
  ASSERT v_pushed BETWEEN now() - interval '1 minute' AND now() + interval '1 minute',
    '1115 H: pushed_at must be the server''s time, got ' || COALESCE(v_pushed::text,'null');

  -- I: the boundary of the seven-day guard, from both sides. Exactly seven days is
  -- not testable without racing now(); one second inside and one minute outside is
  -- the boundary, and it is the pair that fails if someone flips > to >=.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',gen_random_uuid(),
    'created_offline_at', now() - interval '604799 seconds',
    'payload', jsonb_build_object('opening_float', 0))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1115 I: one second inside seven days must be accepted: ' || v_r::text;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',gen_random_uuid(),
    'created_offline_at', now() - interval '604860 seconds',
    'payload', jsonb_build_object('opening_float', 0))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1115 I: one minute outside seven days must be refused: ' || v_r::text;
  ASSERT split_part(v_r->'results'->0->>'reason', ':', 1) = 'SHIFT_TIME_INVALID',
    '1115 I: the boundary refusal must be SHIFT_TIME_INVALID, got ' || (v_r->'results'->0->>'reason');
END
$t$;

ROLLBACK;
