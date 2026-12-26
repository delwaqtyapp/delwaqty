-- Run after the shop-types alignment migration (number assigned by the DB
-- keeper; rename this file to 1381_shop_types_alignment_test.sql in the
-- commit that adds that migration). Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- Until that migration lands this file is RED against master on purpose: it
-- pins behaviour the current server does not have. Today cashier_create_shop
-- whitelists 14 types and silently stores anything else as 'general' (796),
-- so 16 of the 29 cashier types can never be stored and a typo is
-- indistinguishable from a choice. 'other' is whitelisted too, and a shop
-- stored as 'other' is refused by every staff gate (445: the gates call
-- is_cashier_type on the shop's current type).
--
-- What this file pins, once the migration is in:
--   A. the four functions exist with the right execute grants, and the
--      request table has row security on.
--   B. every one of the 28 non-gated cashier types creates a shop stored
--      as exactly that type, and passes is_cashier_type - the predicate
--      the 445 staff gates call before any staff sale or shift. The 29th,
--      'pharmacy', is refused at creation since 1427 (a shop becomes a
--      pharmacy only through the license decision, 1355); that refusal
--      is pinned in supabase/tests/1427_pharmacy_shop_type_server_gate_test.sql,
--      and section J still counts pharmacy among the 29 cashier types.
--   C. 'fruits' stores as 'fruits' and 'vegetables' as 'vegetables': two
--      types, two shops, no merged label.
--   D. 'petShop' keeps its camelCase spelling; 'petshop' is refused.
--   E. a strange value is refused loudly and creates nothing - never
--      silently stored as 'general'. Since 1387 the refusal vocabulary
--      splits: UNKNOWN_SHOP_TYPE for a spelling the registry does not
--      know (with a did_you_mean hint), TYPE_NOT_CASHIER for a known
--      simple-service type.
--   F. "حاجة تانية" is a request, not a type: the shop is created as
--      'general' so it can sell, and the written activity is recorded as a
--      pending type request. A retry returns the same shop and the same
--      request.
--   G. an admin decides: approval with a real cashier type flips the shop
--      to that type; approval with anything else is refused and the request
--      stays pending; rejection leaves the shop on 'general' and the owner
--      may ask again. A customer decides nothing.
--   H. the admin list shows the pending queue to admins only, and is
--      region-scoped like 371's merchant list: a region admin sees their
--      own region's queue, never another region's, and the list scope
--      equals the decide scope (H2). An unplaced merchant (NULL region)
--      is invisible to a region admin and to a self@root admin alike
--      and visible to the owner, in the list as in the decision (H3).
--   I. the request table is RPC-written: a signed-in account can read its
--      own requests and can neither insert nor decide one directly.
--   J. the 445 partition still holds: 29 cashier, 17 simple-service.
--
-- Fixture pattern follows 796 (ids cross roles through temp tables and
-- transaction-local settings) and 1035 (the admin is an owner user).
BEGIN;

CREATE TEMP TABLE ttypes (type text PRIMARY KEY, uid uuid NOT NULL, shop uuid);
INSERT INTO ttypes (type, uid)
SELECT t, gen_random_uuid() FROM unnest(ARRAY[
  'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
  'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood',
  'dairy','spices','general','electronics','mobile','fashion','clothing',
  'shoes','accessories','perfumes','flowers','petShop','furniture','home',
  'advertising']) AS t;

CREATE TEMP TABLE tcast (
  refused uuid, requester uuid, requester2 uuid, short_text uuid,
  suspended uuid, admin_id uuid, customer uuid);
INSERT INTO tcast VALUES (
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT uid, 'ztypes.' || lower(type) || '@example.invalid' FROM ttypes
  UNION ALL SELECT refused, 'ztypes.refused@example.invalid' FROM tcast
  UNION ALL SELECT requester, 'ztypes.requester@example.invalid' FROM tcast
  UNION ALL SELECT requester2, 'ztypes.requester2@example.invalid' FROM tcast
  UNION ALL SELECT short_text, 'ztypes.short@example.invalid' FROM tcast
  UNION ALL SELECT suspended, 'ztypes.suspended@example.invalid' FROM tcast
  UNION ALL SELECT customer, 'ztypes.customer@example.invalid' FROM tcast;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT admin_id, 'ztypes.admin@example.invalid', '{"user_type":"owner"}'::jsonb FROM tcast;

UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT uid FROM ttypes)
    OR id IN (SELECT refused FROM tcast UNION SELECT requester FROM tcast
              UNION SELECT requester2 FROM tcast UNION SELECT short_text FROM tcast
              UNION SELECT customer FROM tcast);
UPDATE public.users SET account_status = 'suspended'
 WHERE id IN (SELECT suspended FROM tcast);
UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
 WHERE id IN (SELECT admin_id FROM tcast);

GRANT SELECT, UPDATE ON ttypes TO PUBLIC;
GRANT SELECT ON tcast TO PUBLIC;
SELECT set_config('ztypes.requester', requester::text, true),
       set_config('ztypes.requester2', requester2::text, true),
       set_config('ztypes.admin', admin_id::text, true)
  FROM tcast;

-- A: objects and grants
DO $$
BEGIN
  ASSERT to_regprocedure('public.cashier_create_shop(text,text)') IS NOT NULL,
    'A: cashier_create_shop missing';
  ASSERT to_regprocedure('public.cashier_create_shop_with_type_request(text,text)') IS NOT NULL,
    'A: cashier_create_shop_with_type_request missing';
  ASSERT to_regprocedure('public.admin_list_shop_type_requests(text,integer,integer)') IS NOT NULL,
    'A: admin_list_shop_type_requests missing';
  ASSERT to_regprocedure('public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)') IS NOT NULL,
    'A: admin_decide_shop_type_request missing';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_create_shop_with_type_request(text,text)', 'EXECUTE'),
    'A: anon must not execute cashier_create_shop_with_type_request';
  ASSERT NOT has_function_privilege('anon', 'public.admin_list_shop_type_requests(text,integer,integer)', 'EXECUTE'),
    'A: anon must not execute admin_list_shop_type_requests';
  ASSERT NOT has_function_privilege('anon', 'public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)', 'EXECUTE'),
    'A: anon must not execute admin_decide_shop_type_request';
  ASSERT has_function_privilege('authenticated', 'public.cashier_create_shop_with_type_request(text,text)', 'EXECUTE'),
    'A: authenticated must execute cashier_create_shop_with_type_request';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.shop_type_requests'::regclass),
    'A: shop_type_requests must have row security on';
END $$;

-- B: every non-gated cashier type creates a shop stored as exactly that type
-- ('pharmacy' is excluded: 1427 refuses it at this door)
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  t record;
BEGIN
  FOR t IN SELECT type, uid FROM ttypes WHERE type <> 'pharmacy' ORDER BY type LOOP
    PERFORM set_config('request.jwt.claim.sub', t.uid::text, true);
    r := public.cashier_create_shop('محل ' || t.type, t.type);
    ASSERT (r->>'ok')::boolean, 'B: create refused for ' || t.type || ': ' || r::text;
    ASSERT (r->>'created')::boolean, 'B: first call did not create for ' || t.type;
    UPDATE ttypes SET shop = (r->>'shop_id')::uuid WHERE type = t.type;
  END LOOP;
END $$;
RESET ROLE;

DO $$
DECLARE
  bad text;
BEGIN
  SELECT string_agg(tt.type || ' stored as ' || coalesce(m.type, 'null'), ', ')
    INTO bad
    FROM ttypes tt LEFT JOIN public.merchants m ON m.id = tt.shop
   WHERE tt.type <> 'pharmacy' AND m.type IS DISTINCT FROM tt.type;
  ASSERT bad IS NULL, 'B: shops stored under the wrong type: ' || bad;
  ASSERT (SELECT bool_and(public.is_cashier_type(m.type))
            FROM ttypes tt JOIN public.merchants m ON m.id = tt.shop),
    'B: a created shop fails is_cashier_type, so the 445 staff gates would refuse it';
  ASSERT (SELECT count(*) FROM ttypes WHERE shop IS NOT NULL) = 28,
    'B: expected 28 created shops (29 cashier types minus pharmacy, refused since 1427)';
END $$;

-- C: fruits and vegetables are two types, not one label
DO $$
DECLARE
  v_fruits text;
  v_vegetables text;
BEGIN
  SELECT m.type INTO v_fruits FROM ttypes tt JOIN public.merchants m ON m.id = tt.shop
   WHERE tt.type = 'fruits';
  SELECT m.type INTO v_vegetables FROM ttypes tt JOIN public.merchants m ON m.id = tt.shop
   WHERE tt.type = 'vegetables';
  ASSERT v_fruits = 'fruits', 'C: a fruits shop stored as ' || coalesce(v_fruits, 'null');
  ASSERT v_vegetables = 'vegetables', 'C: a vegetables shop stored as ' || coalesce(v_vegetables, 'null');
END $$;

-- D + E: strange values are refused loudly and create nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := (SELECT refused FROM tcast);
  v_bad text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  -- 1387 vocabulary: a spelling the registry does not know is
  -- UNKNOWN_SHOP_TYPE (with a did_you_mean hint when only the case
  -- differs); a known simple-service type stays TYPE_NOT_CASHIER.
  FOREACH v_bad IN ARRAY ARRAY['petshop', 'not_a_real_type', 'GROCERY', ''] LOOP
    r := public.cashier_create_shop('محل', v_bad);
    ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
      'E: value ' || quote_literal(v_bad) || ' was not refused as unknown: ' || r::text;
  END LOOP;
  r := public.cashier_create_shop('محل', 'petshop');
  ASSERT r->>'did_you_mean' = 'petShop',
    'E: the petshop hint must name petShop: ' || r::text;
  FOREACH v_bad IN ARRAY ARRAY['other', 'plumbing', ' fitness'] LOOP
    r := public.cashier_create_shop('محل', v_bad);
    ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'TYPE_NOT_CASHIER',
      'E: value ' || quote_literal(v_bad) || ' was not refused loudly: ' || r::text;
  END LOOP;
  r := public.cashier_create_shop('محل', NULL);
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
    'E: a NULL type was not refused loudly: ' || r::text;

  -- A refusal must not poison the account: a real type still works after it.
  r := public.cashier_create_shop('بقالة بعد الرفض', 'grocery');
  ASSERT (r->>'ok')::boolean AND (r->>'created')::boolean,
    'E: a valid type after refusals did not create: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.merchants
           WHERE owner_user_id = (SELECT refused FROM tcast)) = 1,
    'E: the refused calls created shops, or the valid call did not';
  ASSERT (SELECT type FROM public.merchants
           WHERE owner_user_id = (SELECT refused FROM tcast)) = 'grocery',
    'E: the one shop the refused account owns is not the valid grocery';
