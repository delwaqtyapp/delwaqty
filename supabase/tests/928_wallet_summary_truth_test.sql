-- 928: the merchant's headline, in the two cases where it used to lie.
--
-- Both sections fail on 851's view and pass on 928's, which is the only reason
-- they are worth keeping. A: a merchant who has delivered one order at 0%
-- commission used to be told his dues were unknown for ever, because a settled
-- zero leaves no ledger row to find. B: a merchant carrying a
-- merchant_borne_excess memo used to be shown that memo as money he could take.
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
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by)
    VALUES ('individual', 'merchant', m1, 0, ow)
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
END $$;
ROLLBACK;
