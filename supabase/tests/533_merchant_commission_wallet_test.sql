-- Run after 528 to 533. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); rg uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid(); pr uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
  v jsonb; n integer; b numeric; t uuid;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,c,mo,mo2,du,du2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010002'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,c,mo,mo2,du,du2]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, mo, 'Wallet Fixture One', 15, 20, 'active', true), (m2, mo2, 'Wallet Fixture Two', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Wallet Driver One', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, 'Wallet Driver Two', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, 'Wallet Fixture One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70),
           (o2, c, m1, 'Wallet Fixture One', dr, 'delivering', 'pending', 'instapay', 100, 0, 100),
           (o3, c, m1, 'Wallet Fixture One', dr, 'delivering', 'pending', 'instapay', 40, 10, 50),
           (o4, c, m1, 'Wallet Fixture One', dr, 'delivering', 'pending', 'card', 50, 20, 70);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, agreed_fee, agreed_total)
    VALUES (o1, m1, 'instapay', 'fixture-payee', 'confirmed', 20, 70),
           (o2, m1, 'instapay', 'fixture-payee', 'awaiting_payment', 0, 100),
           (o3, m1, 'instapay', 'fixture-payee', 'confirmed', 10, 50);

  -- defaults
  IF (SELECT merchant_commission_pct FROM public.merchant_wallet_settings) <> 3 OR (SELECT delivery_commission_pct FROM public.merchant_wallet_settings) <> 5 THEN RAISE EXCEPTION 'default pct'; END IF;
  IF (SELECT grace_hours FROM public.merchant_wallet_limits WHERE region_id IS NULL) <> 12 OR (SELECT debt_cap FROM public.merchant_wallet_limits WHERE region_id IS NULL) <> 500 THEN RAISE EXCEPTION 'default limits'; END IF;

  -- 604 (ADR-140): _direct_commission_post now reads rates from
  -- commission_rules (single source, fail-loud) and debits only on
  -- 'confirmed' — seed the deterministic rules this file's math pins
  -- (merchant 3, driver 7, the same values CI's seed step and the 600
  -- test use), so the file does not depend on ambient DB state.
  -- 749 (Q-5, §4f): the direct post now reads the merchant rate from the
  -- resolved three-level commission_rates (platform merchant 3, seeded by
  -- the migration) and the driver leg is REMOVED — the commission_rules
  -- seeding below is kept for the non-direct paths in this file (the o4
  -- control order settles via get_commission_rate, 590).
  -- Rolled back with the rest.
  UPDATE public.commission_rules SET is_active = false WHERE entity_type = 'account_type' AND entity_key IN ('merchant', 'driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type', 'merchant', 3, 'EGP', CURRENT_DATE - 30, true), ('account_type', 'driver', 7, 'EGP', CURRENT_DATE - 30, true);

  -- delivery posts commission once (604: single-source rates, confirmed-only).
  -- 749 (Q-5, §4f): the 5% driver leg is REMOVED — the merchant pays the
  -- resolved merchant rate (default 3%) only. o1 confirmed: merchant 3%
  -- of 50 = 1.50; the driver leg posts nothing.
  -- o2 awaiting_payment: posts nothing until its payment is confirmed.
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2);
  UPDATE public.orders SET updated_at = now() WHERE id = o1;
  SELECT balance INTO b FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF b <> -1.50 THEN RAISE EXCEPTION 'balance after two deliveries: %', b; END IF;
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id = o1) <> 1 THEN RAISE EXCEPTION 'o1 entries'; END IF;
  IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id = o2) <> 0 THEN RAISE EXCEPTION 'o2 entries'; END IF;
  -- Driver credit guard: direct orders get no driver_earnings; the non-direct control does.
  -- 616 N4: a confirmed direct order DOES post platform_commissions rows
  -- (merchant 'order', EGP); the unconfirmed o2 posts none.
  -- 749 (Q-5, §4f): the driver 'order_driver' accounting row goes with
  -- the removed leg — a confirmed direct order posts ONE platform row.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id IN (o1, o2)) THEN RAISE EXCEPTION 'driver credited on direct order'; END IF;
  IF (SELECT count(*) FROM public.platform_commissions WHERE reference_id = o1) <> 1 THEN RAISE EXCEPTION 'platform rows on confirmed direct order'; END IF;
  IF EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o2) THEN RAISE EXCEPTION 'platform commission on unconfirmed direct order'; END IF;
  IF (SELECT commission_amount FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order') <> 1.50 THEN RAISE EXCEPTION 'merchant platform row'; END IF;
  IF EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver') THEN RAISE EXCEPTION 'driver platform row posted after 749'; END IF;
  IF (SELECT currency FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order') <> 'EGP' THEN RAISE EXCEPTION 'platform row currency'; END IF;
  -- 616 N4: the direct-order rows are 'settled' (merchant paid the driver directly and the
  -- commission was debited from the merchant wallet); finalize_driver_earnings must not pay
  -- the driver the delivery fee again.
  IF EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o1 AND status <> 'settled') THEN RAISE EXCEPTION 'direct-order platform row not settled'; END IF;
  PERFORM public.finalize_driver_earnings(now() + interval '1 minute');
  IF EXISTS (SELECT 1 FROM public.platform_settlements ps WHERE ps.payout_type = 'driver'
             AND ps.member_id = (SELECT member_id FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver')
             AND ps.reference = 'driver-settlement') THEN RAISE EXCEPTION 'double payout: finalize_driver_earnings paid a direct order'; END IF;
  IF EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id IN (o1, o2)) THEN RAISE EXCEPTION 'obligation on direct order'; END IF;
  UPDATE public.orders SET status = 'delivered' WHERE id = o4;
  IF NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o4) THEN RAISE EXCEPTION 'control order not credited'; END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o4) THEN RAISE EXCEPTION 'commission on non-direct order'; END IF;
  -- handoff rows
  IF (SELECT amount FROM public.direct_handoffs WHERE order_id = o1) <> 20 THEN RAISE EXCEPTION 'handoff amount'; END IF;
  -- episode started, state grace, not locked
  IF (public._merchant_lock_state(m1)->>'state') <> 'grace' THEN RAISE EXCEPTION 'state should be grace: %', public._merchant_lock_state(m1); END IF;

  -- reversal when the payment is cancelled / closed unpaid, idempotent
  UPDATE public.order_direct_payments SET state = 'closed_unpaid' WHERE order_id = o2;
  UPDATE public.order_direct_payments SET state = 'cancelled' WHERE order_id = o2;
  SELECT balance INTO b FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  -- 604: o2 never posted (awaiting_payment), so cancelling it reverses
  -- nothing and the balance is unchanged from -1.50.
  IF b <> -1.50 THEN RAISE EXCEPTION 'balance after reversal: %', b; END IF;
  -- a delivered order whose payment is confirmed later posts at confirm (disputed first)
  UPDATE public.order_direct_payments SET state = 'disputed' WHERE order_id = o3;
  UPDATE public.orders SET status = 'delivered' WHERE id = o3;
  -- 604: disputed is not 'confirmed', so nothing posts at delivery (the
  -- 533 body posted here because disputed was neither cancelled nor
  -- closed_unpaid). The confirm — and the post — happens below, before
  -- the owner reversal that needs posted rows.
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o3 AND kind = 'commission') THEN
    RAISE EXCEPTION 'disputed order posted before confirm';
  END IF;

  -- tables closed to clients; append-only ledger
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM count(*) FROM public.merchant_commission_ledger; RAISE EXCEPTION 'client read ledger';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.merchant_commission_accounts(merchant_id, balance) VALUES (m2, 999); RAISE EXCEPTION 'client wrote account';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','none',true);
  BEGIN UPDATE public.merchant_commission_ledger SET amount = 1; RAISE EXCEPTION 'ledger updatable';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'merchant wallet history is append-only' THEN RAISE; END IF; END;

  -- merchant status: sees own balance only
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  v := public.merchant_wallet_status();
  IF NOT (v->>'ok')::boolean OR (v->'status'->>'state') <> 'grace' THEN RAISE EXCEPTION 'status %', v; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  IF (public.merchant_wallet_status()->'status'->>'balance')::numeric <> 0 THEN RAISE EXCEPTION 'foreign balance visible'; END IF;
  -- settlement model and payment settings are frozen while in debt
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  BEGIN PERFORM public.merchant_set_settlement_model('direct'); RAISE EXCEPTION 'model switched in debt';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT IN ('WALLET_DEBT') THEN RAISE; END IF; END;
  PERFORM set_config('role','none',true);

  -- lock by grace expiry: new orders refused, closed in discovery, in-flight finish, merchant writes blocked
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '13 hours' WHERE merchant_id = m1;
  IF (public._merchant_lock_state(m1)->>'state') <> 'locked' THEN RAISE EXCEPTION 'not locked after grace'; END IF;
  IF public.merchant_accepting_orders(m1) THEN RAISE EXCEPTION 'locked merchant accepting'; END IF;
  BEGIN INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
        VALUES (o5, c, m1, 'x', 'pending', 'pending', 'cash', 10, 5, 15); RAISE EXCEPTION 'order accepted while locked';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'WALLET_LOCKED' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN INSERT INTO public.products(name, price, merchant_id) VALUES ('Blocked item', 5, m1); RAISE EXCEPTION 'menu edit while locked';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT IN ('WALLET_LOCKED') THEN RAISE; END IF; END;
  BEGIN UPDATE public.merchants SET name = 'Renamed while locked' WHERE id = m1; RAISE EXCEPTION 'storefront edit while locked';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT IN ('WALLET_LOCKED') THEN RAISE; END IF; END;
  PERFORM set_config('role','none',true);
  -- sweep: notices once, merchant closed, owner told
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM public._wallet_notify_sweep();
  PERFORM public._wallet_notify_sweep();
  IF (SELECT count(*) FROM public.merchant_wallet_notices WHERE merchant_id = m1 AND state = 'locked') <> 1 THEN RAISE EXCEPTION 'locked notice count'; END IF;
  IF (SELECT is_open FROM public.merchants WHERE id = m1) IS NOT FALSE THEN RAISE EXCEPTION 'storefront not closed'; END IF;
  IF (SELECT lock_count FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 1 THEN RAISE EXCEPTION 'lock count'; END IF;

  -- owner override opens a window, does not reset the clock
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM public.owner_unlock_merchant(m1, 'please'); RAISE EXCEPTION 'merchant unlocked himself';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF NOT (public.owner_unlock_merchant(m1, 'owner override')->>'ok')::boolean THEN RAISE EXCEPTION 'override'; END IF;
  PERFORM set_config('role','none',true);
  IF (public._merchant_lock_state(m1)->>'state') <> 'grace' THEN RAISE EXCEPTION 'override did not open window'; END IF;
  IF (SELECT grace_started_at FROM public.merchant_commission_accounts WHERE merchant_id = m1) > now() - interval '12 hours' THEN RAISE EXCEPTION 'override reset the clock'; END IF;
  UPDATE public.merchant_commission_accounts SET override_until = NULL WHERE merchant_id = m1;

  -- top-up path: merchant requests, cannot approve (not owner), owner approves once
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  v := public.merchant_request_commission_topup(1, 'ref1', NULL);
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'topup request %', v; END IF;
  t := (v->>'id')::uuid;
  BEGIN PERFORM public.admin_review_commission_topup(t, true, NULL); RAISE EXCEPTION 'merchant approved own topup';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF NOT (public.admin_review_commission_topup(t, true, NULL, 1)->>'ok')::boolean THEN RAISE EXCEPTION 'approve'; END IF;
  IF NOT (public.admin_review_commission_topup(t, true, NULL, 1)->>'duplicate')::boolean THEN RAISE EXCEPTION 'double approve'; END IF;
  PERFORM set_config('role','none',true);
  -- a 1 EGP top-up does not clear the debt or reset the clock
  IF (public._merchant_lock_state(m1)->>'state') <> 'locked' THEN RAISE EXCEPTION 'small topup unlocked: %', public._merchant_lock_state(m1); END IF;
  -- full cover clears the episode and the lock
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_adjust_commission_account(m1, 10, 'fixture cover');
  PERFORM set_config('role','none',true);
  IF (public._merchant_lock_state(m1)->>'state') <> 'open' OR (SELECT grace_started_at FROM public.merchant_commission_accounts WHERE merchant_id = m1) IS NOT NULL THEN
    RAISE EXCEPTION 'cover did not clear the episode'; END IF;

  -- debt cap locks before the grace ends
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_adjust_commission_account(m2, -500, 'fixture debt');
  PERFORM set_config('role','none',true);
  IF (public._merchant_lock_state(m2)->>'state') <> 'locked' THEN RAISE EXCEPTION 'cap did not lock'; END IF;
  -- per-region limit override and settings access
  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES (rg, rg::text, 'area', 'Fixture', 'Fixture');
  -- 1449: m2 has no coordinates, so its AUTHORITY region is the country root, not the owner's stored rg.
  -- _mwallet_limits still reads users.region_id (it is a limit resolver, not an authority gate), which is
  -- why the per-region override below still finds rg - the two resolvers answer different questions on
  -- purpose, and this assertion is what keeps that difference visible instead of accidental.
  IF public._merchant_region(m2) IS DISTINCT FROM public._ops_scope_region(NULL) THEN
    RAISE EXCEPTION '533/1449: a shop with no coordinates must resolve the country root, got %', public._merchant_region(m2);
  END IF;
  UPDATE public.users SET region_id = rg WHERE id = mo2;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM public.owner_set_wallet_limits(rg, 24, 900); RAISE EXCEPTION 'merchant set limits';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  BEGIN PERFORM public.owner_update_wallet_settings('{"lock_enabled": false}'::jsonb); RAISE EXCEPTION 'merchant changed settings';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF public.owner_update_wallet_settings('{"nope": 1}'::jsonb)->>'code' <> 'UNKNOWN_KEY' THEN RAISE EXCEPTION 'unknown key'; END IF;
  IF public.owner_set_wallet_limits(rg, 500, 10)->>'code' <> 'OUT_OF_RANGE' THEN RAISE EXCEPTION 'range'; END IF;
  PERFORM public.owner_set_wallet_limits(rg, 24, 900);
  PERFORM set_config('role','none',true);
  IF (SELECT o_debt_cap FROM public._mwallet_limits(m2)) <> 900 THEN RAISE EXCEPTION 'region limit not used'; END IF;
  IF (public._merchant_lock_state(m2)->>'state') = 'locked' THEN RAISE EXCEPTION 'debt 500 under cap 900 should not lock'; END IF;
  IF (SELECT count(*) FROM public.merchant_wallet_changes WHERE area = 'limits') <> 1 THEN RAISE EXCEPTION 'limits not logged'; END IF;
  -- kill switch
  UPDATE public.merchant_wallet_settings SET lock_enabled = false;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '30 hours' WHERE merchant_id = m2;
  IF (public._merchant_lock_state(m2)->>'state') = 'locked' THEN RAISE EXCEPTION 'kill switch ignored'; END IF;
  UPDATE public.merchant_wallet_settings SET lock_enabled = true;

  -- handoff: both sides confirm, strangers cannot, complaint rules
  PERFORM set_config('request.jwt.claim.sub', du2::text, true); PERFORM set_config('role','authenticated',true);
  IF public.confirm_handoff(o1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'foreign driver confirmed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  IF public.driver_file_handoff_complaint(o1, 'x')->>'code' <> 'REASON_REQUIRED' THEN RAISE EXCEPTION 'short reason'; END IF;
  IF NOT (public.confirm_handoff(o1)->>'ok')::boolean THEN RAISE EXCEPTION 'driver confirm'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF NOT (public.confirm_handoff(o1)->>'ok')::boolean THEN RAISE EXCEPTION 'merchant confirm'; END IF;
  PERFORM set_config('role','none',true);
  IF (SELECT state FROM public.direct_handoffs WHERE order_id = o1) <> 'both_confirmed' THEN RAISE EXCEPTION 'handoff state'; END IF;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  IF public.driver_file_handoff_complaint(o1, 'not received')->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'complaint after confirm'; END IF;
  IF NOT (public.driver_file_handoff_complaint(o3, 'merchant did not pay')->>'ok')::boolean THEN RAISE EXCEPTION 'complaint'; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF jsonb_array_length(public.admin_list_handoff_followups()->'items') < 1 THEN RAISE EXCEPTION 'followups'; END IF;
  IF NOT (public.owner_resolve_handoff(o3, 'settled by phone')->>'ok')::boolean THEN RAISE EXCEPTION 'resolve handoff'; END IF;
  PERFORM set_config('role','none',true);
  -- 604 confirmed-only: o3 posted nothing while disputed, so confirm its
  -- payment now — the trigger posts merchant 3% of 40 = 1.20 only
  -- (749: driver leg removed) — and the owner reversal below has rows
  -- to reverse.
  UPDATE public.order_direct_payments SET state = 'confirmed' WHERE order_id = o3;
  SELECT balance INTO b FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_reverse_direct_commission(o3, 'fixture reversal');
  PERFORM set_config('role','none',true);
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <= b THEN RAISE EXCEPTION 'owner reversal did nothing'; END IF;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  BEGIN PERFORM public.owner_reverse_direct_commission(o1, 'merchant tries'); RAISE EXCEPTION 'merchant reversed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('role','none',true);


  -- review fixes: exact cover, stock-only, other uid, proof path, delete, cutoff
  SELECT balance INTO b FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_adjust_commission_account(m1, -10 - b, 'fixture debt');
  PERFORM set_config('role','none',true);
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '13 hours' WHERE merchant_id = m1;
  IF (public._merchant_lock_state(m1)->>'state') <> 'locked' THEN RAISE EXCEPTION 'precondition: locked'; END IF;
  PERFORM public._mwallet_post(m1, 'topup', 10, NULL, 'exact cover', NULL);
  -- 1354: exact cover to zero does NOT clear the episode (empty wallet
  -- starts/keeps the 12h grace); 13h in, zero is locked, not open.
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id = m1) <> 0 OR (public._merchant_lock_state(m1)->>'state') <> 'locked' THEN
    RAISE EXCEPTION 'exact cover to zero must keep the episode (1354): %', public._merchant_lock_state(m1); END IF;
  -- buffer > 0 and balance 0: zero still locks by time (1354); only a
  -- positive balance below the buffer stays grace.
  UPDATE public.merchant_wallet_settings SET unlock_buffer = 5;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '13 hours' WHERE merchant_id = m1;
  IF (public._merchant_lock_state(m1)->>'state') <> 'locked' THEN RAISE EXCEPTION 'zero balance must lock by time (1354)'; END IF;
  UPDATE public.merchant_wallet_settings SET unlock_buffer = 0;
  UPDATE public.merchant_commission_accounts SET grace_started_at = NULL WHERE merchant_id = m1;
  -- locked merchant: stock-only product change passes for the owner, price edit fails; other uid passes
  PERFORM public._mwallet_post(m1, 'adjust', -20, NULL, 'fixture', NULL);
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '13 hours' WHERE merchant_id = m1;
  INSERT INTO public.products(id, name, price, merchant_id, stock_quantity) VALUES (pr, 'Stock item', 5, m1, 10);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  -- 1131 put a guard in front of this column and it fires before 533's wallet trigger sees the
  -- row: a direct stock write as the owner is refused with STOCK_WRITE_REFUSED, so the old form
  -- of this line proved nothing about the wallet. The stock-only exemption is now reached through
  -- the stock door, whose UPDATE touches only stock_quantity, and the direct form is asserted to
  -- be refused - which is the property that replaced it.
  BEGIN
    UPDATE public.products SET stock_quantity = 9, updated_at = now() WHERE id = pr;
    RAISE EXCEPTION 'a direct stock write while locked was accepted';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM NOT LIKE 'STOCK_WRITE_REFUSED:%' THEN RAISE; END IF;
  END;
  PERFORM public.adjust_stock(pr, -1);
  BEGIN UPDATE public.products SET price = 6 WHERE id = pr; RAISE EXCEPTION 'price edit while locked';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'WALLET_LOCKED' THEN RAISE; END IF; END;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  UPDATE public.products SET price = 7 WHERE id = pr; -- not the merchant's owner: trigger does not apply
  UPDATE public.merchants SET status = 'suspended' WHERE id = m1;
  UPDATE public.merchants SET status = 'active' WHERE id = m1;
  PERFORM set_config('request.jwt.claim.sub','',true);
  -- proof path must sit in the caller's own folder
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  IF public.merchant_request_commission_topup(5, 'r', du::text||'/p.png')->>'code' <> 'INVALID_PROOF' THEN RAISE EXCEPTION 'foreign proof accepted'; END IF;
  IF NOT (public.merchant_request_commission_topup(5, 'r', mo::text||'/p.png')->>'ok')::boolean THEN RAISE EXCEPTION 'own proof refused'; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM public.owner_unlock_merchant(m1, 'override');
  PERFORM set_config('role','none',true);
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = mo AND type = 'wallet_unlocked') THEN RAISE EXCEPTION 'no unlock notice'; END IF;
  -- reconcile cutoff: an older delivered direct order stays uncharged until the cutoff moves back
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, created_at)
    VALUES (o6, c, m1, 'Wallet Fixture One', dr, 'delivered', 'pending', 'instapay', 200, 0, 200, now() - interval '2 days');
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, agreed_fee, agreed_total)
    VALUES (o6, m1, 'instapay', 'fixture-payee', 'confirmed', 0, 200);
  UPDATE public.merchant_wallet_settings SET reconcile_from = now() - interval '1 day';
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM public._wallet_notify_sweep();
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o6) THEN RAISE EXCEPTION 'sweep charged an order older than the cutoff'; END IF;
  UPDATE public.merchant_wallet_settings SET reconcile_from = now() - interval '3 days';
  PERFORM public._wallet_notify_sweep();
  IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o6 AND kind = 'commission') THEN RAISE EXCEPTION 'reconcile did not post inside the cutoff'; END IF;
  UPDATE public.merchant_wallet_settings SET reconcile_from = now();
  -- no FKs: deleting a merchant with history works (ledger rows stay)
  DELETE FROM public.pos_sales WHERE merchant_id = m2;
  DELETE FROM public.merchants WHERE id = m2 AND NOT EXISTS (SELECT 1 FROM public.orders WHERE merchant_id = m2);
  IF EXISTS (SELECT 1 FROM public.merchants WHERE id = m2) THEN RAISE EXCEPTION 'merchant with ledger history not deletable'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE merchant_id = m2) THEN RAISE EXCEPTION 'ledger lost on delete'; END IF;

  -- anon cannot call anything new
  PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('role','anon',true);
  BEGIN PERFORM public.merchant_wallet_status(); RAISE EXCEPTION 'anon status';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public._merchant_lock_state(m1); RAISE EXCEPTION 'anon lock state';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','none',true);
END $$;
ROLLBACK;
