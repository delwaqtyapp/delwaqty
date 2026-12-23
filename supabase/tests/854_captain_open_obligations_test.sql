-- 854: the two read RPCs behind the shop's wallet page and the captain's card.
-- Run after 854. Fixtures roll back.
-- Verifies:
--   A. structure: both functions exist, both derive state, and each returns its
--      own name column and only that one (the frozen 14-column shape);
--   B. the shop's list: open only, the four working states plus disputed and
--      confirmed, a ride obligation with no order, and minutes_until_due
--      negative when late;
--   C. authorization: another shop's id and an id that does not exist fail with
--      the IDENTICAL error, and an unauthenticated caller gets the same one;
--   D. the captain's list: only his own rows, the shop's name in the name
--      column, and the platform commission included.
BEGIN;
DO $t854$
DECLARE
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  mu2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  dx uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  ob_hand uuid := gen_random_uuid();
  ob_late uuid := gen_random_uuid();
  ob_done uuid := gen_random_uuid();
  ob_ride uuid := gen_random_uuid();
  ob_plat uuid := gen_random_uuid();
  ob_conf uuid := gen_random_uuid();
  ob_disp uuid := gen_random_uuid();
  v_state text;
  v_name text;
  v_ref text;
  v_min int;
  v_n int;
  v_e1 text;
  v_e2 text;
  v_uid uuid;
  v_ext timestamptz;
