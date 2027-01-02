-- 1352: one commission source. The admin edit reaches the deduction, the
-- display and the report; the governorate rate survives in the one source;
-- a rate is never rounded silently; an empty rules table is seeded instead
-- of stopping settlement; a missing rate refuses by name in deduction and
-- display; historical commissions stay in the report after a rate edit;
-- one order is deducted once. Fixtures roll back.

-- ── empty commission_rules: re-applying the migration seeds the defaults
-- from the rates actually being deducted (commission_rates platform rows),
-- so settlement does not stop with COMMISSION_RATE_MISSING. On the
-- pre-1352 guard this database was skipped and the lookup then raised.
BEGIN;
DO $$
BEGIN
  UPDATE public.commission_rates SET rate_pct = 3.25
   WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;
  UPDATE public.commission_rates SET rate_pct = 7.50
   WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL;
  DELETE FROM public.commission_rules;
END $$;
\i supabase/migrations/1352_commission_single_source.sql
DO $$
BEGIN
  ASSERT public._resolve_commission_rate('merchant', NULL, NULL) = 3.25,
    '1352: empty rules table was not seeded from the deducted merchant rate';
  ASSERT public._resolve_commission_rate('driver', NULL, NULL) = 7.50,
    '1352: empty rules table was not seeded from the deducted driver rate';
  ASSERT public.get_commission_rate('provider', NULL, NULL) = 7,
    '1352: empty rules table was not seeded with the provider default';
END $$;
ROLLBACK;

-- ── one person, both legs: individual merchant 2% and individual driver
-- 9% for the SAME uid convert to two typed overrides and neither leg is
-- deducted at the other leg's rate; owner-set individual afterwards moves
-- each leg without overwriting the other. On the pre-fix head the driver
-- insert was skipped behind the merchant rule and the driver leg resolved
-- at 2%.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  bu uuid := gen_random_uuid();  -- both merchant owner and driver
  bm uuid := gen_random_uuid();
  bd uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,bu]) x;
  INSERT INTO public.users(id,email,role)
    SELECT x, x::text||'@example.invalid', 'customer' FROM unnest(ARRAY[ow,bu]) x
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, status, type)
    VALUES (bm, bu, '1352 both-legs merchant', 'active', 'restaurant');
  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
    VALUES (bd, bu, '1352 both-legs driver', true, true, 'verified');
  INSERT INTO public.commission_rates(scope, entity_type, entity_id, rate_pct, set_by)
    VALUES ('individual', 'merchant', bm, 2, ow),
           ('individual', 'driver', bd, 9, ow);
  CREATE TEMP TABLE t1352both AS SELECT ow AS ow_id, bu AS bu_id, bm AS bm_id, bd AS bd_id;
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant', 'driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type', 'merchant', 3, 'EGP', CURRENT_DATE - 30, true),
           ('account_type', 'driver',   7, 'EGP', CURRENT_DATE - 30, true);
END $$;
\i supabase/migrations/1352_commission_single_source.sql
DO $$
DECLARE
  ow uuid; bu uuid; bm uuid; bd uuid; v jsonb;
