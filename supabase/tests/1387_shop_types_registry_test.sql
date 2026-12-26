-- Suite for migration 1387 (shop-types registry, phase 2).
-- DISPOSABLE-DATABASE-ONLY. Synthetic fixtures, rolled back.
--
-- Red-before-green: this file landed first, alone, and failed on the
-- pre-1387 server - every section names the bad state it plants and the
-- refusal that must replace it. On master 294d6e1b (1381 applied):
--   * 'petshop' is refused as TYPE_NOT_CASHIER with no spelling hint (T1
--     wants UNKNOWN_SHOP_TYPE + did_you_mean petShop);
--   * there is no shop_types registry, no shop_types_list, and a type
--     outside the 46 cannot be stored at all (T2/T4);
--   * approval into a brand-new type is refused by name (T4 wants the
--     registry row, the flip and the customer category in one decision).
-- With 1387 applied the same assertions are the green state. The
-- code-review fixes (D2-D4) carry their own red: on the pre-fix 1387
-- head the T11 surface flip is accepted, the T11 replay meets
-- SHOP_TYPE_INACTIVE, and T5's RPC-planted flags activate a pharmacy
-- catalog category; each fix commit turns its section green.
--
-- Sections map to the design's T1-T10 (shop-types-registry-design
-- 2026-12-14, section 5):
--   T1 unknown spelling refused loudly, hint names the real key
--   T2 the offered list is the registry list; every live cashier type
--      creates a shop the 445 staff gates accept
--   T3 an 'other'-typed shop sells nothing through the staff gates;
--      the 1381 request path (shop sells as 'general' while pending)
--      is the merged phase-1 behaviour and is pinned as-is
--   T4 full cycle: request -> approval creates the type -> list, shop,
--      staff shift, customer category, default units, preset
--   T5 registry flags cannot open the pharmacy surfaces (1355/1366)
--   T6 rollback refuses over post-registry shops, then restores 1207
--   T7 writes are RPC-only; reads are public; owners see only their own
--   T8 server half: a stale client list meets loud refusals, never a
--      silent store (the POS offline half is phase B, ShopTypesTests)
--   T9 the two partition functions answer exactly as before on the 46
--   T10 presets apply only to their type and re-apply as a no-op
--   T11 registry edits cannot break running shops: surface is
--       immutable on an existing key, and deactivation keeps the
--       idempotent create replay (code-review D3/D4)
--   T12 a key matching 1366's medicine category pattern cannot be
--       registered by either write path (security review)
--
-- Owner-sale reading for T3 (design asked for the path to be read
-- first): pos_create_sale (1000) carries no is_cashier_type gate - it
-- gates on license and merchant status - so an owner POS sale is not
-- type-gated today, before or after 1387. The staff gates are the
-- type-gated sale path and T3 proves them. Changing pos_create_sale
-- is outside this migration's design boundary (money paths unchanged).
BEGIN;

CREATE TEMP TABLE zz1387 (
  admin_id uuid, refused uuid, requester uuid, sugar_owner uuid,
  staff_owner uuid, staff_cashier uuid, staff_merchant uuid,
  staff_branch uuid, staff_product uuid, sugar_cashier uuid,
  ph_owner uuid, ph_merchant uuid, ph_customer uuid,
  req_id uuid, sugar_shop uuid, ph_admin uuid
);
INSERT INTO zz1387 SELECT gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid();

CREATE TEMP TABLE zz1387_types (type text PRIMARY KEY, uid uuid NOT NULL, shop uuid);
INSERT INTO zz1387_types (type, uid)
SELECT t, gen_random_uuid() FROM unnest(ARRAY[
  'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
  'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood',
  'dairy','spices','general','electronics','mobile','fashion','clothing',
  'shoes','accessories','perfumes','flowers','petShop','furniture','home',
  'advertising']) AS t;

GRANT SELECT ON zz1387 TO authenticated, anon;
GRANT SELECT, UPDATE ON zz1387_types TO authenticated;

INSERT INTO auth.users(id, email)
  SELECT uid, 'zz1387.' || lower(type) || '@example.invalid' FROM zz1387_types
  UNION ALL SELECT refused, 'zz1387.refused@example.invalid' FROM zz1387
  UNION ALL SELECT requester, 'zz1387.requester@example.invalid' FROM zz1387
  UNION ALL SELECT sugar_owner, 'zz1387.sugar@example.invalid' FROM zz1387
  UNION ALL SELECT staff_owner, 'zz1387.staffowner@example.invalid' FROM zz1387
  UNION ALL SELECT staff_cashier, 'zz1387.cashier@example.invalid' FROM zz1387
  UNION ALL SELECT sugar_cashier, 'zz1387.sugarcashier@example.invalid' FROM zz1387
  UNION ALL SELECT ph_owner, 'zz1387.phowner@example.invalid' FROM zz1387
  UNION ALL SELECT ph_customer, 'zz1387.phcustomer@example.invalid' FROM zz1387;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT admin_id, 'zz1387.admin@example.invalid', '{"user_type":"owner"}'::jsonb FROM zz1387;
INSERT INTO auth.users(id, email)
  SELECT ph_admin, 'zz1387.phadmin@example.invalid' FROM zz1387;

UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT uid FROM zz1387_types)
    OR id IN (SELECT refused FROM zz1387 UNION SELECT requester FROM zz1387
              UNION SELECT sugar_owner FROM zz1387 UNION SELECT staff_owner FROM zz1387
              UNION SELECT staff_cashier FROM zz1387 UNION SELECT sugar_cashier FROM zz1387
              UNION SELECT ph_owner FROM zz1387
              UNION SELECT ph_customer FROM zz1387);
UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
 WHERE id IN (SELECT admin_id FROM zz1387);
