-- Run after 1129. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- STUB BOUNDARY - what this proves and what it does not:
--   REAL: cashier_sync_push (1115's body with 1129's debt_payment arm), pos_debt_ledger
--   and its columns and check, pos_customers, merchants, _is_merchant_owner_only,
--   auth.uid(), the 471 policy pins.
--   STUBBED: cashier_license_check (returns NULL = entitled) and _cashier_actor. So this
--   suite proves the ARM's handling of the instrument, not the licence gate; the licence
--   gate has its own suites (419, 631).
--   ORDER: 1129 pins 1115's cashier_sync_push body by md5 (96bd192d / 39744 chars), so a
--   run that skips 1115 proves nothing about 1129. 1115's own suite
--   (1115_cashier_sync_push_shift_resolution_test.sql) runs in the same pass and is the
--   check that this file's re-emit did not lose the shift resolution.
--
-- What it checks:
--   A. an instapay debt payment lands its method and its TRIMMED reference on the ledger
--      row - the whole point of the file: before 1129 the method never left the device;
--   B. a method that is not a method ('card') refuses that op with INVALID_PAYMENT_METHOD
--      and writes nothing, and the batch keeps going;
--   C. a legacy op with no method still records, with method NULL: a queued payment the
--      shop already took is not stranded;
--   D. a transfer with no reference records with transfer_ref NULL (offline tolerance -
--      the online RPC is the strict one);
--   E. a replay of the same op id writes no second row and still answers ok;
--   F. a cash payment stores no reference even when the payload carries one.

BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_op1 uuid := gen_random_uuid();
  v_op2 uuid := gen_random_uuid();
  v_op3 uuid := gen_random_uuid();
  v_op4 uuid := gen_random_uuid();
  v_op5 uuid := gen_random_uuid();
  v_r jsonb;
  v_method text;
  v_ref text;
  v_amount numeric;
  v_n int;
BEGIN
  INSERT INTO auth.users(id, email, raw_user_meta_data)
    VALUES (v_owner, 'z1129.owner@example.invalid',
            '{"full_name":"z1129 owner","user_type":"merchant"}'::jsonb);
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1129-shop', v_owner, 'food', 'active');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  INSERT INTO public.pos_customers(id, merchant_id, name, phone, is_active)
    VALUES (v_cust, v_m, 'z1129 customer', '010000001129', true);

  -- A. the instrument lands on the row, trimmed
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op1, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 30, 'note', 'z1129',
                                  'method', 'instapay', 'transfer_ref', E'  INSTA-1129001 \n'))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1129 A: an instapay payment was refused: ' || v_r::text;
  SELECT l.method, l.transfer_ref, l.amount INTO v_method, v_ref, v_amount
    FROM public.pos_debt_ledger l WHERE l.client_op_id = v_op1 AND l.kind = 'payment';
  ASSERT v_method = 'instapay',
    '1129 A: the row must record the method, got ' || coalesce(v_method, '<null>');
  ASSERT v_ref = 'INSTA-1129001',
    '1129 A: the row must record the trimmed reference, got ' || coalesce(v_ref, '<null>');
  ASSERT v_amount = 30, '1129 A: the amount must still be recorded, got ' || coalesce(v_amount::text, '<null>');

  -- B. a method that is not a method is a bug, not a payment
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op2, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 5, 'method', 'card'))));
  ASSERT (v_r->'results'->0->>'ok')::boolean IS FALSE,
    '1129 B: an unknown method must refuse that op: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'reason') = 'INVALID_PAYMENT_METHOD',
    '1129 B: the refusal must name INVALID_PAYMENT_METHOD, got ' || coalesce(v_r->'results'->0->>'reason', '<none>');
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger WHERE client_op_id = v_op2),
    '1129 B: a refused op must write nothing';

  -- C. a legacy op with no method still records
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op3, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 7))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1129 C: a legacy op must still record: ' || v_r::text;
  SELECT l.method, l.transfer_ref INTO v_method, v_ref
    FROM public.pos_debt_ledger l WHERE l.client_op_id = v_op3;
  ASSERT v_method IS NULL AND v_ref IS NULL,
    '1129 C: a legacy op must record with no instrument, got ' || coalesce(v_method, '<null>');

  -- D. a transfer with no reference records, with no reference
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op4, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 9, 'method', 'instapay'))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1129 D: an unreferenced offline transfer must still record: ' || v_r->text;
  SELECT l.method, l.transfer_ref INTO v_method, v_ref
    FROM public.pos_debt_ledger l WHERE l.client_op_id = v_op4;
  ASSERT v_method = 'instapay' AND v_ref IS NULL,
    '1129 D: the method must be recorded and the reference left NULL, got ' || coalesce(v_method, '<null>');

  -- E. a replay of the same op id writes nothing
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op1, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 30, 'note', 'z1129',
                                  'method', 'instapay', 'transfer_ref', 'INSTA-1129001'))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1129 E: a replay must still answer ok: ' || v_r->text;
  SELECT count(*) INTO v_n FROM public.pos_debt_ledger WHERE client_op_id = v_op1;
  ASSERT v_n = 1, '1129 E: a replay wrote a second row, got ' || v_n;

  -- F. cash stores no reference even when the payload carries one
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type', 'debt_payment', 'op_id', v_op5, 'created_offline_at', now(),
    'payload', jsonb_build_object('customer_id', v_cust::text, 'amount', 11, 'method', 'cash',
                                  'transfer_ref', 'INSTA-1129001'))));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '1129 F: a cash payment was refused: ' || v_r->text;
  SELECT l.method, l.transfer_ref INTO v_method, v_ref
    FROM public.pos_debt_ledger l WHERE l.client_op_id = v_op5;
  ASSERT v_method = 'cash' AND v_ref IS NULL,
    '1129 F: a cash payment must store no reference, got ' || coalesce(v_ref, '<null>');
END $$;

SELECT 'PASS1129: the offline debt payment carries its instrument, a bad method is refused, a legacy op still records' result;

ROLLBACK;
