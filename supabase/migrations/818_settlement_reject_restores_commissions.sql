-- 818: rejecting a payout puts the captain's commissions back in the queue.
-- No top-level BEGIN/COMMIT (the applier wraps the file). Not re-runnable by design: a second
-- apply aborts at A0 instead of replacing a body this file did not review.
--
-- WHAT THIS PREVENTS (reachable today, by one person, in the normal flow)
--   finalize_driver_earnings creates a driver payout with status 'pending' and, in the same
--   transaction, sets the commissions it pays to 'settled', settlement_id = that payout,
--   fulfilled_at = now(). reject_settlement_request then marked the payout 'rejected' and touched
--   nothing else. The commissions stayed 'settled' pointing at a rejected payout, and every later
--   finalize_driver_earnings run selects only status = 'computed', so no run could ever pay them
--   again. Rejecting a payout because the bank details are wrong is the normal thing to do, and it
--   destroyed the record of what the captain is owed while his screen showed nothing owed. It needs
--   no second party: the owner runs finalize, then rejects his own pending payout. reject has no
--   self-approval guard (approve does), so nothing stopped it.
--
-- WHAT THIS CHANGES
--   1. reject_settlement_request restores the commissions it cancels: status back to 'computed',
--      settlement_id and fulfilled_at cleared, in the same transaction as the rejection. The debt
--      returns to the payout queue and the next run pays it.
--   2. It accepts 'approved' as well as 'pending', for payout_type = 'driver' only. After 819 a
--      driver payout is created already approved (nothing it approves settles anything, and the
--      single owner cannot approve his own), so a pending-only reject could never cancel a
--      wrong-bank payout. Every other payout type stays pending-only: an approved handover has
--      already marked regional_collections settled, and rejecting it would strand those rows the
--      same way the driver path stranded commissions. The handover path is unchanged.
--      'paid' (819) is refused like any other finished state: money that has left cannot be
--      un-recorded by a reject.
--   3. The captain is told. Today the rejection notified nobody: the payout simply vanished from
--      his queue with the money still marked settled. He now gets one notification carrying the
--      amount, the currency, the reason and how many commissions went back to the queue, with an
--      idempotency key on the settlement id so a retry cannot notify him twice.
--   4. The rejection writes an audit row (activity_logs). Today it wrote none, so a rejected payout
--      left no trace beyond the row's own status.
--
-- NOT IN SCOPE: the copy is English, matching the other settlement notifications in this tree
-- (reject_topup_request, 342's settlement notifications). Captain-facing Arabic copy is 686's
-- convention and should be applied to this type when 686 lands.
--
-- NOT APPLIED TO PROD without the keeper. Rollback:
-- supabase/rollback/818_settlement_reject_restores_commissions_rollback.sql restores the pre-818
-- body verbatim.
--
-- PRECONDITION pins the shape of the live body (not its md5, because prod and CI carry different
-- pre-images of some bodies): the reviewed body carries ALREADY_PROCESSED and no repair. A body
-- that already carries the repair, or one that lost ALREADY_PROCESSED, aborts the migration instead
-- of being silently replaced.
DO $a0$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.reject_settlement_request(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '818 A0: reject_settlement_request(uuid,text) is missing';
  END IF;
  IF position('ALREADY_PROCESSED' in v_src) = 0 THEN
    RAISE EXCEPTION '818 A0: the live body is not the reviewed one (no ALREADY_PROCESSED)';
  END IF;
  IF position('SETTLEMENT_REJECTED' in v_src) > 0 THEN
    RAISE EXCEPTION '818 A0: the live body already carries the 818 repair';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.reject_settlement_request(p_settlement_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  s public.platform_settlements;
  v_restored integer := 0;
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO s FROM public.platform_settlements
   WHERE id = p_settlement_id FOR UPDATE;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 818: a driver payout is born approved once 819 lands, and approving one settles nothing, so
  -- cancelling it is still the right repair for wrong bank details. Every other type is pending-only.
  IF NOT (s.status = 'pending' OR (s.status = 'approved' AND s.payout_type = 'driver')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;

  -- 818: the commissions this payout took out of the queue go back into it.
  UPDATE public.platform_commissions
     SET status = 'computed',
         settlement_id = NULL,
         fulfilled_at = NULL,
         updated_at = now()
   WHERE settlement_id = s.id
     AND status = 'settled';
  GET DIAGNOSTICS v_restored = ROW_COUNT;

  UPDATE public.platform_settlements
     SET status = 'rejected', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = p_reason
   WHERE id = s.id;

  -- 818: the captain hears about it, once per payout.
  IF s.member_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    VALUES (
      s.member_id,
      'Payout rejected',
      'Your payout of ' || to_char(s.amount, 'FM999999999999990.00') || ' ' || s.currency ||
      ' was not approved.' ||
      COALESCE(' Reason: ' || v_reason || '.', '') ||
      ' The ' || v_restored || ' commission row(s) it covered are back in your payout queue.',
      'settlement_rejected',
      jsonb_build_object(
        'settlement_id', s.id,
        'amount', s.amount,
        'currency', s.currency,
        'payout_type', s.payout_type,
        'reason', v_reason,
        'restored_commissions', v_restored,
        'deep_link', '/earnings'),
      'settlement_rejected:' || s.id::text)
    ON CONFLICT DO NOTHING;
  END IF;

  PERFORM public.write_audit('SETTLEMENT_REJECTED', 'platform_settlements', s.id::text,
    jsonb_build_object(
      'amount', s.amount,
      'currency', s.currency,
      'payout_type', s.payout_type,
      'member_id', s.member_id,
      'restored_commissions', v_restored,
      'reason', v_reason));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'restored_commissions', v_restored);
END;
$function$;

-- Postcheck: the installed body must carry the repair, and grants must be unchanged.
DO $a1$
DECLARE
  v_src text;
  v_acl_ok boolean;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.reject_settlement_request(uuid,text)'::regprocedure;
  IF position('settlement_id = NULL' in v_src) = 0
     OR position('SETTLEMENT_REJECTED' in v_src) = 0
     OR position('settlement_rejected:' in v_src) = 0
     OR position('payout_type = ''driver''' in v_src) = 0 THEN
    RAISE EXCEPTION '818 A1: the installed body does not carry the whole repair';
  END IF;
  SELECT has_function_privilege('authenticated', 'public.reject_settlement_request(uuid,text)', 'EXECUTE')
    INTO v_acl_ok;
  IF NOT v_acl_ok THEN
    RAISE EXCEPTION '818 A1: authenticated lost EXECUTE on reject_settlement_request';
  END IF;
END $a1$;
