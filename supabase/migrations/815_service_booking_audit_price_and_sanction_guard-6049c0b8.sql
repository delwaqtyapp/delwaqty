-- 815: the admin service-booking status audit row records the stored price, and
-- revoke_sanction's coarse guard resolves the member's region the same way the
-- inner grant gate does.
--
-- Depends on 803 (supabase/migrations/803_exec_grant_and_write_gates.sql) having
-- applied: it re-creates a body 803 writes and calls the _account_region_id
-- resolver 803 adds. It does not depend on 814 and 814 does not depend on it;
-- it is numbered to apply after 814 so the numbers follow the apply order.
--
-- Ordering, for anyone reading this during an incident: 815 never applies
-- before 803, and in any rollback 815 comes back out before 803 does, because
-- 815's rollback is what restores the post-image 803's replay guard expects.
-- Rollback: supabase/rollback/815_service_booking_audit_price_and_sanction_guard_rollback.sql
--
-- Why this is not a commit on 803: 803 was reviewed and cleared as a unit at
-- e2694659, with its CI already running. A late commit on that branch would
-- have produced a new head, a new independent review and a restart on a queue
-- the rest of the train is waiting behind. The two defects the review of that
-- head found are carried here instead, so 803 ships as the unit it was cleared
-- as.
--
-- Why the interval between 803 applying and this applying is acceptable: the
-- defect is a wrong value in a record, not a wrong action. An admin status
-- change on a service booking wrote NULL into the audit row's new_final_price
-- field instead of the price the row actually holds, so the trail disagreed
-- with the row it describes. Nothing else moved: the transition rules, the
-- grant gate, the UPDATE and the stored row are unchanged, no money was
-- computed or moved differently, and no caller was refused that should have
-- been allowed. The platform has no admins besides the owner, and no decision
-- reads this trail yet, so no answer rests on the wrong number while it is
-- live.
--
-- What it changes:
--   1. update_service_booking_status: the audit row records the stored
--      final_price (RETURNING ... INTO v_new_price) instead of the caller's
--      p_final_price argument. The admin branch can never carry an argument of
--      its own - a caller who is not the provider is refused with
--      PRICE_PROVIDER_ONLY - so the field was NULL on every admin status
--      change, priced booking or not.
--   2. revoke_sanction: the outer coarse guard resolved the member's region
--      with _member_region_id, which reads user_region_preferences only and is
--      NULL for a member with no preference row, while the inner
--      _exec_requires_grant gate is given _account_region_id's answer. The
--      guard uses _account_region_id too, so the two halves of one check cannot
--      disagree about which region the member belongs to. The explicit grant
--      the inner gate requires is still the control; this does not widen it.
--
-- Replaying 803 after this file applies will refuse: 803's own guard expects
-- its own post-image for update_service_booking_status, and this file moves
-- that body on. That refusal is the designed behaviour there - 803 aborts
-- rather than quietly putting its body back over a newer one.
--
-- Static-checked only. Not applied to any database by the author.

