-- Run after 968. Fixtures rolled back. pgTAP, 19 assertions, one ok per rule.
--   A   the guard, the resolver and the three columns are installed
--   B   an active shop cannot be INSERTed without both coordinates (23514)
--   C   a pending shop with no coordinates is allowed, and still editable
--   D   that pending shop cannot be pushed live without coordinates
--   E   with coordinates it can go live, and the finance region is then set:
--       the GOVERNORATE of the polygon the pin falls in, not the polygon itself
--   F   once live it cannot lose either coordinate
--   G   the whole table satisfies the invariant
--   H   a region-A owner with a region-B shop: the shop's finance region decides,
--       and the owner's own preference disagrees - which is what makes it a test
--   I   the resolver answers the shop, not the person
--   J   a client write to finance_region_id is refused by the guard (P0001)
--   K   the admin RPC refuses a caller who is not an admin
--   L   moving the pin after the fact shows up as 'pin_moved', and does not re-scope
--   M   re-running the demotion moves nothing
--   N   the pin is not authority: a client pin edit on an active unassigned shop
--       assigns no region (review finding 1)
--   O   a scoped admin cannot take a shop that currently lives outside their scope
--   P   a scoped admin cannot claim an unassigned shop
--   Q   the owner can claim it, and R the claim writes an audit row (finding 3)
--   T   an approval survives a reassignment: it is paid by the same admin, and the
--       request still names the region that approved it (finding 2)
--   U   an unassigned shop's request is listed and marked, not hidden (finding 4)
--
-- PRECONDITION: at least two GOVERNORATE regions. The stored finance region is a
-- governorate, so a fixture built from two arbitrary regions could put both inside
-- the same governorate and prove nothing. The test refuses to run rather than
-- passing vacuously.
--
-- ROLE AND TRANSACTION: a `SET LOCAL ROLE` lasts to the end of the transaction,
-- not to the end of the block that set it. After any assertion that runs as a
-- client role, `RESET ROLE` explicitly, or every later assertion runs as the
-- wrong role and can pass for the wrong reason.
BEGIN;

SELECT plan(37);

-- Two distinct GOVERNORATES, taken from the table rather than invented: the stored
-- finance region is the governorate ancestor of the polygon the pin falls in, so
-- two arbitrary regions could share one governorate and make the split below
-- meaningless.
CREATE TEMP TABLE t968_regions AS
SELECT (SELECT id FROM public.regions WHERE type = 'governorate' ORDER BY id LIMIT 1) AS region_a,
       (SELECT id FROM public.regions WHERE type = 'governorate'
         AND id <> (SELECT id FROM public.regions WHERE type = 'governorate' ORDER BY id LIMIT 1)
         ORDER BY id LIMIT 1) AS region_b;

DO $pre$
BEGIN
  IF (SELECT region_b FROM t968_regions) IS NULL THEN
    RAISE EXCEPTION '968 test: needs at least two governorate rows in public.regions to prove the region split';
  END IF;
END $pre$;

-- ---------------------------------------------------------------- A ---------
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger
                   WHERE tgname = 'trg_merchants_require_coordinates' AND NOT tgisinternal),
  '968A: trg_merchants_require_coordinates exists - without it every assertion below passes for the wrong reason');
SELECT ok(to_regprocedure('public._merchant_finance_region(uuid)') IS NOT NULL,
  '968A2: _merchant_finance_region(uuid) exists');
SELECT ok((SELECT count(*) FROM information_schema.columns
            WHERE table_schema='public' AND table_name='merchants'
              AND column_name IN ('finance_region_id','finance_region_set_at','finance_region_set_by')) = 3,
  '968A3: merchants carries finance_region_id, finance_region_set_at and finance_region_set_by');

-- ---------------------------------------------------------------- B ---------
-- Creation is normalised, not refused: three live paths insert an active shop with
-- no pin (merchant signup 472:340, provisioning 438:170, work-request approval
-- 525:352) and none of them has a pin to give, so a refusal here would fail
-- signup itself. The row is stored pending, which is the truth: it is not live.
CREATE TEMP TABLE t968_norm AS SELECT gen_random_uuid() AS id;
SELECT lives_ok(
  $t$ WITH ins AS (
        INSERT INTO public.merchants (id, name, status)
        SELECT id, 'zz968 active no coords', 'active' FROM t968_norm
        RETURNING id
      ) SELECT count(*) FROM ins $t$,
  '968B: an active shop with no coordinates can be created');