BEGIN
  -- ── A. structure ─────────────────────────────────────────────────────────
  ASSERT position('_open_obligation_state' in pg_get_functiondef('public.merchant_list_open_obligations(uuid)'::regprocedure)) > 0,
    '854 A: merchant_list_open_obligations does not derive state';
  ASSERT position('_open_obligation_state' in pg_get_functiondef('public.captain_open_obligations()'::regprocedure)) > 0,
    '854 A: captain_open_obligations does not derive state';
  ASSERT position('merchant_name' in pg_get_functiondef('public.merchant_list_open_obligations(uuid)'::regprocedure)) = 0,
    '854 A: the shop RPC must not carry merchant_name';
  ASSERT position('captain_name' in pg_get_functiondef('public.captain_open_obligations()'::regprocedure)) = 0,
    '854 A: the captain RPC must not carry captain_name';

  -- ── fixtures ─────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[cu,mu,mu2,du,dx]) x;
  -- on_auth_user_created -> handle_new_user() already wrote these rows with the
  -- same id and email, so this insert is the role/name pass, not the creation.
  INSERT INTO public.users(id,email,full_name,role)
    SELECT x, x::text||'@example.invalid','854 fixture','customer' FROM unnest(ARRAY[cu,mu,mu2,du,dx]) x
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='merchant' WHERE id IN (mu,mu2);
  UPDATE public.users SET role='driver' WHERE id = du;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
    VALUES (m1,mu,'854 shop','active',true,30.0,31.0,15),
           (m2,mu2,'854 other shop','active',true,30.0,31.0,15);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_active,is_verified,accepts_deliveries)
    VALUES (d1,du,'854 captain','online',true,true,true);

  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount)
    VALUES (o1,cu,m1,d1,'delivered','pending','cash',100,15,115),
           (o2,cu,m2,d1,'delivered','pending','cash',100,15,115);

  -- one obligation per state the client renders. The settled row carries settled_via and
  -- settled_amount because 1289's closure constraint requires a settled obligation to record
  -- what settled it; a full settlement needs no shortfall resolution.
  INSERT INTO public.driver_obligations(id,driver_id,order_id,merchant_id,kind,amount,owed_to,status,due_at,settled_via,settled_amount)
    VALUES (ob_hand,d1,o1,m1,'goods',100,'merchant','open',now()+interval '2 hours',NULL,NULL),
           (ob_late,d1,NULL,m1,'goods',150,'merchant','open',now()-interval '1 hour',NULL,NULL),
           (ob_done,d1,NULL,m1,'goods',200,'merchant','settled',now()+interval '1 hour','admin_code',200),
           (ob_ride,d1,NULL,m1,'goods',80,'merchant','open',now()+interval '30 minutes',NULL,NULL),
           (ob_plat,d1,NULL,m1,'commission',40,'platform','open',now()+interval '3 hours',NULL,NULL),
           (ob_conf,d1,NULL,m1,'goods',60,'merchant','open',now()+interval '1 hour',NULL,NULL),
           (ob_disp,d1,NULL,m1,'goods',70,'merchant','open',now()+interval '1 hour',NULL,NULL);
  UPDATE public.driver_obligations SET dispute_reason='854 fixture dispute' WHERE id = ob_disp;

  -- the captain says he handed the cash over; the shop has not confirmed.
  -- The row itself is written by the producer 894 adds, which turns the goods
  -- obligation above into the handoff the two sides confirm; writing it here as
  -- well would be a second row for the same order. The fixture sets the state.
  UPDATE public.direct_handoffs
     SET state='driver_confirmed', driver_confirmed_at=now()
   WHERE order_id = o1;
  -- both sides confirmed on another order
  INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state,driver_confirmed_at,merchant_confirmed_at)
    VALUES (o2,m2,d1,60,'both_confirmed',now(),now());
  -- the confirmed obligation belongs to o2, so move it there
  UPDATE public.driver_obligations SET merchant_id=m1, order_id=o2 WHERE id = ob_conf;
  UPDATE public.direct_handoffs SET merchant_id=m1 WHERE order_id = o2;

  -- an unanswered extension request
  INSERT INTO public.driver_remittance_extensions(driver_id,obligation_id,requested_at)
    VALUES (d1,ob_late,now()-interval '10 minutes');

  -- ── B. the shop's list ───────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);

  SELECT count(*) INTO v_n FROM public.merchant_list_open_obligations(m1);
  ASSERT v_n = 6, '854 B: the shop must see its 6 open obligations (settled excluded), got '||v_n;

  SELECT state INTO v_state FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_hand;
  ASSERT v_state = 'awaiting_merchant', '854 B: a captain-confirmed handover must be awaiting_merchant, got '||COALESCE(v_state,'null');

  SELECT state INTO v_state FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_late;
  ASSERT v_state = 'overdue_captain', '854 B: a past-due obligation with nothing confirmed must be overdue_captain, got '||COALESCE(v_state,'null');

  SELECT state INTO v_state FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_conf;
  ASSERT v_state = 'confirmed', '854 B: both sides confirmed must be confirmed, got '||COALESCE(v_state,'null');

  SELECT state INTO v_state FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_disp;
  ASSERT v_state = 'disputed', '854 B: a dispute_reason must read as disputed, got '||COALESCE(v_state,'null');

  SELECT state, order_id, order_ref INTO v_state, v_uid, v_ref
    FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_ride;
  ASSERT v_uid IS NULL AND v_ref IS NULL,
    '854 B: a ride obligation must carry no order_id and no order_ref, got '||COALESCE(v_uid::text,'null')||' / '||COALESCE(v_ref,'null');
  ASSERT v_state = 'awaiting_handover', '854 B: a ride obligation not yet due must be awaiting_handover, got '||COALESCE(v_state,'null');

  SELECT minutes_until_due INTO v_min FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_late;
  ASSERT v_min < 0, '854 B: minutes_until_due must be negative when late, got '||v_min::text;

  SELECT order_ref INTO v_ref FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_hand;
  ASSERT v_ref = upper(left(o1::text, 8)), '854 B: order_ref must be the order id prefix, got '||COALESCE(v_ref,'null');

  SELECT extension_requested_at INTO v_ext FROM public.merchant_list_open_obligations(m1) WHERE obligation_id = ob_late;
  ASSERT v_ext IS NOT NULL, '854 B: an unanswered extension request must be visible to the shop';

  -- ── C. authorization, and the silence that matters ───────────────────────
  BEGIN
    PERFORM public.merchant_list_open_obligations(m2);
    RAISE EXCEPTION '854 C: another shop''s id must not be readable';
  EXCEPTION WHEN OTHERS THEN v_e1 := SQLERRM;
  END;
  BEGIN
    PERFORM public.merchant_list_open_obligations(gen_random_uuid());
    RAISE EXCEPTION '854 C: an id that does not exist must not be readable';
  EXCEPTION WHEN OTHERS THEN v_e2 := SQLERRM;
  END;
  ASSERT v_e1 = 'not_authorized', '854 C: another shop must raise not_authorized, got '||COALESCE(v_e1,'null');
  ASSERT v_e2 = 'not_authorized', '854 C: a missing shop must raise not_authorized, got '||COALESCE(v_e2,'null');
  ASSERT v_e1 = v_e2,
    '854 C: the two failures must be INDISTINGUISHABLE ('||COALESCE(v_e1,'null')||' vs '||COALESCE(v_e2,'null')||') - otherwise the RPC enumerates shops';

  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    PERFORM public.merchant_list_open_obligations(m1);
    RAISE EXCEPTION '854 C: an unauthenticated caller must not read a shop';
  EXCEPTION WHEN OTHERS THEN v_e1 := SQLERRM;
  END;
  ASSERT v_e1 = 'not_authorized', '854 C: unauthenticated must raise not_authorized, got '||COALESCE(v_e1,'null');

  -- ── D. the captain's list ────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  SELECT count(*) INTO v_n FROM public.captain_open_obligations();
  ASSERT v_n = 6, '854 D: the captain must see his 6 open obligations, got '||v_n;

  SELECT merchant_name INTO v_name FROM public.captain_open_obligations() WHERE obligation_id = ob_hand;
  ASSERT v_name = '854 shop', '854 D: the captain''s row must carry the SHOP''s name, got '||COALESCE(v_name,'null');

  SELECT count(*) INTO v_n FROM public.captain_open_obligations() WHERE owed_to = 'platform';
  ASSERT v_n = 1, '854 D: the platform commission must be on the captain''s list, got '||v_n;

  PERFORM set_config('request.jwt.claim.sub', dx::text, true);
  BEGIN
    PERFORM public.captain_open_obligations();
    RAISE EXCEPTION '854 D: a user who is not a captain must not read a captain''s list';
  EXCEPTION WHEN OTHERS THEN v_e1 := SQLERRM;
  END;
  ASSERT v_e1 = 'not_authorized', '854 D: a non-captain must raise not_authorized, got '||COALESCE(v_e1,'null');

  PERFORM set_config('request.jwt.claim.sub', '', true);
END
$t854$;
ROLLBACK;