END $$;

-- F: "حاجة تانية" records a request and creates a sellable shop
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := (SELECT requester FROM tcast);
  v_shop uuid;
  v_req uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  r := public.cashier_create_shop_with_type_request('لحوم النور', 'لحوم بلدي');
  ASSERT (r->>'ok')::boolean, 'F: request create refused: ' || r::text;
  ASSERT (r->>'created')::boolean, 'F: first request call did not create the shop';
  ASSERT r->>'type_request_status' = 'pending', 'F: the request is not pending: ' || r::text;
  v_shop := (r->>'shop_id')::uuid;
  v_req := (r->>'type_request_id')::uuid;
  ASSERT v_req IS NOT NULL, 'F: no type_request_id in the answer';
  PERFORM set_config('ztypes.requester_shop', v_shop::text, true);
  PERFORM set_config('ztypes.requester_req', v_req::text, true);

  -- The retry: same shop, same request, no duplicate.
  r := public.cashier_create_shop_with_type_request('لحوم النور', 'لحوم بلدي');
  ASSERT (r->>'created')::boolean = false, 'F: the retry created a second shop';
  ASSERT (r->>'shop_id')::uuid = v_shop, 'F: the retry returned a different shop';
  ASSERT (r->>'type_request_id')::uuid = v_req, 'F: the retry recorded a second request';
