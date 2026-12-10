-- 1324: the admin cash queue cannot settle a carried shortfall.
--
-- THE DOOR. _cash_settlement_queue_sweep (1174:148) opens a case for any obligation that is open,
-- owed to the merchant, past due_at + 72 hours, in state overdue_merchant, and not already queued.
-- A carry row meets every one of those once its 24-hour due_at is 72 hours old, so a carried
-- shortfall lands in the admin queue four days after it is created. admin_settle_for_shop then
-- settles whatever obligation the case names, through _749_settle_obligation at 1174:245, with no
-- idea what the row is, and notifies the shop that the platform recorded the captain handing the
-- cash over.
--
-- WHY IT MATTERS MORE THAN THE OTHER QUEUE DEFECT. The sweep's whole premise is a shop that has
-- gone silent about cash the captain says he handed over. A carry is the opposite fact: it is the
-- part of a settlement that did not arrive. Settling it here does not merely close the wrong row,
-- it tells the shop the platform has recorded a handover on a debt that exists because no handover
-- happened.
--
-- WHAT THIS FILE CHANGES. One refusal, placed after the case and obligation checks and before the
-- settlement primitive, so a refused call writes nothing about the money at all: no settlement, no
-- queue state change, no notification to the shop and none to the captain. It does write one audit
-- row, because an admin trying to settle a carry is a thing the owner should be able to see.
--
-- BOTH BODIES ARE PINNED. This file refuses to run against a body that is not the pre-image, its
-- postcheck proves the body it installed is the post-image, and the rollback refuses when the
-- installed body is neither - a body that is neither belongs to a later change, and restoring the
-- pre-image over it would silently un-apply that change and then report success. The refusal names the routes that
-- can close a carry - the merchant's own confirmation, or the captain's remittance QR - and says to
-- dismiss the case and raise it to the owner when neither fits. A refusal that leaves a human with
-- a dead end is a refusal that gets worked around.
--
-- THE PRE-IMAGE, AND THE RULE. admin_settle_for_shop is 1174's own body and nothing patches it
-- afterwards: 3890 characters, prosrc md5 3ae3214610c2fd2c6fcbb56d233c5486. That pin was re-derived
-- from the chain rather than remembered: 1174's prosrc hashed directly, and grepping every migration
-- for a later writer of this function returns none. That is the exception,
-- not the rule - three of the four functions this lane has pinned today were rewritten after
-- creation (_mwallet_post by 749, driver_confirm_settlement by 570 and 1289,
-- merchant_confirm_obligation_paid by 1289), so before pinning any body in this chain, find the
-- last writer rather than the creator.
--
-- ONE DEFECT PER FILE. The dispute ruling is 1325, the merchant's confirmation is 1322, the
-- captain's code is 1321.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. Two claims, and both are true at
-- once. It HAS been run: CI applies the migration chain to a real database and
-- 1324_queue_cannot_settle_a_carry_test.sql runs against the body this file
-- installs, and that run is green at the head this file ships on. It has NOT
-- been applied to production, and nothing in this file has touched a database
-- outside a CI run. The line that used to stand here said "UNEXECUTED. Nothing
-- in this file has been run", which was true when it was written and stopped
-- being true at the first green run. A sentence about the state of the work is
-- only true at the moment it is written, and every head after that is a chance
-- for it to be false.

