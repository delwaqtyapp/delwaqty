-- 928: the merchant's headline, in the four cases where it used to lie.
--
-- A: a merchant who has delivered one order at 0% commission used to be told his
-- dues were unknown for ever, because a settled zero leaves no ledger row to find.
-- B: a merchant carrying a merchant_borne_excess memo used to be shown that memo
-- as money he could take.
--
-- A and B fail on 851's view and pass on 928's. C fails on 928's first version
-- (66f37a2e), where the direct-payment branch read commission_rules instead of the
-- resolved rate, and passes here. D fails on this migration without its set_at
-- clause - a rate lowered after the order was delivered reads as settled at zero
-- there - and passes with it.
BEGIN;
DO $$
DECLARE
  reg uuid;
  ow uuid := gen_random_uuid(); mo1 uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  v jsonb; n integer;
BEGIN
  SELECT id INTO reg FROM public.regions ORDER BY id LIMIT 1;

  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mo1,mo2,cust]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    SELECT x, x::text||'@example.invalid','customer','928 Fixture '||left(x::text,4),
           '+2010028'||lpad((row_number() over ())::text,5,'0'), reg
      FROM unnest(ARRAY[mo1,mo2,cust]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (ow, ow::text||'@example.invalid','owner','928 Owner','+201002899999', reg)
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner'    WHERE id = ow;
  UPDATE public.users SET role = 'merchant' WHERE id IN (mo1, mo2);
  UPDATE public.users SET role = 'customer' WHERE id = cust;

  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo1, '928 Zero Rate', 'restaurant', 15, 20, 'active', true),
           (m2, mo2, '928 Memo Only', 'restaurant', 15, 20, 'active', true);

  -- the wallet settings row is global; the reconcile date is what decides which
  -- orders the pending inference looks at, so it is set wide enough to see this
  -- fixture's order and put back by the rollback at the end of the file.
  INSERT INTO public.merchant_wallet_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
  UPDATE public.merchant_wallet_settings SET reconcile_from = now() - interval '30 days' WHERE id = 1;

  -- A merchant whose commission rate is zero. The individual scope is read
  -- first by _resolve_commission_rate, so the platform seed cannot override it.
  -- set_at is two days back on purpose: the view only trusts a zero rate that was
  -- already in force when the order was created, and a rate set after the order
  -- would (correctly) leave the order pending instead of settled.
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, set_at)
    VALUES ('individual', 'merchant', m1, 0, ow, now() - interval '2 days')
    ON CONFLICT DO NOTHING;

  -- one delivered cash order, settled at that rate, and no commission row:
  -- _mwallet_post returns early on a zero amount, so there is nothing to write.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,created_at)
    VALUES (o1, cust, m1, '928 Zero Rate', 'delivered', 'paid', 'cash', 100, 25, 125, now() - interval '1 hour');

  -- ══ A. a settled zero is settled, not unknown ═══════════════════════════
  PERFORM set_config('request.jwt.claim.sub', mo1::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo1)::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.my_wallet_summary();
  ASSERT (v->>'ok')::boolean IS TRUE, '928: the summary refused: '||v::text;
  ASSERT (v->>'dues_known')::boolean IS TRUE,
    '928: dues_known is false for a merchant whose only order settled at zero. No commission row can exist for it - the writer returns early on zero and both ledgers forbid a zero row - so the headline would never resolve';
  ASSERT (v->'available') IS NOT NULL AND (v->>'available') <> 'null',
    '928: available is NULL for a merchant whose only order settled at zero, got '||v->>'available';
  ASSERT (v->>'available')::numeric = 0,
    '928: available is '||COALESCE(v->>'available','<null>')||' for a merchant with no money in the wallet';
  ASSERT (v->>'dues_known')::boolean IS TRUE,
    '928: dues_known is false for a merchant whose only order settled at zero';
  ASSERT (v->'available') IS NOT NULL AND (v->>'available') <> 'null',
    '928: available is NULL for a merchant whose only order settled at zero, got '||v->>'available';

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
  DECLARE
    mo3 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
    mo4 uuid := gen_random_uuid(); m4 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
    v2 jsonb;
  BEGIN
    PERFORM set_config('role','none',true);
    INSERT INTO auth.users(id,email)
      VALUES (mo3, mo3::text||'@example.invalid'), (mo4, mo4::text||'@example.invalid');
    INSERT INTO public.users(id,email,role,full_name,phone,region_id)
      VALUES (mo3, mo3::text||'@example.invalid','merchant','928 Direct Zero','+201002899991', reg),
             (mo4, mo4::text||'@example.invalid','merchant','928 Rate Moved','+201002899992', reg)
      ON CONFLICT(id) DO NOTHING;
    INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
      VALUES (m3, mo3, '928 Direct Zero', 'restaurant', 15, 20, 'active', true),
             (m4, mo4, '928 Rate Moved', 'restaurant', 15, 20, 'active', true);
    INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, set_at)
      VALUES ('individual', 'merchant', m3, 0, ow, now() - interval '2 days'),
             ('individual', 'merchant', m4, 5, ow, now() - interval '2 days')
      ON CONFLICT DO NOTHING;
    INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,payment_status,payment_method,
                              subtotal,delivery_fee,total_amount,created_at)
      VALUES (o2, cust, m3, '928 Direct Zero', 'delivered', 'paid', 'card', 100, 25, 125, now() - interval '1 hour'),
             (o3, cust, m4, '928 Rate Moved', 'delivered', 'paid', 'cash', 100, 25, 125, now() - interval '1 hour');
    INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
      VALUES (o2, m3, 'instapay', '928 fixture', 'confirmed');

    PERFORM set_config('request.jwt.claim.sub', mo3::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo3)::text, true);
    PERFORM set_config('role','authenticated',true);
    v2 := public.my_wallet_summary();
    ASSERT (v2->>'ok')::boolean IS TRUE, '928 C: the summary refused: '||v2::text;
    ASSERT (v2->>'dues_known')::boolean IS TRUE,
      '928 C: dues_known is false for a confirmed direct-payment order at an individual 0 percent rate, because the view read commission_rules instead of the resolved rate';
    ASSERT (v2->>'pending_commission_orders')::int = 0,
      '928 C: pending_commission_orders is '||(v2->>'pending_commission_orders')||' for an order that settled at zero';

    -- ══ D. a rate cut after the order must not read as settled at zero ═════
    -- m4's order was delivered under a 5 percent rate and no commission row was
    -- written: a debit nobody posted. Lowering the rate to zero afterwards makes
    -- the current rate say "zero", which without the set_at clause reads as
    -- settled at zero and hides the missing debit. It must stay pending. This
    -- case is what the set_at clause is for, so it is also the case that fails if
    -- the clause is ever dropped as redundant.
    PERFORM set_config('role','none',true);
    UPDATE public.commission_rates SET rate_pct = 0, set_at = now()
     WHERE scope = 'individual' AND entity_type = 'merchant' AND entity_id = m4;

    PERFORM set_config('request.jwt.claim.sub', mo4::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', mo4)::text, true);
    PERFORM set_config('role','authenticated',true);
    v2 := public.my_wallet_summary();
    ASSERT (v2->>'ok')::boolean IS TRUE, '928 D: the summary refused: '||v2::text;
    ASSERT (v2->>'dues_known')::boolean IS FALSE,
      '928 D: a rate lowered after the order made a missing commission read as settled at zero, so the headline claims dues that were never posted';
    ASSERT (v2->>'pending_commission_orders')::int = 1,
      '928 D: pending_commission_orders is '||(v2->>'pending_commission_orders')||', expected the one order with no commission row';
    PERFORM set_config('role','none',true);
  END;

END $$;
ROLLBACK;
