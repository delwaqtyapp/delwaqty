-- pgTAP for migration 771: orders get a default branch at insert.
-- Synthetic fixtures only (@example.invalid), everything rolls back.
BEGIN;
SELECT plan(7);

SELECT lives_ok($setup$
DO $do$
DECLARE
  c uuid := gen_random_uuid(); mu1 uuid := gen_random_uuid(); mu2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  b1 uuid := gen_random_uuid(); b2a uuid := gen_random_uuid(); b2b uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[c,mu1,mu2]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','771 fixture','customer' FROM unnest(ARRAY[c,mu1,mu2]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mu1,'771 single-branch shop','active',true,0,0,15),
         (m2,mu2,'771 two-branch shop','active',true,0,0,15);
  INSERT INTO public.branches(id,merchant_id,name,is_active) VALUES
    (b1,m1,'only',true),(b2a,m2,'a',true),(b2b,m2,'b',true);
  CREATE TEMP TABLE _771_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _771_fx VALUES ('c',c),('m1',m1),('m2',m2),('b1',b1),('b2a',b2a),('b2b',b2b);
END $do$;
$setup$, '771 SETUP');

SELECT lives_ok($t1$
DO $do$
DECLARE c uuid := (SELECT v FROM _771_fx WHERE k='c'); m1 uuid := (SELECT v FROM _771_fx WHERE k='m1');
  b1 uuid := (SELECT v FROM _771_fx WHERE k='b1'); o uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,'pending','pending','cash',90,15,105);
  IF (SELECT branch_id FROM public.orders WHERE id=o) IS DISTINCT FROM b1 THEN
    RAISE EXCEPTION '771: an order of a single-branch shop must get that branch, got %',
      (SELECT branch_id FROM public.orders WHERE id=o);
  END IF;
END $do$;
$t1$, '771 single-branch shop: order is stamped with its only branch');

SELECT lives_ok($t2$
DO $do$
DECLARE c uuid := (SELECT v FROM _771_fx WHERE k='c'); m2 uuid := (SELECT v FROM _771_fx WHERE k='m2');
  o uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m2,'pending','pending','cash',90,15,105);
  IF (SELECT branch_id FROM public.orders WHERE id=o) IS NOT NULL THEN
    RAISE EXCEPTION '771: a shop with two branches must NOT be guessed, got %',
      (SELECT branch_id FROM public.orders WHERE id=o);
  END IF;
END $do$;
$t2$, '771 two-branch shop: branch is left NULL (manager-only, as 442 designed)');

SELECT lives_ok($t3$
DO $do$
DECLARE c uuid := (SELECT v FROM _771_fx WHERE k='c'); m1 uuid := (SELECT v FROM _771_fx WHERE k='m1');
  b2a uuid := (SELECT v FROM _771_fx WHERE k='b2a'); o uuid := gen_random_uuid();
BEGIN
  -- an explicit branch is never overridden; a branch of ANOTHER shop is still refused by 442
  BEGIN
    INSERT INTO public.orders(id,user_id,merchant_id,branch_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o,c,m1,b2a,'pending','pending','cash',90,15,105);
    RAISE EXCEPTION '771: a branch of another merchant must still be refused';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%does not belong to merchant%' THEN RAISE; END IF;
  END;
END $do$;
$t3$, '771 explicit foreign branch is still refused');

SELECT lives_ok($t4$
DO $do$
DECLARE c uuid := (SELECT v FROM _771_fx WHERE k='c'); m1 uuid := (SELECT v FROM _771_fx WHERE k='m1');
  b1 uuid := (SELECT v FROM _771_fx WHERE k='b1'); o uuid := gen_random_uuid();
BEGIN
  -- an inactive branch does not count: with b1 inactive the shop has no active branch
  UPDATE public.branches SET is_active=false WHERE id=b1;
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,'pending','pending','cash',90,15,105);
  IF (SELECT branch_id FROM public.orders WHERE id=o) IS NOT NULL THEN
    RAISE EXCEPTION '771: an inactive branch must not be stamped';
  END IF;
  UPDATE public.branches SET is_active=true WHERE id=b1;
END $do$;
$t4$, '771 inactive branch is not stamped');

SELECT lives_ok($t5$
DO $do$
DECLARE c uuid := (SELECT v FROM _771_fx WHERE k='c'); m1 uuid := (SELECT v FROM _771_fx WHERE k='m1');
  b1 uuid := (SELECT v FROM _771_fx WHERE k='b1'); o uuid := gen_random_uuid(); v_br uuid; v_ok boolean;
BEGIN
  -- the original bug: a cashier bound to the branch could not see the order
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id)
  VALUES (m1,c,'zz771-cashier','771 cashier','cashier',b1);
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,'pending','pending','cash',90,15,105);
  SELECT branch_id INTO v_br FROM public.orders WHERE id=o;
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v_ok := public.staff_can_branch(m1, v_br);
  PERFORM set_config('role','none',true);
  IF NOT v_ok THEN
    RAISE EXCEPTION '771: the branch cashier must be able to see the new order of a single-branch shop';
  END IF;
END $do$;
$t5$, '771 branch cashier passes staff_can_branch on the new order');

-- t7: a stamped order does not block deleting its branch (FK clears)
SELECT lives_ok($t$
DO $do$
DECLARE v_o uuid; v_b uuid;
BEGIN
  SELECT id, branch_id INTO v_o, v_b FROM public.orders
   WHERE branch_id IS NOT NULL ORDER BY created_at DESC LIMIT 1;
  IF v_o IS NULL THEN RETURN; END IF;
  DELETE FROM public.branches WHERE id = v_b;
  IF (SELECT branch_id FROM public.orders WHERE id = v_o) IS NOT NULL THEN
    RAISE EXCEPTION '771: branch_id did not clear when the branch was deleted';
  END IF;
END $do$;
$t$, '771 deleting a branch clears the order branch_id instead of failing');

SELECT * FROM finish();
ROLLBACK;
