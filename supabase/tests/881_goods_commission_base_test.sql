-- 881: the merchant commission base is the gross goods value.
-- Run after 881. Fixtures rolled back.
-- Verifies:
--   A. _goods_commission_base is the goods after the merchant's own coupon and
--      before the platform gift credit: subtotal - discount. A gift never
--      shrinks it; a coupon always does; an unpriced order returns 0.
--   B. _749_post_remittance_commissions charges 3% of that base even when the
--      settled amount it is handed is the gift-netted obligation (90 base,
--      60 handed in, 2.70 charged), and the platform_commissions row it
--      writes carries the same base in gross_amount and net_amount.
--   C. a fully gifted order (goods 50, gift 65) is charged on the goods, not
--      skipped: the old guard skipped any call with a zero settled amount, and
--      a gift order has exactly that.
--   D. an order with no pricing at all falls back to the settled amount it was
--      handed, and a call with neither is still skipped with no
--      merchant_commission key.
--   E. the direct model debits the merchant wallet on the same base.
-- Without 881: B charges 1.80 (3% of 60), C is skipped, and E charges 3.45
-- (3% of the pre-gift subtotal of a couponed order) — the three figures this
-- migration makes one.

BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  og uuid := gen_random_uuid(); ogift uuid := gen_random_uuid(); ofull uuid := gen_random_uuid();
  odirect uuid := gen_random_uuid(); oz uuid := gen_random_uuid();
  v jsonb; v_base numeric; b numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010004'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Commission Base Fixture', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Commission Base Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- The platform rates this file's arithmetic pins: the resolver reads
  -- commission_rates (881 makes it the only reader), so own the row.
  UPDATE public.commission_rates SET rate_pct = 3
   WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  SELECT 'platform', 'merchant', NULL, 3, '00000000-0000-0000-0000-000000000000'::uuid, '881 test'
   WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates
                      WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL);
  UPDATE public.commission_rates SET rate_pct = 7
   WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  SELECT 'platform', 'driver', NULL, 7, '00000000-0000-0000-0000-000000000000'::uuid, '881 test'
   WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates
                      WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL);

  -- og: goods 100, delivery 15, coupon 10, gift 20 → total 85, base 90
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
    VALUES (og, c, m1, 'Commission Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 10, 15, 20, 85);
  -- ogift: goods 100, delivery 15, no coupon, gift 20 → total 95, base 100
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
    VALUES (ogift, c, m1, 'Commission Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 0, 15, 20, 95);
  -- ofull: goods 50, gift 65 → total 0, base 50 (the gift covered every pound)
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
    VALUES (ofull, c, m1, 'Commission Base Fixture', dr, 'delivered', 'pending', 'cash', 50, 0, 15, 65, 0);
  -- odirect: goods 100, delivery 15, no gift → base 100, settled direct
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
    VALUES (odirect, c, m1, 'Commission Base Fixture', dr, 'delivered', 'pending', 'instapay', 100, 0, 15, 0, 115);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, agreed_fee, agreed_total)
    VALUES (odirect, m1, 'instapay', 'fixture-payee', 'confirmed', 15, 115);
  -- oz: an order row with no pricing on it at all
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
    VALUES (oz, c, m1, 'Commission Base Fixture', 'delivered', 'pending', 'cash', 0, 0, 0, 0, 0);

  -- ─── A. the base ────────────────────────────────────────────────────────
  v_base := public._goods_commission_base(og);
  ASSERT v_base = 90, '881/A: couponed gift order base must be subtotal - discount (90), got '||v_base;
  v_base := public._goods_commission_base(ogift);
  ASSERT v_base = 100, '881/A: the gift must not shrink the base (100), got '||v_base;
  v_base := public._goods_commission_base(ofull);
  ASSERT v_base = 50, '881/A: a fully gifted order still has a base (50), got '||v_base;
  v_base := public._goods_commission_base(oz);
  ASSERT v_base = 0, '881/A: an unpriced order has no base, got '||v_base;
  v_base := public._goods_commission_base(gen_random_uuid());
  ASSERT v_base = 0, '881/A: a missing order has no base, got '||v_base;

  -- ─── B. the remittance charges on the base, not on what it was handed ───
  v := public._749_post_remittance_commissions(dr, m1, og, 60);
  ASSERT (v->>'merchant_commission')::numeric = 2.70,
    '881/B: merchant commission must be 3% of the 90 base (2.70), got '||coalesce(v->>'merchant_commission','<none>');
  SELECT gross_amount INTO v_base FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = og;
  ASSERT v_base = 90, '881/B: the platform row gross_amount must be the base (90), got '||coalesce(v_base::text,'<none>');
  SELECT commission_amount INTO v_base FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = og;
  ASSERT v_base = 2.70, '881/B: the platform row commission must be 2.70, got '||coalesce(v_base::text,'<none>');
  SELECT net_amount INTO v_base FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = og;
  ASSERT v_base = 87.30, '881/B: the platform row net must be base - commission (87.30), got '||coalesce(v_base::text,'<none>');

  -- ─── C. a fully gifted order is charged, not skipped ────────────────────
  v := public._749_post_remittance_commissions(dr, m1, ofull, 0);
  ASSERT NOT coalesce((v->>'skipped')::boolean, false),
    '881/C: a zero settled amount on a priced order must not skip';
  ASSERT (v->>'merchant_commission')::numeric = 1.50,
    '881/C: the fully gifted order owes 3% of 50 (1.50), got '||coalesce(v->>'merchant_commission','<none>');

  -- ─── D. the fallback, and the only real skip ────────────────────────────
  v := public._749_post_remittance_commissions(dr, m1, oz, 100);
  ASSERT (v->>'merchant_commission')::numeric = 3.00,
    '881/D: an unpriced order falls back to the settled amount (3.00), got '||coalesce(v->>'merchant_commission','<none>');
  v := public._749_post_remittance_commissions(dr, m1, gen_random_uuid(), 0);
  ASSERT coalesce((v->>'skipped')::boolean, false),
    '881/D: nothing to charge must still return skipped';
  ASSERT NOT (v ? 'merchant_commission'),
    '881/D: a skipped call must carry no merchant_commission key';

  -- ─── E. the direct model debits on the same base ────────────────────────
  PERFORM public._direct_commission_post(odirect);
  SELECT balance INTO b FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  ASSERT b = -3.00, '881/E: the direct model must debit 3% of the 100 base (-3.00), got '||coalesce(b::text,'<none>');
  ASSERT (SELECT gross_amount FROM public.platform_commissions
           WHERE reference_type='order' AND reference_id=odirect) = 100.00,
    '881/E: the direct row must record the 100 gross it charged on, got '
    ||coalesce((SELECT gross_amount::text FROM public.platform_commissions
                 WHERE reference_type='order' AND reference_id=odirect),'<none>');
  ASSERT (SELECT net_amount FROM public.platform_commissions
           WHERE reference_type='order' AND reference_id=odirect) = 97.00,
    '881/E: the direct row must net 97.00 on that base, got '
    ||coalesce((SELECT net_amount::text FROM public.platform_commissions
                 WHERE reference_type='order' AND reference_id=odirect),'<none>');
END $$;

ROLLBACK;