-- The pharmacy delegate: PHARMACY_LICENSE_APPROVE is owner-only to
-- grant and self-grants are refused, so the owner grants it to this
-- second admin, who decides (the 1355 pattern). The 1382 decide
-- predicate also demands region footprint; the fixture merchant
-- carries no coordinates, so an assignment at all is what the
-- delegate needs beside his unscoped grant.
UPDATE public.users SET role = 'admin', account_status = 'active'
 WHERE id IN (SELECT ph_admin FROM zz1387);
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT ph_admin, admin_id, true, admin_id FROM zz1387;
INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES ('13870000-0000-0000-0000-0000000000aa', 'T1387R', 'governorate', 'اختبار ١٣٨٧', 'T1387 root')
  ON CONFLICT (id) DO NOTHING;
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT ph_admin, '13870000-0000-0000-0000-0000000000aa', 'descendants', admin_id FROM zz1387
  ON CONFLICT DO NOTHING;

UPDATE public.platform_settings
   SET feature_flags = COALESCE(feature_flags, '{}'::jsonb)
     || '{"cashier_mode_mobile":true,"staff_accounts":true,"merchant_presets":true}'::jsonb
 WHERE id = 'default';

-- ─── S0: objects, grants, registry shape ─────────────────────────────
DO $$
BEGIN
  ASSERT to_regclass('public.shop_types') IS NOT NULL, 'S0: shop_types missing';
  ASSERT to_regclass('public.shop_type_presets') IS NOT NULL, 'S0: shop_type_presets missing';
  ASSERT to_regprocedure('public.shop_types_list(text)') IS NOT NULL, 'S0: shop_types_list missing';
  ASSERT to_regprocedure('public.admin_upsert_shop_type(text,text,text,text,text,text,integer,boolean,boolean,text,text[],text,text[])') IS NOT NULL,
    'S0: admin_upsert_shop_type missing';
  ASSERT to_regprocedure('public.admin_upsert_shop_type_preset(text,text,jsonb,boolean)') IS NOT NULL,
    'S0: admin_upsert_shop_type_preset missing';
  ASSERT to_regprocedure('public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)') IS NOT NULL,
    'S0: extended admin_decide_shop_type_request missing';
  ASSERT (SELECT count(*) FROM public.shop_types WHERE created_via = 'seed') = 46,
    'S0: registry must carry the 46 inherited keys';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'merchants_type_fkey'
                    AND conrelid = 'public.merchants'::regclass AND contype = 'f'),
    'S0: merchants.type must reference the registry';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_constraint
                      WHERE conname = 'merchants_type_check'
                        AND conrelid = 'public.merchants'::regclass),
    'S0: the written CHECK must be gone';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.shop_types'::regclass),
    'S0: shop_types must have row security on';
  ASSERT NOT has_table_privilege('anon', 'public.shop_types', 'INSERT'),
    'S0: anon must not write shop_types';
  ASSERT NOT has_table_privilege('authenticated', 'public.shop_types', 'UPDATE'),
    'S0: authenticated must not write shop_types directly';
  ASSERT has_table_privilege('anon', 'public.shop_types', 'SELECT'),
    'S0: the catalog is public to read';
  ASSERT public._valid_permission('SHOP_TYPES_MANAGE'), 'S0: SHOP_TYPES_MANAGE must be valid';
  ASSERT public._owner_only_permission('SHOP_TYPES_MANAGE'),
    'S0: SHOP_TYPES_MANAGE must be owner-only to grant';
  ASSERT (SELECT gate_kind FROM public.shop_types WHERE key = 'pharmacy') = 'pharmacy_license',
    'S0: pharmacy must declare its gate';
  ASSERT (SELECT customer_visible FROM public.shop_types WHERE key = 'pharmacy') = false,
    'S0: pharmacy seed must not claim customer visibility';
END $$;

-- ─── T9: the partition answers exactly as 1207/445 did ───────────────
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood',
    'dairy','spices','general','electronics','mobile','fashion','clothing',
    'shoes','accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'] LOOP
    ASSERT public.is_cashier_type(t), 'T9: ' || t || ' must stay a cashier type';
    ASSERT NOT public.is_simple_service_type(t), 'T9: ' || t || ' must not be simple-service';
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'service','home_services','plumbing','electrical','cleaning','handyman',
    'carpentry','ac_maintenance','painting','pest_control',
    'appliance_repair','doctor','clinic','other','gas','carwash','fitness'] LOOP
    ASSERT public.is_simple_service_type(t), 'T9: ' || t || ' must stay simple-service';
    ASSERT NOT public.is_cashier_type(t), 'T9: ' || t || ' must not be cashier';
  END LOOP;
  ASSERT NOT public.is_cashier_type(NULL), 'T9: NULL fails closed';
  ASSERT NOT public.is_simple_service_type(NULL), 'T9: NULL fails closed';
  ASSERT NOT public.is_cashier_type('bogus'), 'T9: unknown fails closed';
  ASSERT NOT public.is_simple_service_type('bogus'), 'T9: unknown fails closed';
  ASSERT NOT public.is_cashier_type('petshop'), 'T9: petshop is not petShop';
  ASSERT (SELECT count(*) FROM public.shop_types WHERE surface = 'cashier') = 29,
    'T9: registry cashier count must be 29';
  ASSERT (SELECT count(*) FROM public.shop_types WHERE surface = 'simple_service') = 17,
    'T9: registry simple-service count must be 17';
END $$;

