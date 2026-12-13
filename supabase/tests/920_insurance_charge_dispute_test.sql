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
-- oldest first with the age of the oldest; a charge refunded through an upheld
-- dispute cannot be disputed again and the refusal names it; withdrawing and
-- refiling is allowed, takes one slot in the captain's list, and pages the owner
-- once per charge; the guard triggers themselves refuse edit, delete and
-- truncate with their own messages, not merely the grants; and no client role
-- can write the table directly. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();   -- owner
  ow2 uuid := gen_random_uuid();  -- second owner, added late on purpose
  au uuid := gen_random_uuid();   -- country admin, not owner
  rg uuid := gen_random_uuid();   -- root region the country admin is assigned to
  u1 uuid := gen_random_uuid();   -- captain 1's user
  u2 uuid := gen_random_uuid();   -- captain 2's user
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  l_charge bigint; l_credit bigint; l_charge2 bigint;
  v jsonb; v2 jsonb; n integer; v_bal numeric; v_caught boolean; v_id uuid; v_status text; v_msg text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[ow,au,u1,u2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '920 fixture',
           '+2010920'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,au,u1,u2]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=au;
  -- `au` must satisfy _is_country_admin_uid, which is an active admin PLUS a
  -- 'descendants' assignment on a root region (356:38-47). A bare
  -- users.role='admin' is not that, and a fixture that is easier than the real
  -- thing tests a thing that does not exist.
  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar)
    VALUES (rg, '920-root', NULL, 'country', '920 root');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (au, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (au, rg, 'descendants');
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
  v_id := (v->>'dispute_id')::uuid;
  v2 := public.captain_dispute_insurance_charge(l_charge, 'again');
  ASSERT (v2->>'already')::boolean AND (v2->>'dispute_id')::uuid = v_id,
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
  -- The captain's balance is read the way the app reads it. authenticated has no
  -- SELECT on driver_insurance_accounts (749 revokes it; 853 answers app reads
  -- through this definer RPC), so a table probe here tests a level the product
  -- never uses and goes red the next time a grant is tightened.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT (public.driver_insurance_overview()->>'balance')::numeric INTO v_bal;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  ASSERT v_bal = 380, 'no money may move when the refund is refused, balance '||v_bal;
  UPDATE public.platform_settings SET insurance_adjust_ceiling = NULL WHERE id = 'default';

  -- ── 9. upheld posts the refund through 855's owner correction ─────────────
  v := public.owner_resolve_insurance_charge_dispute(v_id, true, 'captain is right', 'key-920-refund-2');
  ASSERT (v->>'ok')::boolean AND (v->>'status') = 'upheld', 'the decision must be upheld, got '||v::text;
  ASSERT (v->>'refund_ledger_id') IS NOT NULL, 'an upheld dispute must name the ledger row that refunded it';
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT (public.driver_insurance_overview()->>'balance')::numeric INTO v_bal;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  ASSERT v_bal = 500, 'the refund must restore the balance, got '||v_bal;
  -- The refund's ledger row is read the way the app reads it too: the captain's
  -- own ledger comes from driver_insurance_overview(), which is the only path
  -- authenticated has to these rows (749 revokes the table itself).
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT count(*) INTO n
    FROM jsonb_array_elements(public.driver_insurance_overview()->'ledger') e
   WHERE e->>'kind' = 'adjust' AND (e->>'amount')::numeric = 120;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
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
  -- What is under test here is the guard triggers, not the grants (section 11
  -- checks those). As `authenticated` every statement below fails on privilege
  -- before the trigger runs, so the role is reset for each one and the message
  -- has to be the guard's own.
  PERFORM set_config('role','none',true);
  v_caught := false; v_msg := NULL;
  BEGIN
    UPDATE public.insurance_charge_disputes SET reason = 'rewritten' WHERE id = v_id;
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg LIKE 'a decided dispute is final (%',
    'the guard must refuse editing a decided dispute, got '||COALESCE(v_msg,'no error');
  v_caught := false; v_msg := NULL;
  BEGIN
    DELETE FROM public.insurance_charge_disputes WHERE id = v_id;
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg LIKE 'a charge dispute is never deleted%',
    'the guard must refuse deleting a dispute, got '||COALESCE(v_msg,'no error');
  v_caught := false; v_msg := NULL;
  BEGIN
    TRUNCATE public.insurance_charge_disputes;
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg = 'insurance_charge_disputes is append-only: TRUNCATE refused',
    'the guard must refuse TRUNCATE, got '||COALESCE(v_msg,'no error');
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
  v_id := (v->>'dispute_id')::uuid;
  v2 := public.captain_withdraw_insurance_charge_dispute(v_id);
  ASSERT (v2->>'status') = 'withdrawn', 'the captain must be able to withdraw, got '||v2::text;
  v2 := public.captain_withdraw_insurance_charge_dispute(v_id);
  ASSERT (v2->>'code') = 'NOT_OPEN', 'a second withdraw must be refused, got '||v2::text;
  -- Refiling after a withdraw is allowed on purpose: withdrawing is the exit the
  -- design gives him. It must not duplicate the charge in his list, and it must
  -- not page the owner again for a complaint he already saw.
  v := public.captain_dispute_insurance_charge(l_charge2, 'refiled with the photo this time');
  ASSERT (v->>'ok')::boolean, 'a withdrawn dispute must be refilable, got '||v->>'code';
  v2 := public.captain_insurance_charges(50);
  ASSERT jsonb_array_length(v2->'charges') = 2,
    'one charge takes one slot after a refile, got '||v2::text;
  SELECT count(*) INTO n FROM jsonb_array_elements(v2->'charges') e
   WHERE (e->>'ledger_id')::bigint = l_charge2;
  ASSERT n = 1, 'the refiled charge must appear once, found '||n;
  ASSERT (SELECT (e->'dispute'->>'id')::uuid FROM jsonb_array_elements(v2->'charges') e
           WHERE (e->>'ledger_id')::bigint = l_charge2) = (v->>'dispute_id')::uuid,
    'the charge must carry its latest dispute';
  PERFORM set_config('role','none',true);
  -- Counted for the fixture's owner only. The migration notifies every active
  -- owner, so an unfiltered count also sees owners the database already holds.
  SELECT count(*) INTO n FROM public.notifications
   WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text;
  ASSERT n = 1, 'one owner notification per charge, found '||n;
  -- The refile above ran as the captain, so it went through the notification
  -- guard's update path. If that path is refused the whole filing rolls back and
  -- the captain is left with the earlier complaint closed and nothing in its
  -- place - the assertion below is what proves the update landed rather than
  -- merely that the call returned.
  SELECT count(*) INTO n FROM public.notifications
   WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text
     AND (data->>'dispute_id')::uuid = (v->>'dispute_id')::uuid;
  ASSERT n >= 1,
    'the owner notification must point at the live dispute after a refile, got '||
    (SELECT string_agg(data->>'dispute_id', ',') FROM public.notifications
      WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text);
  -- leave nothing open for the next section
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v2 := public.captain_withdraw_insurance_charge_dispute((v->>'dispute_id')::uuid);
  ASSERT (v2->>'status') = 'withdrawn', 'the refiled dispute must be withdrawable, got '||v2::text;
  PERFORM set_config('role','none',true);

  -- ── 13c. a platform with two owners still files ───────────────────────────
  -- The notification was one row per charge under one idempotency key, and the
  -- owner list is a SELECT: two owners meant two rows under the same key in one
  -- statement, which Postgres refuses, so every filing failed on a platform with
  -- more than one owner. The key now carries the owner, and each active owner is
  -- told once per charge.
  INSERT INTO auth.users(id,email) VALUES (ow2, ow2::text||'@example.invalid');
  -- Same shape as the fixture users at the top: the auth.users insert already
  -- creates the public.users row, so a plain INSERT here collides on email.
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (ow2, ow2::text||'@example.invalid', 'customer', '920 second owner', '+201092000099')
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner', full_name='920 second owner', phone='+201092000099' WHERE id=ow2;
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_charge2, 'filed again, two owners on the platform now');
  ASSERT (v->>'ok')::boolean, 'filing must work with more than one owner, got '||v->>'code';
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.notifications
   WHERE idempotency_key IN ('insurance-dispute-charge-' || l_charge2::text || '-' || ow::text,
                             'insurance-dispute-charge-' || l_charge2::text || '-' || ow2::text);
  ASSERT n = 2, 'each active owner must be told once per charge, found '||n;
  -- Withdraw it again: this section proves filing works with two owners, and
  -- leaving the dispute open here would make the next section's empty-queue
  -- assertion fail on this section's own fixture.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v2 := public.captain_withdraw_insurance_charge_dispute((v->>'dispute_id')::uuid);
  ASSERT (v2->>'ok')::boolean, 'the two-owner filing must be withdrawable, got '||v2::text;
  PERFORM set_config('role','none',true);

  -- ── 14. the queue is empty once nothing is open ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_insurance_queue();
  ASSERT (v->>'charge_disputes_open')::int = 0, 'the queue must be empty, got '||v::text;
  PERFORM set_config('role','none',true);

  -- ── 15. a charge refunded once cannot be disputed again ──────────────────
  -- Resolution refunds the whole charge, so a second upheld dispute would be a
  -- second full refund behind a second owner approval. The refusal names the
  -- dispute that already paid it.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_charge, 'i want another refund');
  ASSERT (v->>'code') = 'ALREADY_REFUNDED',
    'an upheld charge must not be disputable again, got '||v::text;
  ASSERT (v->>'dispute_id')::uuid = (SELECT id FROM public.insurance_charge_disputes
                                        WHERE ledger_id = l_charge AND status = 'upheld'),
    'the refusal must name the dispute that refunded it, got '||v::text;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.insurance_charge_disputes WHERE ledger_id = l_charge;
  ASSERT n = 1, 'the refused filing must not leave a row, found '||n;

  -- ── 16. a charge cannot carry two upheld disputes ─────────────────────────
  -- The RPCs serialize filing against deciding, but the invariant is the index:
  -- a later caller that forgets the lock must still be unable to produce a
  -- second full refund for one charge.
  ASSERT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'insurance_charge_disputes_one_upheld_uidx'),
    'the one-upheld-dispute index must exist';
  PERFORM set_config('role','none',true);
  v_caught := false;
  BEGIN
    INSERT INTO public.insurance_charge_disputes
      (ledger_id, driver_id, order_id, charge_amount, ledger_kind, reason, status,
       opened_by, decided_by, decided_at, decision_note, refund_ledger_id)
    VALUES (l_charge, d1, o1, 120, 'guarantee_payout', 'second refund attempt', 'upheld',
            ow, ow, now(), 'forced',
            (SELECT refund_ledger_id FROM public.insurance_charge_disputes
              WHERE ledger_id = l_charge AND status = 'upheld'));
  EXCEPTION WHEN unique_violation THEN v_caught := true;
  END;
  ASSERT v_caught, 'the table must refuse a second upheld dispute for one charge';

  -- ── 17. resolution refuses a charge that is already refunded ──────────────
  -- Built the way the race would have left it: an open dispute on a charge whose
  -- other dispute is upheld. The owner must get a named refusal and no money may
  -- move; the dispute stays open so it can be rejected on its merits.
  INSERT INTO public.insurance_charge_disputes
    (ledger_id, driver_id, order_id, charge_amount, ledger_kind, reason, opened_by)
  VALUES (l_charge, d1, o1, 120, 'guarantee_payout', 'raced filing', u1)
  RETURNING id INTO v_id;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_resolve_insurance_charge_dispute(v_id, true, 'pay it again', 'key-920-race-1');
  ASSERT (v->>'code') = 'ALREADY_REFUNDED',
    'a charge already refunded must refuse a second refund, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT (public.driver_insurance_overview()->>'balance')::numeric INTO v_bal;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  ASSERT v_bal = 500, 'no money may move on that refusal, balance '||v_bal;
  SELECT status INTO v_status FROM public.insurance_charge_disputes WHERE id = v_id;
  ASSERT v_status = 'open', 'the refused decision must leave the dispute open, got '||v_status;

  -- ── 18. withdrawing cannot erase a decision that already paid ─────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v2 := public.captain_withdraw_insurance_charge_dispute(
          (SELECT id FROM public.insurance_charge_disputes
            WHERE ledger_id = l_charge AND status = 'upheld'));
  ASSERT (v2->>'code') = 'NOT_OPEN', 'a decided dispute must not be withdrawable, got '||v2::text;
  SELECT status INTO v_status FROM public.insurance_charge_disputes
   WHERE ledger_id = l_charge AND status = 'upheld';
  ASSERT v_status = 'upheld', 'a refused withdraw must leave the decision alone, got '||COALESCE(v_status,'none');
  PERFORM set_config('role','none',true);

  -- ── 19. an upheld dispute leaves the payment record ──────────────────────
  SELECT count(*) INTO n FROM public.insurance_charge_refunds WHERE ledger_id = l_charge;
  ASSERT n = 1, '920: an upheld dispute must leave exactly one refund record, found '||n;
  ASSERT (SELECT refund_ledger_id FROM public.insurance_charge_refunds WHERE ledger_id = l_charge) IS NOT NULL,
    '920: the refund record must name the ledger row that paid it';
  ASSERT (SELECT charge_amount FROM public.insurance_charge_refunds WHERE ledger_id = l_charge) = 120,
    '920: the refund record must carry the charge amount';

  -- ── 20. the payment record alone is enough to refuse a refile ────────────
  -- This is the state a rollback and reinstall leaves: the complaint rows gone,
  -- the payment record kept. Filing must still refuse, or the captain collects
  -- the same charge twice through 855.
  INSERT INTO public.insurance_charge_refunds
    (ledger_id, dispute_id, driver_id, charge_amount, decided_by, decided_at, refund_ledger_id)
  VALUES (l_charge2, gen_random_uuid(), d1, 30, ow, now(), 999998);
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_charge2, 'the table came back empty');
  ASSERT (v->>'code') = 'ALREADY_REFUNDED',
    '920: a refunded charge must stay refunded with no dispute rows behind it, got '||v::text;
  PERFORM set_config('role','none',true);
  DELETE FROM public.insurance_charge_refunds WHERE ledger_id = l_charge2;

  -- ── 21. the owner's notification follows the live dispute ────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_dispute_insurance_charge(l_charge2, 'first try, wrong photo');
  v_id := (v->>'dispute_id')::uuid;
  v2 := public.captain_withdraw_insurance_charge_dispute(v_id);
  ASSERT (v2->>'status') = 'withdrawn', '920: the first filing must be withdrawable, got '||v2::text;
  v := public.captain_dispute_insurance_charge(l_charge2, 'refiled with the photo');
  ASSERT (v->>'ok')::boolean, '920: the refile must be accepted, got '||v::text;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT count(*) FROM public.notifications
           WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text) = 1,
    '920: one notification per charge, not one per dispute';
  ASSERT (SELECT (data->>'dispute_id')::uuid FROM public.notifications
           WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text) = (v->>'dispute_id')::uuid,
    '920: the owner notification must point at the live dispute, not the withdrawn one';
  ASSERT (SELECT is_read FROM public.notifications
           WHERE idempotency_key = 'insurance-dispute-charge-' || l_charge2::text || '-' || ow::text) = false,
    '920: a refiled dispute must come back as unread';

  -- ── 22. the captain reads a debt in pounds, not in format characters ─────
  -- The notice template's hash characters are not numeric placeholders and it
  -- had no decimal positions, so a charge of 12.50 reached the captain as a
  -- hash and a rounded 13. This is the only string here that reaches a person
  -- who is not us, about his own money.
  DECLARE
    l_small bigint; v_disp3 jsonb; v_body text;
  BEGIN
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
      VALUES (d1,'guarantee_payout',gen_random_uuid(),-12.50,337.50,0,'920 fractional charge')
      RETURNING id INTO l_small;
    PERFORM set_config('request.jwt.claim.sub', u1::text, true);
    PERFORM set_config('role','authenticated',true);
    v_disp3 := public.captain_dispute_insurance_charge(l_small, 'the shop kept half the cash');
    ASSERT (v_disp3->>'ok')::boolean, '920: the fractional charge must be disputable, got '||v_disp3::text;
    -- Read back as the table owner, as section 21 does: row security hides the
    -- owner's notification from the captain's own role, so the read came back NULL.
    PERFORM set_config('role','none',true);
    SELECT body INTO v_body FROM public.notifications
     WHERE idempotency_key = 'insurance-dispute-charge-' || l_small::text || '-' || ow::text;
    ASSERT v_body IS NOT NULL, '920: the owner must be told about the fractional charge';
    ASSERT position('#' IN v_body) = 0, '920: the owner notice prints a format character: '||v_body;
    ASSERT position('12.50' IN v_body) > 0,
      '920: the owner notice must print 12.50, not a rounded figure: '||v_body;
    PERFORM set_config('request.jwt.claim.sub', ow::text, true);
    PERFORM set_config('role','authenticated',true);
    v := public.owner_resolve_insurance_charge_dispute(
           (v_disp3->>'dispute_id')::uuid, true, 'the captain is right', 'key-920-frac-1');
    ASSERT (v->>'ok')::boolean, '920: the fractional refund must post, got '||v::text;
    PERFORM set_config('role','none',true);
    SELECT body INTO v_body FROM public.notifications
     WHERE idempotency_key = 'insurance-dispute-decision-' || (v_disp3->>'dispute_id');
    ASSERT v_body IS NOT NULL, '920: the captain must be told about the fractional refund';
    ASSERT position('#' IN v_body) = 0, '920: the captain notice prints a format character: '||v_body;
    ASSERT position('12.50' IN v_body) > 0,
      '920: the captain notice must print 12.50, not a rounded figure: '||v_body;
    PERFORM set_config('role','none',true);
  END;

  RAISE NOTICE '920 test: all assertions passed';
END $$;

ROLLBACK;
