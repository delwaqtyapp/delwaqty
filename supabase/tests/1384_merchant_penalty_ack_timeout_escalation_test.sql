-- 1384: the acknowledgement deadline and the escalation on silence.
--
-- Proves, in order: the setting defaults to 48 and only an admin moves it
-- (a merchant is refused, an out-of-bounds value is refused by name); a
-- penalty born without a deadline is stamped one by the trigger, exactly
-- the setting in force at its birth; the reminder rung fires once inside
-- the last 12 hours and a second sweep does not re-notify; a penalty past
-- its deadline escalates with a frozen evidence snapshot, both parties
-- told, and no money moved - and a second sweep is a no-op; an
-- acknowledgement before the deadline still executes exactly once and is
-- never escalated after; an objection before the deadline still disputes
-- and a disputed penalty past its deadline is not escalated over the
-- objection; an acknowledgement after escalation is refused
-- IN_ADMIN_REVIEW with no money moved; an objection after escalation is
-- recorded once and the row stays escalated; an admin accept on an
-- escalated penalty executes exactly once (the captain's 15 lands once, a
-- repeat moves nothing) and an admin reject records the decision with no
-- money at all; an admin decision inside the deadline is refused
-- NOT_DISPUTED and a non-admin is refused FORBIDDEN; an escalated row
-- without its stamp and evidence cannot be written; the admin 'review'
-- queue carries disputed and escalated together; and both read surfaces
-- (merchant list, captain claims) carry the deadline and the escalation.
--
-- Fixtures roll back. All windows are computed from now() (R12): no pinned
-- date can age this file red.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  au uuid := gen_random_uuid();  -- admin, by the owner role
  adm2 uuid := gen_random_uuid();  -- region-scoped admin
  root_r uuid;
  leaf_r uuid := gen_random_uuid();
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();  -- reminder rung
  o2 uuid := gen_random_uuid();  -- escalation rung
  o3 uuid := gen_random_uuid();  -- ack before deadline
  o4 uuid := gen_random_uuid();  -- object before deadline
  o5 uuid := gen_random_uuid();  -- escalated, merchant ack refused, admin accepts
  o6 uuid := gen_random_uuid();  -- escalated, objection recorded, admin rejects
  o7 uuid := gen_random_uuid();  -- still inside deadline, admin refused
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  p3 uuid := gen_random_uuid();
  p4 uuid := gen_random_uuid();
  p5 uuid := gen_random_uuid();
  p6 uuid := gen_random_uuid();
  p7 uuid := gen_random_uuid();
  v jsonb; st text; n integer; dl timestamptz; ev jsonb; hrs integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu,au]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid',
           CASE WHEN x = au THEN 'owner' ELSE 'customer' END,
           '1384 fixture', '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1384 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1384 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o2, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o3, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o4, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o5, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o6, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o7, cu, m1, '1384 shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120);

  -- ── 1. the setting: default, admin-only, bounded ─────────────────────────
  SELECT penalty_ack_timeout_hours INTO hrs FROM public.platform_settings WHERE id = 'default';
  ASSERT hrs = 48, '1384: the ack timeout must default to 48 hours, reads ' || coalesce(hrs::text,'NULL');

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_set_penalty_ack_timeout(2);
  ASSERT v->>'code' = 'FORBIDDEN', '1384: a merchant must not set the ack timeout, got ' || v::text;
  PERFORM set_config('role', 'none', true);

  -- A region-scoped admin holding SETTINGS_EDIT only inside one leaf
  -- region still cannot move a platform-wide value (the 672 pair), and a
  -- direct table write cannot move it either.
  INSERT INTO auth.users(id,email) VALUES (adm2, adm2::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,full_name,phone,account_status)
    VALUES (adm2, adm2::text||'@example.invalid', 'admin', '1384 regional admin', '+201092800099', 'active')
    ON CONFLICT (id) DO NOTHING;
  -- The auth.users trigger may have created the profile first with the
  -- customer defaults; the fixture is an admin or the refusal is vacuous.
  UPDATE public.users SET role = 'admin', account_status = 'active' WHERE id = adm2;
  SELECT r.id INTO root_r FROM public.regions r WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
    VALUES (leaf_r,'ZZ1384LEAF','area','1384 leaf','zz1384leaf',root_r);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (adm2, au, true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (adm2, leaf_r, 'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (adm2,'SETTINGS_EDIT',leaf_r,au);
  PERFORM set_config('request.jwt.claim.sub', adm2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',adm2,'role','authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.is_admin(), '1384: the regional fixture is not an active admin - the refusal below would be vacuous';
  ASSERT public.has_permission('SETTINGS_EDIT'), '1384: the regional fixture lost its scoped SETTINGS_EDIT grant';
  v := public.admin_set_penalty_ack_timeout(1);
  ASSERT v->>'code' = 'FORBIDDEN' AND v->>'permission' = 'SETTINGS_EDIT',
    '1384: a region-scoped SETTINGS_EDIT grant must not set a platform-wide deadline, got ' || v::text;
  BEGIN
    UPDATE public.platform_settings SET penalty_ack_timeout_hours = 1 WHERE id = 'default';
  EXCEPTION WHEN OTHERS THEN
    ASSERT position('insufficient_privilege' in SQLERRM) = 1,
      '1384: a direct write failed with an unexpected error: ' || SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT penalty_ack_timeout_hours FROM public.platform_settings WHERE id = 'default') = 48,
    '1384: a direct table write moved the platform-wide deadline';

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_set_penalty_ack_timeout(0);
  ASSERT v->>'code' = 'INVALID_HOURS', '1384: zero hours must be refused by name, got ' || v::text;
  v := public.admin_set_penalty_ack_timeout(721);
  ASSERT v->>'code' = 'INVALID_HOURS', '1384: 721 hours must be refused by name, got ' || v::text;
  v := public.admin_set_penalty_ack_timeout(2);
  ASSERT v->>'code' = 'SET' AND (v->>'hours')::int = 2 AND (v->>'previous_hours')::int = 48,
    '1384: the admin set must land and name the previous value, got ' || v::text;
  PERFORM set_config('role', 'none', true);

  -- ── 2. the trigger stamps the deadline at birth ──────────────────────────
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, state, reason)
    VALUES (p1, m1, o1, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 reminder'),
           (p2, m1, o2, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 escalation'),
           (p3, m1, o3, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 ack'),
           (p4, m1, o4, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 object'),
           (p5, m1, o5, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 escalated accept'),
           (p6, m1, o6, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 escalated reject'),
           (p7, m1, o7, dr, 'cancel_after_captain_arrival', 20, 15, 5, 'pending_ack', '1384 inside deadline');

  SELECT ack_deadline_at INTO dl FROM public.merchant_penalties WHERE id = p1;
  ASSERT dl IS NOT NULL, '1384: a penalty born without a deadline must be stamped one';
  ASSERT abs(extract(epoch FROM (dl - (SELECT created_at FROM public.merchant_penalties WHERE id = p1))) - 7200) < 5,
    '1384: the stamped deadline must be birth + the 2-hour setting in force';

  -- ── 3. the reminder rung fires once ──────────────────────────────────────
  UPDATE public.merchant_penalties SET ack_deadline_at = now() + interval '1 hour' WHERE id = p1;
  v := public._merchant_penalty_ack_sweep();
  ASSERT (v->>'reminded')::int >= 1, '1384: the sweep must remind inside the last 12 hours, got ' || v::text;
  ASSERT EXISTS (SELECT 1 FROM public.merchant_penalties WHERE id = p1 AND ack_reminder_sent_at IS NOT NULL),
    '1384: the reminder must stamp ack_reminder_sent_at';
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = mo AND data->>'penalty_id' = p1::text AND data->>'event' = 'cancel_after_arrival_ack_reminder';
  ASSERT n = 1, '1384: exactly one reminder notification must land, count ' || n;
  v := public._merchant_penalty_ack_sweep();
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = mo AND data->>'penalty_id' = p1::text AND data->>'event' = 'cancel_after_arrival_ack_reminder';
  ASSERT n = 1, '1384: a second sweep must not re-remind, count ' || n;

  -- ── 4. escalation on silence: evidence frozen, no money ──────────────────
  UPDATE public.merchant_penalties SET ack_deadline_at = now() - interval '1 minute' WHERE id IN (p2, p5, p6);
  v := public._merchant_penalty_ack_sweep();
  ASSERT (v->>'escalated')::int >= 3, '1384: the sweep must escalate past-deadline penalties, got ' || v::text;
  SELECT state, escalation_evidence INTO st, ev FROM public.merchant_penalties WHERE id = p2;
  ASSERT st = 'escalated', '1384: a past-deadline penalty must be escalated, state ' || st;
  ASSERT ev IS NOT NULL AND ev->>'order_id' = o2::text AND (ev->>'amount')::numeric = 20
         AND ev ? 'ack_deadline_at' AND ev ? 'notifications',
    '1384: the escalation evidence must carry order, amount, deadline and the notification log, got ' || coalesce(ev::text,'NULL');
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o2),
    '1384: escalation must move no money (no earning row)';
  SELECT count(*) INTO n FROM public.notifications
   WHERE data->>'penalty_id' = p2::text AND data->>'event' = 'cancel_after_arrival_escalated';
  ASSERT n = 2, '1384: escalation must tell merchant and captain (2 notifications), count ' || n;
  v := public._merchant_penalty_ack_sweep();
  ASSERT (v->>'escalated')::int = 0, '1384: a second sweep must escalate nothing again, got ' || v::text;
  SELECT count(*) INTO n FROM public.notifications
   WHERE data->>'penalty_id' = p2::text AND data->>'event' = 'cancel_after_arrival_escalated';
  ASSERT n = 2, '1384: a second sweep must not re-notify the escalation, count ' || n;

  -- ── 5. ack before the deadline executes once, never escalates after ──────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(p3);
  ASSERT v->>'code' = 'EXECUTED', '1384: ack inside the deadline must execute, got ' || v::text;
  v := public.merchant_ack_merchant_penalty(p3);
  ASSERT v->>'code' = 'ALREADY_EXECUTED', '1384: a repeat ack must move nothing, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  UPDATE public.merchant_penalties SET ack_deadline_at = now() - interval '1 minute' WHERE id = p3;
  v := public._merchant_penalty_ack_sweep();
  SELECT state INTO st FROM public.merchant_penalties WHERE id = p3;
  ASSERT st = 'outstanding', '1384: an executed penalty must never escalate, state ' || st;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o3 AND type = 'cancellation_compensation';
  ASSERT n = 1, '1384: the captain must be credited exactly once, count ' || n;

  -- ── 6. objection before the deadline disputes; no escalation over it ─────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(p4, '1384 objection');
  ASSERT v->>'code' = 'DISPUTED', '1384: objection inside the deadline must dispute, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  UPDATE public.merchant_penalties SET ack_deadline_at = now() - interval '1 minute' WHERE id = p4;
  v := public._merchant_penalty_ack_sweep();
  SELECT state INTO st FROM public.merchant_penalties WHERE id = p4;
  ASSERT st = 'disputed', '1384: a disputed penalty must not be escalated over the objection, state ' || st;

  -- ── 7. after escalation: ack refused, objection recorded once ────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(p5);
  ASSERT v->>'code' = 'IN_ADMIN_REVIEW', '1384: ack after escalation must be refused IN_ADMIN_REVIEW, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o5),
    '1384: a refused ack after escalation must move no money';
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(p6, '1384 late objection');
  ASSERT v->>'code' = 'ESCALATED_OBJECTION_RECORDED', '1384: an objection after escalation must be recorded, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  SELECT state INTO st FROM public.merchant_penalties WHERE id = p6;
  ASSERT st = 'escalated', '1384: the objection must not move the row out of escalated, state ' || st;
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(p6, '1384 second objection');
  ASSERT v->>'code' = 'ALREADY_ESCALATED', '1384: a second post-escalation objection must not rewrite the record, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT EXISTS (SELECT 1 FROM public.merchant_penalties WHERE id = p6 AND objection_note = '1384 late objection'),
    '1384: the first post-escalation objection is the record the admin reads';

  -- ── 8. the admin decides escalated rows, once ────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p5, 'accept');
  ASSERT v->>'code' = 'FORBIDDEN', '1384: a non-admin must not decide an escalated penalty, got ' || v::text;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p7, 'accept');
  ASSERT v->>'code' = 'NOT_DISPUTED', '1384: an admin must not decide inside the deadline, got ' || v::text;
  v := public.admin_decide_merchant_penalty(p5, 'accept', '1384 evidence holds');
  ASSERT v->>'code' = 'EXECUTED', '1384: admin accept on escalated must execute, got ' || v::text;
  v := public.admin_decide_merchant_penalty(p5, 'accept');
  ASSERT v->>'code' = 'ALREADY_EXECUTED', '1384: a repeat accept must move nothing, got ' || v::text;
  v := public.admin_decide_merchant_penalty(p6, 'reject', '1384 objection holds');
  ASSERT v->>'code' = 'REJECTED', '1384: admin reject on escalated must record the decision, got ' || v::text;
  v := public.admin_decide_merchant_penalty(p6, 'reject');
  ASSERT v->>'code' = 'ALREADY_DECIDED', '1384: a second decision must be refused by name, got ' || v::text;
  PERFORM set_config('role', 'none', true);

  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o5 AND type = 'cancellation_compensation' AND amount = 15;
  ASSERT n = 1, '1384: admin accept must credit the captain 15 exactly once, count ' || n;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o6),
    '1384: admin reject must move no money';
  ASSERT EXISTS (SELECT 1 FROM public.merchant_penalties
                  WHERE id = p6 AND state = 'rejected' AND decided_by = au AND decision_note = '1384 objection holds'),
    '1384: the reject decision must be recorded with its decider and note';

  -- ── 9. an escalated row without stamp and evidence is unrepresentable ────
  BEGIN
    UPDATE public.merchant_penalties SET state = 'escalated' WHERE id = p7;
    RAISE EXCEPTION '1384: merchant_penalties accepted an escalated row with no stamp or evidence';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- ── 10. the review queue and the read surfaces ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('review') a WHERE a.id IN (p2, p4);
  ASSERT n = 2, '1384: the review queue must carry disputed and escalated together, count ' || n;
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('escalated') a WHERE a.id = p2 AND a.escalation_evidence IS NOT NULL;
  ASSERT n = 1, '1384: the escalated queue must carry the evidence snapshot, count ' || n;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.merchant_my_penalties() p WHERE p.id = p2 AND p.state = 'escalated' AND p.ack_deadline_at IS NOT NULL AND p.escalated_at IS NOT NULL;
  ASSERT n = 1, '1384: the merchant list must show the escalation and its deadline, count ' || n;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.captain_my_penalty_claims() c WHERE c.id = p2 AND c.state = 'escalated' AND c.escalated_at IS NOT NULL;
  ASSERT n = 1, '1384: the captain claims must show the escalation, count ' || n;
  PERFORM set_config('role', 'none', true);

  RAISE NOTICE '1384 test: all assertions passed';
END $$;

ROLLBACK;
