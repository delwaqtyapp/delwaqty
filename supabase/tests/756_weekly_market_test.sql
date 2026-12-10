-- 756_weekly_market_test.sql — pgTAP suite for migration 756 (ADR-183).
--
-- سوق الأسبوع (Weekly Market): a fixed weekly offers day (Friday by
-- default). Migration 756: (1) offers.is_weekly_market opt-in flag;
-- (2) platform_settings.weekly_market_day (DOW 0..6, default 5=Friday);
-- (3) admin_set_weekly_market_day (SETTINGS_EDIT + platform scope);
-- (4) guard_weekly_market_day trigger; (5) manage_offer CREATE accepts
-- is_weekly_market; (6) merchant_set_weekly_market opt-in RPC;
-- (7) list_weekly_market_offers customer read path.
--
-- Style follows supabase/tests/750_ready_order_close_fix_test.sql (DT-19
-- split): BEGIN / SELECT plan(7) / one lives_ok() DO block PER SECTION
-- with RAISE EXCEPTION assertions / SELECT * FROM finish() / ROLLBACK.
-- Every fixture rolls back. Fixture ids are shared via temp table _756_fx.
-- Actor RPCs are called with request.jwt.claim.sub set to the actor and
-- role 'authenticated' (531/613 pattern); direct table reads/assertions run
-- as the session role (set_config('role','none',true)).
-- Fixture offers are inserted as service_role (H2's offers_force_pending
-- bypasses service_role, per H2 DESIGN) with explicit is_active +
-- approval_status; the AFTER INSERT filing side effect (approval_requests
-- rows) is harmless here and rolls back.
-- File in the repo: supabase/tests/756_weekly_market_test.sql
BEGIN;
SELECT plan(7);
SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  mo2 uuid := gen_random_uuid();
  ca uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  mDemo uuid := gen_random_uuid();
  mHidden uuid := gen_random_uuid();
  o_good uuid := gen_random_uuid();
  o_big uuid := gen_random_uuid();
  o_small uuid := gen_random_uuid();
  o_pending uuid := gen_random_uuid();
  o_inactive uuid := gen_random_uuid();
  o_manual uuid := gen_random_uuid();
  o_noopt uuid := gen_random_uuid();
  o_demo uuid := gen_random_uuid();
  o_hidden uuid := gen_random_uuid();
  o_expired uuid := gen_random_uuid();
  o_future uuid := gen_random_uuid();
  root uuid;
  v_today date;
  v_dow int;
  v_tomorrow date;
BEGIN
-- ══════════ SETUP ══════════
-- 756 objects must exist (migration applied before this test runs).
IF to_regprocedure('public.admin_set_weekly_market_day(smallint)') IS NULL THEN
  RAISE EXCEPTION '756: admin_set_weekly_market_day(smallint) missing — apply migration 756 first';
END IF;
IF to_regprocedure('public.merchant_set_weekly_market(uuid,boolean)') IS NULL THEN
  RAISE EXCEPTION '756: merchant_set_weekly_market(uuid,boolean) missing — apply migration 756 first';
END IF;
IF to_regprocedure('public.list_weekly_market_offers(int)') IS NULL THEN
  RAISE EXCEPTION '756: list_weekly_market_offers(int) missing — apply migration 756 first';
END IF;
IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.offers'::regclass AND attname = 'is_weekly_market') THEN
  RAISE EXCEPTION '756: offers.is_weekly_market missing — apply migration 756 first';
END IF;
IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.platform_settings'::regclass AND attname = 'weekly_market_day') THEN
  RAISE EXCEPTION '756: platform_settings.weekly_market_day missing — apply migration 756 first';
