-- 914: an order that never comes back is settled as the captain's debt to the
-- platform's pool, and the merchant is already whole when it happens.
--
-- The owner asked for two directions and named them: the debt appears in the
-- captain's open obligations, and it does not appear in the merchant's. Those
-- are here, with the pool arithmetic on both sides of the repayment, and the
-- reminder ladder and the escalation machine reading the debt without knowing
-- its kind - both sweeps read every open obligation, which is why this change
-- needed no filter edit anywhere.
--
-- What CI proves and what it does not: every assertion below runs one session
-- against the installed functions, so it proves the shape of the row, the money,
-- the two list directions and the sweeps' reach. The race 914 closes (order lock
-- before obligation lock before the payout check) is not provable in one
-- session; that is the two-session arm recorded in the PR, and this file does not
-- replace it.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  v_reg uuid;
  r jsonb; n integer; bal numeric; st text;
BEGIN
  SELECT id INTO v_reg FROM public.regions ORDER BY id LIMIT 1;

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,adm,du2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    SELECT x, x::text||'@example.invalid','customer','914 Fixture '||left(x::text,4),
           '+2010013'||lpad((row_number() over ())::text,5,'0'), v_reg
      FROM unnest(ARRAY[c,mo,du,du2]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (adm, adm::text||'@example.invalid','owner','914 Owner','+201001399999', v_reg)
    ON CONFLICT(id) DO NOTHING;
  -- auth.users carries a trigger that creates the profile as 'customer', so the
  -- roles are set here rather than in the insert above
  UPDATE public.users SET role = 'owner',    region_id = v_reg WHERE id = adm;
  UPDATE public.users SET role = 'merchant', region_id = v_reg WHERE id = mo;
  UPDATE public.users SET role = 'driver',   region_id = v_reg WHERE id = du;
  UPDATE public.users SET role = 'driver',   region_id = v_reg WHERE id = du2;
  UPDATE public.users SET role = 'customer', region_id = v_reg WHERE id = c;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '914 Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '914 Captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, '914 Other Captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'914 Fixture',dr,'delivered','paid','cash',100,25,125),
           (o2,c,m1,'914 Fixture',dr,'delivered','paid','cash',100,25,125),
           (o3,c,m1,'914 Fixture',dr,'delivered','paid','cash',100,25,125);
  -- the goods obligation is what the delivery path leaves behind; the fixture
  -- writes it because the producer is 708/894's transition, not this file
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, status, due_at)
    VALUES (dr, o1, m1, 'goods', 100, 'merchant', 'open', now() + interval '2 hours'),
           (dr, o2, m1, 'goods', 100, 'merchant', 'disputed', now() + interval '2 hours');
  -- 40 of cover against a 100 price is the shortfall the pool takes
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
    VALUES (dr, 40, 0) ON CONFLICT (driver_id) DO UPDATE SET balance = 40, reserved = 0;

  -- ══ 1. the owner settles it ═════════════════════════════════════════════
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', adm)::text, true);
  r := public.admin_settle_unreturned_order(o1, '914 fixture: the captain never brought the goods back');
  ASSERT (r->>'ok')::boolean IS TRUE, '914: the settlement was refused: ' || r::text;
  ASSERT r->>'code' = 'SETTLED', '914: the settlement answered ' || COALESCE(r->>'code','<none>');
  ASSERT (r->>'captain_owes')::numeric = 60, '914: the captain owes ' || COALESCE(r->>'captain_owes','<null>') || ', not 60';
  ASSERT (r->>'from_insurance')::numeric = 40, '914: the cover consumed was ' || COALESCE(r->>'from_insurance','<null>') || ', not 40';

  -- ══ 2. the row became a debt to the pool, not a sale obligation ═════════
  ASSERT EXISTS (SELECT 1 FROM public.driver_obligations d
                  WHERE d.order_id = o1 AND d.kind = 'unreturned_debt'),
    '914: the settled row is not kind unreturned_debt';
  ASSERT (SELECT owed_to FROM public.driver_obligations WHERE order_id = o1) = 'platform',
    '914: the debt is not owed to the platform';
  ASSERT (SELECT merchant_id FROM public.driver_obligations WHERE order_id = o1) IS NULL,
    '914: the debt still names a merchant';
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o1) = 'open',
    '914: the debt is not open';
  ASSERT (SELECT amount FROM public.driver_obligations WHERE order_id = o1) = 60,
    '914: the debt is not the 60 remainder';
  -- the same 2h window every other goods obligation carries: a second clock is
  -- what the reminder and escalation machine cannot survive
  ASSERT (SELECT due_at FROM public.driver_obligations WHERE order_id = o1)
         BETWEEN now() + interval '110 minutes' AND now() + interval '130 minutes',
    '914: the debt did not get the 2h goods window';

  -- ══ 3. the money: pool out 60, merchant in 100 ══════════════════════════
  SELECT balance INTO bal FROM public.platform_guarantee_pool;
  ASSERT bal = -60, '914: the pool balance is ' || COALESCE(bal::text,'<null>') || ', not -60';
  ASSERT EXISTS (SELECT 1 FROM public.platform_guarantee_pool_ledger
                  WHERE order_id = o1 AND kind = 'advance' AND amount = -60),
    '914: the pool has no advance row for the order';
  ASSERT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                  WHERE order_id = o1 AND kind = 'guarantee_payout' AND amount = 100),
    '914: the merchant was not credited the full 100';

  -- ══ 4. both directions of the list question ═════════════════════════════
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', du)::text, true);
  SELECT count(*) INTO n FROM public.captain_open_obligations() x WHERE x.order_id = o1;
  ASSERT n = 1, '914: the debt is not in the captain''s open obligations (' || n || ' rows)';

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo)::text, true);
  SELECT count(*) INTO n FROM public.merchant_list_open_obligations(m1) x WHERE x.order_id = o1;
  ASSERT n = 0, '914: the merchant still sees ' || n || ' open obligation(s) for an order he was paid for';
  SELECT count(*) INTO n FROM public.merchant_list_open_obligations() x WHERE x.order_id = o1;
  ASSERT n = 0, '914: the merchant''s own list still shows the order he was paid for';

  -- ══ 5. the reminder ladder reaches it without knowing its kind ══════════
  -- 879's sweep reads every open obligation past its due time, so the debt is
  -- reminded with no filter edit. The function has to be here: an IF guard would
  -- turn a rename into a green file that tested nothing, so this fails by name.
  ASSERT to_regprocedure('public._obligation_reminder_sweep()') IS NOT NULL,
    '914: _obligation_reminder_sweep is missing or was renamed - the reminder half of this file cannot run, and passing quietly would report success for a sweep that was never called';
  UPDATE public.driver_obligations SET due_at = now() - interval '1 hour' WHERE order_id = o1;
  PERFORM public._obligation_reminder_sweep();
  -- reminded_overdue_at is the ladder's own stamp on the row: it proves the sweep
  -- reached this debt. It does not prove the captain was told - the notification
  -- is the notify path's, and nothing in this file asserts it.
  ASSERT (SELECT reminded_overdue_at FROM public.driver_obligations WHERE order_id = o1) IS NOT NULL,
    '914: the reminder ladder skipped the unreturned debt';

  -- ══ 6. the escalation machine reaches it too ════════════════════════════
  ASSERT to_regprocedure('public._settlement_escalation_sweep()') IS NOT NULL,
    '914: _settlement_escalation_sweep is missing or was renamed - the escalation half of this file cannot run, and passing quietly would report success for a sweep that was never called';
  UPDATE public.driver_obligations SET due_at = now() - interval '30 hours' WHERE order_id = o1;
  PERFORM public._settlement_escalation_sweep();
  ASSERT EXISTS (SELECT 1 FROM public.complaints
                  WHERE order_id = o1 AND category = 'settlement_overdue'),
    '914: the escalation sweep raised no ops complaint for the unreturned debt';

  -- ══ 6b. the actors who must not be able to move this money ══════════════
  -- Two refusals, and each one is checked against the money and the row, not
  -- just against the code it returned: a function that refuses the caller and
  -- posts anyway is worse than one that posts, because the refusal is what a
  -- reader would trust. The pool and the captain's wallet are the things that
  -- must not move.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', du)::text, true);
  SELECT balance INTO bal FROM public.platform_guarantee_pool;
  SELECT count(*) INTO n FROM public.platform_guarantee_pool_ledger WHERE order_id = o1;
  r := public.admin_settle_unreturned_order(o1, '914 fixture: the captain settles his own order');
  ASSERT r->>'code' = 'FORBIDDEN',
    '914: a captain settling his own unreturned order answered ' || COALESCE(r->>'code','<none>') || ' instead of FORBIDDEN';
  ASSERT (SELECT balance FROM public.platform_guarantee_pool) IS NOT DISTINCT FROM bal,
    '914: a refused captain settlement moved the pool';
  ASSERT (SELECT count(*) FROM public.platform_guarantee_pool_ledger WHERE order_id = o1) = n,
    '914: a refused captain settlement posted a pool ledger row';
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o1) = 'open',
    '914: a refused captain settlement changed the debt';

  -- a different captain, repaying a debt that is not his
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', du2)::text, true);
  SELECT balance INTO bal FROM public.platform_guarantee_pool;
  SELECT count(*) INTO n FROM public.platform_guarantee_pool_ledger WHERE order_id = o1;
  r := public.captain_repay_unreturned_debt(o1);
  ASSERT r->>'code' = 'NOT_FOUND',
    '914: another captain repaying this debt answered ' || COALESCE(r->>'code','<none>') || ' instead of NOT_FOUND';
  ASSERT (SELECT balance FROM public.platform_guarantee_pool) IS NOT DISTINCT FROM bal,
    '914: a refused repayment by another captain moved the pool';
  ASSERT (SELECT count(*) FROM public.platform_guarantee_pool_ledger WHERE order_id = o1) = n,
    '914: a refused repayment by another captain posted a pool ledger row';
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = o1) = 'open',
    '914: a refused repayment by another captain closed the debt';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_accounts
                      WHERE driver_id = dr2 AND balance <> 0),
    '914: the other captain was charged for a debt that was not his';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_accounts
                      WHERE driver_id = dr AND balance < 0),
    '914: the other captain''s refusal still charged the captain who owes';

  -- ══ 7. the captain repays, and the pool comes back to zero ══════════════
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', du)::text, true);
  r := public.captain_repay_unreturned_debt(o1);
  ASSERT (r->>'ok')::boolean IS TRUE, '914: the repayment was refused: ' || r::text;
  ASSERT r->>'code' = 'REPAID', '914: the repayment answered ' || COALESCE(r->>'code','<none>');
  ASSERT (r->>'paid')::numeric = 60, '914: the repayment took ' || COALESCE(r->>'paid','<null>') || ', not 60';
  SELECT balance INTO bal FROM public.platform_guarantee_pool;
  ASSERT bal = 0, '914: the pool did not come back to zero (' || COALESCE(bal::text,'<null>') || ')';
  SELECT balance INTO bal FROM public.driver_commission_accounts WHERE driver_id = dr;
  ASSERT bal = -60, '914: the captain''s wallet is ' || COALESCE(bal::text,'<null>') || ', not -60';
  ASSERT (SELECT settled_via FROM public.driver_obligations WHERE order_id = o1) = 'unreturned_debt_paid',
    '914: the debt was not closed as unreturned_debt_paid';
  ASSERT EXISTS (SELECT 1 FROM public.platform_guarantee_pool_ledger
                  WHERE order_id = o1 AND kind = 'repayment' AND amount = 60),
    '914: the pool has no repayment row';

  -- paying twice is not a second payment
  r := public.captain_repay_unreturned_debt(o1);
  ASSERT r->>'code' = 'ALREADY_PAID', '914: a second repayment answered ' || COALESCE(r->>'code','<none>');
  SELECT balance INTO bal FROM public.platform_guarantee_pool;
  ASSERT bal = 0, '914: the second repayment moved the pool to ' || COALESCE(bal::text,'<null>');

  -- ══ 8. no fallback: the refusals name the state ═════════════════════════
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', adm)::text, true);
  r := public.admin_settle_unreturned_order(o1, '914 fixture: settle a settled order again');
  ASSERT r->>'code' = 'ALREADY_SETTLED',
    '914: settling an already-settled order answered ' || COALESCE(r->>'code','<none>');

  r := public.admin_settle_unreturned_order(o2, '914 fixture: the obligation is disputed, not open');
  ASSERT r->>'code' = 'OBLIGATION_NOT_OPEN',
    '914: a disputed obligation answered ' || COALESCE(r->>'code','<none>') || ' instead of naming the state';
  ASSERT r->>'status' = 'disputed', '914: the refusal did not name the state: ' || r::text;

  r := public.admin_settle_unreturned_order(o3, '914 fixture: an order with no obligation at all');
  ASSERT r->>'code' = 'NO_OBLIGATION',
    '914: an order with no obligation answered ' || COALESCE(r->>'code','<none>');
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                      WHERE order_id IN (o2, o3) AND kind = 'guarantee_payout'),
    '914: a refused settlement still credited the merchant';

  -- ══ 9. the rungs cannot be armed out of order ═══════════════════════════
  -- The suspension branch has no age condition: it fires at the next run of
  -- _settlement_escalation_sweep once the captain's platform-owed total passes
  -- settlement_suspension_amount. Scheduling that sweep without the reminder
  -- ladder is what turns this debt into a suspension with nothing sent first.
  IF to_regclass('cron.job') IS NOT NULL THEN
    ASSERT NOT (EXISTS (SELECT 1 FROM cron.job j WHERE j.command ILIKE '%_settlement_escalation_sweep%' AND j.active)
                AND NOT EXISTS (SELECT 1 FROM cron.job j WHERE j.command ILIKE '%_obligation_reminder_sweep%' AND j.active)),
      '914: the escalation sweep is scheduled without the reminder ladder, so a captain can be suspended with no reminder and no complaint sent first';
  END IF;
  -- ══ 10. the suspension branch cannot fire before the complaint ══════════
  -- The guard above is about the schedule. This is about the branch itself: the
  -- suspension sum must count only obligations that have already produced their
  -- ops complaint, or the first run after a debt created that morning suspends a
  -- captain who was never reminded and never complained about.
  DECLARE
    v_src text := pg_get_functiondef('public._settlement_escalation_sweep()'::regprocedure);
  BEGIN
    ASSERT position('AND o.escalated_at IS NOT NULL' IN v_src) > 0,
      '914: the suspension branch does not require an ops complaint before it suspends';
  END;
END $$;
ROLLBACK;