BEGIN
  SELECT ow_id, bu_id, bm_id, bd_id INTO ow, bu, bm, bd FROM t1352both;
  ASSERT public._resolve_commission_rate('merchant', bm, NULL) = 2,
    '1352: both-legs merchant individual rate did not convert at 2';
  ASSERT public._resolve_commission_rate('driver', bd, NULL) = 9,
    '1352: both-legs driver individual rate was dropped or priced at the merchant rate';
  ASSERT EXISTS (SELECT 1 FROM public.commission_rules
                  WHERE entity_type = 'account' AND entity_key = 'merchant:' || bu::text
                    AND rate = 2 AND is_active),
    '1352: merchant typed override missing after conversion';
  ASSERT EXISTS (SELECT 1 FROM public.commission_rules
                  WHERE entity_type = 'account' AND entity_key = 'driver:' || bu::text
                    AND rate = 9 AND is_active),
    '1352: driver typed override missing after conversion';
  -- Owner-set individual per leg: the second write must not overwrite the first.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.owner_set_individual_rate('merchant', bm, 2.50, '1352 both-legs fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_individual_rate merchant refused: ' || v::text;
  v := public.owner_set_individual_rate('driver', bd, 9.50, '1352 both-legs fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_individual_rate driver refused: ' || v::text;
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', bm, NULL) = 2.50,
    '1352: owner-set driver individual rate overwrote the merchant leg';
  ASSERT public._resolve_commission_rate('driver', bd, NULL) = 9.50,
    '1352: owner-set driver individual rate did not reach the driver leg';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();  -- owner (admin editor)
  mu uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- driver user
  cu uuid := gen_random_uuid();  -- customer
  m1 uuid := gen_random_uuid();  -- merchant
  d1 uuid := gen_random_uuid();  -- driver
  o1 uuid := gen_random_uuid();  -- order: goods 200, delivery fee 15
  gov1 uuid := gen_random_uuid();  -- governorate the fixtures live in
  gov2 uuid := gen_random_uuid();  -- another governorate
  dist uuid := gen_random_uuid();  -- district inside gov1
  v jsonb;
  n integer;
  amt numeric;
  bucket_before numeric;
  driver_bucket_before numeric;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,du,cu]) x;
  INSERT INTO public.users(id,email,role)
    SELECT x, x::text||'@example.invalid', 'customer' FROM unnest(ARRAY[ow,mu,du,cu]) x
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
    (gov1, gov1::text, 'governorate', 'محافظة', 'Gov One', NULL),
    (gov2, gov2::text, 'governorate', 'محافظة', 'Gov Two', NULL),
    (dist, dist::text, 'district', 'حي', 'District', gov1);
  UPDATE public.users SET region_id = dist WHERE id = mu;
  UPDATE public.users SET region_id = gov1 WHERE id = du;
  INSERT INTO public.merchants(id, owner_user_id, name, status, type)
    VALUES (m1, mu, '1352 fixture merchant', 'active', 'restaurant');
  -- 1449: this merchant has no coordinates, so the region a rate lookup receives from _merchant_region is
  -- the country root, not the owner's dist. The region tier of _resolve_commission_rate is therefore
  -- skipped here and the platform row answers - asserted rather than assumed, because the day someone gives
  -- this fixture a pin the tier starts applying and this file would otherwise change meaning silently.
  IF public._merchant_region(m1) IS DISTINCT FROM public._ops_scope_region(NULL) THEN
    RAISE EXCEPTION '1352/1449: a shop with no coordinates must resolve the country root, got %', public._merchant_region(m1);
  END IF;
  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
    VALUES (d1, du, '1352 fixture driver', true, true, 'verified');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, d1, 'delivered', 'pending', 'cash', 200, 15, 215);

  -- Deterministic starting rules (the values CI seeds): merchant 3, driver 7.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant', 'driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type', 'merchant', 3, 'EGP', CURRENT_DATE - 30, true),
           ('account_type', 'driver',   7, 'EGP', CURRENT_DATE - 30, true);
  -- The retired table disagrees on purpose: the deduction must not read it.
  UPDATE public.commission_rates SET rate_pct = 9
   WHERE scope = 'platform' AND entity_type IN ('merchant', 'driver');

  ASSERT public._resolve_commission_rate('merchant', m1, dist) = 3,
    '1352: merchant deduction rate is not the admin rule (3)';
  ASSERT public._resolve_commission_rate('driver', d1, gov1) = 7,
    '1352: driver deduction rate is not the admin rule (7)';

  -- The admin edits both rates; deduction and display follow.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM public.set_commission_rate('account_type', 'merchant', 4);
  PERFORM public.set_commission_rate('account_type', 'driver', 8);
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', m1, dist) = 4,
    '1352: admin merchant edit did not reach the deduction lookup';
  ASSERT public._resolve_commission_rate('driver', d1, gov1) = 8,
    '1352: admin driver edit did not reach the deduction lookup';

  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('merchant');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 4, '1352: merchant display rate is not the edited rule: ' || v::text;

  -- One order, deducted once, at the edited rates:
  -- merchant 4% of goods 200 = 8.00; driver 8% of delivery fee 15 = 1.20.
  PERFORM public._749_post_remittance_commissions(d1, m1, o1, 200);
  PERFORM public._749_post_remittance_commissions(d1, m1, o1, 200);
  SELECT count(*), COALESCE(sum(amount), 0) INTO n, amt
    FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1 AND amt = -8.00,
    format('1352: merchant deducted %s time(s) totalling %s, expected once at -8.00', n, amt);
  SELECT count(*), COALESCE(sum(amount), 0) INTO n, amt
    FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1 AND amt = -1.20,
    format('1352: driver deducted %s time(s) totalling %s, expected once at -1.20', n, amt);

  -- The merchant category cannot split display from deduction: even with a
  -- live service_category rule for the merchant's type, both read the one
  -- merchant rate (590 ignores merchant categories; the deduction now
  -- passes the category exactly as the display does).
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('service_category', 'restaurant', 9, 'EGP', CURRENT_DATE - 30, true);
  ASSERT public._resolve_commission_rate('merchant', m1, dist) = 4,
    '1352: merchant category rule leaked into the deduction lookup';
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('merchant');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 4,
    '1352: merchant category rule leaked into the display: ' || v::text;

  -- The governorate feature lives in the one source: setting it through a
  -- district id keys the governorate, wins over the default in that
  -- governorate only, and the display (which derives the caller's region)
  -- shows the same rate the deduction resolves.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.owner_set_governorate_rate('merchant', dist, 2.50, '1352 fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_governorate_rate refused: ' || v::text;
  v := public.owner_set_governorate_rate('driver', gov1, 6.50, '1352 fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_governorate_rate driver refused: ' || v::text;
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', m1, dist) = 2.50,
    '1352: governorate merchant rate does not win in its governorate';
  ASSERT public._resolve_commission_rate('merchant', m1, gov2) = 4,
    '1352: governorate merchant rate leaked into another governorate';
  ASSERT public._resolve_commission_rate('driver', d1, gov1) = 6.50,
    '1352: governorate driver rate does not win in its governorate';
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('merchant');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 2.50 AND (v->>'is_custom')::boolean,
    '1352: merchant display does not show the governorate rate: ' || v::text;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', du, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('driver');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 6.50 AND (v->>'is_custom')::boolean,
    '1352: driver display does not show the governorate rate: ' || v::text;

  -- A per-account override wins over the governorate rate in the deduction
  -- lookup and the display; the retired owner setters write the same source.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.set_commission_rate('account', mu::text, 5);
    RAISE EXCEPTION '1352: uid-only account override key was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Invalid account key%' THEN RAISE; END IF;
  END;
  PERFORM public.set_commission_rate('account', 'merchant:' || mu::text, 5);
  v := public.owner_set_platform_rate('driver', 6, '1352 fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_platform_rate refused: ' || v::text;
  -- The third copy is no longer writable.
  v := public.owner_update_wallet_settings('{"merchant_commission_pct": 9}'::jsonb);
  ASSERT v->>'code' = 'UNKNOWN_KEY',
    '1352: merchant_wallet_settings commission pct is still writable: ' || v::text;
  v := public.owner_update_wallet_settings('{"delivery_commission_pct": 9}'::jsonb);
  ASSERT v->>'code' = 'UNKNOWN_KEY',
    '1352: merchant_wallet_settings delivery pct is still writable: ' || v::text;
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', m1, dist) = 5,
    '1352: per-account override does not win over the governorate rate';
  ASSERT public._resolve_commission_rate('driver', d1, gov2) = 6,
    '1352: owner_set_platform_rate did not write the one source';
  ASSERT public._resolve_commission_rate('driver', NULL, NULL) = 6,
    '1352: driver default is not the owner-set platform rate';

  -- No silent rounding: a three-decimal rate is refused by both setters,
  -- the stored rate does not move, and the audit records the exact rate
  -- that was stored.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.owner_set_platform_rate('merchant', 3.555, '1352 fixture');
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'RATE_PRECISION',
    '1352: owner setter rounded a three-decimal rate instead of refusing: ' || v::text;
  BEGIN
    PERFORM public.set_commission_rate('account_type', 'merchant', 3.555);
    RAISE EXCEPTION '1352: admin setter rounded a three-decimal rate instead of refusing';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'RATE_PRECISION%' THEN RAISE; END IF;
  END;
  v := public.owner_set_platform_rate('merchant', 4.25, '1352 fixture');
  ASSERT (v->>'ok')::boolean, '1352: owner_set_platform_rate 4.25 refused: ' || v::text;
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', NULL, NULL) = 4.25,
    '1352: merchant default is not the exact owner-set rate';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE actor = ow AND action = 'COMMISSION_RATE_SET'
                    AND (after->>'rate_pct')::numeric = 4.25),
    '1352: audit does not record the exact stored rate';
  ASSERT NOT EXISTS (SELECT 1 FROM public.audit_log
                      WHERE actor = ow AND action IN ('COMMISSION_RATE_SET', 'COMMISSION_RATE_CHANGED')
                        AND COALESCE((after->>'rate_pct')::numeric, (after->>'rate')::numeric) = 3.555),
    '1352: audit recorded a pre-round rate nobody was charged';

  -- The report buckets classify by leg, not by the current rate:
  -- commissions charged at yesterday's rate stay counted after the edit,
  -- and reversed rows stay out.
  bucket_before := public._commission_bucket_amount(now() - interval '1 day', now() + interval '1 day', 'merchant');
  driver_bucket_before := public._commission_bucket_amount(now() - interval '1 day', now() + interval '1 day', 'provider');
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES
    (mu, 'order',        gen_random_uuid(), 100, 3.00, 10, 90, 'EGP', 'settled'),
    (mu, 'order',        gen_random_uuid(), 100, 4.25, 20, 80, 'EGP', 'settled'),
    (mu, 'pos_sale',     gen_random_uuid(), 100, 3.00,  5, 95, 'EGP', 'settled'),
    (mu, 'order',        gen_random_uuid(), 100, 3.00, 99,  1, 'EGP', 'reversed'),
    (du, 'order_driver', gen_random_uuid(), 100, 7.00,  7, 93, 'EGP', 'settled'),
    (du, 'ride',         gen_random_uuid(), 100, 8.00,  3, 97, 'EGP', 'settled'),
    (du, 'order_driver', gen_random_uuid(), 100, 7.00, 50, 50, 'EGP', 'reversed');
  ASSERT public._commission_bucket_amount(now() - interval '1 day', now() + interval '1 day', 'merchant')
         = bucket_before + 35,
    '1352: merchant bucket lost pre-edit commissions or counted reversed rows';
  ASSERT public._commission_bucket_amount(now() - interval '1 day', now() + interval '1 day', 'provider')
         = driver_bucket_before + 10,
    '1352: driver bucket lost pre-edit commissions or counted reversed rows';

  -- A missing rate refuses by name in deduction and display -- never zero,
  -- never a guessed 3/7 -- while the historical report still counts what
  -- was actually charged.
  UPDATE public.commission_rules SET is_active = false
   WHERE (entity_type = 'account_type' AND entity_key = 'merchant')
      OR (entity_type = 'account' AND entity_key IN ('merchant:' || mu::text, mu::text))
      OR (entity_type = 'governorate' AND entity_key = 'merchant:' || gov1::text);
  BEGIN
    PERFORM public._resolve_commission_rate('merchant', m1, dist);
    RAISE EXCEPTION '1352: deduction lookup accepted a missing merchant rate';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'COMMISSION_RATE_MISSING merchant%' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.my_commission_rate('merchant');
    RAISE EXCEPTION '1352: display accepted a missing merchant rate';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'COMMISSION_RATE_MISSING merchant%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  ASSERT public._commission_bucket_amount(now() - interval '1 day', now() + interval '1 day', 'merchant')
         = bucket_before + 35,
    '1352: report bucket changed when the current merchant rule was removed';
END $$;
ROLLBACK;

-- ── canonical keys: an uppercase-uuid key is the same rule, not an unread
-- twin. Readers build account/governorate keys from uuid::text
-- (lowercase) and entity_key is text, so on the pre-fix head
-- set_commission_rate('account', 'merchant:<UPPERCASE-uid>', 5) succeeded
-- and audited while deduction and display fell through to the default,
-- a bare uppercase override re-keyed to an unread typed key, and a
-- pre-existing uppercase typed/governorate rule stayed dormant. Fixed
-- uuids with a-f letters, so upper() really changes the key.
BEGIN;
DO $$
DECLARE
  ow  uuid := 'a1352001-0000-4000-8000-000000000001';  -- owner (admin editor)
  mu  uuid := 'a1352002-0000-4000-8000-000000000002';  -- merchant owner, bare uppercase override
  mu2 uuid := 'a1352003-0000-4000-8000-000000000003';  -- merchant owner, governorate only
  du  uuid := 'a1352004-0000-4000-8000-000000000004';  -- driver user, typed uppercase override
  m1  uuid := 'a1352005-0000-4000-8000-000000000005';
  m2  uuid := 'a1352006-0000-4000-8000-000000000006';
  d1  uuid := 'a1352007-0000-4000-8000-000000000007';
  gov uuid := 'a1352008-0000-4000-8000-000000000008';
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,mu2,du]) x;
  INSERT INTO public.users(id,email,role)
    SELECT x, x::text||'@example.invalid', 'customer' FROM unnest(ARRAY[ow,mu,mu2,du]) x
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
    VALUES (gov, gov::text, 'governorate', 'محافظة', 'Gov Canon', NULL);
  UPDATE public.users SET region_id = gov WHERE id IN (mu, mu2, du);
  INSERT INTO public.merchants(id, owner_user_id, name, status, type) VALUES
    (m1, mu,  '1352 canon merchant',     'active', 'restaurant'),
    (m2, mu2, '1352 canon merchant two', 'active', 'restaurant');
  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
    VALUES (d1, du, '1352 canon driver', true, true, 'verified');
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant', 'driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type', 'merchant', 3, 'EGP', CURRENT_DATE - 30, true),
           ('account_type', 'driver',   7, 'EGP', CURRENT_DATE - 30, true),
           -- Pre-existing uppercase keys, as the old setter stored them.
           ('account',     upper(mu::text),               2,    'EGP', CURRENT_DATE - 30, true),
           ('account',     'driver:' || upper(du::text),  9,    'EGP', CURRENT_DATE - 30, true),
           ('governorate', 'merchant:' || upper(gov::text), 2.50, 'EGP', CURRENT_DATE - 30, true);
  CREATE TEMP TABLE t1352canon AS
    SELECT ow AS ow_id, mu AS mu_id, mu2 AS mu2_id, du AS du_id,
           m1 AS m1_id, m2 AS m2_id, d1 AS d1_id, gov AS gov_id;
END $$;
\i supabase/migrations/1352_commission_single_source.sql
DO $$
DECLARE
  ow uuid; mu uuid; mu2 uuid; du uuid; m1 uuid; m2 uuid; d1 uuid; gov uuid; v jsonb;
BEGIN
  SELECT ow_id, mu_id, mu2_id, du_id, m1_id, m2_id, d1_id, gov_id
    INTO ow, mu, mu2, du, m1, m2, d1, gov FROM t1352canon;
  -- Re-applying the migration canonicalised every pre-existing key: the
  -- bare uppercase override re-keyed to a readable typed key, the typed
  -- uppercase override and the uppercase governorate rule now resolve.
  ASSERT public._resolve_commission_rate('merchant', m1, gov) = 2,
    '1352: bare uppercase override did not re-key to a readable typed key';
  ASSERT public._resolve_commission_rate('driver', d1, gov) = 9,
    '1352: pre-existing uppercase typed override is still unread';
  ASSERT public._resolve_commission_rate('merchant', m2, gov) = 2.50,
    '1352: pre-existing uppercase governorate rule is still unread';
  ASSERT NOT EXISTS (SELECT 1 FROM public.commission_rules
                      WHERE entity_type IN ('account', 'governorate') AND is_active
                        AND entity_key <> lower(entity_key)),
    '1352: an active account/governorate key survived non-canonical';

  -- An uppercase account set edits the rule the deduction and the
  -- display read, and stores/audits the canonical key.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM public.set_commission_rate('account', 'merchant:' || upper(mu::text), 5);
  PERFORM public.set_commission_rate('governorate', 'merchant:' || upper(gov::text), 2.75);
  PERFORM public.set_commission_rate('governorate', 'driver:' || upper(gov::text), 6.50);
  RESET ROLE;
  ASSERT public._resolve_commission_rate('merchant', m1, gov) = 5,
    '1352: uppercase account set did not reach the deduction lookup';
  ASSERT public._resolve_commission_rate('merchant', m2, gov) = 2.75,
    '1352: uppercase governorate set did not reach the deduction lookup';
  ASSERT EXISTS (SELECT 1 FROM public.commission_rules
                  WHERE entity_type = 'account' AND entity_key = 'merchant:' || mu::text
                    AND rate = 5 AND is_active),
    '1352: uppercase account set did not store the canonical key';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE actor = ow AND action = 'COMMISSION_RATE_CHANGED'
                    AND after->>'entity_key' = 'merchant:' || mu::text
                    AND (after->>'rate')::numeric = 5),
    '1352: audit does not record the canonical key that was stored';
  ASSERT NOT EXISTS (SELECT 1 FROM public.commission_rules
                      WHERE entity_type IN ('account', 'governorate') AND is_active
                        AND entity_key <> lower(entity_key)),
    '1352: an uppercase set stored a non-canonical key';

  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('merchant');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 5 AND (v->>'is_custom')::boolean,
    '1352: merchant display does not show the uppercase-set rate: ' || v::text;
  PERFORM set_config('request.jwt.claim.sub', mu2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mu2, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('merchant');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 2.75 AND (v->>'is_custom')::boolean,
    '1352: merchant display does not show the uppercase governorate rate: ' || v::text;

  -- The driver governorate set above was masked by the per-account
  -- override; with the override off it is the deducted/displayed rate.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account' AND entity_key = 'driver:' || du::text;
  ASSERT public._resolve_commission_rate('driver', d1, gov) = 6.50,
    '1352: uppercase driver governorate set did not reach the deduction lookup';
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', du, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  v := public.my_commission_rate('driver');
  RESET ROLE;
  ASSERT (v->>'rate')::numeric = 6.50 AND (v->>'is_custom')::boolean,
    '1352: driver display does not show the uppercase governorate rate: ' || v::text;
END $$;
ROLLBACK;