SELECT is((SELECT status FROM public.merchants WHERE id = (SELECT id FROM t968_norm)),
  'pending',
  '968B2: and it is stored pending, not active - creation is normalised, not refused');

-- ---------------------------------------------------------------- C ---------
CREATE TEMP TABLE t968_m (id uuid);
SELECT lives_ok(
  $t$ WITH ins AS (
        INSERT INTO public.merchants (name, status) VALUES ('zz968 pending', 'pending') RETURNING id
      ) INSERT INTO t968_m (id) SELECT id FROM ins $t$,
  '968C: a pending shop with no coordinates is still allowed');
SELECT lives_ok(
  $t$ UPDATE public.merchants SET name = 'zz968 pending renamed' WHERE id = (SELECT id FROM t968_m) $t$,
  '968C2: and it can still be edited while it is not live');

-- ---------------------------------------------------------------- D ---------
SELECT throws_ok(
  $t$ UPDATE public.merchants SET status = 'active' WHERE id = (SELECT id FROM t968_m) $t$,
  '23514', NULL,
  '968D: a shop with no coordinates cannot be pushed to active');

-- ---------------------------------------------------------------- E ---------
SELECT lives_ok(
  $t$ UPDATE public.merchants SET latitude = 30.0444, longitude = 31.2357, status = 'active'
       WHERE id = (SELECT id FROM t968_m) $t$,
  '968E: with coordinates the same shop can go live');
SELECT ok((SELECT finance_region_id FROM public.merchants WHERE id = (SELECT id FROM t968_m)) IS NOT NULL,
  '968E2: going live set finance_region_id - the platform computed it, nobody typed it');
-- The same expression the trigger uses, written out here: the governorate of the
-- polygon, or the country region when no polygon covers the pin. Writing it out is
-- the point - if the trigger stops normalising, this goes red, and it does not go
-- red just because a database's polygon set differs from production's.
SELECT ok(
  (SELECT finance_region_id FROM public.merchants WHERE id = (SELECT id FROM t968_m))
  IS NOT DISTINCT FROM
  coalesce(
    public._region_governorate_id(public._point_region_id(
      (SELECT latitude  FROM public.merchants WHERE id = (SELECT id FROM t968_m)),
      (SELECT longitude FROM public.merchants WHERE id = (SELECT id FROM t968_m)))),
    (SELECT r.id FROM public.regions r WHERE r.parent_region_id IS NULL
      ORDER BY r.created_at LIMIT 1)),
  '968E3: the stored region is the governorate of the pin''s polygon, or the country region when no polygon covers it');

-- ---------------------------------------------------------------- F ---------
SELECT throws_ok(
  $t$ UPDATE public.merchants SET latitude = NULL WHERE id = (SELECT id FROM t968_m) $t$,
  '23514', NULL,
  '968F: a live shop cannot lose its latitude');
SELECT throws_ok(
  $t$ UPDATE public.merchants SET longitude = NULL WHERE id = (SELECT id FROM t968_m) $t$,
  '23514', NULL,
  '968F2: a live shop cannot lose its longitude');

-- ---------------------------------------------------------------- G ---------
SELECT ok((SELECT count(*) FROM public.merchants
            WHERE status = 'active' AND (latitude IS NULL OR longitude IS NULL)) = 0,
  '968G: no active shop in the table lacks coordinates');

-- ---------------------------------------------------------------- H, I ------
-- A person in region A owns a shop whose money is governed by region B. The two
-- answers must disagree, and the shop must win.
CREATE TEMP TABLE t968_owner AS
SELECT gen_random_uuid() AS uid;
INSERT INTO auth.users (id, email, raw_user_meta_data)
  SELECT uid, 'zz968-owner@example.invalid', '{"user_type":"merchant"}'::jsonb FROM t968_owner;
