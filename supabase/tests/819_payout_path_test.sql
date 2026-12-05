-- 819: the payout run pays by id, in one currency, approved, recorded, and it tells the captain.
-- Run after 819 (which requires 818). Fixtures roll back.
-- Verifies:
--   A. settle by id: the payout amount equals the sum of exactly the rows it settled, one row each;
--   B. born approved, and nothing is settled in regional_collections by a driver payout;
--   C. a group in another currency is left unpaid and reported to the owners;
--   D. the trusted system path works with no auth.uid(), and the sentinel it uses holds no
--      permission, cannot authenticate, and cannot be deleted;
--   E. mark_settlement_paid records the transfer (paid_at, paid_by, reference), notifies the
--      captain, audits, and refuses a second call, a missing reference, and a non-owner.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  du1 uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  du3 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  d3 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  c2 uuid := gen_random_uuid();
  c3 uuid := gen_random_uuid();
  c4 uuid := gen_random_uuid();
  sid uuid; sid3 uuid; other uuid; oth uuid := gen_random_uuid();
  v jsonb; st text; n integer; amt numeric; sum_rows numeric;
  v_blocked_delete boolean := false;
  code text;
  codes text[] := ARRAY['ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND','MEMBER_VIEW','MEMBER_VIEW_LOCATION',
    'MEMBER_VIEW_CHAT_HISTORY','MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE',
    'MEMBER_VIEW_DOCUMENTS','MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'MEMBER_BAN','MEMBER_DELETE','EMERGENCY_VIEW','EMERGENCY_AUDIO','OFFER_CREATE','OFFER_REVIEW',
    'OFFER_APPROVE','OFFER_PUBLISH','PLATFORM_REVENUE','FINANCIAL_VIEW',
    'FINANCIAL_SETTLEMENT_APPROVE','FINANCIAL_TOPUP_APPROVE','FINANCIAL_WALLET_MANAGE',
    'FINANCIAL_COLLECT','ORDER_VIEW','ORDER_MANAGE','ORDER_DISPATCH','ORDER_CANCEL','MERCHANT_VIEW',
    'MERCHANT_APPROVE','MERCHANT_SUSPEND','MERCHANT_EDIT','DRIVER_VIEW','DRIVER_APPROVE',
    'DRIVER_VERIFY','DRIVER_SUSPEND','ESCALATION_VIEW','ESCALATION_RESOLVE','SETTINGS_VIEW',
    'SETTINGS_EDIT','AUDIT_LOG_VIEW','ANALYTICS_VIEW'];
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[o,du1,du2,du3]) x;
  INSERT INTO public.users(id,email,role,full_name)
    SELECT o, o::text||'@example.invalid', 'owner', '819 owner'
    UNION ALL SELECT du1, du1::text||'@example.invalid', 'driver', '819 captain one'
    UNION ALL SELECT du2, du2::text||'@example.invalid', 'driver', '819 captain two'
    UNION ALL SELECT du3, du3::text||'@example.invalid', 'driver', '819 captain three';
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active)
    VALUES (d1, du1, '819 captain one', 'approved', true, true),
           (d2, du2, '819 captain two', 'approved', true, true),
           (d3, du3, '819 captain three', 'approved', true, true);

  -- captain one: two EGP rows, no order attached (so 817's cash exclusion does not apply)
  INSERT INTO public.platform_commissions
    (id, member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  VALUES
    (c1, du1, 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'computed', now() - interval '2 hours'),
    (c2, du1, 'order_driver', gen_random_uuid(), 50, 7, 3.5, 46.5, 'EGP', 'computed', now() - interval '2 hours');
  -- captain two: one row in a currency the platform does not use
  INSERT INTO public.platform_commissions
    (id, member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  VALUES
    (c3, du2, 'order_driver', gen_random_uuid(), 60, 7, 4.2, 60, 'SAR', 'computed', now() - interval '2 hours');

  -- ─── A + B + C. the owner's run ─────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.finalize_driver_earnings(now());
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '819: the payout run failed: '||v::text;
  ASSERT (v->>'drivers')::int = 1, '819: paid '||(v->>'drivers')||' captains, expected 1';
  ASSERT (v->>'commissions')::int = 2, '819: settled '||(v->>'commissions')||' rows, expected 2';

  SELECT id, status, amount, admin_id INTO sid, st, amt, other
    FROM public.platform_settlements WHERE member_id = du1 AND payout_type = 'driver';
  ASSERT sid IS NOT NULL, '819: no payout was created for captain one';
  ASSERT st = 'approved', '819: the payout is '||st||', expected approved (born approved)';
  ASSERT amt = 139.50, '819: the payout is '||amt||', expected 139.50';
  ASSERT other = o, '819: the payout admin_id is '||other||', expected the owner';
  ASSERT (SELECT reviewed_by FROM public.platform_settlements WHERE id = sid) IS NULL,
    '819: a system-created payout must not claim a human reviewer';

  -- A. the settled set is exactly the summed set
  SELECT coalesce(sum(net_amount), 0) INTO sum_rows FROM public.platform_commissions
   WHERE settlement_id = sid AND status = 'settled';
  ASSERT sum_rows = amt, '819: settled rows sum to '||sum_rows||' but the payout says '||amt;
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE id IN (c1, c2) AND status = 'settled' AND settlement_id = sid AND fulfilled_at IS NOT NULL;
  ASSERT n = 2, '819: '||n||' of 2 commission rows were settled to the payout';

  -- B. a driver payout settles no regional collection
  SELECT count(*) INTO n FROM public.regional_collections WHERE settlement_id = sid;
  ASSERT n = 0, '819: the driver payout settled '||n||' regional collection row(s)';

  -- the captain was told, once
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = du1 AND type = 'settlement_approved' AND data->>'settlement_id' = sid::text;
  ASSERT n = 1, '819: expected one payout notification for the captain, got '||n;

  -- C. the other currency was left unpaid and reported
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE id = c3 AND status = 'computed' AND settlement_id IS NULL;
  ASSERT n = 1, '819: the SAR commission row was paid or marked';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_settlements WHERE member_id = du2),
    '819: a payout was created for a currency the platform does not use';
  ASSERT jsonb_array_length(v->'blocked') = 1,
    '819: the run did not report the blocked currency';
  ASSERT v->'blocked'->0->>'currency' = 'SAR', '819: the blocked group is not named as SAR';
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = o AND type = 'payout_currency_blocked';
  ASSERT n >= 1, '819: the owners were not told about the blocked currency';

  -- ─── D. the trusted system path ─────────────────────────────────────────
  INSERT INTO public.platform_commissions
    (id, member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  VALUES (c4, du3, 'order_driver', gen_random_uuid(), 20, 7, 1.4, 20, 'EGP', 'computed', now() - interval '1 hour');

  PERFORM set_config('request.jwt.claim.sub', NULL, true);
  PERFORM set_config('role','authenticated', true);
  v := public.finalize_driver_earnings(now());
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '819: the system path failed: '||v::text;
  SELECT id, admin_id INTO sid3, other FROM public.platform_settlements
   WHERE member_id = du3 AND payout_type = 'driver';
  ASSERT sid3 IS NOT NULL, '819: the system path created no payout';
  ASSERT other = public._payout_system_uid(),
    '819: the system payout admin_id is '||other||', expected the sentinel';

  -- the sentinel holds no permission, cannot authenticate, and cannot be deleted
  ASSERT NOT EXISTS (SELECT 1 FROM auth.users WHERE id = public._payout_system_uid()),
    '819: the sentinel has an auth row and could log in';
  ASSERT NOT public._is_owner_uid(public._payout_system_uid()), '819: the sentinel is an owner';
  PERFORM set_config('request.jwt.claim.sub', public._payout_system_uid()::text, true);
  PERFORM set_config('role','authenticated', true);
  ASSERT NOT public.is_admin(), '819: the sentinel is an admin';
  FOREACH code IN ARRAY codes LOOP
    ASSERT NOT public.has_permission(code, NULL), '819: the sentinel holds '||code;
  END LOOP;
  PERFORM set_config('role','none', true);
  SELECT count(*) INTO n FROM public.admin_permission_grants
   WHERE admin_id = public._payout_system_uid();
  ASSERT n = 0, '819: the sentinel has '||n||' permission grant(s)';
  BEGIN
    DELETE FROM public.users WHERE id = public._payout_system_uid();
  EXCEPTION WHEN OTHERS THEN v_blocked_delete := true;
  END;
  ASSERT v_blocked_delete, '819: the sentinel row was deletable, which would cascade-delete payouts';

  -- ─── E. recording the transfer ──────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.mark_settlement_paid(sid, 'TRX-819-001');
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '819: mark_settlement_paid failed: '||v::text;
  SELECT status INTO st FROM public.platform_settlements WHERE id = sid;
  ASSERT st = 'paid', '819: the settlement is '||st||', expected paid';
  ASSERT (SELECT transfer_reference FROM public.platform_settlements WHERE id = sid) = 'TRX-819-001',
    '819: the transfer reference was not recorded';
  ASSERT (SELECT paid_by FROM public.platform_settlements WHERE id = sid) = o,
    '819: paid_by was not recorded';
  ASSERT (SELECT paid_at FROM public.platform_settlements WHERE id = sid) IS NOT NULL,
    '819: paid_at was not recorded';
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = du1 AND type = 'settlement_paid' AND data->>'transfer_reference' = 'TRX-819-001';
  ASSERT n = 1, '819: the captain was not told the payout was sent ('||n||')';
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'SETTLEMENT_PAID' AND resource_id = sid::text;
  ASSERT n = 1, '819: the transfer was not audited ('||n||')';

  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.mark_settlement_paid(sid, 'TRX-819-002');
  PERFORM set_config('role','none', true);
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'ALREADY_PROCESSED',
    '819: a second mark-paid must be refused, got '||v::text;

  -- an approved payout cannot be marked paid without a transfer reference
  INSERT INTO public.platform_settlements (id, admin_id, member_id, payout_type, amount, currency, status)
    VALUES (oth, o, du3, 'driver', 25, 'EGP', 'approved');
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.mark_settlement_paid(oth, '   ');
  PERFORM set_config('role','none', true);
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'INVALID_REFERENCE',
    '819: a blank transfer reference must be refused, got '||v::text;

  -- a non-owner cannot record a transfer
  PERFORM set_config('request.jwt.claim.sub', du1::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.mark_settlement_paid(oth, 'TRX-819-003');
  PERFORM set_config('role','none', true);
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'FORBIDDEN',
    '819: a non-owner must not record a transfer, got '||v::text;
  ASSERT (SELECT status FROM public.platform_settlements WHERE id = oth) = 'approved',
    '819: the refused call changed the settlement';
  -- F. No admin surface presents the system sentinel as a person. Every count below is pinned to
  --    the exact number - all rows except the sentinel - so a surface that excluded it by two, or
  --    that never excluded it, fails here as loudly as one that excluded nothing.
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);

  v := public.admin_list_users(NULL, NULL, 100, 0);
  ASSERT (v->>'ok')::boolean, '819 F: admin_list_users must answer the owner, got '||v::text;
  SELECT count(*) INTO n FROM public.users;
  ASSERT (v->>'total')::int = n - 1,
    '819 F: admin_list_users total must be every user except the sentinel, got '||(v->>'total')||' of '||n;
  SELECT count(*) INTO n FROM jsonb_array_elements(v->'users') x
   WHERE (x->>'id')::uuid = public._payout_system_uid();
  ASSERT n = 0, '819 F: admin_list_users must not list the sentinel ('||n||')';

  v := public.platform_kpi_summary(NULL, NULL, NULL);
  ASSERT v IS NOT NULL, '819 F: platform_kpi_summary must answer the owner';
  SELECT count(*) INTO n FROM public.users;
  ASSERT (v->>'total_users')::int = n - 1,
    '819 F: platform_kpi_summary total_users must be every user except the sentinel, got '||COALESCE(v->>'total_users','null')||' of '||n;
  SELECT count(*) INTO n FROM public.users WHERE user_type = 'customer';
  ASSERT (v->>'customers')::int = n - 1,
    '819 F: platform_kpi_summary customers must be every customer except the sentinel, got '||COALESCE(v->>'customers','null')||' of '||n;

  -- the one that would have failed silently: an unfiltered broadcast must not reach the sentinel
  PERFORM public.admin_broadcast_notification('819 probe', '819 probe body', 'info', NULL, NULL, NULL);
  PERFORM set_config('role','none', true);
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = public._payout_system_uid();
  ASSERT n = 0, '819 F: an unfiltered broadcast must not notify the sentinel ('||n||')';

END $$;
ROLLBACK;
