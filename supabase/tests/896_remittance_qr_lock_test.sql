-- 896: the remittance QR scan takes the obligation rows before it reads the
-- total the token is validated against, and before it spends the token.
--
-- The defect this closes is a race, and a race does not show up in one session:
-- a single-session test of this function passes before the fix and after it. The
-- proof is a two-session experiment, recorded in the PR: session A holds one
-- obligation row and settles it, session B scans the QR at the same moment.
--   before: B blocks, and when A commits, B has already spent the token against
--           the total it read unlocked. It answers ok with cash_received 100 and
--           settled_total 0. The token is burned and the cash is applied to
--           nothing.
--   after:  B blocks before it reads anything. When A commits, B reads a set with
--           nothing open, answers NO_OPEN_OBLIGATIONS, and the token is still
--           unused, so the captain can scan again.
-- What is here is the part a single session can hold: the scan still applies
-- every pound of a token it accepts, and the body keeps the lock where it
-- belongs. The second half is a structural tripwire and is marked as one.
--
-- The limit of what CI guarantees here, plainly: the two-session runs are the
-- behavioural proof and they are not in this file, because a pgTAP file is one
-- session. A later change could put the read back before the lock and CI would
-- stay green, because the assertions below read the installed body. They catch a
-- body that no longer contains the sequence; they do not catch a body that
-- contains it and still deadlocks, and they say nothing at all about a change
-- made elsewhere that takes these rows in another order. A green run is not the
-- statement that the race is impossible. Putting one two-session case into CI,
-- a second connection through dblink or a shell step running two psql sessions,
-- is a separate change and has not been made.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
  r jsonb; st text; rr numeric; tok_used timestamptz; n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010011'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, '896 QR fixture rule'),
         ('account_type', 'merchant', 3, '896 QR fixture rule');
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '896 QR Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '896 QR Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'896 QR Fixture',dr,'delivering','pending','cash',100,20,120);
  -- the real delivery path writes the goods obligation (120 - 20 delivery fee)
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  UPDATE public.orders SET cash_collected_at = now() WHERE id = o1;
  SELECT amount INTO rr FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT rr = 100, '896: the goods obligation is ' || COALESCE(rr::text,'null') || ', not the sale value less the delivery fee';

  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (dr, 100);
  ASSERT public._driver_insurance_reserve(dr, o1, 10) IS TRUE,
    '896: could not place the insurance hold the release is proved against';

  -- the merchant counts the cash and the token carries the actual amount. The
  -- row is written here rather than through merchant_create_remittance_token
  -- only because that function mints its token with pgcrypto, and the token
  -- value is not what this test is about.
  INSERT INTO public.merchant_remittance_tokens(merchant_id, token, amount, expires_at, created_by)
  VALUES (m1, 'qrf-' || replace(o1::text,'-',''), 100, now() + interval '10 minutes', mo);

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.captain_confirm_remittance_qr('qrf-' || replace(o1::text,'-',''));
  ASSERT (r->>'ok')::boolean IS TRUE, '896: the scan failed: ' || r::text;
  -- The answer a scan gives must not report cash it did not apply. That is what
  -- the race produced before the lock moved: ok, cash_received 100,
  -- settled_total 0.
  ASSERT (r->>'cash_received')::numeric = (r->>'settled_total')::numeric,
    '896: the scan reports ' || (r->>'cash_received') || ' received and ' ||
    (r->>'settled_total') || ' settled';
  ASSERT (r->>'settled_total')::numeric = 100, '896: the scan settled ' || (r->>'settled_total') || ', expected 100';

  SELECT used_at INTO tok_used FROM public.merchant_remittance_tokens
   WHERE token = 'qrf-' || replace(o1::text,'-','');
  ASSERT tok_used IS NOT NULL, '896: an accepted scan left the token unused';
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT st = 'settled', '896: the obligation is still ' || st || ' after the scan';
  SELECT status INTO st FROM public.driver_insurance_reservations WHERE order_id = o1;
  ASSERT st = 'released', '896: the scan left the insurance hold in ' || COALESCE(st,'<no row>');
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'both_confirmed', '896: the scan left the handoff in ' || COALESCE(st,'<no row>');

  -- A second scan of the same token is the idempotent no-op, not a second
  -- settlement and not a refusal.
  r := public.captain_confirm_remittance_qr('qrf-' || replace(o1::text,'-',''));
  ASSERT (r->>'already')::boolean IS TRUE, '896: a second scan was not answered already: ' || r::text;
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = o1 AND kind = 'goods' AND status = 'settled';
  ASSERT n = 1, '896: the second scan settled ' || n || ' obligations';
END $$;
ROLLBACK;

-- Single-session tripwire for 1347: lock orders first, then compute the
-- total directly from the locked obligations before validating the token.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_qr text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  v_order integer := strpos(v_qr, 'ORDER BY o.id FOR UPDATE');
  v_total integer := strpos(v_qr, 'INTO v_ob_row_ids, v_total FROM (');
  v_ob integer := strpos(v_qr, 'ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE) s');
  v_validate integer := strpos(v_qr, 'IF tok.amount > v_total');
  v_spend integer := strpos(v_qr, 'UPDATE public.merchant_remittance_tokens SET used_at');
  v_refuse integer := strpos(v_qr, 'applied to nothing; the scan is refused');
  v_loop integer := strpos(v_qr, 'END LOOP;');
BEGIN
  ASSERT 0 < v_order AND v_order < v_total AND v_total < v_ob
    AND v_ob < v_validate AND v_validate < v_spend
    AND strpos(substr(v_qr, 1, v_order - 1), 'ORDER BY due_at ASC, created_at ASC') = 0
    AND strpos(v_qr, 'FOR UPDATE LOOP') = 0,
    '896: expected order locks, total from one locked open set, then token validation and use';
  ASSERT v_refuse > 0, '896: a token that applies to nothing is no longer a refusal';
  ASSERT 0 < v_loop AND v_loop < v_refuse, '896: the leftover refusal is not after the settlement loop';
END $$;
ROLLBACK;