END $$;
RESET ROLE;

DO $$
DECLARE
  v_shop uuid := current_setting('ztypes.requester_shop')::uuid;
  v_req uuid := current_setting('ztypes.requester_req')::uuid;
  v_type text;
BEGIN
  SELECT type INTO v_type FROM public.merchants WHERE id = v_shop;
  ASSERT v_type = 'general',
    'F: a shop waiting on a type request must sell as general, got ' || coalesce(v_type, 'null');
  ASSERT public.is_cashier_type(v_type), 'F: the waiting shop fails the staff gates';
  ASSERT (SELECT count(*) FROM public.shop_type_requests WHERE merchant_id = v_shop) = 1,
    'F: expected exactly one request for the shop';
  ASSERT EXISTS (SELECT 1 FROM public.shop_type_requests
                  WHERE id = v_req AND merchant_id = v_shop
                    AND requested_name = 'لحوم بلدي' AND status = 'pending'),
    'F: the recorded request does not carry the written activity';
END $$;

-- F2: a request with no readable activity, a suspended account, no identity
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_msg text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT short_text FROM tcast)::text, true);
  r := public.cashier_create_shop_with_type_request('محل', 'x');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'REQUESTED_TYPE_REQUIRED',
    'F2: a one-character activity was accepted: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT suspended FROM tcast)::text, true);
  r := public.cashier_create_shop_with_type_request('محل مقفول', 'لحوم');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'ACCOUNT_NOT_ACTIVE',
    'F2: a suspended account was not refused: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    PERFORM public.cashier_create_shop_with_type_request('بلا مستخدم', 'لحوم');
    RAISE EXCEPTION 'ztypes sentinel: an unauthenticated request call returned';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg = 'Not authenticated', 'F2: wrong refusal: ' || v_msg;
  END;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants
                      WHERE owner_user_id IN (SELECT short_text FROM tcast
                                              UNION SELECT suspended FROM tcast)),
    'F2: a refused request call still created a shop';
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_type_requests
                      WHERE user_id IN (SELECT short_text FROM tcast
                                        UNION SELECT suspended FROM tcast)),
    'F2: a refused request call still recorded a request';
