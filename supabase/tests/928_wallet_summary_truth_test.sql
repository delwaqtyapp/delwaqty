-- 928: the merchant's headline, in the five cases where it used to lie.
--
-- A: a merchant who has delivered one cash order at 0% commission, whose goods
-- the captain has already remitted, used to be told his dues were unknown for
-- ever, because a settled zero leaves no ledger row to find.
-- B: a merchant carrying a merchant_borne_excess memo used to be shown that memo
-- as money he could take.
-- C: a confirmed direct-payment order at an individual 0% rate used to freeze the
-- headline, because the view read commission_rules and never commission_rates.
-- D: a rate lowered after the order was delivered used to read as settled at
-- zero, hiding a debit nobody posted.
-- E: a cash order at a zero rate whose goods the captain has not remitted yet is
-- still owed money, so the headline must stay unknown until the obligation is
-- settled - and must resolve the moment it is.
--
-- A and B fail on 851's view and pass on 928's. C fails on 928's first version
-- (66f37a2e), where the direct branch read commission_rules. D fails on 416250f
-- without its set_at clause. E fails on 416250f, where the three readings are a
-- chain of ANDs and a zero rate alone switches the remittance off.
--
-- pending_commission_orders is read from public.account_wallet_balances, never
-- from my_wallet_summary's JSON: 851's RPC does not return that column, so an
-- assertion on the JSON compared against NULL, and that is what went red in CI
-- at 416250f. The view is read after the role is reset, because it is revoked
-- from authenticated and the wallets RLS is self-only, so a read as the merchant
-- returns nothing.
BEGIN;
DO $$
DECLARE
  reg uuid;
  ow uuid := gen_random_uuid();
  mo1 uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid(); mo3 uuid := gen_random_uuid();
  mo4 uuid := gen_random_uuid(); mo5 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  m4 uuid := gen_random_uuid(); m5 uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  du uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid(); ob4 uuid;
  v jsonb; r jsonb; n integer; dk boolean;
