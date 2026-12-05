-- pgTAP for migration 777: the merchant statement pages without changing a total.
BEGIN;
SELECT plan(6);

SELECT lives_ok($setup$
DO $do$
DECLARE mo uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,cu]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','777 fixture','customer' FROM unnest(ARRAY[mo,cu]) z
  ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'merchant' WHERE id = mo;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'777 shop','grocery','active',true,0,0,15);
  INSERT INTO public.orders(user_id,merchant_id,merchant_name,status,payment_status,payment_method,
                            subtotal,delivery_fee,discount,total_amount,created_at)
  -- Fixed Cairo noon, not "now() minus a few minutes": a run that starts just
  -- after midnight would put two of the three orders on the previous date and
  -- the page assertions would fail with pagination working perfectly.
  SELECT cu, m1, '777 shop', 'delivered', 'paid', 'cash', 50, 15, 0, 65,
         ((((now() AT TIME ZONE 'Africa/Cairo')::date)::timestamp + interval '12 hours')
            AT TIME ZONE 'Africa/Cairo') - (n || ' minutes')::interval
    FROM generate_series(1, 3) n;
  CREATE TEMP TABLE _777_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _777_fx VALUES ('mo',mo),('cu',cu),('m1',m1);
END $do$;
$setup$, '777 SETUP');

SELECT lives_ok($t2$
DO $do$
DECLARE mo uuid := (SELECT v FROM _777_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _777_fx WHERE k='m1');
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date; v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d, 2, 0);
  IF jsonb_array_length(v -> 'orders') <> 2 THEN
    RAISE EXCEPTION '777: the first page returned % rows, expected 2', jsonb_array_length(v -> 'orders');
  END IF;
  IF (v -> 'page' ->> 'has_more')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '777: has_more is false with a second page waiting';
  END IF;
  IF (v -> 'page' ->> 'next_offset')::int IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION '777: next_offset is %, expected 2', v -> 'page' ->> 'next_offset';
  END IF;
  IF (v -> 'totals' ->> 'orders')::int <> 3 THEN
    RAISE EXCEPTION '777: totals.orders is %, expected 3 on a two-row page', v -> 'totals' ->> 'orders';
  END IF;
END $do$;
$t2$, '777 the first page returns its rows, points at the next page, and keeps the totals whole');

SELECT lives_ok($t3$
DO $do$
DECLARE mo uuid := (SELECT v FROM _777_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _777_fx WHERE k='m1');
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date; v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d, 2, 2);
  IF jsonb_array_length(v -> 'orders') <> 1 THEN
    RAISE EXCEPTION '777: the second page returned % rows, expected 1', jsonb_array_length(v -> 'orders');
  END IF;
  IF (v -> 'page' ->> 'has_more')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '777: has_more is true on the last page';
  END IF;
  IF (v -> 'page' ->> 'next_offset') IS NOT NULL THEN
    RAISE EXCEPTION '777: the last page still offers a next page';
  END IF;
END $do$;
$t3$, '777 the second page finishes the statement and offers no next page');

SELECT lives_ok($t4$
DO $do$
DECLARE mo uuid := (SELECT v FROM _777_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _777_fx WHERE k='m1');
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date; v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d, 2, 99);
  IF jsonb_array_length(v -> 'orders') <> 0 THEN
    RAISE EXCEPTION '777: an offset past the end returned rows';
  END IF;
  IF (v -> 'page' ->> 'has_more')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '777: an offset past the end still claims more';
  END IF;
  IF (v -> 'page' ->> 'total')::int <> 3 THEN
    RAISE EXCEPTION '777: total is %, expected 3 even past the end', v -> 'page' ->> 'total';
  END IF;
END $do$;
$t4$, '777 an offset past the end is an empty page, not an error');