-- handle_new_user has already created the public.users row from the auth.users
-- insert above (and the storefront it makes for a merchant), so this updates that
-- row instead of inserting a second one.
UPDATE public.users
   SET email = 'zz968-owner@example.invalid', full_name = 'zz968 owner', role = 'merchant'
 WHERE id = (SELECT uid FROM t968_owner);
UPDATE public.users SET region_id = (SELECT region_a FROM t968_regions)
 WHERE id = (SELECT uid FROM t968_owner);
INSERT INTO public.user_region_preferences (user_id, region_id, source)
  SELECT uid, (SELECT region_a FROM t968_regions), 'verified' FROM t968_owner;

CREATE TEMP TABLE t968_shop AS
SELECT gen_random_uuid() AS mid;
INSERT INTO public.merchants (id, name, status, owner_user_id)
  SELECT mid, 'zz968 split-region shop', 'pending', (SELECT uid FROM t968_owner) FROM t968_shop;
-- The admin path, done here as postgres: the guard only refuses clients.
UPDATE public.merchants SET finance_region_id = (SELECT region_b FROM t968_regions)
 WHERE id = (SELECT mid FROM t968_shop);

SELECT ok(public._merchant_region((SELECT mid FROM t968_shop)) = (SELECT region_b FROM t968_regions),
  '968H: the shop resolver answers the shop''s finance region (B), not the owner''s (A)');
SELECT ok(public._member_region_id((SELECT uid FROM t968_owner)) = (SELECT region_a FROM t968_regions),
  '968H2: the owner''s preference really does say A - so H is a disagreement, not a coincidence');
SELECT ok(public._merchant_finance_region((SELECT mid FROM t968_shop)) = (SELECT region_b FROM t968_regions),
  '968I: _merchant_finance_region answers B');

-- ---------------------------------------------------------------- J ---------
-- As a client, the finance region is not writable: the guard raises P0001. An
-- RLS refusal would be 42501, so the SQLSTATE distinguishes the guard from a policy.
SELECT throws_ok(
  $t$ SET LOCAL ROLE authenticated;
      UPDATE public.merchants SET finance_region_id = (SELECT region_a FROM t968_regions)
       WHERE id = (SELECT mid FROM t968_shop) $t$,
  'P0001', NULL,
  '968J: a client write to finance_region_id is refused by the guard');

-- Back to the test's own role: SET LOCAL ROLE lasts to the end of the transaction,
-- so without this every assertion after J would run as `authenticated` and be
-- subject to RLS and the guard it is testing.
RESET ROLE;

-- ---------------------------------------------------------------- K ---------
-- With no admin JWT, auth.uid() is NULL, so the RPC must refuse.
SELECT throws_ok(
  $t$ SELECT public.admin_set_merchant_finance_region((SELECT mid FROM t968_shop),
                                                      (SELECT region_a FROM t968_regions), 'zz968 test') $t$,
  'P0001', NULL,
  '968K: admin_set_merchant_finance_region refuses a caller who is not an admin');

-- ---------------------------------------------------------------- L ---------
-- Move the pin somewhere that resolves to a different region (or to nothing), and
-- confirm the finance region did not follow it, and that the view says so.
UPDATE public.merchants SET latitude = -33.8688, longitude = 151.2093
 WHERE id = (SELECT mid FROM t968_shop);
SELECT ok((SELECT finance_region_id FROM public.merchants WHERE id = (SELECT mid FROM t968_shop))
            = (SELECT region_b FROM t968_regions),
  '968L: moving the pin did not move the finance region');
SELECT ok((SELECT kind FROM public.merchant_region_discrepancies WHERE merchant_id = (SELECT mid FROM t968_shop))
            IN ('pin_moved','pin_outside_known_regions','country_level_only'),
  '968L2: the disagreement is visible in merchant_region_discrepancies');

-- ---------------------------------------------------------------- M ---------
CREATE TEMP TABLE t968_moved AS
  WITH moved AS (
    UPDATE public.merchants SET status = 'pending'
     WHERE status = 'active' AND (latitude IS NULL OR longitude IS NULL)
    RETURNING 1
  ) SELECT count(*) AS n FROM moved;