END IF;
SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
IF root IS NULL THEN RAISE EXCEPTION '756 SETUP: no root region'; END IF;
v_today := (now() AT TIME ZONE 'Africa/Cairo')::date;
v_dow := EXTRACT(DOW FROM v_today)::int;
v_tomorrow := v_today + 1;
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,mo,mo2,ca,cu]) z;
INSERT INTO public.users(id,email,role)
SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,mo,mo2,ca,cu]) z ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=ow;
UPDATE public.users SET role='admin' WHERE id=ca;
UPDATE public.users SET role='merchant' WHERE id IN (mo,mo2);
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ca,ow,true);
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ca,root,'descendants');
INSERT INTO public.merchants(id,owner_user_id,name,email,type,status,is_open,is_demo,is_demo_hidden)
VALUES (m1,mo,'756 store 1',mo::text||'@example.invalid','other','active',true,false,false),
       (m2,mo2,'756 store 2',mo2::text||'@example.invalid','other','active',true,false,false),
       (mDemo,mo,'756 demo store',mo::text||'@example.invalid','other','active',true,true,false),
       (mHidden,mo,'756 hidden store',mo::text||'@example.invalid','other','active',true,false,true);
-- Market day = today (so the market is LIVE today in this test).
PERFORM set_config('role','service_role',true);
UPDATE public.platform_settings SET weekly_market_day = v_dow WHERE id = 'default';
-- Fixture offers (service_role INSERT bypasses H2's force-pending trigger).
INSERT INTO public.offers(id,merchant_id,title,description,discount_type,discount_value,minimum_order,maximum_discount,product_ids,is_active,is_automatic,is_weekly_market,starts_at,expires_at,approval_status)
VALUES
  (o_good,   m1,'756 good','good offer','percentage',20,0,NULL,'[]'::jsonb,true,true,true,NULL,NULL,'approved'),
  (o_big,    m1,'756 big','big offer','percentage',30,0,NULL,'[]'::jsonb,true,true,true,NULL,NULL,'approved'),
  (o_small,  m1,'756 small','small offer','percentage',5,0,NULL,'[]'::jsonb,true,true,true,NULL,NULL,'approved'),
  (o_pending,m1,'756 pending','pending offer','percentage',25,0,NULL,'[]'::jsonb,false,true,true,NULL,NULL,'pending_review'),
  (o_inactive,m1,'756 inactive','inactive offer','percentage',25,0,NULL,'[]'::jsonb,false,true,true,NULL,NULL,'approved'),
  (o_manual, m1,'756 manual','manual offer','percentage',25,0,NULL,'[]'::jsonb,true,false,true,NULL,NULL,'approved'),
  (o_noopt,  m1,'756 noopt','not opted in','percentage',25,0,NULL,'[]'::jsonb,true,true,false,NULL,NULL,'approved'),
  (o_demo,   mDemo,'756 demo','demo shop offer','percentage',25,0,NULL,'[]'::jsonb,true,true,true,NULL,NULL,'approved'),
  (o_hidden, mHidden,'756 hidden','hidden shop offer','percentage',25,0,NULL,'[]'::jsonb,true,true,true,NULL,NULL,'approved'),
  (o_expired,m1,'756 expired','expired offer','percentage',25,0,NULL,'[]'::jsonb,true,true,true,NULL,(v_today::timestamp AT TIME ZONE 'Africa/Cairo') - interval '1 hour','approved'),
  (o_future, m1,'756 future','future offer','percentage',25,0,NULL,'[]'::jsonb,true,true,true,(v_tomorrow::timestamp AT TIME ZONE 'Africa/Cairo'),NULL,'approved');
PERFORM set_config('role','none',true);
CREATE TEMP TABLE _756_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _756_fx (k, v) VALUES
  ('ow', ow), ('mo', mo), ('mo2', mo2), ('ca', ca), ('cu', cu),
  ('m1', m1), ('m2', m2), ('mDemo', mDemo), ('mHidden', mHidden),
  ('o_good', o_good), ('o_big', o_big), ('o_small', o_small),
  ('o_pending', o_pending), ('o_inactive', o_inactive),
  ('o_manual', o_manual), ('o_noopt', o_noopt),
  ('o_demo', o_demo), ('o_hidden', o_hidden),
  ('o_expired', o_expired), ('o_future', o_future);
END
$do$, '756 SETUP: fixture merchants + offers, market day = today');