SELECT lives_ok($t5$
DO $do$
DECLARE mo uuid := (SELECT v FROM _777_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _777_fx WHERE k='m1');
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date; v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d);
  IF jsonb_array_length(v -> 'orders') <> 3 THEN
    RAISE EXCEPTION '777: a three-argument call returned % rows, expected the default page of 3',
      jsonb_array_length(v -> 'orders');
  END IF;
END $do$;
$t5$, '777 a three-argument call still works on the defaulted page');

-- tguard: the permission guards, proved negatively. 652 threaded the merchant's
-- own region into FINANCIAL_VIEW; the rewrite of this function must not lose it.
SELECT lives_ok($tguard$
DO $do$
DECLARE ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  cu uuid := gen_random_uuid(); ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid();
  ma uuid := gen_random_uuid(); mb uuid := gen_random_uuid();
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v jsonb; v_err text; v_allowed boolean;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid'
    FROM unnest(ARRAY[ow,ad,mu,cu]) z;
  INSERT INTO public.users(id,email,role) SELECT z, z::text||'@example.invalid','customer'
    FROM unnest(ARRAY[ow,ad,mu,cu]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner'    WHERE id=ow;
  UPDATE public.users SET role='admin'    WHERE id=ad;
  UPDATE public.users SET role='merchant' WHERE id=mu;
  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES
    (ra,'ZZ777A','area','777A','zz777A'), (rb,'ZZ777B','area','777B','zz777B');
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (ra,3,ST_Multi(ST_GeomFromText('POLYGON((9.9 9.9,10.1 9.9,10.1 10.1,9.9 10.1,9.9 9.9))',4326)),'zz777','zz777-a'),
    (rb,3,ST_Multi(ST_GeomFromText('POLYGON((19.9 19.9,20.1 19.9,20.1 20.1,19.9 20.1,19.9 19.9))',4326)),'zz777','zz777-b');
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (ad,ra,'self'),(ad,rb,'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ad,'FINANCIAL_VIEW',rb,ow);
  INSERT INTO public.merchants(id,owner_user_id,name,status,latitude,longitude) VALUES
    (ma,mu,'777 merchant A','active',10.0,10.0),
    (mb,mu,'777 merchant B','active',20.0,20.0);
  IF public._merchant_region_id(ma) IS DISTINCT FROM ra OR public._merchant_region_id(mb) IS DISTINCT FROM rb THEN
    RAISE EXCEPTION '777: the fixture regions did not resolve (% / %)',
      public._merchant_region_id(ma), public._merchant_region_id(mb);
  END IF;

  -- a signed-in stranger who owns nothing here
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_allowed := false; v_err := NULL;
  BEGIN
    PERFORM public.merchant_statement(ma, d, d);
    v_allowed := true;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role','none',true);
  IF v_allowed THEN
    RAISE EXCEPTION '777: a signed-in stranger read a merchant statement';
  END IF;
  IF v_err NOT LIKE '%FORBIDDEN%' THEN
    RAISE EXCEPTION '777: a stranger was refused with % instead of FORBIDDEN', v_err;
  END IF;

  -- an admin whose FINANCIAL_VIEW is scoped to region B, asking about region A
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v_allowed := false; v_err := NULL;
  BEGIN
    PERFORM public.merchant_statement(ma, d, d);
    v_allowed := true;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role','none',true);
  IF v_allowed THEN
    RAISE EXCEPTION '777: a region-B financial grant read a region-A merchant statement';
  END IF;
  IF v_err NOT LIKE '%FORBIDDEN%' THEN
    RAISE EXCEPTION '777: the wrong-region admin was refused with % instead of FORBIDDEN', v_err;
  END IF;

  -- and the same admin, on the merchant in his own region, still reads it
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_statement(mb, d, d);
  PERFORM set_config('role','none',true);
  IF v->'page' IS NULL THEN
    RAISE EXCEPTION '777: the in-region admin was refused his own region: %', v::text;
  END IF;
END $do$;
$tguard$, '777 the statement keeps 652''s region-aware guard (stranger and wrong-region admin refused)');

SELECT * FROM finish();