-- ─── T1: unknown spellings are refused loudly, with the hint ─────────
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := (SELECT refused FROM zz1387);
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  r := public.cashier_create_shop('محل حيوانات', 'petshop');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
    'T1: petshop must be UNKNOWN_SHOP_TYPE: ' || r::text;
  ASSERT r->>'did_you_mean' = 'petShop',
    'T1: the hint must name petShop: ' || r::text;

  r := public.cashier_create_shop('محل', 'zz_no_such_type');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
    'T1: a garbage type must be UNKNOWN_SHOP_TYPE: ' || r::text;
  ASSERT r->'did_you_mean' = 'null'::jsonb,
    'T1: garbage gets no hint: ' || r::text;

  r := public.cashier_create_shop('محل', 'other');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'TYPE_NOT_CASHIER',
    'T1: other is known but not cashier: ' || r::text;
  r := public.cashier_create_shop('محل', 'plumbing');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'TYPE_NOT_CASHIER',
    'T1: plumbing is known but not cashier: ' || r::text;

  r := public.cashier_create_shop('محل حيوانات', 'petShop');
  ASSERT (r->>'ok')::boolean AND (r->>'created')::boolean,
    'T1: petShop spelled right must create: ' || r::text;
  ASSERT r->'shop_type'->>'key' = 'petShop',
    'T1: the reply must carry the type bundle: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.merchants
           WHERE owner_user_id = (SELECT refused FROM zz1387)) = 1,
    'T1: refused calls created shops';
  ASSERT (SELECT type FROM public.merchants
           WHERE owner_user_id = (SELECT refused FROM zz1387)) = 'petShop',
    'T1: the one shop is not stored as petShop';
END $$;

-- T1/T8: deactivation refuses new shops loudly; reactivation restores
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers',
    'local_florist', '#E91E63', 24, false, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T8: deactivation failed: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_owner FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_owner FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop('محل زهور', 'flowers');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'SHOP_TYPE_INACTIVE',
    'T8: a deactivated type must refuse loudly: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.shop_types_list('cashier')) e
                      WHERE e->>'key' = 'flowers'),
    'T8: a deactivated type must leave the offered list';

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers',
    'local_florist', '#E91E63', 24, true, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T8: reactivation failed: ' || r::text;
END $$;
RESET ROLE;

-- ─── T2: the offered list is the registry; every type creates ────────
DO $$
DECLARE
  v_diff int;
BEGIN
  SELECT count(*) INTO v_diff FROM (
    (SELECT key FROM public.shop_types WHERE surface = 'cashier' AND is_active
     EXCEPT SELECT e->>'key' FROM jsonb_array_elements(public.shop_types_list('cashier')) e)
    UNION ALL
    (SELECT e->>'key' FROM jsonb_array_elements(public.shop_types_list('cashier')) e
     EXCEPT SELECT key FROM public.shop_types WHERE surface = 'cashier' AND is_active)
  ) d;
  ASSERT v_diff = 0, 'T2: shop_types_list(cashier) differs from the registry by ' || v_diff;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.shop_types_list('cashier')) e
                      WHERE e->>'key' = 'other'),
    'T2: other must not be an offered cashier type';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(public.shop_types_list('cashier')) e
                  WHERE e->>'key' = 'petShop' AND e->>'name_ar' <> ''),
    'T2: list rows must carry the bundle (name_ar)';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  t record;
BEGIN
  -- 1427: pharmacy is refused at this door (license proof first);
  -- its refusal is asserted in the 1427 test, creation here covers
  -- every other cashier type.
  FOR t IN SELECT type, uid FROM zz1387_types WHERE type <> 'pharmacy' ORDER BY type LOOP
    PERFORM set_config('request.jwt.claim.sub', t.uid::text, true);
    PERFORM set_config('request.jwt.claims',
      jsonb_build_object('sub', t.uid, 'role', 'authenticated')::text, true);
    r := public.cashier_create_shop('محل ' || t.type, t.type);
    ASSERT (r->>'ok')::boolean, 'T2: create refused for ' || t.type || ': ' || r::text;
    ASSERT r->'shop_type'->>'key' = t.type,
      'T2: bundle key mismatch for ' || t.type || ': ' || r::text;
    UPDATE zz1387_types SET shop = (r->>'shop_id')::uuid WHERE type = t.type;
  END LOOP;
END $$;
RESET ROLE;
DO $$
DECLARE
  bad text;
BEGIN
  SELECT string_agg(tt.type || ' stored as ' || coalesce(m.type, 'null'), ', ')
    INTO bad
    FROM zz1387_types tt LEFT JOIN public.merchants m ON m.id = tt.shop
   WHERE tt.type <> 'pharmacy' AND m.type IS DISTINCT FROM tt.type;
  ASSERT bad IS NULL, 'T2: shops stored under the wrong type: ' || bad;
  ASSERT (SELECT bool_and(public.is_cashier_type(m.type))
            FROM zz1387_types tt JOIN public.merchants m ON m.id = tt.shop),
    'T2: a created shop fails is_cashier_type, so the 445 gates would refuse it';
END $$;