DO $pre$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1324: public.admin_settle_for_shop(uuid,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 <> '3ae3214610c2fd2c6fcbb56d233c5486' THEN
    RAISE EXCEPTION '1324: admin_settle_for_shop is not the body this file was written against (prosrc md5 %, length %, expected 3ae3214610c2fd2c6fcbb56d233c5486 and 3890). Nothing has been changed by this attempt.',
      v_md5, v_len;
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.admin_settle_for_shop(p_queue_id uuid, p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  q public.cash_settlement_queue%ROWTYPE;
  v_ob public.driver_obligations%ROWTYPE;
  v_comm numeric := 0;
  v_merchant_uid uuid;
  v_captain_uid uuid;
  v_region uuid;
  v_reason text := left(btrim(COALESCE(p_reason, '')), 300);
BEGIN
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority (owner ruling 2026-12-05, 9:25 PM): an explicit financial permission, scoped to the
  -- shop's region, plus the write scope every other admin action uses. is_admin() alone is not
  -- authority to move a captain's debt, and a scoped admin settles only inside his region.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;
  IF q.state <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;
  IF NOT FOUND OR v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_ob.status);
  END IF;
  -- 1324: the 72-hour rung exists for a shop that has gone silent on cash the captain says he
  -- handed over. A carried shortfall is a different debt: it is the part of a settlement that did
  -- not arrive, created after the delivery was already confirmed, and the shop was never asked to
  -- confirm it in the first place. Settling it from this screen would write off cash that never
  -- arrived, and the notification below would tell the shop the platform recorded a handover that
  -- nobody claims happened.
  --
  -- Refused before the primitive runs, so a refused call writes nothing: the obligation keeps its
  -- state and the queue row stays open for a human. The refusal names the routes that can close a
  -- carry, because a door that only says no gets worked around.
  IF v_ob.carried_at IS NOT NULL THEN
    -- Logged before the return, and only the log: no settlement, no queue stamp, no notification.
    -- The trace is the point - an admin who tries to settle a carry through this queue is visible
    -- to the owner, and the row he tried it on is untouched.
    PERFORM public.log_admin_action(
      'OBLIGATION_CARRY_NOT_SETTLED_BY_QUEUE', 'driver_obligation',
      v_ob.id::text, NULL,
      jsonb_build_object('queue_id', q.id, 'amount', v_ob.amount, 'carried_at', v_ob.carried_at),
      COALESCE(NULLIF(v_reason, ''), 'settling a carried shortfall through the admin queue was refused'),
      'GLOBAL');
    RETURN jsonb_build_object(
      'ok', false,
      'code', 'CARRIED_SHORTFALL_NOT_SETTLED_BY_QUEUE',
      'settled', false,
      'next_step', 'This obligation carries a shortfall: it is cash that never arrived, and this queue settles cash the captain says he handed over. It can only be closed on a route that takes cash - the merchant''s own confirmation of the obligation, or the captain''s remittance QR. Dismiss the case if neither route fits it and raise it to the owner.',
      'queue_state', 'left open');
  END IF;

  -- The only settlement path. It stamps status, settled_at and settled_via (the settled_via it
  -- writes is the one passed in), and it posts both commission legs.
  PERFORM public._749_settle_obligation(v_ob.id, 'admin_settle_for_shop',
                                        v_ob.amount, v_ob.amount, 0, 0);

  -- The shop's commission for this order, as the primitive actually posted it.
  SELECT COALESCE(-amount, 0) INTO v_comm
    FROM public.merchant_commission_ledger
   WHERE order_id = v_ob.order_id AND kind = 'commission';
  v_comm := COALESCE(v_comm, 0);

  UPDATE public.cash_settlement_queue
     SET state = 'settled', settled_at = now(), settled_by = auth.uid(), settle_reason = v_reason
   WHERE id = q.id;

  SELECT m.owner_user_id INTO v_merchant_uid FROM public.merchants m WHERE m.id = v_ob.merchant_id;
  SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_ob.driver_id;

  -- The shop's notice names the commission and the goods cash separately, so a dispute can never
  -- confuse the two (owner's ruling).
  IF v_merchant_uid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_merchant_uid, 'تم تسوية كاش كابتن على طلبك',
      'المنصة سجلت إن الكابتن سلّم كاش ' || trim(to_char(v_ob.amount, 'FM999990.##')) ||
        ' جنيه للطلب ' || left(COALESCE(v_ob.order_id::text, ''), 8) ||
        '، لأن مفيش تأكيد استلام منك خلال 72 ساعة. الكاش نفسه مش على المنصة: ' ||
        'المسجل عندنا هو عمولة الطلب ' || trim(to_char(v_comm, 'FM999990.##')) || ' جنيه.' ||
        ' لو الكاش مجاش، عندك 7 أيام تعترض من صفحة الطلبات.',
      'cash_settled_for_shop',
      jsonb_build_object('obligation_id', v_ob.id, 'order_id', v_ob.order_id,
                         'goods_cash', v_ob.amount, 'commission', v_comm),
      'high', true);
  END IF;
  IF v_captain_uid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_captain_uid, 'اتقفلت مديونية الكاش',
      'مديونية الطلب ' || left(COALESCE(v_ob.order_id::text, ''), 8) ||
        ' اتقفلت بعد ما المنصة راجعت الحالة. حسابك شغال عادي.',
      'settlement_closed_for_captain',
      jsonb_build_object('obligation_id', v_ob.id), 'normal', true);
  END IF;

  RETURN jsonb_build_object('ok', true, 'obligation_id', v_ob.id, 'settled_via', 'admin_settle_for_shop',
                            'goods_cash', v_ob.amount, 'commission', v_comm);
END;
$function$;

DO $pc$
DECLARE v_def text; v_n integer; v_bare text; v_guard integer; v_write integer;
  v_ref constant text := $q$  IF v_ob.carried_at IS NOT NULL THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);

  -- One assertion against the raw definition, so the postcheck checker can resolve it: the guard is
  -- not in the pre-image, so finding it here can only be this file's doing.
  IF position(v_ref in v_def) = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the carried-shortfall guard is not in the installed body at all';
  END IF;

  -- Everything below is on the definition with its full-line comments stripped, because a count
  -- over the raw text proves presence, not position, and a comment carrying the guard line would
  -- satisfy it after the real guard was deleted.
  SELECT string_agg(l, E'\n') INTO v_bare
    FROM unnest(string_to_array(v_def, E'\n')) AS l
   WHERE btrim(l) NOT LIKE '--%';

  v_n := (length(v_bare) - length(replace(v_bare, v_ref, ''))) / length(v_ref);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1324 postcheck: the carried-shortfall guard appears % times with comments stripped, expected 1', v_n;
  END IF;

  v_guard := position(v_ref in v_bare);
  v_write := position('PERFORM public._749_settle_obligation' in v_bare);
  IF v_write = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the settlement primitive is not in the body at all';
  END IF;
  IF v_guard = 0 OR v_guard > v_write THEN
    RAISE EXCEPTION '1324 postcheck: the guard sits at % and the settlement primitive at %, so the guard does not run before the settlement', v_guard, v_write;
  END IF;

  IF position('CARRIED_SHORTFALL_NOT_SETTLED_BY_QUEUE' in v_bare) = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the refusal does not name itself';
  END IF;
  IF position('OBLIGATION_CARRY_NOT_SETTLED_BY_QUEUE' in v_bare) = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the refusal leaves no audit trace';
  END IF;
  IF position('_749_settle_obligation(v_ob.id' in v_bare) = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the settlement primitive is gone from the body this file wrote';
  END IF;
  IF position('cash_settled_for_shop' in v_bare) = 0 THEN
    RAISE EXCEPTION '1324 postcheck: the shop notification is gone from the body this file wrote';
  END IF;

  -- The post-image, not just "a refusal is in there somewhere".
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure))
     <> '4d651af4a389676c523a884455d74d10' THEN
    RAISE EXCEPTION '1324 postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, expected 4d651af4a389676c523a884455d74d10)', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure));
  END IF;
END
$pc$;
