-- 1122 HANDOFF DEADLOCK: the first confirmer can report, the merchant can report, and a
-- handoff that has sat past the line announces itself to both the merchant and the owner,
-- once each, on the screen each of them can open.
--
-- The fixture drives the real delivery transition, as 894_handoff_settlement_test.sql
-- does, so the handoff rows are the ones the producer writes rather than rows the test
-- invented. Two orders carry the two deadlock shapes: o1 has the captain confirmed
-- first, o2 has the merchant confirmed first.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  ow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid();
  ox uuid[] := ARRAY[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  r jsonb; st text; n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,ow]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du,ow]) x ON CONFLICT(id) DO NOTHING;
  -- THE AUDIENCE. Both complaint paths notify `users WHERE role = 'owner'` (907:694, and the
  -- merchant path mirrors it). No migration seeds an owner, so a fixture of three customers
  -- gets zero notices and the assertion below would be measuring the fixture, not the code.
  -- 533's own test promotes its owner the same way (533_merchant_commission_wallet_test.sql:15).
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Handoff deadlock fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Deadlock Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, 'handoff deadlock fixture rule'),
         ('account_type', 'merchant', 3, 'handoff deadlock fixture rule');

  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'Handoff deadlock fixture',dr,'delivering','pending','cash',100,20,120),
           (o2,c,m1,'Handoff deadlock fixture',dr,'delivering','pending','cash',100,20,120);
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2);
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2);
  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id IN (o1, o2);
  ASSERT n = 2, 'the delivery transition wrote ' || n || ' handoff rows, not two';

  -- ── o1: the captain confirms first, the merchant never does ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS TRUE, 'captain confirm failed: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'driver_confirmed', 'the captain''s confirm left the handoff ' || st;

  -- THE FIX. 907:676 refused this call with INVALID_STATE because the captain had
  -- already confirmed, which locked out the only party with something to report.
  r := public.driver_file_handoff_complaint(o1, 'التاجر مكتبش يستلم');
  ASSERT (r->>'ok')::boolean IS TRUE, 'a captain who confirmed first cannot complain: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'complaint', 'the captain''s complaint left the handoff ' || st;
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o1) = 'driver',
    'the captain''s complaint did not record its side';
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o1) = dr,
    'the captain''s complaint did not record its filer';
  ASSERT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = ow AND type = 'handoff_complaint'
                    AND (data->>'order_id')::uuid = o1),
    'the captain''s complaint did not reach the owner';

  -- the complaint freezes the handoff: the merchant cannot confirm it into settlement
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'a complaint no longer blocks confirmation: ' || r::text;
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods') = 'open',
    'a frozen handoff settled its obligation';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission'),
    'a frozen handoff charged the captain';

  -- ── o2: the merchant confirms first, the captain never does ──
  r := public.confirm_handoff(o2);
  ASSERT (r->>'ok')::boolean IS TRUE, 'merchant confirm failed: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o2;
  ASSERT st = 'merchant_confirmed', 'the merchant''s confirm left the handoff ' || st;

  -- THE OTHER HALF OF THE FIX: before this file the merchant had no path at any state.
  r := public.merchant_file_handoff_complaint(o2, 'الكابتن ماردش يأكد');
  ASSERT (r->>'ok')::boolean IS TRUE, 'a merchant who confirmed first cannot complain: ' || r::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o2;
  ASSERT st = 'complaint', 'the merchant''s complaint left the handoff ' || st;
  ASSERT (SELECT complaint_side FROM public.direct_handoffs WHERE order_id = o2) = 'merchant',
    'the merchant''s complaint did not record its side';
  ASSERT (SELECT complaint_filed_by FROM public.direct_handoffs WHERE order_id = o2) IS NULL,
    'a merchant''s complaint wrote a captain''s id into complaint_filed_by';

  -- the captain cannot push it to settlement either
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.confirm_handoff(o2);
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'INVALID_STATE',
    'a complaint no longer blocks the captain''s confirmation: ' || r::text;

  -- a stranger is neither side
  r := public.merchant_file_handoff_complaint(o2, 'x y z');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'NOT_FOUND',
    'a non-merchant filed a merchant complaint: ' || r::text;

  -- ── one complaint per handoff ──
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r := public.merchant_file_handoff_complaint(o2, 'الكابتن ماردش يأكد');
  ASSERT (r->>'already')::boolean IS TRUE, 'a repeat complaint was not answered already: ' || r::text;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = ow AND type = 'handoff_complaint_merchant' AND (data->>'order_id')::uuid = o2;
  ASSERT n = 1, 'the two merchant complaint calls wrote ' || n || ' notices to the owner, not one';

  -- ── the 5-in-24h limit, counted per merchant and per side ──
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    SELECT x, c, m1, 'Handoff deadlock fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120 FROM unnest(ox) x;
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, complaint_reason, complaint_at, complaint_side)
    SELECT x, m1, dr, 100, 'complaint', 'حد سابق', now() - interval '1 hour', 'merchant' FROM unnest(ox) x;
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o3, c, m1, 'Handoff deadlock fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o3, m1, dr, 100, 'pending');
  r := public.merchant_file_handoff_complaint(o3, 'التسليم واقف');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'RATE_LIMITED',
    'the merchant complaint limit did not hold: ' || r::text;

  -- ── the list announces itself, to both audiences, once ──
  -- the clock moves instead of the row: 25 hours on the two stuck handoffs
  UPDATE public.direct_handoffs SET delivered_at = now() - interval '25 hours'
   WHERE order_id IN (o1, o2);
  -- and the 24-hour branch on its own terms, because o1 and o2 are already complaints and
  -- would be swept by the complaint branch whatever their age: o4 has sat past the line
  -- without a complaint, o5 has not.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o4, c, m1, 'Handoff deadlock fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120),
           (o5, c, m1, 'Handoff deadlock fixture', dr, 'pending', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, merchant_confirmed_at, delivered_at)
    VALUES (o4, m1, dr, 100, 'merchant_confirmed', now() - interval '25 hours', now() - interval '25 hours'),
           (o5, m1, dr, 100, 'merchant_confirmed', now(), now());
  PERFORM public._handoff_followup_announce();

  ASSERT (SELECT count(*) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o4) = 2,
    'a handoff past 24 hours with no complaint was not announced to both audiences';
  ASSERT NOT EXISTS (SELECT 1 FROM public.notifications
                      WHERE idempotency_key LIKE 'handoff_followup:%'
                        AND (data->>'entity_id')::uuid = o5),
    'a handoff inside the 24 hours was announced';

  -- The recipient is the assertion, not the key. A sweep that told only the merchant, or
  -- only the owner, passes a key-and-count test; it does not pass these.
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE user_id = mo
             AND idempotency_key = 'handoff_followup:merchant:' || o1::text
             AND deep_link = '/merchant-dashboard/wallet') = 1,
    'the sweep did not reach the merchant on the screen where he confirms or complains';
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE user_id = ow
             AND idempotency_key = 'handoff_followup:owner:' || ow::text || ':' || o1::text
             AND deep_link = '/admin/handoffs') = 1,
    'the sweep did not reach the platform owner whose follow-up list this is';
  -- two people, two routes, one order: the key carries the audience so neither notice
  -- can be swallowed as a duplicate of the other
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o1) = 2,
    'one stuck handoff did not produce exactly two notices, one per audience';
  ASSERT (SELECT count(DISTINCT deep_link) FROM public.notifications
           WHERE idempotency_key LIKE 'handoff_followup:%'
             AND (data->>'entity_id')::uuid = o1) = 2,
    'both audiences were sent to the same route';

  SELECT count(*) INTO n FROM public.notifications WHERE idempotency_key LIKE 'handoff_followup:%';
  PERFORM public._handoff_followup_announce();
  ASSERT (SELECT count(*) FROM public.notifications WHERE idempotency_key LIKE 'handoff_followup:%') = n,
    'a second sweep announced the same handoffs again';

  -- ── the owner cannot close a case the money has not closed ──
  -- o1's goods obligation is still open (asserted at :75), so the close is refused and the
  -- case stays where both watchers can see it.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  r := public.owner_resolve_handoff(o1, 'closing it anyway');
  ASSERT (r->>'ok')::boolean IS FALSE AND (r->>'code') = 'OBLIGATION_OPEN',
    'the owner closed a handoff whose goods obligation is still open: ' || r::text;
  ASSERT (SELECT state FROM public.direct_handoffs WHERE order_id = o1) = 'complaint',
    'the refused close changed the handoff state anyway';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(public.admin_list_handoff_followups()->'items') i
                  WHERE (i->>'order_id')::uuid = o1),
    'the refused close took the handoff out of the follow-up list';
  -- and the guard is scoped to the obligation, not a blanket refusal: o3 has none
  r := public.owner_resolve_handoff(o3, 'nothing owed on this one');
  ASSERT (r->>'ok')::boolean IS TRUE,
    'a handoff with no open obligation could not be closed: ' || r->>'code';

  -- nothing closed itself, and nothing settled on its own
  ASSERT (SELECT count(*) FROM public.direct_handoffs WHERE order_id IN (o1, o2) AND state = 'resolved') = 0,
    'a handoff closed itself';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_obligations
                      WHERE order_id IN (o1, o2) AND kind = 'goods' AND status <> 'open'),
    'a stuck handoff settled its obligation on its own';
END $$;
ROLLBACK;
