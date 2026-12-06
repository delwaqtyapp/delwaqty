-- 888: one commission resolver, reading both rate tables at every scope.
-- Run after 888. Fixtures rolled back.
--
-- The point of the file is the promise: an account that has a rate in
-- commission_rules keeps exactly that rate, because the resolver reads
-- commission_rules first at every scope it can express, and commission_rates
-- only where the rules table has nothing.
--
--   A. an account rule (rules) beats an individual rate row (rates)
--   B. the governorate value comes from commission_rates, because
--      commission_rules has no column saying which account type a governorate
--      row is for - reading it there would hand a merchant's rate to captains
--   C. a captain with no overrides gets the platform rule
--   D. the user-id entry point finds the same account rule as the row-id one
--   E. get_commission_rate delegates, so the screen and settlement agree
--   F. with the rules inactive, the rate rows take over
--   G. with nothing anywhere, nothing answers and the money refuses
--
-- Without 888, A returns 5 (the rate row) and D returns NULL: settlement would
-- charge a different rate from the one the app shows.

BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();
  mu uuid := gen_random_uuid(); mu2 uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  rg uuid; city uuid := gen_random_uuid();
  v numeric;
  j jsonb;
BEGIN
  SELECT id INTO rg FROM public.regions WHERE type = 'governorate' ORDER BY id LIMIT 1;
  ASSERT rg IS NOT NULL, '888 fixture: no governorate region to test with';
  INSERT INTO public.regions(id, code, type, parent_region_id, name_ar)
    VALUES (city, '888-city', 'city', rg, '888 city')
    ON CONFLICT (id) DO NOTHING;

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,mu2,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010006'||lpad((row_number() over ())::text,5,'0'),
           CASE WHEN x = ow THEN NULL ELSE city END
    FROM unnest(ARRAY[ow,mu,mu2,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open, type)
    VALUES (m1, mu, '888 Fixture One', 15, 20, 'active', true, 'restaurant'),
           (m2, mu2, '888 Fixture Two', 15, 20, 'active', true, 'restaurant');
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1, du, '888 Fixture Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- the platform values, in both tables, deliberately different so the test can
  -- tell which one answered
  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver') AND scope IN ('platform','governorate','individual')
    AND (entity_id IS NULL OR entity_id IN (m1, m2, d1, rg));
  INSERT INTO public.commission_rates(scope, entity_type, entity_id, rate_pct, set_by, reason)
    VALUES ('platform','merchant',NULL,3.5,ow,'888 test'),
           ('platform','driver',NULL,7.5,ow,'888 test'),
           ('governorate','merchant',rg,2,ow,'888 test'),
           ('individual','merchant',m1,5,ow,'888 test');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,description)
    VALUES ('account_type','merchant',3,'888 test'),
           ('account_type','driver',7,'888 test'),
           ('account',mu::text,4.5,'888 test');

  -- A: the account rule wins over the individual rate row
  SELECT public._resolve_commission_rate('merchant', m1, rg) INTO v;
  ASSERT v = 4.5, '888/A: the account rule must win over the individual rate row, got '||coalesce(v::text,'NULL');

  -- B: no rule for this merchant, so the governorate rate row answers
  SELECT public._resolve_commission_rate('merchant', m2, rg) INTO v;
  ASSERT v = 2, '888/B: the governorate rate row answers when no rule exists, got '||coalesce(v::text,'NULL');

  -- C: a captain with no override gets the platform rule
  SELECT public._resolve_commission_rate('driver', d1, rg) INTO v;
  ASSERT v = 7, '888/C: the captain must read the platform rule (7), got '||coalesce(v::text,'NULL');

  -- D: the user-id entry point agrees with the row-id one
  SELECT public._resolve_commission_rate('merchant', NULL, NULL, mu, NULL) INTO v;
  ASSERT v = 4.5, '888/D: the user-id call must find the same rule, got '||coalesce(v::text,'NULL');

  -- E: get_commission_rate is the same reader
  SELECT public.get_commission_rate('merchant', NULL, mu) INTO v;
  ASSERT v = 4.5, '888/E: get_commission_rate must delegate to the resolver, got '||coalesce(v::text,'NULL');

  -- F: with the rules inactive, the rate rows take over
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type IN ('account','account_type') AND (entity_key = mu::text OR entity_key IN ('merchant','driver'));
  SELECT public._resolve_commission_rate('merchant', m2, rg) INTO v;
  ASSERT v = 2, '888/F: the governorate rate row answers with the rules inactive, got '||coalesce(v::text,'NULL');
  SELECT public._resolve_commission_rate('merchant', m1, rg) INTO v;
  ASSERT v = 5, '888/F: the individual rate row answers with the rules inactive, got '||coalesce(v::text,'NULL');

  -- H: an owner with two shops must never have one shop's rate land on the
  -- other. m1 was created first and carries an individual row of 5; a user-id
  -- call for mu must answer from the platform row, not from m1.
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open, type)
    VALUES (m3, mu, '888 Fixture Three', 15, 20, 'active', true, 'restaurant');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mu, NULL)->>'level' = 'platform_rate',
    '888/H: a two-shop owner resolved from the user id must come from the platform level, got '
      || coalesce(public._commission_rate_resolution('merchant', NULL, NULL, mu, NULL)::text, 'NULL');
  ASSERT (public._commission_rate_resolution('merchant', NULL, NULL, mu, NULL)->>'rate')::numeric = 3.5,
    '888/H: and must not carry the other shop individual rate, got '
      || coalesce(public._commission_rate_resolution('merchant', NULL, NULL, mu, NULL)->>'rate', 'NULL');
  ASSERT (public._commission_rate_resolution('merchant', m1, NULL)->>'rate')::numeric = 5,
    '888/H: a shop passed by row must keep its own rate, got '
      || coalesce(public._commission_rate_resolution('merchant', m1, NULL)->>'rate', 'NULL');

  -- G: nothing anywhere, so nothing answers, and the money refuses
  -- The compiled 3 and 7 are gone (owner ruling relayed by main 2026-12-06
  -- 03:15): a merchant with no rate that anyone set must not be charged at a
  -- rate nobody set. The reader reports the miss, and the refusing entry point
  -- is where it becomes an error the transaction rolls back on.
  DELETE FROM public.commission_rates WHERE entity_type = 'merchant' AND (entity_id IS NULL OR entity_id IN (m1, m2, rg));
  SELECT public._resolve_commission_rate('merchant', m2, rg) INTO v;
  ASSERT v IS NULL, '888/G: with no configured row the resolver must answer no rate, got '||coalesce(v::text,'NULL');
  ASSERT public._commission_rate_resolution('merchant', m2, rg)->>'level' = 'none',
    '888/G: with no configured row the level must be none, got '
      ||coalesce(public._commission_rate_resolution('merchant', m2, rg)->>'level','NULL');
  DECLARE v_msg text;
  BEGIN
    PERFORM public._require_commission_rate('merchant', m2, rg);
    RAISE EXCEPTION '888/G: the money resolver charged a merchant with no configured rate';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    IF v_msg LIKE '888/G%' THEN RAISE; END IF;
    ASSERT v_msg LIKE '749: no platform commission rate for merchant%', '888/G: wrong error: '||v_msg;
  END;

  -- and the screen reports the individual rate row as custom, so what it shows
  -- is what settlement charges
  PERFORM set_config('request.jwt.claim.sub', mu2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu2,'role','authenticated')::text, true);
  INSERT INTO public.commission_rates(scope, entity_type, entity_id, rate_pct, set_by, reason)
    VALUES ('individual','merchant',m2,6,ow,'888 test');
  -- the captain platform row has to go too: left in place it answers at
  -- platform_rate 7.5 and the default-level assertion below would be wrong
  DELETE FROM public.commission_rates WHERE entity_type = 'driver';

  -- the explanation names the scope that answered, so a disputed charge can be
  -- read off the level instead of from the resolver's code
  -- G left m1 with nothing at all: its account rule and the merchant platform
  -- rules are inactive, and the platform, governorate and m1's own rate rows
  -- were deleted above. The assertion names that one answer rather than a set of
  -- acceptable ones, because 'default' used to be in this list and is exactly
  -- what the compiled 3 and 7 used to answer; a level set wide enough to hold
  -- both would not have caught their removal.
  ASSERT public._commission_rate_resolution('merchant', m1, rg)->>'level' = 'none',
    '888: m1 has no rule and no rate row left, so the level must be none, got '||coalesce(public._commission_rate_resolution('merchant', m1, rg)->>'level','NULL');
  ASSERT public._commission_rate_resolution('driver', d1, rg)->>'level' = 'none',
    '888: the captain after the deletes must report no rate, got '
      ||coalesce(public._commission_rate_resolution('driver', d1, rg)->>'level','NULL');
  -- a type with no stated rate answers none here, and the money path is where
  -- that turns loud (595's COMMISSION_RATE_MISSING)
  ASSERT public._commission_rate_resolution('nosuchtype', NULL, NULL)->>'rate' IS NULL,
    '888: a type with no stated rate must not answer a rate, got '||coalesce(public._commission_rate_resolution('nosuchtype', NULL, NULL)::text,'NULL');
  ASSERT public._commission_rate_resolution('nosuchtype', NULL, NULL)->>'level' = 'none',
    '888: a type with no stated rate must report level none, got '||coalesce(public._commission_rate_resolution('nosuchtype', NULL, NULL)->>'level','NULL');

  j := public.my_commission_rate('merchant');
  ASSERT (j->>'is_custom')::boolean, '888: an individual rate row must show as custom: '||j::text;
  ASSERT (j->>'rate')::numeric = 6, '888: the screen must show the rate settlement charges, got '||j::text;
END $$;

ROLLBACK;