DO $g815$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._account_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '815 requires 803: _account_region_id is missing';
  END IF;

  v_def := pg_get_functiondef('public.update_service_booking_status(uuid,text,numeric)'::regprocedure);
  IF position('RETURNING final_price INTO v_new_price' in v_def) = 0
     AND position('''new_final_price'', p_final_price' in v_def) = 0 THEN
    RAISE EXCEPTION '815: update_service_booking_status is neither the 803 body nor the 815 body; refusing to overwrite a later revision';
  END IF;

  v_def := pg_get_functiondef('public.revoke_sanction(uuid,text)'::regprocedure);
  IF position('public._account_region_id(v_member_id)' in v_def) = 0
     AND position('public._member_region_id(v_member_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '815: revoke_sanction is neither the baseline body nor the 815 body; refusing to overwrite a later revision';
  END IF;
END $g815$;

CREATE OR REPLACE FUNCTION public.update_service_booking_status(p_booking_id uuid, p_status text, p_final_price numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_book service_bookings%ROWTYPE;
  v_is_customer boolean;
  v_is_provider boolean;
  v_is_admin boolean := false;
  v_region uuid;
  v_allowed boolean := false;
  v_cur_status text;
  v_provider_uid uuid;
  v_gross numeric;
  v_rate numeric;
  v_commission numeric;
  v_new_price numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_status NOT IN ('confirmed','inProgress','completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATUS');
  END IF;
  IF p_final_price IS NOT NULL AND p_final_price <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PRICE');
  END IF;

  SELECT * INTO v_book
    FROM public.service_bookings
   WHERE id = p_booking_id
   FOR UPDATE;
  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;

  v_is_customer := v_book.user_id = v_uid;
  v_is_provider := public.is_service_provider_owner(v_book.provider_id);

  -- Admin branch is region-scoped (195/196): the booking's region is the
  -- booking customer's users.region_id; NULL-region customers fall back to
  -- owner/global admins only (_admin_scope_allows), matching the 194
  -- incident pattern and the 190 appeals precedent.
  IF NOT (v_is_customer OR v_is_provider) THEN
    IF public._is_owner_uid(v_uid) THEN
      v_is_admin := true;
    ELSE
      -- 803: cancelling a booking moves booking state and its money, so an
      -- explicit grant is required; the default matrix does not count. The
      -- region comes from the one resolver, so an account with no region on
      -- file is country scope instead of silently region-less (users.region_id
      -- is NULL on 35 of 37 prod users). SERVICE_MANAGE is not in the
      -- permission vocabulary (523), so that OR branch could never fire.
      v_region := public._account_region_id(v_book.user_id);
      v_is_admin := public._has_explicit_grant(v_uid, 'MEMBER_MODERATE', v_region)
                AND public._admin_scope_allows(v_region);
    END IF;
  END IF;

  IF NOT (v_is_customer OR v_is_provider OR v_is_admin) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_YOUR_BOOKING');
  END IF;

  v_cur_status := v_book.status;
  IF v_cur_status IN ('completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TERMINAL_STATE', 'status', v_cur_status);
  END IF;

  -- Role transition matrix.
  IF v_is_customer THEN
    v_allowed := p_status = 'cancelled' AND v_cur_status IN ('pending','confirmed');
  ELSIF v_is_provider THEN
    v_allowed := (v_cur_status = 'pending'    AND p_status = 'confirmed')
              OR (v_cur_status = 'confirmed'  AND p_status = 'inProgress')
              OR (v_cur_status = 'inProgress' AND p_status = 'completed');
  ELSE -- region-scoped admin: support cancellation only
    v_allowed := p_status = 'cancelled';
  END IF;

  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_TRANSITION',
      'from', v_cur_status, 'to', p_status);
  END IF;

  -- Only the provider may quote the final price, and only while the booking
  -- is live (196: commission base = provider final_price, else estimate).
  IF p_final_price IS NOT NULL AND NOT v_is_provider THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_PROVIDER_ONLY');
  END IF;

  -- 199: completion needs a real price. A quote-less completion (NULL
  -- estimate, no stored final, no completion-time quote) would price the
  -- platform commission at zero.
  IF p_status = 'completed'
     AND COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0) <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
  END IF;

  UPDATE public.service_bookings
     SET status = p_status,
         final_price = CASE WHEN p_final_price IS NOT NULL THEN p_final_price ELSE final_price END,
         completed_at = CASE WHEN p_status = 'completed' THEN now() ELSE completed_at END,
         updated_at = now()
   WHERE id = p_booking_id
  RETURNING final_price INTO v_new_price;

  -- 803: an admin status change leaves a trace with the price it carried.
  -- 815: the trace records the price the row holds. The admin branch can never
  -- carry a p_final_price of its own (PRICE_PROVIDER_ONLY refuses one from a
  -- caller who is not the provider), so recording the argument wrote NULL on
  -- every admin status change while the row kept its own price.
  IF v_is_admin THEN
    PERFORM public.write_audit('SERVICE_BOOKING_STATUS_CHANGED', 'service_bookings', p_booking_id::text,
      jsonb_build_object('old_status', v_cur_status, 'new_status', p_status,
                         'old_final_price', v_book.final_price,
                         'new_final_price', v_new_price,
                         'actor', v_uid, 'region', v_region));
  END IF;

  -- Completion records the platform's commission on the provider: the agreed
  -- price (final when set, else the estimate) at the provider rate, once.
  -- 197: price from the POST-update values - p_final_price lands in the same
  -- statement, so the pre-update v_book copy is stale here.
  IF p_status = 'completed' THEN
    SELECT user_id INTO v_provider_uid
      FROM public.service_providers WHERE id = v_book.provider_id;
    IF v_provider_uid IS NOT NULL THEN
      v_gross := COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0);
      v_rate := public.get_commission_rate('provider', v_book.category_type, v_provider_uid);
      IF v_rate IS NULL THEN
        RAISE EXCEPTION 'COMMISSION_RATE_MISSING provider' USING ERRCODE = 'P0001';
      END IF;
      v_commission := public.calculate_commission(v_gross, v_rate);
      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_provider_uid, 'service_booking', p_booking_id, v_gross, v_rate,
              v_commission, v_gross - v_commission, 'EGP', 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'status', p_status);
END;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_sanction(p_sanction_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
BEGIN
  SELECT target_user_id INTO v_member_id FROM public.sanctions WHERE id = p_sanction_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sanction not found';
  END IF;
  -- 815: _member_region_id reads user_region_preferences only, so an
  -- unplaced member gave this coarse guard a NULL region while the inner
  -- _exec_requires_grant gate was given _account_region_id's answer. Both
  -- halves of the check now resolve the region the same way.
  IF NOT public.has_permission('MEMBER_MODERATE', public._account_region_id(v_member_id)) THEN
    RAISE EXCEPTION 'Not authorized for this member';
  END IF;
  PERFORM public._member_exec_revoke_sanction(auth.uid(), p_sanction_id, p_reason);
END;
$function$
;

DO $g815p$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.update_service_booking_status(uuid,text,numeric)'::regprocedure);
  IF position('RETURNING final_price INTO v_new_price' in v_def) = 0
     OR position('''new_final_price'', v_new_price' in v_def) = 0 THEN
    RAISE EXCEPTION '815: update_service_booking_status does not record the stored price in its audit row';
  END IF;
  IF position('PRICE_PROVIDER_ONLY' in v_def) = 0 THEN
    RAISE EXCEPTION '815: the provider-only price guard went missing from update_service_booking_status';
  END IF;

  v_def := pg_get_functiondef('public.revoke_sanction(uuid,text)'::regprocedure);
  IF position('public._account_region_id(v_member_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '815: revoke_sanction still resolves the region with the preference resolver';
  END IF;
END $g815p$;
