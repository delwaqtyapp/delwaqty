-- 615: cashier_sync_push bulk_price_pct client_op_id dedupe (audit A1).
-- Synthetic fixtures, transaction-wrapped: every fixture and effect rolls back.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); m uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid(); p2 uuid := gen_random_uuid();
  op1 uuid := gen_random_uuid(); op2 uuid := gen_random_uuid();
  v jsonb; n integer; v_price numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (u,u::text||'@example.invalid','merchant') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,latitude,longitude) VALUES (m,u,'615 shop','grocery',30.0444,31.2357);
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days,pro)
    VALUES (m,'615-K1','core_annual','active',7,true);
  INSERT INTO public.products(id,merchant_id,name,price,is_available) VALUES
    (p1,m,'615 a',100,true),(p2,m,'615 b',50,true);

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role','authenticated',true);

  -- 615A: the first apply raises prices once and stamps the op id.
  v := public.cashier_sync_push(m, jsonb_build_array(jsonb_build_object('type','bulk_price_pct','op_id',op1,'payload',jsonb_build_object('pct',10))));
  ASSERT (v->'results'->0->>'ok')::boolean AND v->'results'->0->>'duplicate' IS NULL, '615A: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT price INTO v_price FROM public.products WHERE id=p1;
  ASSERT v_price = 110, '615A price: ' || v_price;
  SELECT count(*) INTO n FROM public.pos_price_history WHERE merchant_id=m AND client_op_id=op1 AND product_id IS NOT NULL;
  ASSERT n = 2, '615A: history rows must equal the product count, got: ' || n;
  SELECT count(*) INTO n FROM public.pos_price_history WHERE merchant_id=m AND client_op_id=op1 AND product_id IS NULL;
  ASSERT n = 1, '615A marker rows: ' || n;

  -- 615B: a resend of the same op id reports duplicate and does not compound.
  PERFORM set_config('role','authenticated',true);
  v := public.cashier_sync_push(m, jsonb_build_array(jsonb_build_object('type','bulk_price_pct','op_id',op1,'payload',jsonb_build_object('pct',10))));
  ASSERT (v->'results'->0->>'ok')::boolean AND (v->'results'->0->>'duplicate')::boolean, '615B: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT price INTO v_price FROM public.products WHERE id=p1;
  ASSERT v_price = 110, '615B compounded: ' || v_price;
  SELECT count(*) INTO n FROM public.pos_price_history WHERE merchant_id=m AND client_op_id=op1 AND product_id IS NOT NULL;
  ASSERT n = 2, '615B history grew: ' || n;
  SELECT count(*) INTO n FROM public.pos_price_history WHERE merchant_id=m AND client_op_id=op1 AND product_id IS NULL;
  ASSERT n = 1, '615B marker duplicated: ' || n;

  -- 615C: a new op id applies again.
  PERFORM set_config('role','authenticated',true);
  v := public.cashier_sync_push(m, jsonb_build_array(jsonb_build_object('type','bulk_price_pct','op_id',op2,'payload',jsonb_build_object('pct',10))));
  ASSERT (v->'results'->0->>'ok')::boolean AND v->'results'->0->>'duplicate' IS NULL, '615C: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT price INTO v_price FROM public.products WHERE id=p1;
  ASSERT v_price = 121, '615C price: ' || v_price;

  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;
ROLLBACK;
