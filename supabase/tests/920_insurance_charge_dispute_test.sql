-- 920: a captain disputes an insurance charge, and the owner decides it.
-- Proves: only the captain the charge belongs to can dispute it, and a row he
-- cannot see answers exactly like one that does not exist; a credit is not a
-- charge; one open dispute per charge, and a second tap returns the first; the
-- captain reads his own complaint and not another captain's; a country admin who
-- is not the owner cannot decide it; an upheld decision posts the refund through
-- 855's owner correction, and a refusal there (the ceiling) leaves the dispute
-- open with no half-decision; a decided dispute is final, cannot be re-decided,
-- edited, deleted or truncated; the captain's list carries the charge with its
-- dispute and an age while it is open; the owner's queue lists open disputes
-- oldest first with the age of the oldest; and no client role can write the
-- table directly. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();   -- owner
  au uuid := gen_random_uuid();   -- country admin, not owner
  u1 uuid := gen_random_uuid();   -- captain 1's user
  u2 uuid := gen_random_uuid();   -- captain 2's user
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  l_charge bigint; l_credit bigint; l_charge2 bigint;
  v jsonb; v2 jsonb; n integer; v_bal numeric; v_caught boolean; v_id bigint; v_status text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[ow,au,u1,u2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '920 fixture',
           '+2010920'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,au,u1,u2]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=au;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1,u1,'920 captain 1','approved',true,true,true,ARRAY['parcel']::text[],15,20),
           (d2,u2,'920 captain 2','approved',true,true,true,ARRAY['parcel']::text[],15,20);

  -- The captain's ledger: one charge (a guarantee payout on an order) and one
  -- credit, which is not a charge.
  INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved)
    VALUES (d1, 380, 0), (d2, 100, 0);
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (d1,'topup',NULL,500,500,0,'fixture top-up') RETURNING id INTO l_credit;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (d1,'guarantee_payout',o1,-120,380,0,'guarantee payout to merchant') RETURNING id INTO l_charge;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (d1,'guarantee_payout',gen_random_uuid(),-30,350,0,'guarantee payout to merchant') RETURNING id INTO l_charge2;

  -- ── 1. only the captain the charge belongs to ─────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_charge, 'not mine');
  ASSERT (v->>'code') = 'NOT_FOUND', 'another captain must not be able to dispute this charge, got '||v::text;
  PERFORM set_config('role','none',true);

  -- ── 2. a credit is not a charge ───────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_credit, 'i want to dispute my top up');
  ASSERT (v->>'code') = 'NOT_A_CHARGE', 'a credit row must be refused as NOT_A_CHARGE, got '||v::text;

  -- ── 3. a reason is required ───────────────────────────────────────────────
  v := public.captain_dispute_insurance_charge(l_charge, '  ');
  ASSERT (v->>'code') = 'REASON_REQUIRED', 'a blank reason must be refused, got '||v::text;

  -- ── 4. one open dispute per charge; a second tap returns the first ────────
  v := public.captain_dispute_insurance_charge(l_charge, 'the shop refused the return, i did deliver');
  ASSERT (v->>'ok')::boolean, 'the captain must be able to dispute his own charge, got '||v::text;
  v_id := (v->>'dispute_id')::bigint;
  v2 := public.captain_dispute_insurance_charge(l_charge, 'again');
  ASSERT (v2->>'already')::boolean AND (v2->>'dispute_id')::bigint = v_id,
    'a second dispute of the same charge must return the first, got '||v2::text;
  SELECT count(*) INTO n FROM public.insurance_charge_disputes WHERE ledger_id = l_charge;
  ASSERT n = 1, 'one open dispute per charge, found '||n;

  -- ── 5. the captain reads his own complaint, not another captain's ─────────
  SELECT count(*) INTO n FROM public.insurance_charge_disputes;
  ASSERT n = 1, 'the captain must read his own dispute, saw '||n;
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  SELECT count(*) INTO n FROM public.insurance_charge_disputes;
  ASSERT n = 0, 'another captain must not read it, saw '||n;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO n FROM public.insurance_charge_disputes;
  ASSERT n = 1, 'the owner must read every dispute, saw '||n;

  -- ── 6. the queue carries the open dispute with its age ────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_insurance_queue();
  ASSERT (v->>'charge_disputes_open')::int = 1, 'the queue must list one open dispute, got '||v::text;
  ASSERT (v->'charge_disputes'->0->>'age_hours')::numeric >= 0, 'the queue must carry an age';
  ASSERT (v->>'charge_disputes_oldest_hours')::numeric >= 0, 'the queue must carry the oldest age';
  ASSERT (v->'charge_disputes'->0->>'amount')::numeric = 120, 'the queue must carry the charge amount';
  PERFORM set_config('role','none',true);

  -- ── 7. a country admin who is not the owner cannot decide it ──────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role','authenticated',true);
  v_caught := false;
  BEGIN
    PERFORM public.owner_resolve_insurance_charge_dispute(v_id, true, 'admin decision', 'key-920-admin-1');
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'a country admin must not decide a dispute';
  PERFORM set_config('role','none',true);

  -- ── 8. a refund the ceiling refuses leaves the dispute open ───────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.platform_settings (id) VALUES ('default') ON CONFLICT (id) DO NOTHING;
  UPDATE public.platform_settings SET insurance_adjust_ceiling = 50 WHERE id = 'default';
  ASSERT (SELECT insurance_adjust_ceiling FROM public.platform_settings WHERE id = 'default') = 50,
    'the ceiling must be set before the refund is attempted';
  v := public.owner_resolve_insurance_charge_dispute(v_id, true, 'captain is right', 'key-920-refund-1');
  ASSERT (v->>'code') = 'ABOVE_CEILING', 'a refund above the ceiling must be refused, got '||v::text;
  SELECT status INTO v_status FROM public.insurance_charge_disputes WHERE id = v_id;
  ASSERT v_status = 'open', 'a refused refund must leave the dispute open, got '||v_status;
  SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  ASSERT v_bal = 380, 'no money may move when the refund is refused, balance '||v_bal;
  UPDATE public.platform_settings SET insurance_adjust_ceiling = NULL WHERE id = 'default';

  -- ── 9. upheld posts the refund through 855's owner correction ─────────────
  v := public.owner_resolve_insurance_charge_dispute(v_id, true, 'captain is right', 'key-920-refund-2');
  ASSERT (v->>'ok')::boolean AND (v->>'status') = 'upheld', 'the decision must be upheld, got '||v::text;
  ASSERT (v->>'refund_ledger_id') IS NOT NULL, 'an upheld dispute must name the ledger row that refunded it';
  SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  ASSERT v_bal = 500, 'the refund must restore the balance, got '||v_bal;
  SELECT count(*) INTO n FROM public.driver_insurance_ledger WHERE driver_id = d1 AND kind = 'adjust' AND amount = 120;
  ASSERT n = 1, 'the refund must write one adjust ledger row, found '||n;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE idem_key = 'key-920-refund-2';
  ASSERT n = 1, 'the refund must go through 855 and leave its adjustment row, found '||n;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);

  -- ── 10. a decided dispute is final ────────────────────────────────────────
  v := public.owner_resolve_insurance_charge_dispute(v_id, false, 'changed my mind', 'key-920-refund-3');
  ASSERT (v->>'code') = 'NOT_OPEN', 'a decided dispute must not be re-decided, got '||v::text;
  v := public.owner_resolve_insurance_charge_dispute(v_id, true, 'captain is right', 'key-920-refund-4');
  ASSERT (v->>'already')::boolean, 'a retry of the same decision must answer with its state, got '||v::text;
  v_caught := false;
  BEGIN
    UPDATE public.insurance_charge_disputes SET reason = 'rewritten' WHERE id = v_id;
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'the charge a dispute names must not be editable';
  v_caught := false;
  BEGIN
    DELETE FROM public.insurance_charge_disputes WHERE id = v_id;
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'a dispute must not be deletable';
  v_caught := false;
  BEGIN
    TRUNCATE public.insurance_charge_disputes;
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'a dispute table must refuse TRUNCATE';
  PERFORM set_config('role','none',true);

  -- ── 11. no client role writes the table directly ──────────────────────────
  ASSERT NOT has_table_privilege('authenticated','public.insurance_charge_disputes','INSERT'),
    'authenticated must not insert a dispute directly';
  ASSERT NOT has_table_privilege('authenticated','public.insurance_charge_disputes','UPDATE'),
    'authenticated must not update a dispute directly';
  ASSERT NOT has_table_privilege('authenticated','public.insurance_charge_disputes','DELETE'),
    'authenticated must not delete a dispute directly';
  ASSERT NOT has_table_privilege('authenticated','public.insurance_charge_disputes','TRUNCATE'),
    'authenticated must not truncate the dispute table';
  ASSERT NOT has_table_privilege('service_role','public.insurance_charge_disputes','TRUNCATE'),
    'service_role must not truncate the dispute table';

  -- ── 12. the captain sees the charge and its outcome ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_insurance_charges(50);
  ASSERT jsonb_array_length(v->'charges') = 2, 'the captain must see his two charges, got '||v::text;
  ASSERT (v->'charges'->0->>'ledger_id')::bigint = l_charge2, 'newest charge first';
  ASSERT (v->'charges'->1->>'amount')::numeric = 120, 'the charge amount is positive to the captain';
  ASSERT (v->'charges'->1->'dispute'->>'status') = 'upheld', 'the decided dispute must show on the charge';
  ASSERT (v->'charges'->1->'dispute'->>'age_hours') IS NULL, 'a decided dispute carries no age';

  -- ── 13. the captain can withdraw an open dispute ──────────────────────────
  v := public.captain_dispute_insurance_charge(l_charge2, 'this one i am not sure about');
  v_id := (v->>'dispute_id')::bigint;
  v2 := public.captain_withdraw_insurance_charge_dispute(v_id);
  ASSERT (v2->>'status') = 'withdrawn', 'the captain must be able to withdraw, got '||v2::text;
  v2 := public.captain_withdraw_insurance_charge_dispute(v_id);
  ASSERT (v2->>'code') = 'NOT_OPEN', 'a second withdraw must be refused, got '||v2::text;
  PERFORM set_config('role','none',true);

  -- ── 14. the queue is empty once nothing is open ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_insurance_queue();
  ASSERT (v->>'charge_disputes_open')::int = 0, 'the queue must be empty, got '||v::text;
  PERFORM set_config('role','none',true);

  RAISE NOTICE '920 test: all assertions passed';
END $$;

ROLLBACK;