-- ─── T11: registry edits cannot break running shops ──────────────────
-- D3: surface is the partition identity, not a bundle knob. Flipping
-- it on a live key would instantly reclassify every running shop of
-- that type (the 445 staff gates read is_cashier_type live), so the
-- upsert refuses it in both directions; reclassification goes through
-- a new key. Same-surface bundle edits stay allowed.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_err text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);

  BEGIN
    PERFORM public.admin_upsert_shop_type('flowers', 'simple_service', 'زهور', 'Flowers',
      'local_florist', '#E91E63', 240, true, true, 'none',
      ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
    RAISE EXCEPTION 'zz1387 sentinel: surface flip on flowers accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%surface%immutable%',
    'T11/D3: cashier->simple_service flip must refuse as immutable: ' || coalesce(v_err, 'none');

  v_err := NULL;
  BEGIN
    PERFORM public.admin_upsert_shop_type('plumbing', 'cashier', 'سباكة', 'Plumbing',
      'plumbing', '#607D8B', 330, true, true, 'none',
      ARRAY[]::text[], NULL, ARRAY[]::text[]);
    RAISE EXCEPTION 'zz1387 sentinel: surface flip on plumbing accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%surface%immutable%',
    'T11/D3: simple_service->cashier flip must refuse as immutable: ' || coalesce(v_err, 'none');

  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers (renamed)',
    'local_florist', '#E91E63', 240, true, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T11/D3: same-surface edit refused: ' || r::text;
  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers',
    'local_florist', '#E91E63', 240, true, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T11/D3: restore edit refused: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT surface FROM public.shop_types WHERE key = 'flowers') = 'cashier',
    'T11/D3: flowers surface moved';
  ASSERT (SELECT surface FROM public.shop_types WHERE key = 'plumbing') = 'simple_service',
    'T11/D3: plumbing surface moved';
  ASSERT public.is_cashier_type('flowers'),
    'T11/D3: the running flowers shop lost its staff gate';
  ASSERT public.is_simple_service_type('plumbing'),
    'T11/D3: plumbing was reclassified';
  ASSERT EXISTS (SELECT 1 FROM public.merchants m
                  JOIN zz1387_types t ON t.shop = m.id
                 WHERE t.type = 'flowers' AND m.type = 'flowers'),
    'T11/D3: the running flowers shop was disturbed';
END $$;

-- D4: deactivation stops new shops only. An owner who already has a
-- shop and retries after their type was deactivated gets their shop
-- back (the 1381 retry-after-lost-answer contract), while unknown
-- spellings and non-cashier types still refuse before the replay,
-- and a shop-less owner still meets SHOP_TYPE_INACTIVE.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_flowers_owner uuid := (SELECT uid FROM zz1387_types WHERE type = 'flowers');
  v_flowers_shop uuid := (SELECT shop FROM zz1387_types WHERE type = 'flowers');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers',
    'local_florist', '#E91E63', 240, false, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T11/D4: deactivation failed: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', v_flowers_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_flowers_owner, 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop('محل زهور', 'flowers');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'created')::boolean,
    'T11/D4: replay after deactivation must return the shop, not a refusal: ' || r::text;
  ASSERT (r->>'shop_id')::uuid = v_flowers_shop,
    'T11/D4: replay returned a different shop: ' || r::text;
  ASSERT r->'shop_type'->>'key' = 'flowers',
    'T11/D4: replay bundle must name the shop''s type: ' || r::text;

  r := public.cashier_create_shop('محل', 'petshop');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
    'T11/D4: an unknown spelling must still refuse before the replay: ' || r::text;
  r := public.cashier_create_shop('محل', 'other');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'TYPE_NOT_CASHIER',
    'T11/D4: a non-cashier type must still refuse before the replay: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_owner FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_owner FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop('محل زهور', 'flowers');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'SHOP_TYPE_INACTIVE',
    'T11/D4: a genuinely new shop on an inactive type must still refuse: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('flowers', 'cashier', 'زهور', 'Flowers',
    'local_florist', '#E91E63', 240, true, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T11/D4: reactivation failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.merchants
           WHERE owner_user_id = (SELECT uid FROM zz1387_types WHERE type = 'flowers')) = 1,
    'T11/D4: the replay created a second shop';
  ASSERT (SELECT is_active FROM public.shop_types WHERE key = 'flowers'),
    'T11/D4: flowers was not reactivated';
END $$;

-- ─── T3: an 'other' shop sells nothing through the staff gates ───────
INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  SELECT staff_merchant, 'zz1387-other-shop', staff_owner, 'other', 'active' FROM zz1387;
INSERT INTO public.branches(id, merchant_id, name, is_primary)
  SELECT staff_branch, staff_merchant, 'zz1387-b1', true FROM zz1387;
INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity)
  SELECT staff_product, staff_merchant, 'zz1387-tea', 'شاي', 25, 100 FROM zz1387;
INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password)
  SELECT staff_merchant, staff_cashier, 'zz1387cashier', 'Cashier', 'cashier', staff_branch, true, false FROM zz1387;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1387), 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.staff_shift_open(0, gen_random_uuid());
    RAISE EXCEPTION 'zz1387 sentinel: shift opened on an other-type shop';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'staff sales need a cashier-type shop', 'T3 wrong error: ' || SQLERRM; END;
  BEGIN PERFORM public.staff_create_walk_in_sale(
    format('[{"product_id":"%s","qty":1}]', (SELECT staff_product FROM zz1387))::jsonb,
    '[{"method":"cash","amount":25}]'::jsonb, gen_random_uuid());
    RAISE EXCEPTION 'zz1387 sentinel: staff sale on an other-type shop';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'staff sales need a cashier-type shop', 'T3 wrong error: ' || SQLERRM; END;
END $$;
RESET ROLE;
UPDATE public.merchants SET type = 'general' WHERE id = (SELECT staff_merchant FROM zz1387);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1387), 'role', 'authenticated')::text, true);
  PERFORM public.staff_shift_open(50, gen_random_uuid());
  PERFORM public.staff_shift_close(50);
END $$;
RESET ROLE;

-- T3: the 1381 request path stays: sellable 'general' shop + pending request
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT requester FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT requester FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop_with_type_request('محل عصير قصب', 'عصير قصب');
  ASSERT (r->>'ok')::boolean AND r->>'type_request_status' = 'pending',
    'T3: request path failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT m.type FROM public.merchants m
           WHERE m.owner_user_id = (SELECT requester FROM zz1387)) = 'general',
    'T3: request shop must stay general while pending (1381)';
  ASSERT EXISTS (SELECT 1 FROM public.shop_type_requests r
                  JOIN public.merchants m ON m.id = r.merchant_id
                 WHERE m.owner_user_id = (SELECT requester FROM zz1387)
                   AND r.status = 'pending' AND r.requested_name = 'عصير قصب'),
    'T3: pending request row missing';
END $$;

