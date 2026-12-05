p = 'supabase/tests/888_one_commission_resolver_test.sql'
s = open(p).read()

# 1. regions fixture: the table has no name column and needs code + name_ar
old = """  INSERT INTO public.regions(id, name, type, parent_region_id) VALUES (city, '888 city', 'city', rg)
    ON CONFLICT (id) DO NOTHING;"""
new = """  INSERT INTO public.regions(id, code, type, parent_region_id, name_ar)
    VALUES (city, '888-city', 'city', rg, '888 city')
    ON CONFLICT (id) DO NOTHING;"""
assert s.count(old) == 1, 'regions anchor'
s = s.replace(old, new)

# 2. two-shop ambiguity case, after F and before G
old = """  -- G: nothing anywhere, so the compiled default answers"""
new = """  -- H: an owner with two shops must never have one shop's rate land on the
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

  -- G: nothing anywhere, so the compiled default answers"""
assert s.count(old) == 1, 'G anchor'
s = s.replace(old, new)

# 3. drop the driver platform row before the default-level assertion
old = """  -- the explanation names the scope that answered, so a disputed charge can be"""
new = """  -- the captain platform row has to go too: left in place it answers at
  -- platform_rate 7.5 and the default-level assertion below would be wrong
  DELETE FROM public.commission_rates WHERE entity_type = 'driver';

  -- the explanation names the scope that answered, so a disputed charge can be"""
assert s.count(old) == 1, 'level anchor'
s = s.replace(old, new)

# declare m3
old = """  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();"""
new = """  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();"""
assert s.count(old) == 1, 'declare anchor'
s = s.replace(old, new)

open(p, 'w').write(s)
print('test edited')