END $$;

-- G: the admin decides
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_req uuid := current_setting('ztypes.requester_req')::uuid;
  v_shop uuid := current_setting('ztypes.requester_shop')::uuid;
  v_req2 uuid;
  v_shop2 uuid;
BEGIN
  -- A customer decides nothing.
  PERFORM set_config('request.jwt.claim.sub', (SELECT customer FROM tcast)::text, true);
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req, true, 'meat', 'ztypes customer');
    RAISE EXCEPTION 'ztypes sentinel: a customer decided a type request';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not authorized' THEN RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;

  -- The second requester asks for an activity with no existing type value.
  PERFORM set_config('request.jwt.claim.sub', (SELECT requester2 FROM tcast)::text, true);
  r := public.cashier_create_shop_with_type_request('مستلزمات النور', 'مستلزمات طبية');
  ASSERT (r->>'ok')::boolean, 'G: second request create refused: ' || r::text;
  v_req2 := (r->>'type_request_id')::uuid;
  v_shop2 := (r->>'shop_id')::uuid;
  PERFORM set_config('ztypes.requester2_req', v_req2::text, true);
  PERFORM set_config('ztypes.requester2_shop', v_shop2::text, true);

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM tcast)::text, true);

  -- Approval into a value that is not a cashier type is refused, twice over:
  -- an unknown slug without its creation bundle (1387: a new type is
  -- created by the decision, but never without its names) and a
  -- simple-service type. The request stays pending.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req2, true, 'medical_supplies', 'ztypes');
    RAISE EXCEPTION 'ztypes sentinel: approval into an unknown type succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'UNKNOWN_SHOP_TYPE: medical_supplies (a new type needs name_ar and name_en)' THEN
      RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req2, true, 'plumbing', 'ztypes');
    RAISE EXCEPTION 'ztypes sentinel: approval into a simple-service type succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not a cashier type: plumbing' THEN
      RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- Approval into a real cashier type flips the shop.
  r := public.admin_decide_shop_type_request(v_req, true, 'meat', 'ztypes approve');
  ASSERT r->>'status' = 'approved' AND r->>'type' = 'meat',
    'G: the approval did not report the flip: ' || r::text;

  -- A decided request cannot be decided again.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(v_req, false, NULL, 'ztypes again');
    RAISE EXCEPTION 'ztypes sentinel: a decided request was decided again';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Request already decided' THEN
      RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- An unknown request id is refused by name.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(gen_random_uuid(), true, 'meat', 'ztypes');
    RAISE EXCEPTION 'ztypes sentinel: an unknown request was decided';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Type request not found' THEN
      RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- Rejection: the shop stays general, and the owner may ask again.
  r := public.admin_decide_shop_type_request(v_req2, false, NULL, 'ztypes reject');
  ASSERT r->>'status' = 'rejected', 'G: the rejection did not report: ' || r::text;

  PERFORM set_config('request.jwt.claim.sub', (SELECT requester2 FROM tcast)::text, true);
  r := public.cashier_create_shop_with_type_request('مستلزمات النور', 'أدوات طبية');
  ASSERT (r->>'ok')::boolean AND (r->>'created')::boolean = false,
    'G: re-asking after rejection failed: ' || r::text;
  ASSERT (r->>'type_request_id')::uuid <> v_req2,
    'G: re-asking returned the rejected request instead of a new one';
  PERFORM set_config('ztypes.requester2_req2', r->>'type_request_id', true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_shop uuid := current_setting('ztypes.requester_shop')::uuid;
  v_req uuid := current_setting('ztypes.requester_req')::uuid;
  v_shop2 uuid := current_setting('ztypes.requester2_shop')::uuid;
  v_req2 uuid := current_setting('ztypes.requester2_req')::uuid;
BEGIN
  ASSERT (SELECT type FROM public.merchants WHERE id = v_shop) = 'meat',
    'G: the approved shop was not flipped to meat';
  ASSERT EXISTS (SELECT 1 FROM public.shop_type_requests
                  WHERE id = v_req AND status = 'approved' AND approved_type = 'meat'
                    AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL),
    'G: the approved request does not record its decision';
  ASSERT (SELECT type FROM public.merchants WHERE id = v_shop2) = 'general',
    'G: the rejected shop moved off general';
  ASSERT EXISTS (SELECT 1 FROM public.shop_type_requests
                  WHERE id = v_req2 AND status = 'rejected'),
    'G: the rejected request is not marked rejected';
  ASSERT (SELECT count(*) FROM public.shop_type_requests
           WHERE merchant_id = v_shop2 AND status = 'pending') = 1,
    'G: the re-ask did not leave exactly one pending request';
END $$;

-- H: the admin list
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_req2_new uuid := current_setting('ztypes.requester2_req2')::uuid;
  v_req uuid := current_setting('ztypes.requester_req')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT customer FROM tcast)::text, true);
  BEGIN
    PERFORM public.admin_list_shop_type_requests('pending', 50, 0);
    RAISE EXCEPTION 'ztypes sentinel: a customer listed type requests';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not authorized' THEN RAISE EXCEPTION 'H: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;

  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM tcast)::text, true);
  r := public.admin_list_shop_type_requests('pending', 50, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', v_req2_new)),
    'H: the pending list does not carry the open request: ' || r::text;
  r := public.admin_list_shop_type_requests('approved', 50, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', v_req)),
    'H: the approved list does not carry the approved request: ' || r::text;
END $$;
RESET ROLE;

-- H2: the admin list is region-scoped (the 371 pattern). A region admin
-- holding MERCHANT_EDIT sees their own region's queue and nothing of
-- another region's, and list scope equals decide scope: the request they
-- cannot see is the one the decide RPC refuses as outside their region,
-- and the one they see they can decide. If the scope filter is dropped
-- or regresses, the NOT-contains assertion below fails, because the
-- unscoped list carries the other region's request.
CREATE TEMP TABLE th2 (
  in_user uuid, out_user uuid, region_admin uuid,
  region_in uuid, region_out uuid,
  lat_in double precision, lon_in double precision,
  lat_out double precision, lon_out double precision,
  in_shop uuid, out_shop uuid, in_req uuid, out_req uuid);
INSERT INTO th2 (in_user, out_user, region_admin)
VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

-- Self-contained regions, the 969 pattern: two synthetic level-3 areas
-- under the root with their own boundaries, so the case does not depend
-- on how many real boundaries the test database happens to seed.
DO $$
DECLARE
  v_root uuid;
  v_region_in uuid := gen_random_uuid();
  v_region_out uuid := gen_random_uuid();
BEGIN
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT v_root IS NOT NULL, 'H2: harness assumption broken - no root region';
  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_in, 'ZZ1935A', 'area', '1935أ', 'zz1935A', v_root),
    (v_region_out, 'ZZ1935B', 'area', '1935ب', 'zz1935B', v_root);
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (v_region_in, 3, ST_Multi(ST_GeomFromText('POLYGON((11.9 11.9,12.1 11.9,12.1 12.1,11.9 12.1,11.9 11.9))', 4326)), 'zz1935', 'zz1935-a'),
    (v_region_out, 3, ST_Multi(ST_GeomFromText('POLYGON((21.9 21.9,22.1 21.9,22.1 22.1,21.9 22.1,21.9 21.9))', 4326)), 'zz1935', 'zz1935-b');
  ASSERT public._point_region_id(12.0, 12.0) = v_region_in
     AND public._point_region_id(22.0, 22.0) = v_region_out,
    'H2: harness assumption broken - the fixture points do not resolve to the fixture regions';
  UPDATE th2 SET region_in = v_region_in, region_out = v_region_out,
                 lat_in = 12.0, lon_in = 12.0,
                 lat_out = 22.0, lon_out = 22.0;
END $$;

INSERT INTO auth.users(id, email)
  SELECT in_user, 'ztypes.h2in@example.invalid' FROM th2
  UNION ALL SELECT out_user, 'ztypes.h2out@example.invalid' FROM th2
  UNION ALL SELECT region_admin, 'ztypes.h2admin@example.invalid' FROM th2;
UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT in_user FROM th2 UNION SELECT out_user FROM th2);
UPDATE public.users SET role = 'admin', account_status = 'active', verification_status = 'approved'
 WHERE id IN (SELECT region_admin FROM th2);
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT region_admin, (SELECT admin_id FROM tcast), true, (SELECT admin_id FROM tcast) FROM th2;
INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope)
  SELECT region_admin, region_in, (SELECT admin_id FROM tcast), 'descendants' FROM th2;
INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by)
  SELECT region_admin, 'MERCHANT_EDIT', (SELECT admin_id FROM tcast) FROM th2;
GRANT SELECT, UPDATE ON th2 TO PUBLIC;

SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT in_user FROM th2)::text, true);
  r := public.cashier_create_shop_with_type_request('محل المنطقة الأولى', 'نشاط المنطقة الأولى');
  ASSERT (r->>'ok')::boolean, 'H2: in-region request create refused: ' || r::text;
  UPDATE th2 SET in_shop = (r->>'shop_id')::uuid, in_req = (r->>'type_request_id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', (SELECT out_user FROM th2)::text, true);
  r := public.cashier_create_shop_with_type_request('محل المنطقة التانية', 'نشاط المنطقة التانية');
  ASSERT (r->>'ok')::boolean, 'H2: out-region request create refused: ' || r::text;
  UPDATE th2 SET out_shop = (r->>'shop_id')::uuid, out_req = (r->>'type_request_id')::uuid;
END $$;
RESET ROLE;

-- Place the two shops by coordinates, then prove the placement resolved
-- to the two fixture regions before any scope assertion relies on it.
UPDATE public.merchants m SET latitude = t.lat_in, longitude = t.lon_in
  FROM th2 t WHERE m.id = t.in_shop;
