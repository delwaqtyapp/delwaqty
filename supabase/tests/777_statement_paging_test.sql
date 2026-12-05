-- pgTAP for migration 777: the merchant statement pages without changing a total.
BEGIN;
SELECT plan(5);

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
  SELECT cu, m1, '777 shop', 'delivered', 'paid', 'cash', 50, 15, 0, 65, now() - (n || ' minutes')::interval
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

SELECT * FROM finish();