-- ─── T4: approval creates the type end to end ────────────────────────
-- Resolve the request/shop ids as postgres first: the authenticated
-- role carries no SELECT on merchants, and the approval itself is
-- what runs under that role below.
UPDATE zz1387 SET
  req_id = (SELECT r.id FROM public.shop_type_requests r
             JOIN public.merchants m ON m.id = r.merchant_id
            WHERE m.owner_user_id = (SELECT requester FROM zz1387)
              AND r.status = 'pending'),
  sugar_shop = (SELECT m.id FROM public.merchants m
                 WHERE m.owner_user_id = (SELECT requester FROM zz1387));
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_req uuid;
  v_shop uuid;
BEGIN
  v_req := (SELECT req_id FROM zz1387);
  v_shop := (SELECT sugar_shop FROM zz1387);

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);

  -- A new key without its name bundle is refused and stays pending.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req, true, 'sugarcane_juice', 'zz1387');
    RAISE EXCEPTION 'zz1387 sentinel: bundle-less new type approved';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE 'UNKNOWN_SHOP_TYPE%', 'T4 wrong error: ' || SQLERRM; END;

  r := public.admin_decide_shop_type_request(v_req, true, 'sugarcane_juice', 'zz1387 approve',
    'عصير قصب', 'Sugarcane juice', 'local_drink', '#7CB342', 55,
    ARRAY['weight','money','piece'], NULL, ARRAY['piece','kg','g','litre','pack'], 'none', true);
  ASSERT r->>'status' = 'approved' AND r->>'type' = 'sugarcane_juice',
    'T4: approval failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
DECLARE
  v_shop uuid;
BEGIN
  SELECT m.id INTO v_shop FROM public.merchants m
   WHERE m.owner_user_id = (SELECT requester FROM zz1387);
  ASSERT (SELECT type FROM public.merchants WHERE id = v_shop) = 'sugarcane_juice',
    'T4: shop not flipped to the new type';
  ASSERT EXISTS (SELECT 1 FROM public.shop_types
                  WHERE key = 'sugarcane_juice' AND surface = 'cashier'
                    AND created_via = 'admin_request'
                    AND default_unit_kinds = ARRAY['weight','money','piece']),
    'T4: registry row for the new type is wrong';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(public.shop_types_list('cashier')) e
                  WHERE e->>'key' = 'sugarcane_juice'),
    'T4: new type missing from the offered list';
  ASSERT EXISTS (SELECT 1 FROM public.catalog_categories
                  WHERE merchant_type = 'sugarcane_juice' AND is_active
                    AND name_ar = 'عصير قصب'),
    'T4: customer category for the new type missing';
  ASSERT public.is_cashier_type('sugarcane_juice'),
    'T4: new type must pass the staff-gate predicate';
END $$;

-- T4: a second shop is born with the new type; its staff can work
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_owner FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_owner FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop('عصير قصب تاني', 'sugarcane_juice');
  ASSERT (r->>'ok')::boolean AND (r->>'created')::boolean,
    'T4: second sugarcane shop refused: ' || r::text;
  ASSERT r->'shop_type'->'default_unit_kinds' = '["weight","money","piece"]'::jsonb,
    'T4: bundle must carry the default units: ' || r::text;
END $$;
RESET ROLE;
INSERT INTO public.branches(id, merchant_id, name, is_primary)
  SELECT gen_random_uuid(), m.id, 'zz1387-sugar-b1', true
    FROM public.merchants m WHERE m.owner_user_id = (SELECT requester FROM zz1387);
INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password)
  SELECT m.id, z.sugar_cashier, 'zz1387sugar', 'Cashier', 'cashier', b.id, true, false
    FROM public.merchants m JOIN public.branches b ON b.merchant_id = m.id, zz1387 z
   WHERE m.owner_user_id = (SELECT requester FROM zz1387);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_cashier FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_cashier FROM zz1387), 'role', 'authenticated')::text, true);
  PERFORM public.staff_shift_open(10, gen_random_uuid());
  PERFORM public.staff_shift_close(10);
END $$;
RESET ROLE;

-- ─── T10: presets bind to their type, re-apply is a no-op ────────────
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_sugar uuid;
  v_grocery uuid;
  v_cafe uuid;
BEGIN
  v_sugar := (SELECT sugar_shop FROM zz1387);
  SELECT shop INTO v_grocery FROM zz1387_types WHERE type = 'grocery';
  SELECT shop INTO v_cafe FROM zz1387_types WHERE type = 'cafe';

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type_preset('sugarcane', 'sugarcane_juice',
    '{"products":[{"key":"cane_cup","name":"Sugarcane cup","name_ar":"كوب قصب","price":15}],"groups":[]}'::jsonb, true);
  ASSERT (r->>'ok')::boolean, 'T10: preset upsert failed: ' || r::text;
  r := public.admin_upsert_shop_type('sugarcane_juice', 'cashier', 'عصير قصب',
    'Sugarcane juice', 'local_drink', '#7CB342', 55, true, true, 'none',
    ARRAY['weight','money','piece'], 'sugarcane', ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T10: type preset link failed: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT requester FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT requester FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.merchant_apply_preset('sugarcane', v_sugar);
  ASSERT (r->>'products_inserted')::int = 1, 'T10: preset insert failed: ' || r::text;
  r := public.merchant_apply_preset('sugarcane', v_sugar);
  ASSERT (r->>'products_inserted')::int = 0 AND (r->>'products_existing')::int = 1,
    'T10: re-apply must be a no-op: ' || r::text;

  BEGIN PERFORM public.merchant_apply_preset('sugarcane', v_grocery);
    RAISE EXCEPTION 'zz1387 sentinel: sugarcane preset applied to a grocery';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM IN ('preset does not match this shop type',
                       'Merchant not found or not owned by caller')
       OR SQLERRM LIKE '%not owned%' OR SQLERRM LIKE '%not found%',
      'T10 wrong error: ' || SQLERRM; END;

  PERFORM set_config('request.jwt.claim.sub', (SELECT uid FROM zz1387_types WHERE type = 'grocery')::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT uid FROM zz1387_types WHERE type = 'grocery'), 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.merchant_apply_preset('sugarcane', v_grocery);
    RAISE EXCEPTION 'zz1387 sentinel: sugarcane preset applied to a grocery by its owner';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'preset does not match this shop type', 'T10 wrong error: ' || SQLERRM; END;
  BEGIN PERFORM public.merchant_apply_preset('zz_no_preset', v_grocery);
    RAISE EXCEPTION 'zz1387 sentinel: unknown preset applied';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'unknown preset', 'T10 wrong error: ' || SQLERRM; END;

  PERFORM set_config('request.jwt.claim.sub', (SELECT uid FROM zz1387_types WHERE type = 'cafe')::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT uid FROM zz1387_types WHERE type = 'cafe'), 'role', 'authenticated')::text, true);
  r := public.merchant_apply_preset('cafe', v_cafe);
  ASSERT (r->>'products_inserted')::int = 6, 'T10: migrated cafe preset must insert 6: ' || r::text;
  r := public.merchant_apply_preset('cafe', v_cafe);
  ASSERT (r->>'products_inserted')::int = 0 AND (r->>'products_existing')::int = 6,
    'T10: cafe re-apply must be a no-op: ' || r::text;