BEGIN
  SELECT id INTO reg FROM public.regions ORDER BY id LIMIT 1;

  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mo1,mo2,mo3,mo4,mo5,cust,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    SELECT x, x::text||'@example.invalid','customer','928 Fixture '||left(x::text,4),
           '+2010028'||lpad((row_number() over ())::text,5,'0'), reg
      FROM unnest(ARRAY[mo1,mo2,mo3,mo4,mo5,cust,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (ow, ow::text||'@example.invalid','owner','928 Owner','+201002899999', reg)
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner'    WHERE id = ow;
  UPDATE public.users SET role = 'merchant' WHERE id IN (mo1, mo2, mo3, mo4, mo5);
  UPDATE public.users SET role = 'customer' WHERE id = cust;
  UPDATE public.users SET role = 'driver'   WHERE id = du;

  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo1, '928 Zero Rate', 'restaurant', 15, 20, 'active', true),
           (m2, mo2, '928 Memo Only', 'restaurant', 15, 20, 'active', true),
           (m3, mo3, '928 Direct Zero', 'restaurant', 15, 20, 'active', true),
           (m4, mo4, '928 Rate Moved', 'restaurant', 15, 20, 'active', true),
           (m5, mo5, '928 Cash Unremitted', 'restaurant', 15, 20, 'active', true);

  -- the captain who carries the cash orders below. 749's settlement path writes
  -- the goods obligation against him at delivery; the fixture writes the rows
  -- that path would write, because what is under test here is the view's reading
  -- of them, not the settlement path (settlement_system_regression covers that).
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1, du, '928 Captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- the wallet settings row is global; the reconcile date is what decides which
  -- orders the pending inference looks at, so it is set wide enough to see this
  -- fixture's orders and put back by the rollback at the end of the file.
  INSERT INTO public.merchant_wallet_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
  UPDATE public.merchant_wallet_settings SET reconcile_from = now() - interval '30 days' WHERE id = 1;

  -- Individual rates. _resolve_commission_rate reads the individual scope first,
  -- so the platform seed cannot override these. set_at is two days back on
  -- purpose: the view only trusts a zero rate that was already in force when the
  -- order was created, and a rate set after the order would (correctly) leave it
  -- pending instead of settled.
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, set_at)
    VALUES ('individual','merchant',m1,0,ow,now() - interval '2 days'),
           ('individual','merchant',m3,0,ow,now() - interval '2 days'),
           ('individual','merchant',m4,5,ow,now() - interval '2 days'),
           ('individual','merchant',m5,0,ow,now() - interval '2 days')
    ON CONFLICT DO NOTHING;

  -- The platform row is seeded by 749 when the migrations run, which is AFTER the
  -- orders below are created. Reading (b) would then fire for every order through a
  -- row that governs none of them - each merchant here carries its own individual
  -- row - so the fixture would be testing a shadowed change, not a governing one.
  -- Move it back before the fixture's orders. The transaction rolls this back.
  UPDATE public.commission_rates
     SET set_at = now() - interval '3 days'
   WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;

  -- o1: cash, settled at 0%, no commission row - _mwallet_post returns early on a
  --     zero amount and both ledgers forbid a zero row, so there is nothing to
  --     write. The captain has remitted the goods.
  -- o2: card with a confirmed direct payment, 0% - the same zero through the other
  --     branch of the inference.
  -- o3: cash, delivered under 5%, no commission row, goods already remitted. The
  --     remittance is settled here on purpose: it leaves the changed rate as the
  --     only reason this order can still be pending, which is what D tests.
  -- o4: cash at 0%, goods not remitted yet.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,created_at)
    VALUES (o1, cust, m1, '928 Zero Rate',     d1, 'delivered','paid','cash', 100, 25, 125, now() - interval '1 hour'),
           (o2, cust, m3, '928 Direct Zero',   NULL,'delivered','paid','card', 100, 25, 125, now() - interval '1 hour'),
           (o3, cust, m4, '928 Rate Moved',    d1, 'delivered','paid','cash', 100, 25, 125, now() - interval '1 hour'),
           (o4, cust, m5, '928 Cash Unremitted',d1,'delivered','paid','cash', 100, 25, 125, now() - interval '1 hour');
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
    VALUES (o2, m3, 'instapay', '928 fixture', 'confirmed');

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, status, due_at, settled_at)
    VALUES (d1, o1, m1, 'goods', 100, 'merchant', 'settled', now() + interval '2 hours', now()),
           (d1, o3, m4, 'goods', 100, 'merchant', 'settled', now() + interval '2 hours', now()),
           (d1, o4, m5, 'goods', 100, 'merchant', 'open',    now() + interval '2 hours', NULL);

  -- ══ A. a settled zero, already remitted, is settled - not unknown ═══════
  PERFORM set_config('request.jwt.claim.sub', mo1::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo1)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928: the summary refused: '||v::text;
  ASSERT (v->>'dues_known')::boolean IS TRUE,
    '928: dues_known is false for a merchant whose only order settled at zero and whose goods were remitted. No commission row can exist for it - the writer returns early on zero and both ledgers forbid a zero row - so the headline would never resolve';
  ASSERT (v->'available') IS NOT NULL AND (v->>'available') <> 'null',
    '928: available is NULL for a merchant whose only order settled at zero, got '||v->>'available';
  ASSERT (v->>'available')::numeric = 0,
    '928: available is '||COALESCE(v->>'available','<null>')||' for a merchant with no money in the wallet';

  PERFORM set_config('role','none',true);
  SELECT COALESCE(max(b.pending_commission_orders), -1), COALESCE(bool_or(b.dues_known), false)
    INTO n, dk
    FROM public.account_wallet_balances b
   WHERE b.account_type = 'merchant' AND b.account_id = m1;
  ASSERT n = 0,
    '928 A: account_wallet_balances counts '||n||' pending commission orders for an order that settled at zero and was remitted';
  ASSERT dk IS TRUE, '928 A: dues_known is false in account_wallet_balances for the same merchant';

  -- ══ B. a memo is not a balance ══════════════════════════════════════════
  -- merchant_borne_excess is written straight into merchant_cash_ledger with
  -- balance_after copied and merchant_cash_balances untouched: it records a loss
  -- the merchant already bore, it does not credit him anything.
  -- the fixture writes below are the owner's, not the merchant's: the merchant
  -- role cannot insert a cash row and should not be able to.
  PERFORM set_config('role','none',true);
  INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason)
    VALUES (m2, 'merchant_borne_excess', NULL, 500, 0, '928 fixture: excess the merchant bore');
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo2)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928: the summary refused for the memo merchant: '||v::text;
  ASSERT (v->>'compensations')::numeric = 0,
    '928: a 500 merchant_borne_excess memo is reported as compensation of '||COALESCE(v->>'compensations','<null>');
  ASSERT (v->>'available')::numeric = 0,
    '928: available is '||COALESCE(v->>'available','<null>')
    ||' for a merchant whose only cash row is a memo. That number is money he cannot take';

  -- and the balance the money path keeps is still what is reported, so the fix
  -- did not simply ignore the cash side
  PERFORM set_config('role','none',true);
  INSERT INTO public.merchant_cash_balances (merchant_id, balance) VALUES (m2, 250)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 250;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo2)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'compensations')::numeric = 250,
    '928: a real cash balance of 250 is reported as '||COALESCE(v->>'compensations','<null>');
  ASSERT (v->>'available')::numeric = 250,
    '928: available is '||COALESCE(v->>'available','<null>')||' against a real cash balance of 250';

  -- ══ C. a confirmed direct-payment order at an individual 0% rate ═════════
  -- The view read get_commission_rate for the direct branch, which reads
  -- commission_rules and never commission_rates, so an individual 0% rate was
  -- invisible to it: the posting path computed zero and wrote nothing, and the
  -- view counted the order as pending for ever. Both now use the posting path's
  -- resolver. This is the same defect as A, seen through the other rate table.
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', mo3::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo3)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928 C: the summary refused: '||v::text;
  ASSERT (v->>'dues_known')::boolean IS TRUE,
    '928 C: dues_known is false for a confirmed direct-payment order at an individual 0 percent rate, because the view read commission_rules instead of the resolved rate';

  PERFORM set_config('role','none',true);
  SELECT COALESCE(max(b.pending_commission_orders), -1), COALESCE(bool_or(b.dues_known), false)
    INTO n, dk
    FROM public.account_wallet_balances b
   WHERE b.account_type = 'merchant' AND b.account_id = m3;
  ASSERT n = 0,
    '928 C: account_wallet_balances counts '||n||' pending commission orders for an order that settled at zero';

  -- ══ D. a rate cut after the order must not read as settled at zero ═════
  -- m4's order was delivered under a 5 percent rate and no commission row was
  -- written: a debit nobody posted. Lowering the rate to zero afterwards makes
  -- the current rate say "zero", which without the set_at clause reads as settled
  -- at zero and hides the missing debit. Its goods are remitted, so nothing but
  -- the changed rate can keep it pending. This is the case the set_at clause is
  -- for, and the case that fails if the clause is ever dropped as redundant.
  PERFORM set_config('role','none',true);
  UPDATE public.commission_rates SET rate_pct = 0, set_at = now()
   WHERE scope = 'individual' AND entity_type = 'merchant' AND entity_id = m4;

  PERFORM set_config('request.jwt.claim.sub', mo4::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo4)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928 D: the summary refused: '||v::text;
  ASSERT (v->>'dues_known')::boolean IS FALSE,
    '928 D: a rate lowered after the order made a missing commission read as settled at zero, so the headline claims dues that were never posted';

  PERFORM set_config('role','none',true);
  SELECT COALESCE(max(b.pending_commission_orders), -1), COALESCE(bool_or(b.dues_known), false)
    INTO n, dk
    FROM public.account_wallet_balances b
   WHERE b.account_type = 'merchant' AND b.account_id = m4;
  ASSERT n = 1,
    '928 D: account_wallet_balances counts '||n||' pending commission orders, expected the one order with no commission row';

  -- ══ E. cash at a zero rate, not yet remitted: still owed, so still unknown ══
  -- A zero commission is not the same as a paid merchant. 749's settlement path
  -- writes the goods obligation at delivery and it stays open until the
  -- remittance is confirmed; while it is open the merchant has not been paid for
  -- the goods, so his dues are not final and the headline must not pretend they
  -- are. On 416250f this order read as settled, because a zero rate switched the
  -- whole inference off.
  PERFORM set_config('request.jwt.claim.sub', mo5::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo5)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928 E: the summary refused: '||v::text;
  ASSERT (v->>'dues_known')::boolean IS FALSE,
    '928 E: dues_known is true for a cash order at a zero rate whose goods the captain has not remitted. The merchant has not been paid for the goods he handed over, so the headline is not a final number';

  PERFORM set_config('role','none',true);
  SELECT COALESCE(max(b.pending_commission_orders), -1), COALESCE(bool_or(b.dues_known), false)
    INTO n, dk
    FROM public.account_wallet_balances b
   WHERE b.account_type = 'merchant' AND b.account_id = m5;
  ASSERT n = 1,
    '928 E: account_wallet_balances counts '||n||' pending commission orders for an unremitted cash order, expected 1';
  ASSERT dk IS FALSE, '928 E: dues_known is true in account_wallet_balances for an unremitted cash order';

  -- the merchant confirms the captain paid him: the real route that settles it
  SELECT id INTO ob4 FROM public.driver_obligations WHERE order_id = o4 AND kind = 'goods';
  PERFORM set_config('request.jwt.claim.sub', mo5::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo5)::text, true);
  PERFORM set_config('role','authenticated',true);
  r := public.merchant_confirm_obligation_paid(ob4);
  ASSERT (r->>'ok')::boolean IS TRUE, '928 E: the merchant could not confirm the remittance: '||r::text;
  v := public.my_wallet_summary();
  ASSERT (v->>'dues_known')::boolean IS TRUE,
    '928 E: dues_known is still false after the merchant confirmed the captain paid him for the goods';

  PERFORM set_config('role','none',true);
  SELECT COALESCE(max(b.pending_commission_orders), -1), COALESCE(bool_or(b.dues_known), false)
    INTO n, dk
    FROM public.account_wallet_balances b
   WHERE b.account_type = 'merchant' AND b.account_id = m5;
  ASSERT n = 0,
    '928 E: account_wallet_balances still counts '||n||' pending commission orders after the remittance was settled';
  ASSERT dk IS TRUE, '928 E: dues_known is false in account_wallet_balances after the remittance was settled';
END $$;
ROLLBACK;