SELECT lives_ok($s1$
DO $do$
BEGIN
-- ─── S1. Structure ─────────────────────────────────────────────────────
-- opt-in column: boolean NOT NULL (default false, checked by the migration)
IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name='offers'
                  AND column_name='is_weekly_market' AND is_nullable='NO'
                  AND data_type='boolean') THEN
  RAISE EXCEPTION '756 S1: offers.is_weekly_market must be boolean NOT NULL';
END IF;
-- market-day column + CHECK 0..6 + default 5 (Friday)
IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name='platform_settings'
                  AND column_name='weekly_market_day' AND is_nullable='NO'
                  AND data_type='smallint') THEN
  RAISE EXCEPTION '756 S1: platform_settings.weekly_market_day must be smallint NOT NULL';
END IF;
IF NOT EXISTS (SELECT 1 FROM pg_constraint
                WHERE conrelid='public.platform_settings'::regclass
                  AND conname='platform_settings_weekly_market_day_check') THEN
  RAISE EXCEPTION '756 S1: weekly_market_day CHECK constraint missing';
END IF;
-- guard trigger on platform_settings
IF NOT EXISTS (SELECT 1 FROM pg_trigger
                WHERE tgrelid='public.platform_settings'::regclass
                  AND tgname='trg_guard_weekly_market_day') THEN
  RAISE EXCEPTION '756 S1: trg_guard_weekly_market_day missing';
END IF;
-- manage_offer CREATE patch: is_weekly_market in the INSERT
IF position('is_weekly_market' IN pg_get_functiondef('public.manage_offer(text,jsonb)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '756 S1: manage_offer has no is_weekly_market — 756 patch missing';
END IF;
-- list function is granted to anon (public read path)
IF NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges
                WHERE routine_schema='public' AND routine_name='list_weekly_market_offers'
                  AND grantee='anon' AND privilege_type='EXECUTE') THEN
  RAISE EXCEPTION '756 S1: list_weekly_market_offers must be EXECUTE-granted to anon';
END IF;
END
$do$, '756 S1: structure — columns, CHECK, guard trigger, manage_offer patch, anon grant');