UPDATE public.merchants m SET latitude = t.lat_out, longitude = t.lon_out
  FROM th2 t WHERE m.id = t.out_shop;
DO $$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM th2;
  ASSERT public._merchant_region_id(t.in_shop) = t.region_in,
    'H2: harness assumption broken - the in-region shop does not resolve to the fixture region';
  ASSERT public._merchant_region_id(t.out_shop) = t.region_out,
    'H2: harness assumption broken - the out-region shop does not resolve to the fixture region';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  t record;
BEGIN
  SELECT * INTO t FROM th2;
  PERFORM set_config('request.jwt.claim.sub', t.region_admin::text, true);

  r := public.admin_list_shop_type_requests('pending', 200, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', t.in_req)),
    'H2: the region admin cannot see their own region''s pending request: ' || r::text;
  ASSERT NOT (r @> jsonb_build_array(jsonb_build_object('id', t.out_req))),
    'H2: the region admin sees another region''s pending request - the list scope leaked: ' || r::text;

  -- List scope = decide scope: the unseen request is refused by name.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(t.out_req, true, 'meat', 'ztypes h2 out');
    RAISE EXCEPTION 'ztypes sentinel: a region admin decided another region''s request';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Outside authorized region' THEN
      RAISE EXCEPTION 'H2: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- And the seen one is decidable.
  r := public.admin_decide_shop_type_request(t.in_req, true, 'meat', 'ztypes h2 in');
  ASSERT r->>'status' = 'approved' AND r->>'type' = 'meat',
    'H2: the region admin could not decide their own region''s request: ' || r::text;

  -- The owner still sees both sides of the scope line.
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM tcast)::text, true);
  r := public.admin_list_shop_type_requests('pending', 200, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', t.out_req)),
    'H2: the owner lost the out-region pending request: ' || r::text;
  r := public.admin_list_shop_type_requests('approved', 200, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', t.in_req)),
    'H2: the owner lost the approved in-region request: ' || r::text;
END $$;
RESET ROLE;

-- H3: an unplaced merchant (no coordinates, so _merchant_region_id is
-- NULL) is owner/country-only in the queue, exactly as in the decision.
-- The 371 pattern coalesces NULL to the root region, and an admin
-- assigned scope='self' AT the root passes is_admin_for_region(root)
-- and the NULL-region row-permission check, so a list gate without the
-- decision's own _admin_write_scope conjunct would show that admin the
-- unplaced shop's name and written activity while the decide RPC
-- refuses the same request (security review 7711250972 on 04d8eb1e).
-- The harness guards under the self@root identity prove the case is
-- not vacuous: every pre-fix list conjunct passes for that actor on a
-- NULL region and _admin_write_scope(NULL) refuses, so the
-- NOT-contains assertion below fails against the pre-fix list text and
-- passes only with the conjunct in place. Like the rest of this file
-- the section executes at numbering on CI; until then section A keeps
-- the file red by design.
CREATE TEMP TABLE th3 (
  unplaced_user uuid, selfroot_admin uuid, root_region uuid,
  unplaced_shop uuid, unplaced_req uuid);
INSERT INTO th3 (unplaced_user, selfroot_admin)
VALUES (gen_random_uuid(), gen_random_uuid());

DO $$
DECLARE v_root uuid;
BEGIN
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT v_root IS NOT NULL, 'H3: harness assumption broken - no root region';
  UPDATE th3 SET root_region = v_root;
END $$;

INSERT INTO auth.users(id, email)
  SELECT unplaced_user, 'ztypes.h3user@example.invalid' FROM th3
  UNION ALL SELECT selfroot_admin, 'ztypes.h3admin@example.invalid' FROM th3;
UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT unplaced_user FROM th3);
UPDATE public.users SET role = 'admin', account_status = 'active', verification_status = 'approved'
 WHERE id IN (SELECT selfroot_admin FROM th3);
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT selfroot_admin, (SELECT admin_id FROM tcast), true, (SELECT admin_id FROM tcast) FROM th3;
INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope)
  SELECT selfroot_admin, root_region, (SELECT admin_id FROM tcast), 'self' FROM th3;
INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by)
  SELECT selfroot_admin, 'MERCHANT_EDIT', (SELECT admin_id FROM tcast) FROM th3;
GRANT SELECT, UPDATE ON th3 TO PUBLIC;

SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT unplaced_user FROM th3)::text, true);
  r := public.cashier_create_shop_with_type_request('محل بلا مكان', 'نشاط بلا مكان');
  ASSERT (r->>'ok')::boolean, 'H3: unplaced request create refused: ' || r::text;
  UPDATE th3 SET unplaced_shop = (r->>'shop_id')::uuid,
                 unplaced_req = (r->>'type_request_id')::uuid;
END $$;
RESET ROLE;

-- The shop stays unplaced: no coordinates are ever set on it, and the
-- region resolution must come back NULL before any scope assertion
-- relies on that.
DO $$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM th3;
  ASSERT public._merchant_region_id(t.unplaced_shop) IS NULL,
    'H3: harness assumption broken - the unplaced shop resolves to a region';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  t record;
  h record;
BEGIN
  SELECT * INTO t FROM th3;
  SELECT * INTO h FROM th2;

  -- Non-vacuity guards under the self@root identity: every conjunct of
  -- the pre-fix list gate passes for this actor on a NULL region, and
  -- the decision's write gate refuses. The list assertion below can
  -- therefore pass only because of the _admin_write_scope conjunct.
  PERFORM set_config('request.jwt.claim.sub', t.selfroot_admin::text, true);
  ASSERT public.admin_has_permission('MERCHANT_EDIT'),
    'H3: harness assumption broken - the self@root admin lacks the coarse MERCHANT_EDIT gate';
  ASSERT NOT public._is_country_admin_uid(t.selfroot_admin),
    'H3: harness assumption broken - a self@root assignment must not read as country-level';
  ASSERT public.is_admin_for_region(t.root_region),
    'H3: harness assumption broken - the self@root admin must pass the 371 root check';
  ASSERT public.admin_has_row_permission('MERCHANT_EDIT', NULL::uuid),
    'H3: harness assumption broken - the self@root admin must pass the NULL-region row gate';
  ASSERT NOT public._admin_write_scope(NULL::uuid),
    'H3: harness assumption broken - _admin_write_scope(NULL) must refuse a self@root admin';

  r := public.admin_list_shop_type_requests('pending', 200, 0);
  ASSERT NOT (r @> jsonb_build_array(jsonb_build_object('id', t.unplaced_req))),
    'H3: the self@root admin sees an unplaced merchant''s pending request - list scope exceeds decide scope: ' || r::text;

  -- List scope = decide scope: the unseen request is refused by name.
  BEGIN
    PERFORM public.admin_decide_shop_type_request(t.unplaced_req, true, 'meat', 'ztypes h3 selfroot');
    RAISE EXCEPTION 'ztypes sentinel: a self@root admin decided an unplaced request';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Outside authorized region' THEN
      RAISE EXCEPTION 'H3: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- The H2 region admin is equally blind to the unplaced queue, and
  -- equally refused by the decision.
  PERFORM set_config('request.jwt.claim.sub', h.region_admin::text, true);
  ASSERT NOT public._admin_write_scope(NULL::uuid),
    'H3: harness assumption broken - _admin_write_scope(NULL) must refuse a region admin';
  r := public.admin_list_shop_type_requests('pending', 200, 0);
  ASSERT NOT (r @> jsonb_build_array(jsonb_build_object('id', t.unplaced_req))),
    'H3: the region admin sees an unplaced merchant''s pending request: ' || r::text;
  BEGIN
    PERFORM public.admin_decide_shop_type_request(t.unplaced_req, true, 'meat', 'ztypes h3 region');
    RAISE EXCEPTION 'ztypes sentinel: a region admin decided an unplaced request';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Outside authorized region' THEN
      RAISE EXCEPTION 'H3: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- The owner sees the unplaced request and can decide it: the owner
  -- is the actor _admin_write_scope(NULL) admits besides country-level.
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_id FROM tcast)::text, true);
  r := public.admin_list_shop_type_requests('pending', 200, 0);
  ASSERT r @> jsonb_build_array(jsonb_build_object('id', t.unplaced_req)),
    'H3: the owner lost the unplaced pending request: ' || r::text;
  r := public.admin_decide_shop_type_request(t.unplaced_req, true, 'meat', 'ztypes h3 owner');
  ASSERT r->>'status' = 'approved' AND r->>'type' = 'meat',
    'H3: the owner could not decide the unplaced request: ' || r::text;
