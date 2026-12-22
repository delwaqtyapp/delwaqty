-- 1338 rollback (code-review HOLD H6 on #1899), executed once: the undo
-- must run on a system that merely has rides.
--
-- The rollback's evidence guard counted rides where
-- `arrival_location_verified IS NOT NULL`, but the column is NOT NULL
-- DEFAULT false, so every ride counted as evidence and the rollback
-- refused before changing anything even when no arrival evidence existed.
-- Fail-closed is right; counting default false as evidence made the undo
-- dead code. The guard now counts only true evidence: a verified arrival,
-- or a recorded acceptance/arrival distance or position.
--
-- This file runs the rollbacks in chain order (1404 first - its appeals
-- table references merchant_penalties and its settle splice sits on
-- 1339's body; then 1401, which widens
-- the refund helper 1398 spliced; then 1400, whose refusing route and
-- hold trigger sit on 1398's incident rows; then 1399's collector; then
-- 1398, whose rollback restores the captain bodies 1386's rollback
-- pins; then 1386, which patches both refusal bodies this chain
-- installs and whose rollback restores the 1384 bodies; then 1384,
-- whose rollback restores the bodies 1339's rollback pins; then 1339,
-- whose doors and views sit on 1338's table; then 1338) against a
-- database whose only ride carries
-- the column defaults: verified false, no distances, no positions. That
-- ride is the counter-case: with the old guard the 1338 rollback refuses
-- here and this file fails; with the fixed guard the undo completes. The
-- read-backs are taken from the catalog after the files have run, not
-- from their text.
--
-- Everything below rolls back, so this file leaves the database as it
-- found it.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();  -- a ride with no evidence at all
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1338 rollback fixture',
           '+2010934'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1338 rollback shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1338 rollback captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1338 rollback shop', dr, 'preparing', 'pending', 'cash', 100, 20, 120);
  -- No evidence columns named: the row carries the defaults the old guard
  -- miscounted - arrival_location_verified false, every distance and
  -- position NULL.
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'matched',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr);
  ASSERT EXISTS (SELECT 1 FROM public.rides
                  WHERE id = r1 AND arrival_location_verified = false
                    AND arrival_distance_m IS NULL AND accepted_distance_km IS NULL
                    AND accepted_lat IS NULL AND accepted_lon IS NULL),
    '1338 H6: the no-evidence ride fixture did not land, so the rollback below would prove nothing';
  ASSERT to_regclass('public.merchant_penalties') IS NOT NULL,
    '1338 H6: merchant_penalties is missing before the rollback, so its absence after would prove nothing';
  ASSERT to_regprocedure('public.merchant_ack_merchant_penalty(uuid)') IS NOT NULL,
    '1338 H6: the acknowledgement door is missing before the rollback';
  ASSERT to_regclass('public.merchant_penalty_appeals') IS NOT NULL,
    '1338 H6: the 1404 appeals table is missing before the rollback, so its absence after would prove nothing';
END $$;

-- ── the rollbacks, run for real, newest first: 1404's appeal layer
-- (its appeals FK references merchant_penalties, so 1338's DROP TABLE
-- cannot run until 1404's rollback drops the appeals table), 1401's
-- helper widening, 1400's refusing route and hold trigger, 1399's
-- collector, then 1398
-- (its rollback restores the captain bodies to the 1386 pins 1386's
-- rollback expects), then 1386's body patches (its rollback restores
-- the refusal body to the 1339-era pin 1339's rollback expects), then
-- 1384's deadline layer (its rollback restores the 1339 bodies), then
-- 1339's doors and views, then 1338 ──
\i supabase/rollback/1404_merchant_penalty_appeal_and_waiver_rollback.sql
\i supabase/rollback/1401_order_refund_credited_counts_remainders_rollback.sql
\i supabase/rollback/1400_refusal_collection_required_and_fee_held_rollback.sql
\i supabase/rollback/1399_pay_my_delivery_debt_rollback.sql
\i supabase/rollback/1398_refusal_debt_and_reversal_rollback.sql
\i supabase/rollback/1386_captain_fee_server_flags_rollback.sql
\i supabase/rollback/1384_merchant_penalty_ack_timeout_escalation_rollback.sql
\i supabase/rollback/1339_merchant_penalty_collection_and_refusal_earning_type_rollback.sql
\i supabase/rollback/1338_arrival_penalty_and_door_refusal_rollback.sql

DO $$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'rides'
     AND column_name IN ('accepted_lat','accepted_lon','accepted_distance_km',
                         'arrival_distance_m','arrival_location_verified');
  ASSERT n = 0,
    '1338 H6: the evidence columns survived the rollback ('||n||' still present), so the undo did not run';
  ASSERT to_regclass('public.merchant_penalties') IS NULL,
    '1338 H6: merchant_penalties survived the rollback';
  ASSERT to_regclass('public.merchant_penalty_appeals') IS NULL,
    '1338 H6: the 1404 appeals table survived the rollback chain';
  ASSERT to_regprocedure('public.merchant_ack_merchant_penalty(uuid)') IS NULL,
    '1338 H6: the acknowledgement door survived the rollback';
  ASSERT to_regprocedure('public.admin_decide_merchant_penalty(uuid,text,text)') IS NULL,
    '1338 H6: the admin decision door survived the 1339 rollback';
  ASSERT to_regprocedure('public.driver_arrive(uuid,uuid)') IS NOT NULL,
    '1338 H6: driver_arrive is gone after the rollback - the undo must restore it, not delete it';
  ASSERT to_regprocedure('public.cancel_order(uuid,text)') IS NOT NULL,
    '1338 H6: cancel_order is gone after the rollback';
  -- the ride that carried no evidence is still there: the undo removes
  -- 1338's columns, not the system's rides
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE status = 'matched'),
    '1338 H6: the no-evidence ride vanished in the rollback';
  RAISE NOTICE '1338 H6 rollback evidence-guard test: all assertions passed';
END $$;

ROLLBACK;