SELECT lives_ok($s2$
DO $do$
DECLARE
  mo uuid; m2 uuid; o_noopt uuid; v_res jsonb; v_flag boolean; v_status text; v_active boolean;
BEGIN
-- ─── S2. Opt-in RPC ────────────────────────────────────────────────────
SELECT v INTO mo FROM _756_fx WHERE k='mo';
SELECT v INTO m2 FROM _756_fx WHERE k='m2';
SELECT v INTO o_noopt FROM _756_fx WHERE k='o_noopt';
-- merchant opts in (o_noopt belongs to m1, owned by mo)
PERFORM set_config('request.jwt.claims', json_build_object('sub',mo,'role','authenticated')::text, true);
PERFORM set_config('role','authenticated',true);
v_res := public.merchant_set_weekly_market(o_noopt, true);
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION '756 S2: opt-in failed (%s)', v_res::text;
END IF;
IF NOT (v_res->>'is_weekly_market')::boolean THEN
  RAISE EXCEPTION '756 S2: opt-in did not set the flag';
END IF;
-- merchant opts out again (restore fixture state for S4)
v_res := public.merchant_set_weekly_market(o_noopt, false);
IF (v_res->>'is_weekly_market')::boolean THEN
  RAISE EXCEPTION '756 S2: opt-out did not clear the flag';
END IF;
-- non-owner merchant (mo2 owns m2, not m1) gets FORBIDDEN
PERFORM set_config('request.jwt.claims', json_build_object('sub',(SELECT v FROM _756_fx WHERE k='mo2'),'role','authenticated')::text, true);
v_res := public.merchant_set_weekly_market(o_noopt, true);
IF (v_res->>'code') <> 'FORBIDDEN' THEN
  RAISE EXCEPTION '756 S2: non-owner opt-in must be FORBIDDEN, got %s', v_res::text;
END IF;
-- unauthenticated gets UNAUTHENTICATED
PERFORM set_config('role','none',true);
PERFORM set_config('request.jwt.claims','',true);
v_res := public.merchant_set_weekly_market(o_noopt, true);
IF (v_res->>'code') <> 'UNAUTHENTICATED' THEN
  RAISE EXCEPTION '756 S2: unauthenticated opt-in must be UNAUTHENTICATED, got %s', v_res::text;
END IF;
-- missing offer gets NOT_FOUND (as the merchant)
PERFORM set_config('request.jwt.claims', json_build_object('sub',mo,'role','authenticated')::text, true);
PERFORM set_config('role','authenticated',true);
v_res := public.merchant_set_weekly_market(gen_random_uuid(), true);
IF (v_res->>'code') <> 'NOT_FOUND' THEN
  RAISE EXCEPTION '756 S2: missing offer must be NOT_FOUND, got %s', v_res::text;
END IF;
PERFORM set_config('role','none',true);
-- opt-in does NOT touch approval state (H2 guard not tripped): o_noopt is
-- still approved + active after the opt-in/out round-trip.
SELECT is_weekly_market, approval_status, is_active INTO v_flag, v_status, v_active
  FROM public.offers WHERE id = o_noopt;
IF v_flag THEN RAISE EXCEPTION '756 S2: o_noopt flag not restored to false'; END IF;
IF v_status <> 'approved' OR NOT v_active THEN
  RAISE EXCEPTION '756 S2: opt-in round-trip changed approval state (%s/%s)', v_status, v_active;
END IF;
END
$do$, '756 S2: opt-in RPC — in/out, FORBIDDEN, UNAUTHENTICATED, NOT_FOUND, approval state untouched');

SELECT lives_ok($s3$
DO $do$
DECLARE
  mo uuid; m1 uuid; v_res jsonb; v_id uuid; v_flag boolean;
BEGIN
-- ─── S3. manage_offer CREATE accepts is_weekly_market ──────────────────
SELECT v INTO mo FROM _756_fx WHERE k='mo';
SELECT v INTO m1 FROM _756_fx WHERE k='m1';
PERFORM set_config('request.jwt.claims', json_build_object('sub',mo,'role','authenticated')::text, true);
PERFORM set_config('role','authenticated',true);
v_res := public.manage_offer('create', jsonb_build_object(
  'merchant_id', m1, 'title', '756 via manage_offer',
  'discount_type', 'percentage', 'discount_value', 15,
  'is_automatic', true, 'is_weekly_market', true));
PERFORM set_config('role','none',true);
IF NOT (v_res->>'ok')::boolean THEN
  RAISE EXCEPTION '756 S3: manage_offer create failed (%s)', v_res::text;
END IF;
v_id := (v_res->'offer'->>'id')::uuid;
SELECT is_weekly_market INTO v_flag FROM public.offers WHERE id = v_id;
IF NOT v_flag THEN
  RAISE EXCEPTION '756 S3: manage_offer create did not store is_weekly_market=true';
END IF;
-- the new offer starts pending_review + inactive (H2), so it does NOT
-- appear in the market list yet (proves S4's approval filter independently).
IF EXISTS (SELECT 1 FROM public.list_weekly_market_offers(20) WHERE offer_id = v_id) THEN
  RAISE EXCEPTION '756 S3: a pending offer must not appear in the market list';
END IF;
END
$do$, '756 S3: manage_offer CREATE stores is_weekly_market; new offer stays pending');

SELECT lives_ok($s4$
DO $do$
DECLARE
  v_n int; v_first uuid; v_ids uuid[];
BEGIN
-- ─── S4. List filters (market is LIVE today) ───────────────────────────
PERFORM set_config('role','anon',true);
-- exactly the 3 eligible offers appear
SELECT count(*) INTO v_n FROM public.list_weekly_market_offers(20);
IF v_n <> 3 THEN
  RAISE EXCEPTION '756 S4: expected 3 market offers, got %', v_n;
END IF;
-- ordered by discount DESC: 30% first, 5% last
SELECT offer_id INTO v_first FROM public.list_weekly_market_offers(20) ORDER BY discount_value DESC LIMIT 1;
IF v_first <> (SELECT v FROM _756_fx WHERE k='o_big') THEN
  RAISE EXCEPTION '756 S4: first market offer must be the 30%% one';
END IF;
-- every ineligible offer is absent
SELECT array_agg(offer_id) INTO v_ids FROM public.list_weekly_market_offers(20);
IF (SELECT v FROM _756_fx WHERE k='o_pending') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: pending offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_inactive') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: inactive offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_manual') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: non-automatic offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_noopt') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: non-opted-in offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_demo') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: demo-shop offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_hidden') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: hidden-demo-shop offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_expired') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: expired offer listed'; END IF;
IF (SELECT v FROM _756_fx WHERE k='o_future') = ANY(v_ids) THEN RAISE EXCEPTION '756 S4: future offer listed on today''s market'; END IF;
PERFORM set_config('role','none',true);
END
$do$, '756 S4: list filters — only approved+active+automatic+opted-in, discount order, demo excluded');

