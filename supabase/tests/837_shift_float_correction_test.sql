-- Run after 631 and 837. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 837: a corrected shift-opening float reaches the server. The loss it closes:
-- the server held the opening at zero, the cashier then typed the real float,
-- the replay of the same op id was answered ok and changed nothing, and the
-- close computed expected cash on zero.
--
-- Proves: a replay with a different float applies while the shift is open (same
-- shift id back); the same float changes nothing; a closed shift is never
-- touched; the close carries a late correction and computes expected cash on
-- it, recording what it replaced; a close without a figure, with a negative
-- figure, or without the float argument behaves as before.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_op1 uuid := gen_random_uuid();
  v_op2 uuid := gen_random_uuid();
  v_op3 uuid := gen_random_uuid();
  v_op4 uuid := gen_random_uuid();
  v_r jsonb; v_shift uuid; v_shift2 uuid; v_f numeric; v_n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z837.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z837-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '837-K1', 'core_monthly', true, 'active', 3);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 837 A: signatures and grants
  ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)') IS NOT NULL,
    '837 A: the six-argument close is missing';
  -- exact-identity lookup: the five-argument form is gone because 837 dropped it
  -- (837_shift_float_correction.sql:656) before installing the six-argument one,
  -- whose trailing default keeps five-argument CALLS working. Paired with the
  -- presence assertion above, so this cannot pass on a chain that never ran 837.
  ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NULL,
    '837 A: a five-argument close survived next to the six-argument one';
  ASSERT NOT has_function_privilege('anon',
    'public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)', 'EXECUTE'),
    '837 A: anon can close shifts';

  -- 837 b: the first open, at zero (the first sale opens it that way)
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op1,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 0))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '837 b: open refused: ' || v_r::text;
  v_shift := (v_r->'results'->0->>'shift_id')::uuid;
  ASSERT v_shift IS NOT NULL, '837 b: no shift id back';
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_f = 0, '837 b: the shift must open at zero, got ' || v_f;

  -- 837 c: the replay with the figure the cashier typed, shift still open
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op1,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 500))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '837 c: replay refused: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'shift_id')::uuid = v_shift, '837 c: the replay returned another shift';
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_f = 500, '837 c: the corrected float must be applied while open, got ' || v_f;
  SELECT count(*) INTO v_n FROM public.pos_shifts WHERE merchant_id = v_m;
  ASSERT v_n = 1, '837 c: the replay created a second shift';

  -- 837 d: the same figure again changes nothing and still answers ok
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op1,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 500))));
  ASSERT (v_r->'results'->0->>'ok')::boolean AND (v_r->'results'->0->>'shift_id')::uuid = v_shift,
    '837 d: an unchanged replay must answer ok with the same shift: ' || v_r::text;
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_f = 500, '837 d: an unchanged replay moved the float';

  -- 837 e: close the way an older till does, without the float argument, then replay after the close
  v_r := public.cashier_daily_close(v_m, v_shift, 500);
  ASSERT (v_r->>'ok')::boolean, '837 e: close without the float refused: ' || v_r::text;
  ASSERT (v_r->>'expected_cash')::numeric = 500, '837 e: expected cash on the corrected float, got ' || (v_r->>'expected_cash');
  ASSERT (SELECT totals->'opening_float_corrected_from' FROM public.pos_shifts WHERE id = v_shift) = 'null'::jsonb,
    '837 e: a close that changed nothing must not claim a correction';
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op1,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 900))));
  ASSERT (v_r->'results'->0->>'ok')::boolean AND (v_r->'results'->0->>'shift_id')::uuid = v_shift,
    '837 f: a replay on a closed shift must still answer ok with its id: ' || v_r::text;
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_f = 500, '837 f: a closed shift was rewritten, got ' || v_f;

  -- 837 g: the opening synced at zero and was remapped; the correction rides on the close
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op2,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 0))));
  v_shift2 := (v_r->'results'->0->>'shift_id')::uuid;
  v_r := public.cashier_daily_close(v_m, v_shift2, 300, NULL, NULL, 300);
  ASSERT (v_r->>'ok')::boolean, '837 g: close refused: ' || v_r::text;
  ASSERT (v_r->>'expected_cash')::numeric = 300,
    '837 g: expected cash must use the float the close carried, got ' || (v_r->>'expected_cash');
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift2;
  ASSERT v_f = 300, '837 g: the shift row must hold the corrected float, got ' || v_f;
  ASSERT (SELECT (totals->>'opening_float')::numeric FROM public.pos_shifts WHERE id = v_shift2) = 300,
    '837 g: totals must record the corrected float';
  ASSERT (SELECT (totals->>'opening_float_corrected_from')::numeric FROM public.pos_shifts WHERE id = v_shift2) = 0,
    '837 g: totals must record what the correction replaced';

  -- 837 h: a close with no figure leaves the float alone
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op3,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 50))));
  v_shift := (v_r->'results'->0->>'shift_id')::uuid;
  v_r := public.cashier_daily_close(v_m, v_shift, 50, NULL, NULL, NULL);
  ASSERT (v_r->>'expected_cash')::numeric = 50, '837 h: no figure must leave the float alone, got ' || (v_r->>'expected_cash');
  ASSERT (SELECT totals->'opening_float_corrected_from' FROM public.pos_shifts WHERE id = v_shift) = 'null'::jsonb,
    '837 h: nothing was corrected';

  -- 837 i: a negative figure is ignored, not applied
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','shift_open','op_id',v_op4,'created_offline_at',now(),
    'payload', jsonb_build_object('opening_float', 20))));
  v_shift := (v_r->'results'->0->>'shift_id')::uuid;
  v_r := public.cashier_daily_close(v_m, v_shift, 20, NULL, NULL, -5);
  ASSERT (v_r->>'expected_cash')::numeric = 20, '837 i: a negative figure must be ignored, got ' || (v_r->>'expected_cash');
  SELECT opening_float INTO v_f FROM public.pos_shifts WHERE id = v_shift;
  ASSERT v_f = 20, '837 i: a negative figure was applied, got ' || v_f;
END $$;
ROLLBACK;