END $$;
RESET ROLE;

-- I: the table is RPC-written; owners read only their own requests
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_shop uuid := current_setting('ztypes.requester_shop')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT requester FROM tcast)::text, true);
  ASSERT (SELECT count(id) FROM public.shop_type_requests) = 1,
    'I: an owner must see exactly their own requests';
  ASSERT EXISTS (SELECT 1 FROM public.shop_type_requests WHERE merchant_id = v_shop),
    'I: the owner cannot see their own request';

  BEGIN
    INSERT INTO public.shop_type_requests (user_id, merchant_id, requested_name)
    VALUES ((SELECT requester FROM tcast), v_shop, 'مزيف');
    RAISE EXCEPTION 'ztypes sentinel: a direct insert landed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    UPDATE public.shop_type_requests SET status = 'approved' WHERE merchant_id = v_shop;
    RAISE EXCEPTION 'ztypes sentinel: a direct update landed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;
RESET ROLE;

-- J: the 445 partition the gates rely on
DO $$
BEGIN
  ASSERT (SELECT bool_and(public.is_cashier_type(t)) FROM unnest(ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood',
    'dairy','spices','general','electronics','mobile','fashion','clothing',
    'shoes','accessories','perfumes','flowers','petShop','furniture','home',
    'advertising']) AS t), 'J: a cashier type fails is_cashier_type';
  ASSERT (SELECT bool_and(NOT public.is_cashier_type(t)) FROM unnest(ARRAY[
    'service','home_services','plumbing','electrical','cleaning','handyman',
    'carpentry','ac_maintenance','painting','pest_control','appliance_repair',
    'doctor','clinic','other','gas','carwash','fitness']) AS t),
    'J: a simple-service type passes is_cashier_type';
  ASSERT public.is_simple_service_type('other'), 'J: other must stay simple-service';
END $$;

ROLLBACK;