SELECT ok((SELECT n FROM t968_moved) = 0,
  '968M: re-running the demotion moves nothing - the data step is idempotent');

-- ---------------------------------------------------------------- N ---------
-- Review finding 1: the pin is merchant-editable, so it must not decide who
-- governs the money. The row at risk is an ACTIVE shop that has no finance region
-- yet, which is the shape a pre-968 row has. Building it now takes the trigger off,
-- and that is the finding stated as a fixture: nothing else produces this state,
-- and the trigger used to fill it in on the next client write.
CREATE TEMP TABLE t968_unassigned AS SELECT gen_random_uuid() AS mid;
ALTER TABLE public.merchants DISABLE TRIGGER trg_merchants_require_coordinates;
INSERT INTO public.merchants (id, name, status, owner_user_id, latitude, longitude)
  SELECT mid, 'zz968 active unassigned', 'active', (SELECT uid FROM t968_owner), 30.0444, 31.2357
    FROM t968_unassigned;
ALTER TABLE public.merchants ENABLE TRIGGER trg_merchants_require_coordinates;
SELECT ok((SELECT finance_region_id FROM public.merchants
            WHERE id = (SELECT mid FROM t968_unassigned)) IS NULL,
  '968N0: the fixture is an active shop with coordinates and no finance region');

DO $n$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', (SELECT uid FROM t968_owner))::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT uid FROM t968_owner)::text, true);
END $n$;
SELECT lives_ok(
  $t$ SET LOCAL ROLE authenticated;
      UPDATE public.merchants SET latitude = 30.1000
       WHERE id = (SELECT mid FROM t968_unassigned) $t$,
  '968N1: the shop''s own owner can still correct the pin');
RESET ROLE;
-- The edit must have LANDED, or the assertion below passes because RLS refused the
-- write and nothing was tested at all.
SELECT is((SELECT latitude FROM public.merchants WHERE id = (SELECT mid FROM t968_unassigned)),
  30.1000::numeric,
  '968N2: the pin edit landed - the owner really did move the pin');
SELECT ok((SELECT finance_region_id FROM public.merchants
            WHERE id = (SELECT mid FROM t968_unassigned)) IS NULL,
  '968N: a client pin edit did not hand the shop a finance region - the pin is not authority');

-- ---------------------------------------------------------------- O, P, Q, R --
-- Review finding 3: the setter checked the destination and never the shop's
-- current region. Two admins, one scoped to each region, and a shop that lives in B.
CREATE TEMP TABLE t968_admins AS
SELECT gen_random_uuid() AS adm_a, gen_random_uuid() AS adm_b, gen_random_uuid() AS adm_owner;
INSERT INTO auth.users (id, email)
  SELECT g, g::text || '@zz968-admin.invalid'
    FROM t968_admins, unnest(ARRAY[adm_a, adm_b, adm_owner]) AS g;
INSERT INTO public.users (id, email, full_name, role)
  SELECT g, g::text || '@zz968-admin.invalid', 'zz968 admin',
         CASE WHEN g = (SELECT adm_owner FROM t968_admins) THEN 'owner' ELSE 'admin' END
    FROM t968_admins, unnest(ARRAY[adm_a, adm_b, adm_owner]) AS g;
INSERT INTO public.admin_management (admin_id, supervisor_id, is_active)
  SELECT g, (SELECT adm_owner FROM t968_admins), true
    FROM t968_admins, unnest(ARRAY[adm_a, adm_b, adm_owner]) AS g;
INSERT INTO public.admin_region_assignments (admin_id, region_id, scope)
  SELECT adm_a, (SELECT region_a FROM t968_regions), 'self' FROM t968_admins
  UNION ALL
  SELECT adm_b, (SELECT region_b FROM t968_regions), 'self' FROM t968_admins;