SELECT lives_ok($s5$
DO $do$
DECLARE
  v_today date; v_dow int; v_tom_dow int; v_market date; v_live boolean; v_n int; v_ids uuid[];
BEGIN
-- ─── S5. Market date + window ──────────────────────────────────────────
v_today := (now() AT TIME ZONE 'Africa/Cairo')::date;
v_dow := EXTRACT(DOW FROM v_today)::int;
-- today the market is live (market day = today)
PERFORM set_config('role','anon',true);
SELECT market_date, is_live INTO v_market, v_live FROM public.list_weekly_market_offers(20) LIMIT 1;
IF v_market <> v_today OR NOT v_live THEN
  RAISE EXCEPTION '756 S5: today''s market must be live with market_date=today (%s/%s)', v_market, v_live;
END IF;
PERFORM set_config('role','none',true);
-- move the market day to tomorrow: the market becomes a preview (not live)
-- and the future offer (starts tomorrow) now appears.
v_tom_dow := (v_dow + 1) % 7;
PERFORM set_config('role','service_role',true);
UPDATE public.platform_settings SET weekly_market_day = v_tom_dow WHERE id = 'default';
PERFORM set_config('role','none',true);
PERFORM set_config('role','anon',true);
SELECT market_date, is_live INTO v_market, v_live FROM public.list_weekly_market_offers(20) LIMIT 1;
IF v_market <> v_today + 1 OR v_live THEN
  RAISE EXCEPTION '756 S5: tomorrow''s market must be a preview (%s/%s)', v_market, v_live;
END IF;
SELECT array_agg(offer_id) INTO v_ids FROM public.list_weekly_market_offers(20);
IF NOT ((SELECT v FROM _756_fx WHERE k='o_future') = ANY(v_ids)) THEN
  RAISE EXCEPTION '756 S5: future offer must appear on tomorrow''s market';
END IF;
IF (SELECT v FROM _756_fx WHERE k='o_expired') = ANY(v_ids) THEN
  RAISE EXCEPTION '756 S5: expired offer must stay excluded on tomorrow''s market';
END IF;
SELECT count(*) INTO v_n FROM public.list_weekly_market_offers(20);
IF v_n <> 4 THEN
  RAISE EXCEPTION '756 S5: tomorrow''s market must list 4 offers, got %', v_n;
END IF;
PERFORM set_config('role','none',true);
-- restore the market day to today (fixture state for later sections)
PERFORM set_config('role','service_role',true);
UPDATE public.platform_settings SET weekly_market_day = v_dow WHERE id = 'default';
PERFORM set_config('role','none',true);
END
$do$, '756 S5: market date — live today, preview tomorrow, window shifts with it');

