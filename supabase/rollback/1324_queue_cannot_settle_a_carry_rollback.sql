-- Rollback for 1324: restore admin_settle_for_shop to the body it had before this file.
--
-- Restored whole, not by reversing a string: the pre-image is 1174's body, 3890 characters, prosrc
-- md5 3ae3214610c2fd2c6fcbb56d233c5486.
--
-- TWO BODIES ARE ACCEPTABLE HERE AND NO THIRD ONE IS. The pre-image is what 1324 replaced; the
-- post-image is what it installed, prosrc md5 4d651af4a389676c523a884455d74d10. A body that is neither belongs to a later change
-- that patched this function after 1324 ran, and restoring the pre-image over it would silently
-- un-apply that change and then report success, because the postcheck would find exactly the
-- pre-image it pinned.

DO $pre$
DECLARE v_src text; v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1324 rollback: public.admin_settle_for_shop(uuid,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 = '3ae3214610c2fd2c6fcbb56d233c5486' THEN
    RAISE NOTICE '1324 rollback: the installed body is the pre-image, so this file is not applied; nothing to roll back';
    RETURN;
  END IF;
  IF v_md5 <> '4d651af4a389676c523a884455d74d10' THEN
    RAISE EXCEPTION '1324 rollback: the installed body is neither the pre-image (3ae3214610c2fd2c6fcbb56d233c5486) nor the post-image (4d651af4a389676c523a884455d74d10), so a later change owns this function and rolling 1324 back would silently un-apply it. Nothing has been changed by this attempt.';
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
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);
  IF position('CARRIED_SHORTFALL_NOT_SETTLED_BY_QUEUE' in v_def) > 0 THEN
    RAISE EXCEPTION '1324 rollback postcheck: the refusal is still in the body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure))
     <> '3ae3214610c2fd2c6fcbb56d233c5486' THEN
    RAISE EXCEPTION '1324 rollback postcheck: the restored body is not the pre-image this file pinned';
  END IF;
END
$pc$;