-- The fixture only means anything if the two regions do not nest. If A covers B,
-- admin A really is entitled to move a B shop and O would pass for the wrong
-- reason, so refuse to run rather than report a false pass.
DO $pre2$
BEGIN
  IF public._admin_covers_region((SELECT adm_a FROM t968_admins), (SELECT region_b FROM t968_regions))
     OR public._admin_covers_region((SELECT adm_b FROM t968_admins), (SELECT region_a FROM t968_regions)) THEN
    RAISE EXCEPTION '968 test: region_a and region_b nest, so the scope split cannot be proven';
  END IF;
END $pre2$;

DO $o$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', (SELECT adm_a FROM t968_admins))::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT adm_a FROM t968_admins)::text, true);
END $o$;
SELECT is(
  public.admin_set_merchant_finance_region((SELECT mid FROM t968_shop),
    (SELECT region_a FROM t968_regions), 'zz968 take') ->> 'reason',
  'outside_current_region_scope',
  '968O: an admin scoped to A cannot take a shop that currently lives in B');
SELECT is(
  public.admin_set_merchant_finance_region((SELECT mid FROM t968_unassigned),
    (SELECT region_a FROM t968_regions), 'zz968 claim') ->> 'reason',
  'unassigned_claim_owner_only',
  '968P: a scoped admin cannot claim an unassigned shop');

DO $q$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', (SELECT adm_owner FROM t968_admins))::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT adm_owner FROM t968_admins)::text, true);
END $q$;
SELECT is(
  public.admin_set_merchant_finance_region((SELECT mid FROM t968_unassigned),
    (SELECT region_a FROM t968_regions), 'zz968 owner claim') ->> 'ok',
  'true',
  '968Q: the owner can claim an unassigned shop');
SELECT ok(EXISTS (SELECT 1 FROM public.audit_log
                   WHERE action = 'MERCHANT_FINANCE_REGION_CLAIMED'
                     AND resource_id = (SELECT mid FROM t968_unassigned)::text),
  '968R: the claim wrote an audit row naming the shop');

SELECT set_config('request.jwt.claims', '{}', true);
SELECT set_config('request.jwt.claim.sub', '', true);

-- ---------------------------------------------------------------- V ----------
-- Promotion: a shop created pending by an approval path goes live the moment it has
-- a location, and its region is computed by the same transition rule. The writer is
-- not a client role here, because the guard's "status is managed by the admin RPCs"
-- rule still applies to a direct client write; update_my_storefront (479:14) is
-- SECURITY DEFINER and reaches the trigger as its owner.
UPDATE public.users SET verification_status = 'approved' WHERE id = (SELECT uid FROM t968_owner);
CREATE TEMP TABLE t968_promo AS SELECT gen_random_uuid() AS mid;
INSERT INTO public.merchants (id, name, status, owner_user_id)
  SELECT mid, 'zz968 promotion', 'pending', (SELECT uid FROM t968_owner) FROM t968_promo;
UPDATE public.merchants SET latitude = 30.0444, longitude = 31.2357
 WHERE id = (SELECT mid FROM t968_promo);
SELECT is((SELECT status FROM public.merchants WHERE id = (SELECT mid FROM t968_promo)),
  'active',
  '968V: a verified owner''s pending shop goes live when it gets a location');
SELECT ok((SELECT finance_region_id FROM public.merchants WHERE id = (SELECT mid FROM t968_promo)) IS NOT NULL,
  '968V2: and the promotion assigned its finance region through the same transition');

-- ------------------------------------------------- T, U (fixes 2 and 4) ------
-- A scoped admin cannot reach this surface at all: every payout RPC opens with
-- _is_country_admin_uid, which requires the owner or a 'descendants' assignment on
-- a ROOT region (356:40-48). So the approver below is country-level, and the region
-- pair still matters: it is the record that stays honest if the gate ever widens.
CREATE TEMP TABLE t968_country AS
SELECT gen_random_uuid() AS adm,
       (SELECT id FROM public.regions WHERE parent_region_id IS NULL
         ORDER BY created_at LIMIT 1) AS root_region;
INSERT INTO auth.users (id, email)
  SELECT adm, adm::text || '@zz968-country.invalid' FROM t968_country;
INSERT INTO public.users (id, email, full_name, role)
  SELECT adm, adm::text || '@zz968-country.invalid', 'zz968 country admin', 'admin'
    FROM t968_country;