SELECT lives_ok($s6$
DO $do$
DECLARE
  ow uuid; ca uuid; cu uuid; v_res jsonb; v_day smallint; v_err text;
BEGIN
-- ─── S6. Setter + guard ────────────────────────────────────────────────
SELECT v INTO ow FROM _756_fx WHERE k='ow';
SELECT v INTO ca FROM _756_fx WHERE k='ca';
SELECT v INTO cu FROM _756_fx WHERE k='cu';
-- owner sets the day (valid)
PERFORM set_config('request.jwt.claims', json_build_object('sub',ow,'role','authenticated')::text, true);
PERFORM set_config('role','authenticated',true);
v_res := public.admin_set_weekly_market_day(0);
IF NOT ((v_res->>'weekly_market_day')::smallint = 0) THEN
  RAISE EXCEPTION '756 S6: owner set day 0 failed (%s)', v_res::text;
END IF;
-- invalid day rejected (7, -1, NULL)
BEGIN v_res := public.admin_set_weekly_market_day(7); v_err := 'NO ERROR';
EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
IF v_err NOT LIKE '%invalid_market_day%' THEN
  RAISE EXCEPTION '756 S6: day 7 must raise invalid_market_day, got %s', v_err;
END IF;
BEGIN v_res := public.admin_set_weekly_market_day(-1); v_err := 'NO ERROR';
EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
IF v_err NOT LIKE '%invalid_market_day%' THEN
  RAISE EXCEPTION '756 S6: day -1 must raise invalid_market_day, got %s', v_err;
END IF;
BEGIN v_res := public.admin_set_weekly_market_day(NULL); v_err := 'NO ERROR';
EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
IF v_err NOT LIKE '%invalid_market_day%' THEN
  RAISE EXCEPTION '756 S6: NULL day must raise invalid_market_day, got %s', v_err;
END IF;
-- plain customer (no SETTINGS_EDIT) rejected
PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
BEGIN v_res := public.admin_set_weekly_market_day(3); v_err := 'NO ERROR';
EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
IF v_err NOT LIKE '%SETTINGS_EDIT%' THEN
  RAISE EXCEPTION '756 S6: customer setter must raise SETTINGS_EDIT, got %s', v_err;
END IF;
-- country admin WITHOUT SETTINGS_EDIT: direct UPDATE is blocked by the guard
-- (the 367 policy admits a country admin; the guard is the second door).
PERFORM set_config('request.jwt.claims', json_build_object('sub',ca,'role','authenticated')::text, true);
BEGIN
  UPDATE public.platform_settings SET weekly_market_day = 3 WHERE id = 'default';
  v_err := 'NO ERROR';
EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
IF v_err NOT LIKE '%SETTINGS_EDIT%' THEN
  RAISE EXCEPTION '756 S6: guard must block a non-privileged admin direct UPDATE, got %s', v_err;
END IF;
PERFORM set_config('role','none',true);
-- restore the market day to today (owner)
PERFORM set_config('request.jwt.claims', json_build_object('sub',ow,'role','authenticated')::text, true);
PERFORM set_config('role','authenticated',true);
v_res := public.admin_set_weekly_market_day(
  EXTRACT(DOW FROM (now() AT TIME ZONE 'Africa/Cairo')::date)::smallint);
PERFORM set_config('role','none',true);
SELECT weekly_market_day INTO v_day FROM public.platform_settings WHERE id='default';
IF v_day <> EXTRACT(DOW FROM (now() AT TIME ZONE 'Africa/Cairo')::date)::smallint THEN
  RAISE EXCEPTION '756 S6: market day not restored to today''s DOW';
END IF;
END
$do$, '756 S6: setter — owner sets, invalid rejected, customer refused, guard blocks direct UPDATE');
SELECT * FROM finish();
ROLLBACK;
