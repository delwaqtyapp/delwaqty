-- 818: rejecting a payout restores the commissions it cancelled.
-- Run after 818. Fixtures roll back.
-- Verifies:
--   A. the owner's normal flow (finalize -> pending payout -> reject) puts the commissions back to
--      'computed' with settlement_id and fulfilled_at cleared, so the next run pays them again —
--      the debt record survives a rejection;
--   B. the captain is notified once, with the amount and the reason, and the rejection is audited;
--   C. a handover settlement stays pending-only: an approved one is refused, unchanged;
--   D. an approved DRIVER payout can still be cancelled (819 creates them approved);
--   E. a non-owner cannot reject.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  c2 uuid := gen_random_uuid();
  sid uuid; sid2 uuid; hsid uuid := gen_random_uuid(); psid uuid := gen_random_uuid();
  v jsonb; st text; n integer; amt numeric;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,du]) x;
  INSERT INTO public.users(id,email,role,full_name)
    SELECT ow, ow::text||'@example.invalid', 'owner', '818 owner'
    UNION ALL
    SELECT du, du::text||'@example.invalid', 'customer', '818 captain';
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active)
    VALUES (d, du, '818 captain', 'approved', true, true);

  -- two unpaid commission rows for this captain
  INSERT INTO public.platform_commissions
    (id, member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  VALUES
    (c1, du, 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'computed', now() - interval '2 hours'),
    (c2, du, 'order_driver', gen_random_uuid(), 50, 7, 3.5, 46.5, 'EGP', 'computed', now() - interval '2 hours');

  -- ─── the owner runs the payout ───────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.finalize_driver_earnings(now());
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '818: finalize failed: '||v::text;
  SELECT id INTO sid FROM public.platform_settlements WHERE member_id = du AND payout_type = 'driver';
  ASSERT sid IS NOT NULL, '818: finalize created no driver payout';
  SELECT status, amount INTO st, amt FROM public.platform_settlements WHERE id = sid;
  ASSERT st = 'pending', '818: payout is '||st||', expected pending';
  ASSERT amt = 139.50, '818: payout amount is '||coalesce(amt::text,'null')||', expected 139.50';
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE member_id = du AND status = 'settled' AND settlement_id = sid;
  ASSERT n = 2, '818: expected 2 settled commissions, got '||n;

  -- ─── A. the owner rejects it (wrong bank details) ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.reject_settlement_request(sid, 'wrong bank details');
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '818: reject failed: '||v::text;
  ASSERT (v->>'restored_commissions')::int = 2,
    '818: restored_commissions is '||coalesce(v->>'restored_commissions','null')||', expected 2';

  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE id IN (c1,c2) AND status = 'computed' AND settlement_id IS NULL AND fulfilled_at IS NULL;
  ASSERT n = 2, '818: commissions were not restored ('||n||' of 2 back in the queue)';

  SELECT status INTO st FROM public.platform_settlements WHERE id = sid;
  ASSERT st = 'rejected', '818: payout status is '||st;

  -- ─── B. the captain hears about it once, and it is audited ──────────────
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = du AND type = 'settlement_rejected'
     AND data->>'settlement_id' = sid::text
     AND data->>'restored_commissions' = '2';
  ASSERT n = 1, '818: expected one captain notification, got '||n;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'SETTLEMENT_REJECTED' AND resource_id = sid::text;
  ASSERT n = 1, '818: expected one audit row, got '||n;

  -- ─── the debt is back in the queue: the next run pays it ────────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.finalize_driver_earnings(now());
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '818: second finalize failed: '||v::text;
  SELECT id INTO sid2 FROM public.platform_settlements
   WHERE member_id = du AND payout_type = 'driver' AND status = 'pending';
  ASSERT sid2 IS NOT NULL AND sid2 <> sid,
    '818: the restored debt was not picked up by the next payout run';
  SELECT count(*) INTO n FROM public.platform_commissions WHERE settlement_id = sid2;
  ASSERT n = 2, '818: the second payout settled '||n||' commissions, expected 2';

  -- ─── C. an approved handover stays pending-only ─────────────────────────
  INSERT INTO public.platform_settlements
    (id, admin_id, member_id, payout_type, amount, currency, payment_method, status)
  VALUES (hsid, ow, du, 'handover', 200, 'EGP', 'bank_transfer', 'approved');
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.reject_settlement_request(hsid, 'no');
  PERFORM set_config('role','none', true);
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'ALREADY_PROCESSED',
    '818: an approved handover must stay pending-only, got '||v::text;
  SELECT status INTO st FROM public.platform_settlements WHERE id = hsid;
  ASSERT st = 'approved', '818: handover status changed to '||st;

  -- ─── D. an approved DRIVER payout can still be cancelled ────────────────
  UPDATE public.platform_settlements SET status = 'approved' WHERE id = sid2;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.reject_settlement_request(sid2, 'account closed');
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '818: an approved driver payout must be cancellable: '||v::text;
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE id IN (c1,c2) AND status = 'computed' AND settlement_id IS NULL;
  ASSERT n = 2, '818: cancelling an approved driver payout did not restore the commissions ('||n||' of 2)';

  -- ─── E. a non-owner cannot reject ───────────────────────────────────────
  INSERT INTO public.platform_settlements
    (id, admin_id, member_id, payout_type, amount, currency, status)
  VALUES (psid, ow, du, 'driver', 10, 'EGP', 'pending');
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.reject_settlement_request(psid, 'x');
  PERFORM set_config('role','none', true);
  ASSERT NOT (v->>'ok')::boolean AND v->>'code' = 'FORBIDDEN',
    '818: a non-owner reject must be FORBIDDEN, got '||v::text;
  SELECT status INTO st FROM public.platform_settlements WHERE id = psid;
  ASSERT st = 'pending', '818: a refused reject changed the row to '||st;
END $$;
ROLLBACK;