INSERT INTO public.admin_management (admin_id, supervisor_id, is_active)
  SELECT adm, (SELECT adm_owner FROM t968_admins), true FROM t968_country;
INSERT INTO public.admin_region_assignments (admin_id, region_id, scope)
  SELECT adm, root_region, 'descendants' FROM t968_country;
INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
  SELECT adm, 'FINANCIAL_SETTLEMENT_APPROVE', (SELECT adm_owner FROM t968_admins)
    FROM t968_country;

-- Fix 2: approve, then reassign the shop, then mark paid as the same admin.
CREATE TEMP TABLE t968_req AS SELECT gen_random_uuid() AS rid;
INSERT INTO public.merchant_ledger (merchant_id, entry_type, amount, currency, description)
  VALUES ((SELECT mid FROM t968_shop), 'credit', 100, 'EGP', 'zz968 fixture');
INSERT INTO public.merchant_payout_requests (id, merchant_id, amount, currency, status, requested_by)
  SELECT rid, (SELECT mid FROM t968_shop), 40, 'EGP', 'pending', (SELECT uid FROM t968_owner)
    FROM t968_req;

DO $t1$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', (SELECT adm FROM t968_country))::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT adm FROM t968_country)::text, true);
END $t1$;
SELECT is(public.admin_review_payout((SELECT rid FROM t968_req), true) ->> 'ok', 'true',
  '968T1: the country admin approves the request');
SELECT is((SELECT finance_region_id FROM public.merchant_payout_requests
            WHERE id = (SELECT rid FROM t968_req)),
          (SELECT region_b FROM t968_regions),
  '968T2: the request records the region that approved it');

-- The reassignment: the shop moves to the other governorate.
UPDATE public.merchants SET finance_region_id = (SELECT region_a FROM t968_regions)
 WHERE id = (SELECT mid FROM t968_shop);

SELECT is(public.admin_mark_payout_paid((SELECT rid FROM t968_req), 'zz968 paid') ->> 'ok', 'true',
  '968T3: marking paid still succeeds after the shop was reassigned');
SELECT ok(
  (SELECT finance_region_id FROM public.merchant_payout_requests WHERE id = (SELECT rid FROM t968_req))
    = (SELECT region_b FROM t968_regions)
  AND (SELECT finance_region_id FROM public.merchants WHERE id = (SELECT mid FROM t968_shop))
    = (SELECT region_a FROM t968_regions),
  '968T4: the request still names the region that approved it while the shop names the new one');

-- Fix 4: an unassigned shop's request appears in the list, marked, instead of
-- being dropped for everyone but the owner. Built the same way as 968N0, because
-- an active shop with no finance region is exactly the shape that is at risk.
CREATE TEMP TABLE t968_unassigned2 AS SELECT gen_random_uuid() AS mid;
ALTER TABLE public.merchants DISABLE TRIGGER trg_merchants_require_coordinates;
INSERT INTO public.merchants (id, name, status, owner_user_id, latitude, longitude)
  SELECT mid, 'zz968 unassigned two', 'active', (SELECT uid FROM t968_owner), 30.0444, 31.2357
    FROM t968_unassigned2;
ALTER TABLE public.merchants ENABLE TRIGGER trg_merchants_require_coordinates;
CREATE TEMP TABLE t968_req2 AS SELECT gen_random_uuid() AS rid;
INSERT INTO public.merchant_payout_requests (id, merchant_id, amount, currency, status, requested_by)
  SELECT rid, (SELECT mid FROM t968_unassigned2), 10, 'EGP', 'pending', (SELECT uid FROM t968_owner)
    FROM t968_req2;
SELECT ok((SELECT bool_or((x ->> 'region_unassigned')::boolean)
             FROM jsonb_array_elements(
                    public.admin_list_payout_requests('pending', 200) -> 'requests') x
            WHERE (x ->> 'id')::uuid = (SELECT rid FROM t968_req2)),
  '968U: an unassigned shop''s request is listed and marked region_unassigned, not hidden');

SELECT * FROM finish();
ROLLBACK;
