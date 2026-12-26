-- Run after 533, 535 and 1425. Fixtures roll back.
-- Fails on the pre-1425 bodies: 10.999 was stored as 11.00 instead of refused.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); mo uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  v jsonb; id1 uuid; n int; amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mo]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010004'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,mo]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, mo, 'Rounding One', 15, 20, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);

  -- unrounded amounts are refused, and no row is written
  FOREACH amt IN ARRAY ARRAY[10.999, 10.994, 0.005, 0.004]::numeric[] LOOP
    v := public.merchant_request_commission_topup(amt, 'r');
    IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'unrounded % was not refused: %', amt, v;
    END IF;
  END LOOP;
  v := public.merchant_request_commission_topup('NaN'::numeric, 'r');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'NaN was not refused: %', v; END IF;
  v := public.merchant_request_commission_topup('Infinity'::numeric, 'r');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'Infinity was not refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.merchant_commission_topups WHERE merchant_id = m1;
  IF n <> 0 THEN RAISE EXCEPTION 'refused amounts wrote % rows', n; END IF;
  PERFORM set_config('role','authenticated',true);

  -- exact amounts succeed and are stored as written; idempotent retry unchanged
  v := public.merchant_request_commission_topup(10.99, 'r', NULL, NULL, 'key-1425abcd');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'exact 10.99 refused: %', v; END IF;
  id1 := (v->>'id')::uuid;
  v := public.merchant_request_commission_topup(10.99, 'r', NULL, NULL, 'key-1425abcd');
  IF (v->>'id')::uuid <> id1 OR NOT (v->>'duplicate')::boolean THEN RAISE EXCEPTION 'retry made a new request'; END IF;
  v := public.merchant_request_commission_topup(100, 'r');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'exact 100 refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT amount INTO amt FROM public.merchant_commission_topups WHERE id = id1;
  IF amt <> 10.99 THEN RAISE EXCEPTION 'stored amount % is not 10.99', amt; END IF;

  -- owner adjust door: same rule
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_commission_account(m1, 1.005, 'rounding fixture');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID' THEN RAISE EXCEPTION 'owner adjust 1.005 was not refused: %', v; END IF;
  v := public.owner_adjust_commission_account(m1, 'NaN'::numeric, 'rounding fixture');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID' THEN RAISE EXCEPTION 'owner adjust NaN was not refused: %', v; END IF;
  v := public.owner_adjust_commission_account(m1, 1.01, 'rounding fixture');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'owner adjust exact 1.01 refused: %', v; END IF;
  PERFORM set_config('role','none',true);
END $$;
ROLLBACK;