END $$;
RESET ROLE;

-- ─── T5: registry flags cannot open the pharmacy surfaces ────────────
-- 1427: plant the pharmacy as a server write (claims cleared);
-- with a caller's claims set the guard trigger refuses it.
SELECT set_config('request.jwt.claims', '{}', true);
SELECT set_config('request.jwt.claim.sub', '', true);
INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open)
  SELECT ph_merchant, ph_owner, 'zz1387 pharmacy', 'pharmacy', 'active', true FROM zz1387;
INSERT INTO storage.objects(bucket_id, name, metadata)
  SELECT 'pharmacy-licenses', 'pharmacy_licenses/' || ph_merchant::text || '/proof.pdf',
         jsonb_build_object('eTag', 'etag-1387-1', 'size', 101) FROM zz1387;
-- Plant the bad state through the admin RPC, the only write path a
-- real admin has: first customer_visible=true alone, then gate_kind
-- cleared too. A direct UPDATE would bypass the category sync and
-- prove nothing about the surface the RPC opens (D2): the sync must
-- never activate a pharmacy catalog category, or offers would join
-- it on is_active - the exact state 431 retired.
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'pharmacy' AND is_active),
    'T5: an active pharmacy category exists before planting (431 state broken)';
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('pharmacy', 'cashier', 'صيدلية', 'Pharmacy',
    'local_pharmacy', '#00897B', 160, true, true, 'pharmacy_license',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T5: planting customer_visible failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT customer_visible FROM public.shop_types WHERE key = 'pharmacy'),
    'T5: customer_visible was not planted';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'pharmacy' AND is_active),
    'T5: customer_visible=true opened an active pharmacy category through the sync';
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('pharmacy', 'cashier', 'صيدلية', 'Pharmacy',
    'local_pharmacy', '#00897B', 160, true, true, 'none',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T5: clearing gate_kind failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT customer_visible FROM public.shop_types WHERE key = 'pharmacy')
     AND (SELECT gate_kind FROM public.shop_types WHERE key = 'pharmacy') = 'none',
    'T5: the ungated flags were not planted';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'pharmacy' AND is_active),
    'T5: clearing gate_kind opened an active pharmacy category through the sync';
END $$;

SET LOCAL ROLE anon;
DO $$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.merchant_storefront
   WHERE id = (SELECT ph_merchant FROM zz1387);
  ASSERT v_n = 0, 'T5: anon sees a pharmacy in merchant_storefront despite 1366';
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT ph_customer FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT ph_customer FROM zz1387), 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront
   WHERE id = (SELECT ph_merchant FROM zz1387);
  ASSERT v_n = 0, 'T5: a customer sees a pharmacy in merchant_storefront despite 1366';
