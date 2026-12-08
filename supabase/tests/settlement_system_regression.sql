-- Run after migration 390. Every fixture and resulting row is rolled back.
-- Verifies: cash completion creates the goods obligation (owed to the
-- merchant, due at collection + 3h) and the settlement notification — and,
-- after 749 (§4e/§4b, Q-5): NO 'commission' obligation row and NO merchant
-- ledger credit for cash goods; the dispatch gate excludes overdue/
-- over-ceiling drivers from CASH dispatches only; the admin-code and
-- merchant-confirm settlement flows; dispute half-weight; escalation +
-- suspension-review sweeps; payout request/approval; RLS and privilege guards.
BEGIN;
-- Deterministic rule fixtures: staging may intentionally have no default rules.
INSERT INTO public.commission_rules(entity_type,entity_key,rate,is_active,effective_from)
VALUES('account_type','driver',7,true,current_date),('account_type','merchant',3,true,current_date);
DO $$
DECLARE
  c uuid := gen_random_uuid();
  m_user uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r uuid;
  a jsonb;
  v_ob uuid;
  v_obp uuid;
  v_ob2 uuid;
  v_code text;
  v_count int;
  v_balance numeric;
  v_payout uuid;
  v_ts timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(m_user,m_user::text||'@example.invalid'),
    (u1,u1::text||'@example.invalid'),(adm,adm::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(m_user,m_user::text||'@example.invalid'),
    (u1,u1::text||'@example.invalid'),(adm,adm::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=adm;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (adm, m_user, true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude)
    VALUES (d1,u1,'Synthetic settlement driver','online',true,true,true,30,31);
  -- 749: the fixture captain needs insurance cover, or the P-DISPATCH
  -- capacity gate (§4m) skips him for every cash dispatch below.
  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (d1, 10000);
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
    VALUES (v1,d1,'motorcycle','AUDIT-S',true);
  UPDATE public.drivers SET active_vehicle_id=v1, location_updated_at=now() WHERE id=d1;
  INSERT INTO public.merchants(id,name,owner_user_id,latitude,longitude,type)
    VALUES (m,'Synthetic settlement merchant',m_user,30,31,'restaurant');

  -- ── helpers: run the full cash order -> delivered flow ──────────────
  -- (inlined twice below with different merchants)

  -- ============ 1. Model A cash order: obligations + ledger credit =====
  INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
    VALUES (o,c,m,100,120,20,30.001,31.001,'cash');

  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.merchant_dispatch_order_driver(o);
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'dispatch failed: %', a; END IF;
  SELECT id INTO r FROM public.rides WHERE order_id=o;

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.accept_ride_request(r, d1);
  IF a->>'success' <> 'true' THEN RAISE EXCEPTION 'accept failed: %', a; END IF;
  a := public.driver_arrive(r, d1);
  IF a->>'success' <> 'true' THEN RAISE EXCEPTION 'arrive failed: %', a; END IF;
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.delivery_handoff_code('pickup', r, NULL);
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.start_trip(r, d1, a->>'code');
  IF a->>'success' <> 'true' THEN RAISE EXCEPTION 'start failed: %', a; END IF;
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.delivery_handoff_code('dropoff', r, NULL);
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.complete_delivery(r, d1, NULL, NULL, a->>'code');
  PERFORM set_config('role','none',true);
  IF a->>'success' <> 'true' THEN RAISE EXCEPTION 'completion failed: %', a; END IF;

  -- 708, before the stamp: the order is delivered and cash, and nothing is
  -- settled yet. This is the half that can fail - if settlement still ran at
  -- delivery time these rows would already be here.
  PERFORM 1 FROM public.driver_obligations WHERE order_id=o AND kind='goods';
  IF FOUND THEN RAISE EXCEPTION '708: goods obligation exists before the collection stamp'; END IF;
  PERFORM 1 FROM public.driver_earnings WHERE order_id=o;
  IF FOUND THEN RAISE EXCEPTION '708: earnings exist before the collection stamp'; END IF;

  -- 708: a cash order's settlement rows are recorded when the captain confirms
  -- he has the cash, not at delivery. Collect before asserting on them, and
  -- assert the collection itself landed - the COLLECTED code, the paid status
  -- and the stamp - not merely ok.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.confirm_cash_collection('order', o);
  PERFORM set_config('role','none',true);
  IF a->>'ok' IS DISTINCT FROM 'true' OR a->>'code' IS DISTINCT FROM 'COLLECTED' THEN
    RAISE EXCEPTION 'cash collection failed: %', a; END IF;
  PERFORM 1 FROM public.orders WHERE id=o AND payment_status='paid' AND cash_collected_at IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION '708: the collection did not stamp the order paid'; END IF;

  -- The check above is null-safe on purpose: with `<>` an absent key makes the
  -- comparison NULL, the IF never fires, and a response that lost 'code' would
  -- pass. Prove the form can fail, in every run, on a response with the key
  -- removed - a test that has never been seen failing is a guess.
  BEGIN
    IF ('{"ok":"true"}'::jsonb->>'code') IS DISTINCT FROM 'COLLECTED' THEN
      RAISE EXCEPTION '708 self-check: an absent code is caught';
    END IF;
    RAISE EXCEPTION '708 self-check: the assertion form did not catch an absent code';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM '708 self-check: an absent code is caught' THEN RAISE; END IF;
  END;

  -- Goods obligation: subtotal 100 (§4b), owed to the merchant (§4n), due at
  -- collection + 2h — 749 §4a replaced the old settings-driven window with the
  -- owner's fixed 2h (749:3749, owner 2026-12-03 00:48:51, Q-1). This line
  -- asked for 3h, which no migration has ever written.
  SELECT cash_collected_at INTO v_ts FROM public.orders WHERE id=o;
  SELECT id INTO v_ob FROM public.driver_obligations
   WHERE order_id=o AND kind='goods';
  IF v_ob IS NULL THEN RAISE EXCEPTION 'no goods obligation for cash order'; END IF;
  PERFORM 1 FROM public.driver_obligations
   WHERE id=v_ob AND amount=100 AND owed_to='merchant' AND status='open'
     AND due_at = v_ts + interval '2 hours';
  IF NOT FOUND THEN RAISE EXCEPTION 'goods obligation wrong: %',
    (SELECT row_to_json(x) FROM public.driver_obligations x WHERE id=v_ob); END IF;

  -- 749 (§4e, Q-5): the 'commission' obligation row is NO LONGER created.
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id=o AND kind='commission';
  IF FOUND THEN RAISE EXCEPTION 'commission obligation must not exist after 749'; END IF;

  -- 749 (§4b): NO merchant ledger credit for cash goods.
  PERFORM 1 FROM public.merchant_ledger
   WHERE merchant_id=m AND order_id=o AND entry_type='credit';
  IF FOUND THEN RAISE EXCEPTION 'merchant ledger credit must not exist for cash goods after 749'; END IF;

  -- Driver got the settlement notification.
  PERFORM 1 FROM public.notifications
   WHERE user_id=u1 AND type='settlement' AND data->>'order_id'=o::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'no settlement notification'; END IF;

  -- Idempotency: a second earnings pass creates nothing new.
  PERFORM public._record_delivery_earnings(r);
  SELECT count(*) INTO v_count FROM public.driver_obligations WHERE order_id=o;
  IF v_count <> 1 THEN RAISE EXCEPTION 'obligation idempotency broken: %', v_count; END IF;

  -- ============ 2. Dispatch gate ========================================
  -- Not overdue, under ceiling: a fresh cash order still dispatches to d1.
  DECLARE
    o2 uuid := gen_random_uuid();
    r2 uuid;
  BEGIN
    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (o2,c,m,50,70,20,30.001,31.001,'cash');
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o2);
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'under-ceiling dispatch blocked: %', a; END IF;
    SELECT id INTO r2 FROM public.rides WHERE order_id=o2;
    PERFORM 1 FROM public.ride_requests WHERE ride_id=r2 AND driver_id=d1;
    IF NOT FOUND THEN RAISE EXCEPTION 'under-ceiling driver not offered'; END IF;
    UPDATE public.rides SET status='cancelled' WHERE id=r2;
    DELETE FROM public.ride_requests WHERE ride_id=r2;

    -- Overdue open obligation: excluded from cash dispatch.
    UPDATE public.driver_obligations SET due_at = now() - interval '1 hour' WHERE id=v_ob;
    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (gen_random_uuid(),c,m,50,70,20,30.001,31.001,'cash')
      RETURNING id INTO o2;
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o2);
    PERFORM set_config('role','none',true);
    IF a->>'ok' = 'true' THEN
      SELECT id INTO r2 FROM public.rides WHERE order_id=o2;
      PERFORM 1 FROM public.ride_requests WHERE ride_id=r2 AND driver_id=d1 AND status IN ('offered','accepted');
      IF FOUND THEN RAISE EXCEPTION 'overdue driver offered cash dispatch'; END IF;
    END IF;

    -- ...but a NON-cash order still dispatches to him.
    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (gen_random_uuid(),c,m,50,70,20,30.001,31.001,'instapay')
      RETURNING id INTO o2;
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o2);
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'non-cash dispatch wrongly gated: %', a; END IF;
    SELECT id INTO r2 FROM public.rides WHERE order_id=o2;
    PERFORM 1 FROM public.ride_requests WHERE ride_id=r2 AND driver_id=d1;
    IF NOT FOUND THEN RAISE EXCEPTION 'overdue driver lost non-cash dispatch'; END IF;
    UPDATE public.rides SET status='cancelled' WHERE id=r2;
    DELETE FROM public.ride_requests WHERE ride_id=r2;
  END;

  -- ============ 3. Escalation + suspension sweeps =======================
  -- 830: the goods obligation this flow produced is owed to the MERCHANT, and a
  -- captain is never warned, complained about, suspended or kept suspended for
  -- cash the shop owes him. So it stays out of the sweep even at 25h overdue.
  PERFORM public._settlement_escalation_sweep();
  PERFORM 1 FROM public.complaints WHERE category='settlement_overdue' AND order_id=o;
  IF FOUND THEN RAISE EXCEPTION 'escalation fired before its window'; END IF;

  UPDATE public.driver_obligations SET due_at = now() - interval '25 hours' WHERE id=v_ob;
  PERFORM public._settlement_escalation_sweep();
  PERFORM 1 FROM public.complaints WHERE category='settlement_overdue' AND order_id=o;
  IF FOUND THEN RAISE EXCEPTION '830: a merchant-owed obligation escalated against the captain'; END IF;
  PERFORM 1 FROM public.driver_obligations WHERE id=v_ob AND escalated_at IS NOT NULL;
  IF FOUND THEN RAISE EXCEPTION '830: a merchant-owed obligation was stamped escalated'; END IF;

  -- The same window on a PLATFORM-owed obligation still escalates, once. This is
  -- the arm that proves the sweep still fires; without it the assertions above
  -- would pass just as well with the sweep switched off.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,due_at)
    VALUES (d1,'goods',1,'platform',now() - interval '25 hours');
  PERFORM public._settlement_escalation_sweep();
  PERFORM 1 FROM public.complaints WHERE category='settlement_overdue' AND priority='high';
  IF NOT FOUND THEN RAISE EXCEPTION 'no escalation complaint for a platform-owed obligation'; END IF;
  PERFORM 1 FROM public.driver_obligations
   WHERE driver_id=d1 AND kind='goods' AND owed_to='platform' AND escalated_at IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'escalated_at not stamped'; END IF;
  -- Second sweep: no duplicate.
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO v_count FROM public.complaints WHERE category='settlement_overdue';
  IF v_count <> 1 THEN RAISE EXCEPTION 'duplicate escalation complaints: %', v_count; END IF;
  DELETE FROM public.driver_obligations
   WHERE driver_id=d1 AND kind='goods' AND owed_to='platform' AND amount=1;

  -- Suspension review: outstanding above the 5000 setting.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,due_at)
    VALUES (d1,'goods',6000,'platform',now() + interval '1 day');
  PERFORM public._settlement_escalation_sweep();
  PERFORM 1 FROM public.complaints WHERE category='settlement_suspension_review' AND priority='urgent';
  IF NOT FOUND THEN RAISE EXCEPTION 'no suspension-review complaint'; END IF;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO v_count FROM public.complaints WHERE category='settlement_suspension_review';
  IF v_count <> 1 THEN RAISE EXCEPTION 'duplicate suspension reviews: %', v_count; END IF;

  -- ============ 4. Admin-code settlement (model A) ======================
  -- The settlement subject is a PLATFORM-owed obligation. 749 stopped
  -- producing one for cash goods (the captain pays the shop directly, so the
  -- goods debt is owed_to='merchant'), and 749:193 deliberately left pre-749
  -- rows on their old owed_to. admin_create_settlement_code still guards
  -- owed_to='platform' (baseline:4105) because it is the path those legacy
  -- rows settle through, so the fixture constructs one explicitly instead of
  -- asserting that a merchant-owed row can be settled this way.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,due_at)
    VALUES (d1,'goods',100,'platform',now() + interval '2 hours')
    RETURNING id INTO v_obp;

  -- Non-admin cannot mint a code.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_create_settlement_code(v_obp);
  PERFORM set_config('role','none',true);
  IF a->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'code mint not admin-gated: %', a; END IF;

  -- The merchant-owed goods obligation is refused by name, not settled.
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_create_settlement_code(v_ob);
  PERFORM set_config('role','none',true);
  IF a->>'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION '830: a merchant-owed obligation was offered a settlement code: %', a; END IF;

  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_create_settlement_code(v_obp);
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'admin code mint failed: %', a; END IF;
  v_code := a->>'code';
  IF v_code !~ '^[0-9]{4}$' THEN RAISE EXCEPTION 'bad code shape: %', v_code; END IF;

  -- Wrong code rejected; right code settles.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.driver_confirm_settlement(v_obp, '0000');
  IF a->>'code' IS DISTINCT FROM 'INVALID_CODE' THEN RAISE EXCEPTION 'wrong code accepted: %', a; END IF;
  a := public.driver_confirm_settlement(v_obp, v_code);
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'right code rejected: %', a; END IF;
  PERFORM 1 FROM public.driver_obligations
   WHERE id=v_obp AND status='settled' AND settled_via='admin_code' AND settlement_code IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'settlement state wrong'; END IF;

  -- ============ 5. Dispute half-weight ==================================
  -- Fresh driver d2 with ONE disputed 1500 obligation: half weight = 750
  -- (<= 1000 ceiling) so cash dispatch still reaches him; flipped back to
  -- open, 1500 > 1000 blocks him.
  SELECT id INTO v_ob2 FROM public.driver_obligations
   WHERE driver_id=d1 AND kind='goods' AND amount=6000;
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.dispute_obligation(v_ob2, 'المبلغ غلط');
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'dispute failed: %', a; END IF;
  DECLARE
    o3 uuid := gen_random_uuid();
    r3 uuid;
    u2 uuid := gen_random_uuid();
    d2 uuid := gen_random_uuid();
    v2 uuid := gen_random_uuid();
    v_obd uuid;
  BEGIN
    INSERT INTO auth.users(id,email) VALUES (u2,u2::text||'@example.invalid');
    INSERT INTO public.users(id,email) VALUES (u2,u2::text||'@example.invalid') ON CONFLICT(id) DO NOTHING;
    INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude)
      VALUES (d2,u2,'Synthetic dispute driver','online',true,true,true,30,31);
    -- 749: d2 needs insurance cover too, or the P-DISPATCH capacity gate
    -- (§4m) skips him and the half-weight dispatch below never reaches him.
    INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (d2, 10000);
    INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
      VALUES (v2,d2,'motorcycle','AUDIT-D',true);
    UPDATE public.drivers SET active_vehicle_id=v2, location_updated_at=now() WHERE id=d2;
    INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,due_at)
      VALUES (d2,'goods',1500,'platform',now() + interval '1 day')
      RETURNING id INTO v_obd;
    PERFORM set_config('request.jwt.claim.sub', u2::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.dispute_obligation(v_obd, 'اختبار اعتراض');
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'd2 dispute failed: %', a; END IF;

    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (o3,c,m,50,70,20,30.001,31.001,'cash');
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o3);
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'disputed half-weight wrongly gated: %', a; END IF;
    SELECT id INTO r3 FROM public.rides WHERE order_id=o3;
    PERFORM 1 FROM public.ride_requests WHERE ride_id=r3 AND driver_id=d2;
    IF NOT FOUND THEN RAISE EXCEPTION 'disputed half-weight driver not offered'; END IF;
    PERFORM 1 FROM public.ride_requests WHERE ride_id=r3 AND driver_id=d1;
    IF FOUND THEN RAISE EXCEPTION 'over-ceiling d1 offered cash dispatch'; END IF;
    UPDATE public.rides SET status='cancelled' WHERE id=r3;
    DELETE FROM public.ride_requests WHERE ride_id=r3;

    -- Flip the dispute back to open: 1500 > 1000 blocks d2 now.
    UPDATE public.driver_obligations SET status='open' WHERE id=v_obd;
    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (gen_random_uuid(),c,m,50,70,20,30.001,31.001,'cash')
      RETURNING id INTO o3;
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o3);
    PERFORM set_config('role','none',true);
    IF a->>'ok' = 'true' THEN
      SELECT id INTO r3 FROM public.rides WHERE order_id=o3;
      PERFORM 1 FROM public.ride_requests WHERE ride_id=r3 AND driver_id=d2 AND status IN ('offered','accepted');
      IF FOUND THEN RAISE EXCEPTION 'over-ceiling d2 offered cash dispatch'; END IF;
    END IF;
  END;

  -- ============ 6. Merchant model switch guard ==========================
  -- 749: the §1 settlement credit no longer exists for cash goods (§4b),
  -- so seed the balance the guard needs — switching to direct is blocked
  -- while the merchant has an unpaid ledger balance (the §7/§8 payout
  -- flow below reads the same 97).
  INSERT INTO public.merchant_ledger(merchant_id, order_id, entry_type, amount, currency, description)
    VALUES (m, o, 'credit', 97, 'EGP', '749: seeded for the §6 model-switch guard');
  -- m has a 97 ledger credit: switching to direct is blocked.
  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.merchant_set_settlement_model('direct');
  IF a->>'code' IS DISTINCT FROM 'UNPAID_BALANCE' THEN
    RAISE EXCEPTION 'model switch not blocked by balance: %', a;
  END IF;
  PERFORM set_config('role','none',true);

  -- ============ 7. Payout request + approval ============================
  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.merchant_request_payout(1000);
  IF a->>'code' IS DISTINCT FROM 'INSUFFICIENT_BALANCE' THEN
    RAISE EXCEPTION 'over-balance payout allowed: %', a;
  END IF;
  a := public.merchant_request_payout(50);
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'payout request failed: %', a; END IF;
  v_payout := (a->>'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_review_payout(v_payout, true);
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'payout approval failed: %', a; END IF;
  -- 971: this approval is the platform owner's, and they hold no region, so the
  -- row must say platform authority rather than carry a region. Asserted here
  -- because this is the real path a payout takes, not a fixture written to fit
  -- the constraint.
  PERFORM 1 FROM public.merchant_payout_requests
   WHERE id=v_payout AND authority_level='platform' AND region_authority_id IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION '971: the platform approval did not record platform authority'; END IF;
  -- 1055: the debit belongs at mark-paid, not at approval. A ledger records money that
  -- moved; at approval the owner has said yes and nothing has left the shop, so a debit
  -- written here would tell the merchant money left when it had not. Asserted in both
  -- directions below: nothing at approval, the row at mark-paid. Proving only the second
  -- half would not prove the debit stopped happening at the earlier moment.
  -- Do not reorder the mark-paid below above this check, and do not drop it: it is also
  -- what frees the merchant's one live payout slot. merchant_payout_requests_one_live_uidx
  -- covers pending and approved, so while this request sat at approved the second request
  -- further down could not be created at all. Marking it paid is what lets that one exist -
  -- the index working as designed, not a test dodging it.
  PERFORM 1 FROM public.merchant_ledger
   WHERE merchant_id=m AND entry_type='debit' AND amount=50;
  IF FOUND THEN RAISE EXCEPTION '1055: approval wrote the payout debit'; END IF;

  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_mark_payout_paid(v_payout, 'settlement regression', 'TRX-SR');
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'mark-paid failed: %', a; END IF;
  PERFORM 1 FROM public.merchant_ledger
   WHERE merchant_id=m AND entry_type='debit' AND amount=50;
  IF NOT FOUND THEN RAISE EXCEPTION 'payout debit missing after mark-paid'; END IF;

  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.get_my_merchant_ledger();
  PERFORM set_config('role','none',true);
  IF (a->>'balance')::numeric <> 47 THEN RAISE EXCEPTION 'ledger balance wrong: %', a; END IF;

  -- Balance now spent: model switch to direct succeeds.
  -- (balance 47 > 0 still blocks; pay it out first)
  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.merchant_request_payout(47);
  v_payout := (a->>'id')::uuid;
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'second payout failed: %', a; END IF;
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_review_payout(v_payout, true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'second payout approval failed: %', a; END IF;
  -- 1055 writes the debit at mark-paid, so approving this one leaves the balance at 47 and
  -- the model switch below is refused UNPAID_BALANCE. The approval alone was enough only
  -- while approval still moved the money.
  a := public.admin_mark_payout_paid(v_payout, 'settlement regression', 'TRX-SR-2');
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'second payout mark-paid failed: %', a; END IF;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.merchant_set_settlement_model('direct');
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'model switch after zeroing failed: %', a; END IF;

  -- ============ 8. Model B: merchant confirms / reports =================
  DECLARE
    o4 uuid := gen_random_uuid();
    r4 uuid;
    v_obm uuid;
    u3 uuid := gen_random_uuid();
    d3 uuid := gen_random_uuid();
    v3 uuid := gen_random_uuid();
  BEGIN
    -- d1 (6000 disputed) and d2 (1500 open) are both over the cash ceiling by
    -- design; the model-B flow needs a clean driver.
    INSERT INTO auth.users(id,email) VALUES (u3,u3::text||'@example.invalid');
    INSERT INTO public.users(id,email) VALUES (u3,u3::text||'@example.invalid') ON CONFLICT(id) DO NOTHING;
    INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude)
      VALUES (d3,u3,'Synthetic model-B driver','online',true,true,true,30,31);
    -- 749: d3 needs insurance cover too, or the P-DISPATCH capacity gate
    -- (§4m) skips him and the model-B dispatch below never reaches him.
    INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (d3, 10000);
    INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
      VALUES (v3,d3,'motorcycle','AUDIT-B',true);
    UPDATE public.drivers SET active_vehicle_id=v3, location_updated_at=now() WHERE id=d3;
    INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method)
      VALUES (o4,c,m,100,120,20,30.001,31.001,'cash');
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_dispatch_order_driver(o4);
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'model B dispatch failed: %', a; END IF;
    SELECT id INTO r4 FROM public.rides WHERE order_id=o4;
    PERFORM set_config('request.jwt.claim.sub', u3::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.accept_ride_request(r4, d3);
    a := public.driver_arrive(r4, d3);
    PERFORM set_config('role','none',true);
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.delivery_handoff_code('pickup', r4, NULL);
    PERFORM set_config('role','none',true);
    PERFORM set_config('request.jwt.claim.sub', u3::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.start_trip(r4, d3, a->>'code');
    PERFORM set_config('role','none',true);
    PERFORM set_config('request.jwt.claim.sub', c::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.delivery_handoff_code('dropoff', r4, NULL);
    PERFORM set_config('role','none',true);
    PERFORM set_config('request.jwt.claim.sub', u3::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.complete_delivery(r4, d3, NULL, NULL, a->>'code');
    PERFORM set_config('role','none',true);
    IF a->>'success' <> 'true' THEN RAISE EXCEPTION 'model B completion failed: %', a; END IF;

    -- 708: the same gate in model B, checked on both sides of the stamp.
    PERFORM 1 FROM public.driver_obligations WHERE order_id=o4 AND kind='goods';
    IF FOUND THEN RAISE EXCEPTION '708 model B: goods obligation exists before the collection stamp'; END IF;
    PERFORM set_config('request.jwt.claim.sub', u3::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.confirm_cash_collection('order', o4);
    PERFORM set_config('role','none',true);
    IF a->>'ok' IS DISTINCT FROM 'true' OR a->>'code' IS DISTINCT FROM 'COLLECTED' THEN
      RAISE EXCEPTION 'model B cash collection failed: %', a; END IF;
    PERFORM 1 FROM public.orders WHERE id=o4 AND payment_status='paid' AND cash_collected_at IS NOT NULL;
    IF NOT FOUND THEN RAISE EXCEPTION '708 model B: the collection did not stamp the order paid'; END IF;

    -- Goods owed to the MERCHANT now; no ledger credit in model B.
    SELECT id INTO v_obm FROM public.driver_obligations
     WHERE order_id=o4 AND kind='goods' AND owed_to='merchant';
    IF v_obm IS NULL THEN RAISE EXCEPTION 'model B obligation not owed to merchant'; END IF;
    PERFORM 1 FROM public.merchant_ledger WHERE order_id=o4;
    IF FOUND THEN RAISE EXCEPTION 'model B wrongly credited the ledger'; END IF;

    -- Driver cannot self-confirm; merchant confirms.
    PERFORM set_config('request.jwt.claim.sub', u3::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_confirm_obligation_paid(v_obm);
    IF a->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'driver self-confirmed: %', a; END IF;
    PERFORM set_config('role','none',true);
    PERFORM set_config('request.jwt.claim.sub', m_user::text, true);
    PERFORM set_config('role','authenticated',true);
    a := public.merchant_report_obligation_unpaid(v_obm, 'لسه مادفعش');
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'unpaid report failed: %', a; END IF;
    a := public.merchant_confirm_obligation_paid(v_obm);
    PERFORM set_config('role','none',true);
    IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'merchant confirm failed: %', a; END IF;
    PERFORM 1 FROM public.driver_obligations
     WHERE id=v_obm AND status='settled' AND settled_via='merchant_confirm';
    IF NOT FOUND THEN RAISE EXCEPTION 'merchant settle state wrong'; END IF;
    PERFORM 1 FROM public.complaints WHERE category='settlement_unpaid' AND order_id=o4;
    IF NOT FOUND THEN RAISE EXCEPTION 'unpaid complaint missing'; END IF;
  END;

  -- ============ 9. RLS + privilege guards ===============================
  -- Driver reads his own obligations via RLS; the customer sees none.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM 1 FROM public.driver_obligations WHERE driver_id=d1;
  IF NOT FOUND THEN RAISE EXCEPTION 'driver cannot read own obligations'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM 1 FROM public.driver_obligations WHERE driver_id=d1;
  IF FOUND THEN RAISE EXCEPTION 'customer sees driver obligations'; END IF;
  -- Direct writes are revoked.
  BEGIN
    INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,due_at)
      VALUES (d1,'goods',1,'platform',now());
    RAISE EXCEPTION 'authenticated direct insert into driver_obligations';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount)
      VALUES (m,'credit',1);
    RAISE EXCEPTION 'authenticated direct insert into merchant_ledger';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('role','none',true);

  -- Admin waive: logged and terminal.
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.admin_waive_obligation(v_ob2, 'اختبار شطب');
  PERFORM set_config('role','none',true);
  IF a->>'ok' <> 'true' THEN RAISE EXCEPTION 'waive failed: %', a; END IF;
  PERFORM 1 FROM public.driver_obligations WHERE id=v_ob2 AND status='waived';
  IF NOT FOUND THEN RAISE EXCEPTION 'waive state wrong'; END IF;

  RAISE NOTICE 'settlement_system_regression: all assertions passed';
END $$;
SELECT 'PASS: settlement_system_regression.sql' AS result;
ROLLBACK;
