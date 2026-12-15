-- Test for 1395 (handoff follow-up re-cut of 1122). Run after the
-- migration, on the final schema. Everything is rolled back.
--
--   A  the static bodies: the driver refusal no longer names a confirmed
--      captain, the merchant path authorizes the merchant owner and
--      writes no captain filer, the captain-change backfill is
--      side-aware and the settled lock is loud, the follow-up list
--      returns the complaining side beside the reason, the sweep
--      carries both audiences' screens and separate keys, the
--      obligation guard sits before the close, and every posture is
--      the pinned one. The exact
--      body digests are the migration's own postcheck, proven there;
--      this file asserts what the bodies do, in B and C, by calling
--      them.
--   B  the behaviour, by calling the thing, on handoff rows the real
--      delivery transition wrote: the captain who confirmed first can
--      complain and the complaint freezes confirmation and settlement;
--      the merchant who confirmed first can complain at parity and his
--      complaint names no captain; a stranger is refused; a repeat
--      complaint is answered already with one notice; the 5-in-24h
--      limit holds per merchant and side; a merchant complaint moved
--      to another captain keeps its side and gains no filer, while a
--      driver's keeps its filer; a settled handoff refuses a captain
--      change loudly and refuses a late complaint; the sweep announces
--      a stuck handoff to the merchant on his wallet screen and to the
--      owner on the follow-up list, once each, and a second sweep
--      announces nothing new; the owner's follow-up list names the
--      complaining side on each complaint row - 'driver' on the
--      captain's, 'merchant' on the merchant's, no side on a row
--      nobody complained about - so the two complaints this file
--      separates are distinguishable where the owner acts; the owner
--      cannot close over an open goods obligation and can close once
--      it is settled. The arms
--      that pass are what let this file tell a narrowed refusal from a
--      function that refuses everything.
--   C  the red world, rebuilt by hand: the splices come back out of
--      the four bodies and the merchant path is dropped. The rebuilt
--      driver body refuses the captain who confirmed first, the
--      merchant name holds no function at all, the rebuilt owner body
--      closes a handoff over an open obligation, the rebuilt
--      captain-change writes a captain's id onto a merchant complaint
--      it carries, and the rebuilt list returns no complaining side
--      at all, so a merchant's complaint and a captain's are the same
--      row to the owner - the five holes, live. The splices go back in, the
--      merchant path is recreated, and the same calls answer the fixed
--      way. A splice whose anchors had quietly moved would refuse in
--      this section instead of healing, and this file would say so.
--   D  the cron job and the column, re-asserted statically: the job
--      holds its name on the 30-minute schedule, the column carries
--      its check constraint, and no complaint row lacks a side.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- A: the static bodies ---------------------------------------------------------
DO $a1395$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: driver_file_handoff_complaint is missing';
  ASSERT position('driver_confirmed_at IS NOT NULL' in v_src) = 0,
    'A: the driver complaint still refuses a captain who confirmed';
  ASSERT position('''both_confirmed'', ''resolved''' in v_src) > 0,
    'A: the settled-state refusal is gone - a settled handoff must stay un-complainable';
  ASSERT position('complaint_side = ''driver''' in v_src) > 0
     AND position('RATE_LIMITED' in v_src) > 0
     AND position('REASON_REQUIRED' in v_src) > 0
     AND position('UNAUTHENTICATED' in v_src) > 0,
    'A: the driver body lost its side record or a refusal it had';
  ASSERT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure),
    'A: driver lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE'),
    'A: authenticated lost EXECUTE on the driver complaint';
  ASSERT NOT has_function_privilege('anon', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE'),
    'A: the driver complaint is executable by anon';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: merchant_file_handoff_complaint is missing - the merchant has no path';
  ASSERT position('owner_user_id' in v_src) > 0,
    'A: the merchant complaint does not authorize the merchant owner';
  ASSERT position('complaint_side = ''merchant''' in v_src) > 0
     AND position('RATE_LIMITED' in v_src) > 0
     AND position('''both_confirmed'', ''resolved''' in v_src) > 0,
    'A: the merchant body lost its side record, its rate limit or its settled refusal';
  ASSERT position('complaint_filed_by = ' in v_src) = 0,
    'A: the merchant path writes complaint_filed_by - a captain''s column';
  ASSERT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure),
    'A: merchant lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', 'public.merchant_file_handoff_complaint(uuid,text)', 'EXECUTE'),
    'A: authenticated lost EXECUTE on the merchant complaint';
  ASSERT NOT has_function_privilege('anon', 'public.merchant_file_handoff_complaint(uuid,text)', 'EXECUTE'),
    'A: the merchant complaint is executable by anon';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: _direct_handoff_captain_change is missing';
  ASSERT position('COALESCE(NEW.complaint_side, OLD.complaint_side) = ''driver''' in v_src) > 0,
    'A: the filer backfill is not side-aware';
  ASSERT position('HANDOFF_CAPTAIN_LOCKED' in v_src) > 0,
    'A: a settled handoff still changes captain silently';
  ASSERT NOT has_function_privilege('authenticated', 'public._direct_handoff_captain_change()', 'EXECUTE')
     AND NOT has_function_privilege('anon', 'public._direct_handoff_captain_change()', 'EXECUTE'),
    'A: captain-change is executable by a client role';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.direct_handoffs'::regclass
                    AND tgname = 'trg_direct_handoff_captain_change' AND NOT tgisinternal),
    'A: trg_direct_handoff_captain_change is gone';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._handoff_followup_announce()'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: _handoff_followup_announce is missing';
  ASSERT position('/merchant-dashboard/wallet' in v_src) > 0
     AND position('/admin/handoffs' in v_src) > 0,
    'A: the sweep does not reach both audiences on their own screens';
  ASSERT position('handoff_followup:owner:' in v_src) > 0
     AND position('handoff_followup:merchant:' in v_src) > 0,
    'A: the sweep shares one key across two audiences';
  ASSERT NOT has_function_privilege('authenticated', 'public._handoff_followup_announce()', 'EXECUTE')
     AND NOT has_function_privilege('anon', 'public._handoff_followup_announce()', 'EXECUTE'),
    'A: the sweep is executable by a client role';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: owner_resolve_handoff is missing';
  ASSERT position('OBLIGATION_OPEN' in v_src) > 0
     AND position('kind = ''goods''' in v_src) > 0
     AND position('status = ''open''' in v_src) > 0,
    'A: the obligation guard is not in the body';
  ASSERT position('OBLIGATION_OPEN' in v_src) < position('SET state = ''resolved''' in v_src),
    'A: the obligation guard sits after the close';
  ASSERT position('FORBIDDEN' in v_src) > 0 AND position('INVALID_STATE' in v_src) > 0,
    'A: owner-resolve lost a refusal it had';
  ASSERT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure),
    'A: owner-resolve lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE')
     AND NOT has_function_privilege('anon', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE'),
    'A: owner-resolve EXECUTE posture moved';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: admin_list_handoff_followups is missing';
  ASSERT position('''complaint_side'', complaint_side' in v_src) > 0,
    'A: the follow-up list does not return which side complained - a merchant complaint and a captain complaint are the same row to the owner';
  ASSERT position('''complaint_reason'', complaint_reason' in v_src) > 0
     AND position('''delivered_at'', delivered_at' in v_src) > 0
     AND position('FORBIDDEN' in v_src) > 0,
    'A: the follow-up list lost an output or its owner refusal';
  ASSERT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure),
    'A: admin list lost SECURITY DEFINER';
  ASSERT has_function_privilege('authenticated', 'public.admin_list_handoff_followups(integer)', 'EXECUTE')
     AND NOT has_function_privilege('anon', 'public.admin_list_handoff_followups(integer)', 'EXECUTE'),
    'A: admin-list EXECUTE posture moved';
END
$a1395$;

-- B: the behaviour, by calling the thing ---------------------------------------
DO $b1395$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid(); ow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
  ox uuid[] := ARRAY[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  r jsonb; st text; n integer; v_err text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,du2,ow]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du,du2,ow]) x ON CONFLICT(id) DO NOTHING;
  -- THE AUDIENCE. Both complaint paths notify `users WHERE role = 'owner'`.
  -- No migration seeds an owner, so a fixture of customers gets zero notices
  -- and the assertions below would be measuring the fixture, not the code.
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Handoff followup fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Followup Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, 'Followup Driver Two', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, 'handoff followup fixture rule'),
         ('account_type', 'merchant', 3, 'handoff followup fixture rule');

  -- the fixture drives the real delivery transition, so the handoff rows are
  -- the ones the producer writes rather than rows the test invented
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'Handoff followup fixture',dr,'delivering','pending','cash',100,20,120),
           (o2,c,m1,'Handoff followup fixture',dr,'delivering','pending','cash',100,20,120),
           (o6,c,m1,'Handoff followup fixture',dr,'delivering','pending','cash',100,20,120);
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2, o6);
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2, o6);
  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id IN (o1, o2, o6);
  ASSERT n = 3, 'B: the delivery transition wrote ' || n || ' handoff rows, not three';

  -- ── o1: the captain confirms first, the merchant never does ──
  PERFORM pg_temp.as_user(du);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: captain confirm failed: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'driver_confirmed', 'B: the captain''s confirm left the handoff ' || st;

  -- THE FIX. 907 refused this call with INVALID_STATE because the captain
  -- had already confirmed, which locked out the only party with something
  -- to report.
  r := public.driver_file_handoff_complaint(o1, 'التاجر مكتبش يستلم');
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: a captain who confirmed first cannot complain: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'complaint', 'B: the captain''s complaint left the handoff ' || st;
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o1) = 'driver',
    'B: the captain''s complaint did not record its side';
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o1) = dr,
    'B: the captain''s complaint did not record its filer';
  ASSERT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = ow AND type = 'handoff_complaint'
                    AND (data->>'order_id')::uuid = o1),
    'B: the captain''s complaint did not reach the owner';

  -- the complaint freezes the handoff: the merchant cannot confirm it into
  -- settlement, and no money moves under it
  PERFORM pg_temp.as_user(mo);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'B: a complaint no longer blocks confirmation: ' || r::text;
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods') = 'open',
    'B: a frozen handoff settled its obligation';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission'),
    'B: a frozen handoff charged the captain';

  -- a driver's complaint moved to another captain keeps its filer and side
  UPDATE public.direct_handoffs SET driver_id = dr2 WHERE order_id = o1;
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o1) = dr,
    'B: a moved driver complaint lost or changed its filer';
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o1) = 'driver',
    'B: a moved driver complaint lost its side';
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o1) = 'complaint',
    'B: a moved complaint stopped being a complaint';
  UPDATE public.direct_handoffs SET driver_id = dr WHERE order_id = o1;

  -- ── o2: the merchant confirms first, the captain never does ──
  r := public.confirm_handoff(o2);
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: merchant confirm failed: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o2;
  ASSERT st = 'merchant_confirmed', 'B: the merchant''s confirm left the handoff ' || st;

  -- THE OTHER HALF OF THE FIX: before this file the merchant had no path
  -- at any state.
  r := public.merchant_file_handoff_complaint(o2, 'الكابتن ماردش يأكد');
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: a merchant who confirmed first cannot complain: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o2;
  ASSERT st = 'complaint', 'B: the merchant''s complaint left the handoff ' || st;
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o2) = 'merchant',
    'B: the merchant''s complaint did not record its side';
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o2) IS NULL,
    'B: a merchant''s complaint wrote a captain''s id into complaint_filed_by';
  ASSERT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = ow AND type = 'handoff_complaint_merchant'
                    AND (data->>'order_id')::uuid = o2),
    'B: the merchant''s complaint did not reach the owner';

  -- the captain cannot push it to settlement either
  PERFORM pg_temp.as_user(du);
  r := public.confirm_handoff(o2);
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'B: a complaint no longer blocks the captain''s confirmation: ' || r::text;

  -- a stranger is neither side
  r := public.merchant_file_handoff_complaint(o2, 'x y z');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'NOT_FOUND',
    'B: a non-merchant filed a merchant complaint: ' || r::text;
  PERFORM pg_temp.as_user(c);
  r := public.driver_file_handoff_complaint(o2, 'x y z');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'NOT_FOUND',
    'B: a non-captain filed a driver complaint: ' || r::text;

  -- a merchant's complaint moved to another captain gains no filer
  UPDATE public.direct_handoffs SET driver_id = dr2 WHERE order_id = o2;
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o2) IS NULL,
    'B: a moved merchant complaint gained a captain''s id as its filer';
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o2) = 'merchant',
    'B: a moved merchant complaint lost its side';
  UPDATE public.direct_handoffs SET driver_id = dr WHERE order_id = o2;

  -- ── one complaint per handoff ──
  PERFORM pg_temp.as_user(mo);
  r := public.merchant_file_handoff_complaint(o2, 'الكابتن ماردش يأكد');
  ASSERT (r->>'already')::boolean IS TRUE, 'B: a repeat complaint was not answered already: ' || r::text;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = ow AND type = 'handoff_complaint_merchant' AND (data->>'order_id')::uuid = o2;
  ASSERT n = 1, 'B: the two merchant complaint calls wrote ' || n || ' notices to the owner, not one';

  -- ── the 5-in-24h limit, counted per merchant and per side ──
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    SELECT x, c, m1, 'Handoff followup fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120 FROM unnest(ox) x;
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, complaint_reason, complaint_at, complaint_side)
    SELECT x, m1, dr, 100, 'complaint', 'حد سابق', now() - interval '1 hour', 'merchant' FROM unnest(ox) x;
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o3, c, m1, 'Handoff followup fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o3, m1, dr, 100, 'pending');
  r := public.merchant_file_handoff_complaint(o3, 'التسليم واقف');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'RATE_LIMITED',
    'B: the merchant complaint limit did not hold: ' || r::text;

  -- ── o6: settled is settled - no late complaint, no silent captain change ──
  PERFORM pg_temp.as_user(du);
  r := public.confirm_handoff(o6);
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: o6 captain confirm failed: ' || r::text;
  PERFORM pg_temp.as_user(mo);
  r := public.confirm_handoff(o6);
  ASSERT (r->>'ok')::boolean IS TRUE, 'B: o6 merchant confirm failed: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o6;
  ASSERT st = 'both_confirmed', 'B: o6 did not settle to both_confirmed, it is ' || st;
  PERFORM pg_temp.as_user(du);
  r := public.driver_file_handoff_complaint(o6, 'شكوى متأخرة');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'B: a settled handoff accepted a driver complaint: ' || r::text;
  PERFORM pg_temp.as_user(mo);
  r := public.merchant_file_handoff_complaint(o6, 'شكوى متأخرة');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'B: a settled handoff accepted a merchant complaint: ' || r::text;
  v_err := NULL;
  BEGIN
    UPDATE public.direct_handoffs SET driver_id = dr2 WHERE order_id = o6;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err IS NOT NULL AND position('HANDOFF_CAPTAIN_LOCKED' in v_err) > 0,
    'B: a settled handoff changed captain without the loud refusal (error was: ' || coalesce(v_err, 'none') || ')';
  ASSERT (SELECT driver_id FROM public.direct_handoffs WHERE order_id = o6) = dr,
    'B: the settled handoff moved captain anyway';

  -- ── the list announces itself, to both audiences, once ──
  UPDATE public.direct_handoffs SET delivered_at = now() - interval '25 hours'
   WHERE order_id IN (o1, o2);
  -- the 24-hour branch on its own terms, because o1 and o2 are already
  -- complaints and would be swept by the complaint branch whatever their
  -- age: o4 has sat past the line without a complaint, o5 has not
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o4, c, m1, 'Handoff followup fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120),
           (o5, c, m1, 'Handoff followup fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, merchant_confirmed_at, delivered_at)
    VALUES (o4, m1, dr, 100, 'merchant_confirmed', now() - interval '25 hours', now() - interval '25 hours'),
           (o5, m1, dr, 100, 'merchant_confirmed', now(), now());
  PERFORM public._handoff_followup_announce();

  ASSERT (SELECT count(*) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o4) = 2,
    'B: a handoff past 24 hours with no complaint was not announced to both audiences';
  ASSERT NOT EXISTS (SELECT 1 FROM public.notifications
                      WHERE idempotency_key LIKE 'handoff_followup:%'
                        AND (data->>'entity_id')::uuid = o5),
    'B: a handoff inside the 24 hours was announced';

  -- The recipient is the assertion, not the key. A sweep that told only
  -- the merchant, or only the owner, passes a key-and-count test; it does
  -- not pass these.
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE user_id = mo
             AND idempotency_key = 'handoff_followup:merchant:' || o1::text
             AND deep_link = '/merchant-dashboard/wallet') = 1,
    'B: the sweep did not reach the merchant on the screen where he confirms or complains';
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE user_id = ow
             AND idempotency_key = 'handoff_followup:owner:' || ow::text || ':' || o1::text
             AND deep_link = '/admin/handoffs') = 1,
    'B: the sweep did not reach the platform owner whose follow-up list this is';
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o1) = 2,
    'B: one stuck handoff did not produce exactly two notices, one per audience';
  ASSERT (SELECT count(DISTINCT deep_link) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o1) = 2,
    'B: both audiences were sent to the same route';

  SELECT count(*) INTO n FROM public.notifications WHERE idempotency_key LIKE 'handoff_followup:%';
  PERFORM public._handoff_followup_announce();
  ASSERT (SELECT count(*) FROM public.notifications WHERE idempotency_key LIKE 'handoff_followup:%') = n,
    'B: a second sweep announced the same handoffs again';

  -- ── the owner's list names who complained ──
  -- The side is recorded by both complaint paths; this is the read the
  -- owner acts on. Without it the captain's complaint (o1) and the
  -- merchant's (o2) reach his screen as the same card.
  PERFORM pg_temp.as_user(ow);
  r := public.admin_list_handoff_followups();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o1 AND i->>'complaint_side' = 'driver'),
    'B: the follow-up list does not name the captain as the complaining side on o1: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o2 AND i->>'complaint_side' = 'merchant'),
    'B: the follow-up list does not name the merchant as the complaining side on o2: ' || r::text;
  -- a row nobody complained about carries the key with no side, so the
  -- screen can tell "no complaint" from "the list never said"
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o4 AND i ? 'complaint_side'
                    AND i->>'complaint_side' IS NULL),
    'B: a complaint-free row in the follow-up list carries a side, or no side key at all: ' || r::text;
  -- and the two complaint rows are distinguishable from each other, not
  -- merely present: the sides differ
  ASSERT (SELECT i->>'complaint_side' FROM jsonb_array_elements(r->'items') i
           WHERE (i->>'order_id')::uuid = o1)
      <> (SELECT i->>'complaint_side' FROM jsonb_array_elements(r->'items') i
           WHERE (i->>'order_id')::uuid = o2),
    'B: the captain complaint and the merchant complaint carry the same side in the follow-up list';

  -- ── the owner cannot close a case the money has not closed ──
  PERFORM pg_temp.as_user(ow);
  r := public.owner_resolve_handoff(o1, 'closing it anyway');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'OBLIGATION_OPEN',
    'B: the owner closed a handoff whose goods obligation is still open: ' || r::text;
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o1) = 'complaint',
    'B: the refused close changed the handoff state anyway';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(public.admin_list_handoff_followups()->'items') i
                  WHERE (i->>'order_id')::uuid = o1),
    'B: the refused close took the handoff out of the follow-up list';
  -- the guard is scoped to the obligation, not a blanket refusal: o3 has none
  r := public.owner_resolve_handoff(o3, 'nothing owed on this one');
  ASSERT (r->>'ok')::boolean IS TRUE,
    'B: a handoff with no open obligation could not be closed: ' || r::text;
  -- and once the obligation is settled, the close goes through
  -- settled the way 1388's closure-attribution check requires a settled row
  -- to be written: a route and a settled amount, no shortfall to attribute
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = amount
   WHERE order_id = o1 AND kind = 'goods';
  r := public.owner_resolve_handoff(o1, 'obligation cleared, closing');
  ASSERT (r->>'ok')::boolean IS TRUE,
    'B: a handoff whose obligation was settled could not be closed: ' || r::text;
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o1) = 'resolved',
    'B: the settled close did not resolve the handoff';
  -- a non-owner still gets the old refusal
  PERFORM pg_temp.as_user(mo);
  v_err := NULL;
  BEGIN
    r := public.owner_resolve_handoff(o2, 'not mine to close');
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err IS NOT NULL AND position('FORBIDDEN' in v_err) > 0,
    'B: a non-owner closed a handoff (error was: ' || coalesce(v_err, 'none') || ')';

  -- nothing closed itself, and nothing settled on its own
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o2) = 'complaint',
    'B: o2 closed itself';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_obligations
                      WHERE order_id = o2 AND kind = 'goods' AND status <> 'open'),
    'B: a stuck handoff settled its obligation on its own';
END
$b1395$;

-- C: the red world, rebuilt by hand --------------------------------------------
DO $c1395$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid(); ow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  o7 uuid := gen_random_uuid(); o8 uuid := gen_random_uuid(); o9 uuid := gen_random_uuid();
  r jsonb; v_src text; v_def text; v_new text;
  d_old0 text := $cd0$  IF h.state IN ('both_confirmed', 'resolved') OR h.driver_confirmed_at IS NOT NULL THEN
$cd0$;
  d_new0 text := $cd1$  -- 1395: 907 refused a captain who had already confirmed. He is the first confirmer
  -- this file exists for, so only the settled states refuse him now.
  IF h.state IN ('both_confirmed', 'resolved') THEN
$cd1$;
  d_old1 text := $cd2$         complaint_filed_by = h.driver_id
$cd2$;
  d_new1 text := $cd3$         complaint_filed_by = h.driver_id, complaint_side = 'driver'
$cd3$;
  c_old0 text := $cc0$  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    RAISE WARNING '907: handoff % is %; it stays with the captain it names', OLD.order_id, OLD.state;
    NEW.driver_id := OLD.driver_id;
    RETURN NEW;
  END IF;
$cc0$;
  c_new0 text := $cc1$  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    -- 1395: a reassignment silently reverted into a log line looks handled and is not.
    -- Once the money for this handoff is settled the captain it names is the captain who
    -- is paid, so a change to it is refused where the person making it can see the
    -- refusal, and the handoff moves only through the dispute path.
    RAISE EXCEPTION 'HANDOFF_CAPTAIN_LOCKED: handoff % is % and stays with the captain it names (driver %). Moving it needs the dispute path, not an update.',
      OLD.order_id, OLD.state, OLD.driver_id
      USING ERRCODE = 'P0001';
  END IF;
$cc1$;
  c_old1 text := $cc2$    NEW.driver_confirmed_at := NULL;
    NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
$cc2$;
  c_new1 text := $cc3$    NEW.driver_confirmed_at := NULL;
    -- 1395: the filer is recorded only for a driver's complaint: complaint_filed_by is a
    -- drivers(id) and cannot hold a merchant, so a merchant's complaint must not gain a
    -- captain's name when the handoff later moves.
    IF COALESCE(NEW.complaint_side, OLD.complaint_side) = 'driver' THEN
      NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    END IF;
    NEW.complaint_side := COALESCE(NEW.complaint_side, OLD.complaint_side);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
$cc3$;
  o_old0 text := $co0$BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
$co0$;
  l_old0 text := $cl0$'complaint_reason', complaint_reason, 'delivered_at', delivered_at$cl0$;
  l_new0 text := $cl1$'complaint_reason', complaint_reason, 'complaint_side', complaint_side, 'delivered_at', delivered_at$cl1$;
  o_new0 text := $co1$DECLARE v_ob uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 1395: the money this handoff exists to settle. Closing the row while it is open
  -- would remove the case from the follow-up list and the sweep, and a resolved row
  -- cannot be confirmed (533:490), so the handoff path could never settle it afterwards.
  SELECT id INTO v_ob FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
   LIMIT 1;
  IF v_ob IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OPEN',
      'message_ar', 'فيه مستحقات مفتوحة على الطلب ده. اقفلها الأول، بعدين اقفل المتابعة.',
      'message_en', 'This order still has an open goods obligation. Clear it first, then close the follow-up.');
  END IF;
$co1$;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,du2,ow]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Red '||left(x::text,4),
           '+2010009'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du,du2,ow]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Handoff red fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Red Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, 'Red Driver Two', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- take the splices back out: the four pre-images, rebuilt by removal
  v_def := pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure);
  v_new := replace(replace(v_def, d_new0, d_old0), d_new1, d_old1);
  ASSERT v_new <> v_def, 'C: removing the driver splices changed nothing - the anchors moved';
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  ASSERT position('driver_confirmed_at IS NOT NULL' in v_src) > 0,
    'C: the rebuilt driver body does not carry the confirmed-captain refusal - the red world is not red';
  ASSERT position('complaint_side' in v_src) = 0,
    'C: the rebuilt driver body still records a side - the splice removal was partial';

  v_def := pg_get_functiondef('public._direct_handoff_captain_change()'::regprocedure);
  v_new := replace(replace(v_def, c_new0, c_old0), c_new1, c_old1);
  ASSERT v_new <> v_def, 'C: removing the captain splices changed nothing - the anchors moved';
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  ASSERT position('HANDOFF_CAPTAIN_LOCKED' in v_src) = 0,
    'C: the rebuilt captain body still refuses a settled captain change loudly - the red world is not red';
  ASSERT position('complaint_side' in v_src) = 0,
    'C: the rebuilt captain body still reads the side - the splice removal was partial';

  v_def := pg_get_functiondef('public.owner_resolve_handoff(uuid,text)'::regprocedure);
  v_new := replace(v_def, o_new0, o_old0);
  ASSERT v_new <> v_def, 'C: removing the owner splice changed nothing - the anchor moved';
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  ASSERT position('OBLIGATION_OPEN' in v_src) = 0,
    'C: the rebuilt owner body still carries the obligation guard - the red world is not red';

  v_def := pg_get_functiondef('public.admin_list_handoff_followups(integer)'::regprocedure);
  v_new := replace(v_def, l_new0, l_old0);
  ASSERT v_new <> v_def, 'C: removing the admin-list splice changed nothing - the anchor moved';
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  ASSERT position('''complaint_side''' in v_src) = 0,
    'C: the rebuilt list still returns a complaining side - the red world is not red';
  ASSERT position('''complaint_reason'', complaint_reason' in v_src) > 0,
    'C: the rebuilt list lost the reason too - the splice removal took more than the side';

  DROP FUNCTION public.merchant_file_handoff_complaint(uuid, text);
  ASSERT to_regprocedure('public.merchant_file_handoff_complaint(uuid,text)') IS NULL,
    'C: the merchant path survived its own drop - the red world is not red';

  -- hole 1: the captain who confirmed first is refused
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o7,c,m1,'Handoff red fixture',dr,'pending','pending','cash',100,20,120),
           (o8,c,m1,'Handoff red fixture',dr,'pending','pending','cash',100,20,120),
           (o9,c,m1,'Handoff red fixture',dr,'pending','pending','cash',100,20,120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o7, m1, dr, 100, 'driver_confirmed', now());
  PERFORM pg_temp.as_user(du);
  r := public.driver_file_handoff_complaint(o7, 'التاجر مكتبش يستلم');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'C: the red driver body did not refuse the confirmed-first captain - the hole is not live: ' || r::text;

  -- hole 3: the owner closes over an open goods obligation
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o8, m1, dr, 100, 'complaint');
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, status, due_at)
    VALUES (dr, o8, m1, 'goods', 100, 'merchant', 'open', now() + interval '2 hours');
  PERFORM pg_temp.as_user(ow);
  r := public.owner_resolve_handoff(o8, 'closing over the money');
  ASSERT (r->>'ok')::boolean IS TRUE,
    'C: the red owner body refused the close - the hole is not live: ' || r::text;
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o8) = 'resolved',
    'C: the red close did not resolve the handoff';
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o8 AND kind = 'goods') = 'open',
    'C: the red close settled the obligation - the hole is a different shape';

  -- hole 4: the red captain-change writes a captain onto a merchant complaint
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, complaint_reason, complaint_at, complaint_side)
    VALUES (o9, m1, dr, 100, 'complaint', 'الكابتن ماردش', now(), 'merchant');
  UPDATE public.direct_handoffs SET driver_id = dr2 WHERE order_id = o9;
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o9) = dr,
    'C: the red captain-change did not backfill a filer onto the merchant complaint - the hole is not live';

  -- hole 5: the red list cannot say who complained. o9's row records
  -- 'merchant' in the table, but the owner's read carries no side at
  -- all - the key is absent, not merely empty - so his screen shows
  -- the merchant's complaint exactly as it would a captain's.
  PERFORM pg_temp.as_user(ow);
  r := public.admin_list_handoff_followups();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o9),
    'C: the red list does not carry the merchant complaint row at all - the hole is a different shape';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                      WHERE (i->>'order_id')::uuid = o9 AND i ? 'complaint_side'),
    'C: the red list returns a complaining side - the hole is not live';

  -- put the fix back: splices in, merchant path recreated
  v_def := pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure);
  EXECUTE replace(replace(v_def, d_old0, d_new0), d_old1, d_new1);
  v_def := pg_get_functiondef('public._direct_handoff_captain_change()'::regprocedure);
  EXECUTE replace(replace(v_def, c_old0, c_new0), c_old1, c_new1);
  v_def := pg_get_functiondef('public.owner_resolve_handoff(uuid,text)'::regprocedure);
  EXECUTE replace(v_def, o_old0, o_new0);
  v_def := pg_get_functiondef('public.admin_list_handoff_followups(integer)'::regprocedure);
  EXECUTE replace(v_def, l_old0, l_new0);
  EXECUTE $recreate1395$CREATE OR REPLACE FUNCTION public.merchant_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  -- the same owner test confirm_handoff uses at 533:487, so the two agree on who the merchant is
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- his own confirmation does not refuse him: he is the first confirmer in the case this exists for
  IF h.state IN ('both_confirmed', 'resolved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF (SELECT count(*) FROM public.direct_handoffs x
       WHERE x.merchant_id = h.merchant_id
         AND x.complaint_side = 'merchant'
         AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs
     SET state = 'complaint', complaint_reason = v_reason, complaint_at = now(),
         complaint_side = 'merchant'
   WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى تاجر: التسليم معلق', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من التاجر.',
         'handoff_complaint_merchant', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$$recreate1395$;
  REVOKE ALL ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) TO authenticated;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  ASSERT position('driver_confirmed_at IS NOT NULL' in v_src) = 0
     AND position('complaint_side = ''driver''' in v_src) > 0,
    'C: the healed driver body does not carry the fix';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  ASSERT position('OBLIGATION_OPEN' in v_src) > 0,
    'C: the healed owner body does not carry the obligation guard';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  ASSERT position('''complaint_side'', complaint_side' in v_src) > 0,
    'C: the healed list does not return the complaining side';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure;
  ASSERT v_src IS NOT NULL AND position('owner_user_id' in v_src) > 0,
    'C: the recreated merchant body does not authorize the merchant owner';

  -- the same calls, answered the fixed way
  PERFORM pg_temp.as_user(du);
  r := public.driver_file_handoff_complaint(o7, 'التاجر مكتبش يستلم');
  ASSERT (r->>'ok')::boolean IS TRUE,
    'C: the healed driver body still refuses the confirmed-first captain: ' || r::text;
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o7) = 'driver',
    'C: the healed driver complaint did not record its side';

  -- the same owner's read that was blind in hole 5 now names both
  -- sides: the captain's on o7, the merchant's on o9
  PERFORM pg_temp.as_user(ow);
  r := public.admin_list_handoff_followups();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o7 AND i->>'complaint_side' = 'driver'),
    'C: the healed list does not name the captain as the complaining side on o7: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'items') i
                  WHERE (i->>'order_id')::uuid = o9 AND i->>'complaint_side' = 'merchant'),
    'C: the healed list does not name the merchant as the complaining side on o9: ' || r::text;

  UPDATE public.direct_handoffs SET driver_id = dr WHERE order_id = o9;
  UPDATE public.direct_handoffs SET complaint_filed_by = NULL WHERE order_id = o9;
  UPDATE public.direct_handoffs SET driver_id = dr2 WHERE order_id = o9;
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o9) IS NULL,
    'C: the healed captain-change still writes a captain onto a merchant complaint';

  PERFORM pg_temp.as_user(ow);
  UPDATE public.direct_handoffs SET state = 'complaint', resolved_by = NULL, resolved_at = NULL
   WHERE order_id = o8;
  r := public.owner_resolve_handoff(o8, 'closing over the money again');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'OBLIGATION_OPEN',
    'C: the healed owner body closed over an open obligation: ' || r::text;
END
$c1395$;

-- D: the cron job and the column, re-asserted statically ------------------------
DO $d1395$
DECLARE v_n int;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    ASSERT EXISTS (SELECT 1 FROM cron.job
                    WHERE jobname = 'handoff-followup-announce'
                      AND schedule = '*/30 * * * *' AND active
                      AND command LIKE '%_handoff_followup_announce()%'),
      'D: the follow-up cron job is missing, inactive or on another definition';
  END IF;
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.direct_handoffs'::regclass
                    AND conname = 'direct_handoffs_complaint_side_check'),
    'D: the complaint_side check constraint is missing';
  SELECT count(*) INTO v_n FROM public.direct_handoffs
   WHERE complaint_at IS NOT NULL AND complaint_side IS NULL;
  ASSERT v_n = 0, 'D: ' || v_n || ' complaint row(s) carry no side';
END
$d1395$;

ROLLBACK;