END $$;
RESET ROLE;
DO $$
DECLARE v_err text;
BEGIN
  BEGIN
    INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
      SELECT ph_merchant, 'zz1387 med', 'دواء', 'pharmacy', 60, 20 FROM zz1387;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    'T5: medicine insert without a license was not refused (err: ' || coalesce(v_err, 'none') || ')';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_sub timestamptz;
  v_doc text;
  v_etag text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT ph_owner FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT ph_owner FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.submit_pharmacy_license((SELECT ph_merchant FROM zz1387), 'LIC-1387',
    'pharmacy_licenses/' || (SELECT ph_merchant FROM zz1387)::text || '/proof.pdf');
  ASSERT (r->>'ok')::boolean, 'T5: license submit failed: ' || r::text;
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  PERFORM public.grant_admin_permission((SELECT ph_admin FROM zz1387), 'PHARMACY_LICENSE_APPROVE', NULL);
  PERFORM set_config('request.jwt.claim.sub', (SELECT ph_admin FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT ph_admin FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.merchant_pharmacy_license_state((SELECT ph_merchant FROM zz1387));
  v_sub := (r->>'submitted_at')::timestamptz;
  v_doc := r->>'document_path';
  v_etag := r->>'document_etag';
  r := public.decide_pharmacy_license((SELECT ph_merchant FROM zz1387), true, NULL, NULL,
    v_sub, v_doc, v_etag);
  ASSERT (r->>'ok')::boolean AND r->>'status' = 'approved',
    'T5: license approval failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
DECLARE v_n int;
BEGIN
  ASSERT public._pharmacy_license_approved((SELECT ph_merchant FROM zz1387)),
    'T5: approved pharmacy must pass the license gate';
  INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
    SELECT ph_merchant, 'zz1387 med', 'دواء', 'pharmacy', 60, 20 FROM zz1387;
  SELECT count(*) INTO v_n FROM public.products
   WHERE merchant_id = (SELECT ph_merchant FROM zz1387) AND category = 'pharmacy';
  ASSERT v_n = 1, 'T5: licensed medicine insert did not land';
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT ph_customer FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT ph_customer FROM zz1387), 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront
   WHERE id = (SELECT ph_merchant FROM zz1387);
  ASSERT v_n = 0, 'T5: a customer sees even a licensed pharmacy in merchant_storefront';
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.admin_upsert_shop_type('pharmacy', 'cashier', 'صيدلية', 'Pharmacy',
    'local_pharmacy', '#00897B', 160, true, false, 'pharmacy_license',
    ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
  ASSERT (r->>'ok')::boolean, 'T5: restoring the pharmacy flags failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT (SELECT customer_visible FROM public.shop_types WHERE key = 'pharmacy')
     AND (SELECT gate_kind FROM public.shop_types WHERE key = 'pharmacy') = 'pharmacy_license',
    'T5: the pharmacy flags were not restored';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'pharmacy' AND is_active),
    'T5: an active pharmacy category survived the restore';
END $$;

-- ─── T12: a key that names medicine cannot be registered ─────────────
-- 721 auto-fills a product's empty category from the merchant type,
-- and 1366 R3 exempts exactly that auto-fill value from the
-- medicine definition. A type keyed 'medicine_shop' would therefore
-- make its shops' auto-filled products read as non-medicine and
-- open unlicensed medicine sales to customers. Both write paths
-- refuse any key 1366's own _medicine_category_match accepts
-- ('pharmacy' excepted: the licensed type itself, T5). No registry
-- row and no customer category may appear for a refused key.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_err text;
  v_key text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);

  FOREACH v_key IN ARRAY ARRAY['medicine_shop', 'drug_store', 'pharmacy_plus'] LOOP
    v_err := NULL;
    BEGIN
      PERFORM public.admin_upsert_shop_type(v_key, 'cashier', 'أدوية', 'Medicine',
        'local_pharmacy', '#00897B', 161, true, true, 'none',
        ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
      RAISE EXCEPTION 'zz1387 sentinel: medicine key % accepted', v_key;
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
      v_err := SQLERRM;
    END;
    ASSERT v_err LIKE '%medicine category pattern%',
      'T12: key ' || v_key || ' must refuse as medicine-pattern: ' || coalesce(v_err, 'none');
  END LOOP;

  -- A pharmacy_license declaration does not launder the key either.
  v_err := NULL;
  BEGIN
    PERFORM public.admin_upsert_shop_type('medicine_shop', 'cashier', 'أدوية', 'Medicine',
      'local_pharmacy', '#00897B', 161, true, true, 'pharmacy_license',
      ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack']);
    RAISE EXCEPTION 'zz1387 sentinel: gated medicine key accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%medicine category pattern%',
    'T12: a gated medicine key must still refuse: ' || coalesce(v_err, 'none');
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_types
                      WHERE key IN ('medicine_shop', 'drug_store', 'pharmacy_plus')),
    'T12: a medicine-pattern key reached the registry';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type IN ('medicine_shop', 'drug_store', 'pharmacy_plus')
                        AND is_active),
    'T12: a medicine-pattern key opened a customer category';
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_types
                      WHERE key <> 'pharmacy'
                        AND public._medicine_category_match(key)),
    'T12: the registry carries a medicine-pattern key';
END $$;

-- The approval path creates types too, so it refuses the same keys:
-- the request stays pending, no row, no category, no flip.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_cashier FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_cashier FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop_with_type_request('محل أدوية', 'أدوية');
  ASSERT (r->>'ok')::boolean AND r->>'type_request_status' = 'pending',
    'T12: request path failed: ' || r::text;
END $$;
RESET ROLE;
UPDATE zz1387 SET
  req_id = (SELECT r.id FROM public.shop_type_requests r
             JOIN public.merchants m ON m.id = r.merchant_id
            WHERE m.owner_user_id = (SELECT sugar_cashier FROM zz1387)
              AND r.status = 'pending');
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_err text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_id FROM zz1387), 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.admin_decide_shop_type_request(
      (SELECT req_id FROM zz1387), true, 'medicine_shop', 'zz1387 t12',
      'أدوية', 'Medicine shop', 'local_pharmacy', '#00897B', 161,
      ARRAY['piece','pack'], NULL, ARRAY['piece','kg','g','litre','pack'], 'none', true);
    RAISE EXCEPTION 'zz1387 sentinel: medicine key approved into existence';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%medicine category pattern%',
    'T12: approval must refuse a medicine-pattern key: ' || coalesce(v_err, 'none');
  r := public.admin_decide_shop_type_request(
    (SELECT req_id FROM zz1387), false, NULL, 'zz1387 t12 reject');
  ASSERT r->>'status' = 'rejected', 'T12: cleanup rejection failed: ' || r::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_types WHERE key = 'medicine_shop'),
    'T12: approval created a medicine-pattern type';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'medicine_shop' AND is_active),
    'T12: approval opened a medicine customer category';
  ASSERT (SELECT m.type FROM public.merchants m
           WHERE m.owner_user_id = (SELECT sugar_cashier FROM zz1387)) = 'general',
    'T12: the refused approval flipped the shop';
END $$;

-- ─── T7: writes are RPC-only, reads are public ───────────────────────
SET LOCAL ROLE anon;
DO $$
BEGIN
  BEGIN
    INSERT INTO public.shop_types(key, surface, name_ar, name_en)
    VALUES ('zz_anon_type', 'cashier', 'x', 'x');
    RAISE EXCEPTION 'zz1387 sentinel: anon inserted a shop type';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF; RAISE;
  END;
  ASSERT jsonb_array_length(public.shop_types_list('cashier')) > 0,
    'T7: anon must read the live catalog';
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_req uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT ph_customer FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT ph_customer FROM zz1387), 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.admin_upsert_shop_type('zz_customer_type', 'cashier', 'x', 'x',
      NULL, NULL, 0, true, true, 'none', ARRAY['piece'], NULL, ARRAY['piece']);
    RAISE EXCEPTION 'zz1387 sentinel: a customer upserted a shop type';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'Not authorized', 'T7 wrong error: ' || SQLERRM; END;
  SELECT r.id INTO v_req FROM public.shop_type_requests r LIMIT 1;
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req, true, 'grocery', 'zz1387');
    RAISE EXCEPTION 'zz1387 sentinel: a customer decided a type request';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'zz1387 sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM = 'Not authorized', 'T7 wrong error: ' || SQLERRM; END;
  ASSERT (SELECT count(*) FROM public.shop_type_requests) = 0,
    'T7: a customer reads other owners'' requests';
END $$;
RESET ROLE;

-- ─── T6: rollback refuses over new-type shops, then restores ─────────
DO $$
DECLARE
  v_bad text;
BEGIN
  -- The rollback file's own guard predicate, planted state first: a
  -- sugarcane_juice merchant exists, so the guard must name it. The
  -- harness (1387_harness.sh) runs the file itself for both cases.
  SELECT string_agg(m.id::text || ' (' || m.type || ')', ', ') INTO v_bad
    FROM public.merchants m
   WHERE m.type NOT IN (
     'food','restaurant','grocery','supermarket','pharmacy','electronics',
     'fashion','flowers','bakery','general','fruits','meat','seafood',
     'sweets','clothing','shoes','mobile','furniture','home','cafe',
     'petShop','fitness','gas','carwash','perfumes','spices','dairy',
     'accessories','butcher','vegetables','service','home_services',
     'plumbing','electrical','cleaning','handyman','carpentry',
     'ac_maintenance','painting','pest_control','appliance_repair',
     'doctor','clinic','other','juice_shop','advertising');
  ASSERT v_bad IS NOT NULL AND v_bad LIKE '%sugarcane_juice%',
    'T6: guard predicate must see the post-registry shop';
END $$;

UPDATE public.merchants SET type = 'general' WHERE type = 'sugarcane_juice';
DELETE FROM public.products WHERE preset_source = 'sugarcane';
DELETE FROM public.shop_type_presets WHERE preset_key = 'sugarcane';
UPDATE public.shop_types SET preset_key = NULL WHERE key = 'sugarcane_juice';
DELETE FROM public.shop_types WHERE key = 'sugarcane_juice';
DELETE FROM public.catalog_categories WHERE merchant_type = 'sugarcane_juice';

-- 1427 spliced the two bodies the 1387 rollback pins, so it is undone
-- first, in reverse order; this test's world ends rolled back either
-- way, and the outer transaction restores the chain afterwards.
\ir ../rollback/1427_pharmacy_shop_type_server_gate_rollback.sql
\ir ../rollback/1387_shop_types_registry_rollback.sql

DO $$
DECLARE
  v_err text;
BEGIN
  -- Behaviour, not body text (R13): the restored CHECK refuses a
  -- post-registry type and accepts the inherited spellings, the
  -- restored 1381 gate refuses the new type by its old vocabulary,
  -- and the restored 446 preset gate knows 'cafe' and nothing else.
  -- The harness (1387_harness.sh) pins the restored bodies by md5
  -- against the real rollback file.
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'merchants_type_check'
                    AND conrelid = 'public.merchants'::regclass),
    'T6: rollback must restore merchants_type_check';
  BEGIN
    INSERT INTO public.merchants(id, owner_user_id, name, type, status)
      SELECT gen_random_uuid(), refused, 'zz1387 post-rollback', 'sugarcane_juice', 'pending' FROM zz1387;
  EXCEPTION WHEN check_violation THEN v_err := 'check_violation';
  END;
  ASSERT v_err = 'check_violation',
    'T6: restored CHECK must refuse a post-registry type';
  ASSERT public.is_cashier_type('petShop'), 'T6: petShop must classify after rollback';
  ASSERT NOT public.is_cashier_type('sugarcane_juice'), 'T6: new type must not classify after rollback';
  ASSERT to_regclass('public.shop_types') IS NULL, 'T6: shop_types must be dropped';
  ASSERT to_regclass('public.shop_type_requests') IS NOT NULL,
    'T6: 1381 request table must survive a 1387 rollback';
  ASSERT NOT public._valid_permission('SHOP_TYPES_MANAGE'),
    'T6: SHOP_TYPES_MANAGE must leave the vocabulary';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT sugar_owner FROM zz1387)::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT sugar_owner FROM zz1387), 'role', 'authenticated')::text, true);
  r := public.cashier_create_shop('محل بعد الرجوع', 'sugarcane_juice');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'TYPE_NOT_CASHIER',
    'T6: restored 1381 gate must refuse the new type as TYPE_NOT_CASHIER: ' || r::text;
  PERFORM set_config('request.jwt.claim.sub', (SELECT uid FROM zz1387_types WHERE type = 'juice_shop')::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT uid FROM zz1387_types WHERE type = 'juice_shop'), 'role', 'authenticated')::text, true);
  r := public.merchant_apply_preset('cafe', (SELECT shop FROM zz1387_types WHERE type = 'juice_shop'));
  ASSERT (r->>'products_inserted')::int = 6,
    'T6: restored 446 preset must apply cafe to a juice shop: ' || r::text;
END $$;
RESET ROLE;

ROLLBACK;
