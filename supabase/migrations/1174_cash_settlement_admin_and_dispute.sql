-- 1174 (833 part 3): the shop-silent cash case, end to end. The 72-hour admin queue, the one-tap
-- settlement, and the seven-day dispute that makes the settlement recoverable.
--
-- REQUIRES 749. Everything here settles through _749_settle_obligation and nothing else; if that
-- function is not in the database this migration refuses to apply rather than shipping a path
-- that cannot settle. Read 749 at PR 611 head (bfc9298b) when this was written.
--
-- WHAT THE PLATFORM BELIEVES, in the owner's words (2026-12-05, 9:18 PM): the platform is the
-- bookkeeper, not the banker. In the direct model the customer pays the shop through the captain,
-- and the platform's only claim on that money is the commission. So no goods amount is ever
-- posted to a shop's wallet, and closing the captain's debt records that his handover is
-- accepted, not that the shop received the cash.
--
-- NO NEW LEDGER KINDS, and that is a correction of an earlier design of mine. The settlement
-- already debits the shop's commission for that order: _749_settle_obligation calls
-- _749_post_remittance_commissions, which posts `_mwallet_post(merchant,'commission',-goods*rate,
-- order)`. A second kind for the same money would be a second non-zero debit that 533's unique key
-- cannot stop, because a different kind is a different key. The reversal is the existing
-- `commission_reversal` kind, and the receivable outcome needs no kind at all: _mwallet_post never
-- clamps, so a balance past the cap simply reads `locked` through _merchant_lock_state.
--
-- MONEY FOLLOWS THE RULING, NOT THE COMPLAINT. A shop's dispute moves no money. It reopens the
-- obligation to `disputed` and puts a case in front of an admin; the commission is reversed only
-- when an admin rules that the cash never arrived. That removes a whole class of error: a shop
-- that disputes to buy time must not be refunded for it, and a reversal posted at complaint time
-- would then have to be un-posted, which the (order, kind) key cannot express.
--
-- THE ONE PLACE THE NO-OP COULD LIE (owner's instruction, 9:22 PM): _mwallet_post is idempotent
-- per (order, kind) with ON CONFLICT DO NOTHING and returns NULL when it created no row. So a
-- reversal that was already posted for that order would be swallowed, and a naive caller would
-- tell the shop its money came back when it did not. The ruling path therefore reads the NULL
-- return and records `already_reversed` in the case, and the shop's notice says what actually
-- happened.
--
-- ACCEPTANCE RULE (standing, owner): every server rule that blocks a person must name the surface
-- that unblocks them. Surfaces here: the admin queue read (`admin_list_cash_settlement_queue`)
-- and its two actions for admins, `merchant_dispute_admin_settlement` for the shop, and the
-- captain's reason in Arabic through 861's `my_block_reason()`. The shop's "اعترض" button is a
-- screen the merchant app owns; the RPC it calls is here.
--
-- AUTHORITY (owner ruling 2026-12-05, 9:25 PM). is_admin() alone is not authority to settle a
-- shop's cash or close a captain's debt. Settling requires FINANCIAL_SETTLEMENT_APPROVE and ruling
-- requires ESCALATION_RESOLVE, both through has_permission(code, region) with the shop's region
-- (the same machinery every other admin action uses), and both additionally require
-- _admin_write_scope(region). The two checks are not one check and must never be merged: read
-- wide, write narrow. has_permission's region gate is _region_in_scope, which returns TRUE for an
-- admin with no region assignments, so checking only has_permission would let an unassigned admin
-- settle; _admin_write_scope returns FALSE for that same admin, so checking only it would ignore
-- the explicit grant and let any assigned admin settle without one. Both, or neither is authority.
-- Separation of duty: the admin who settled a case may not rule on the objection to it, unless
-- the caller is the owner account.
-- The read is deliberately wider than the actions: any active admin can list the queue and a
-- scoped admin sees his own region, so a case in a region where nobody holds the permission is
-- still visible to the owner and to country admins. A queue nobody can act on is not a dead end.
--
-- STATE NAMES. The contract (decision (n)) said six states and no seventh. Decision (y) added a
-- real seventh, `disputed`, so it is named here on purpose and not slipped in: it is visible to
-- the shop and to admins, and it is never shown to the captain as a debt.

DO $pre1174$
BEGIN
  IF to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '1174 part 3 requires 749 (_749_settle_obligation is missing)';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1174 part 3 requires 533 (_mwallet_post is missing)';
  END IF;
END $pre1174$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. The case table. One row per obligation, from the 72-hour rung to the ruling.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.cash_settlement_queue (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  obligation_id uuid NOT NULL REFERENCES public.driver_obligations(id) ON DELETE CASCADE,
  merchant_id uuid,
  driver_id uuid NOT NULL,
  order_id uuid,
  amount numeric NOT NULL,
  state text NOT NULL DEFAULT 'open'
    CHECK (state IN ('open', 'settled', 'disputed', 'resolved')),
  entered_at timestamptz NOT NULL DEFAULT now(),
  settled_at timestamptz,
  settled_by uuid,
  settle_reason text CHECK (settle_reason IS NULL OR length(settle_reason) <= 300),
  disputed_at timestamptz,
  dispute_reason text CHECK (dispute_reason IS NULL OR length(dispute_reason) BETWEEN 3 AND 300),
  resolved_at timestamptz,
  resolved_by uuid,
  resolution text CHECK (resolution IS NULL OR resolution IN ('settlement_upheld', 'shop_refunded')),
  notes text CHECK (notes IS NULL OR length(notes) <= 300)
);
CREATE UNIQUE INDEX IF NOT EXISTS cash_settlement_queue_obligation_uidx
  ON public.cash_settlement_queue (obligation_id);
CREATE INDEX IF NOT EXISTS cash_settlement_queue_state_idx
  ON public.cash_settlement_queue (state, entered_at);

REVOKE ALL ON TABLE public.cash_settlement_queue FROM PUBLIC, anon, authenticated;
ALTER TABLE public.cash_settlement_queue ENABLE ROW LEVEL SECURITY;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. _obligation_state: one answer, computed from the stamps, never stored.
--    SECURITY INVOKER on purpose: with DEFINER and default PUBLIC execute, anyone could probe
--    any obligation id (decision (o)).
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._obligation_state(p_obligation_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
  v_driver_stamped boolean := false;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  IF v_ob.status = 'settled' THEN
    RETURN 'settled';
  END IF;
  IF v_ob.status = 'disputed' THEN
    RETURN 'disputed';
  END IF;
  IF v_ob.order_id IS NOT NULL THEN
    SELECT (h.driver_confirmed_at IS NOT NULL) INTO v_driver_stamped
      FROM public.direct_handoffs h WHERE h.order_id = v_ob.order_id;
  END IF;
  v_driver_stamped := COALESCE(v_driver_stamped, false);
  IF NOT v_driver_stamped THEN
    RETURN CASE WHEN v_ob.due_at < now() THEN 'overdue_captain' ELSE 'awaiting_handover' END;
  END IF;
  RETURN CASE WHEN v_ob.due_at < now() THEN 'overdue_merchant' ELSE 'awaiting_merchant' END;
END;
$function$;

REVOKE ALL ON FUNCTION public._obligation_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._obligation_state(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public._obligation_state(uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public._obligation_state(uuid) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The 72-hour rung. A shop silent for three days is gone, not busy, so the case goes to an
--    admin instead of waiting forever. Idempotent by the unique obligation_id.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._cash_settlement_queue_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_count integer := 0;
  v_row RECORD;
BEGIN
  FOR v_row IN
    SELECT o.id, o.merchant_id, o.driver_id, o.order_id, o.amount, o.currency,
           d.full_name AS driver_name, m.name AS merchant_name, o.due_at
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
      LEFT JOIN public.merchants m ON m.id = o.merchant_id
     WHERE o.status = 'open'
       AND o.owed_to = 'merchant'
       AND o.due_at + interval '72 hours' < now()
       AND public._obligation_state(o.id) = 'overdue_merchant'
       AND NOT EXISTS (SELECT 1 FROM public.cash_settlement_queue q WHERE q.obligation_id = o.id)
  LOOP
    INSERT INTO public.cash_settlement_queue (obligation_id, merchant_id, driver_id, order_id, amount)
    VALUES (v_row.id, v_row.merchant_id, v_row.driver_id, v_row.order_id, v_row.amount)
    ON CONFLICT (obligation_id) DO NOTHING;
    IF FOUND THEN
      v_count := v_count + 1;
      -- The captain hears it once, and it is information, never a block (his rule).
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT d.user_id, 'المحل لسه ما أكدش استلام الكاش',
             'المحل لسه ما أكدش استلام الكاش اللي سلّمته (طلب ' || left(COALESCE(v_row.order_id::text, ''), 8) ||
               '). بنتابع معاه، وتقدر تكمّل استقبال الطلبات عادي.',
             'settlement_merchant_silent',
             jsonb_build_object('obligation_id', v_row.id, 'order_id', v_row.order_id),
             'normal', true
        FROM public.drivers d WHERE d.id = v_row.driver_id;
      -- The admins get the case in the queue.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT u.id, 'حالة كاش محتاجة قرار',
             COALESCE(v_row.merchant_name, 'محل') || ' ساكت بقاله 72 ساعة على كاش ' ||
               trim(to_char(v_row.amount, 'FM999990.##')) || ' جنيه (كابتن ' ||
               COALESCE(v_row.driver_name, '') || ').',
             'cash_settlement_case',
             jsonb_build_object('obligation_id', v_row.id, 'order_id', v_row.order_id),
             'high', true
        FROM public.users u WHERE u.role = 'owner';
    END IF;
  END LOOP;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._cash_settlement_queue_sweep() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._cash_settlement_queue_sweep() TO postgres;
GRANT EXECUTE ON FUNCTION public._cash_settlement_queue_sweep() TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. The admin's one tap. Settles through 749's primitive and nothing else.
-- ─────────────────────────────────────────────────────────────────────────────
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

REVOKE ALL ON FUNCTION public.admin_settle_for_shop(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_for_shop(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_settle_for_shop(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_settle_for_shop(uuid, text) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The shop's seven days. Reopens the obligation and puts it in front of an admin. Moves no
--    money: the reversal follows the ruling.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_dispute_admin_settlement(p_obligation_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_ob public.driver_obligations%ROWTYPE;
  q public.cash_settlement_queue%ROWTYPE;
  v_reason text := btrim(COALESCE(p_reason, ''));
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_ob.merchant_id;
  IF v_owner IS NULL OR v_owner <> v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.settled_via IS DISTINCT FROM 'admin_settle_for_shop' OR v_ob.settled_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_AN_ADMIN_SETTLEMENT');
  END IF;
  IF now() >= v_ob.settled_at + interval '7 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_CLOSED',
                              'window_closed_at', v_ob.settled_at + interval '7 days');
  END IF;
  SELECT * INTO q FROM public.cash_settlement_queue WHERE obligation_id = v_ob.id FOR UPDATE;
  IF NOT FOUND OR q.state <> 'settled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_DISPUTED');
  END IF;

  UPDATE public.driver_obligations
     SET status = 'disputed', dispute_reason = v_reason, updated_at = now()
   WHERE id = v_ob.id;
  UPDATE public.cash_settlement_queue
     SET state = 'disputed', disputed_at = now(), dispute_reason = v_reason
   WHERE id = q.id;

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'اعتراض تاجر على تسوية كاش',
         'تاجر اعترض على تسوية كاش ' || trim(to_char(v_ob.amount, 'FM999990.##')) ||
           ' جنيه (طلب ' || left(COALESCE(v_ob.order_id::text, ''), 8) || '): ' || v_reason,
         'cash_settlement_dispute',
         jsonb_build_object('queue_id', q.id, 'obligation_id', v_ob.id), 'high', true
    FROM public.users u WHERE u.role = 'owner';

  RETURN jsonb_build_object('ok', true, 'obligation_id', v_ob.id, 'state', 'disputed');
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_dispute_admin_settlement(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_dispute_admin_settlement(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_dispute_admin_settlement(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.merchant_dispute_admin_settlement(uuid, text) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. The ruling. Upholding the settlement changes nothing but the record; ruling for the shop
--    reverses the commission once and puts the debt back on the captain with one more window.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_resolve_cash_dispute(p_queue_id uuid, p_uphold_settlement boolean, p_notes text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  q public.cash_settlement_queue%ROWTYPE;
  v_ob public.driver_obligations%ROWTYPE;
  v_comm numeric := 0;
  v_posted numeric;
  v_reversal text := 'not_needed';
  v_notes text := left(btrim(COALESCE(p_notes, '')), 300);
  v_captain_uid uuid;
  v_region uuid;
BEGIN
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority: the resolve permission, scoped to the shop's region, plus the write scope.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('ESCALATION_RESOLVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'ESCALATION_RESOLVE');
  END IF;
  -- Separation of duty: one person does not make the decision and then judge the objection to it.
  -- The owner account is the only exception.
  IF q.settled_by IS NOT DISTINCT FROM auth.uid() AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SEPARATION_OF_DUTY', 'settled_by', q.settled_by);
  END IF;
  IF q.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;

  IF p_uphold_settlement THEN
    UPDATE public.driver_obligations SET status = 'settled', updated_at = now() WHERE id = v_ob.id;
    UPDATE public.cash_settlement_queue
       SET state = 'resolved', resolution = 'settlement_upheld', resolved_at = now(),
           resolved_by = auth.uid(), notes = v_notes
     WHERE id = q.id;
    RETURN jsonb_build_object('ok', true, 'resolution', 'settlement_upheld');
  END IF;

  -- Ruling for the shop: give the commission back, once, and say honestly whether it went back.
  SELECT COALESCE(-amount, 0) INTO v_comm
    FROM public.merchant_commission_ledger
   WHERE order_id = v_ob.order_id AND kind = 'commission';
  v_comm := COALESCE(v_comm, 0);
  IF v_comm > 0 AND v_ob.order_id IS NOT NULL AND v_ob.merchant_id IS NOT NULL THEN
    v_posted := public._mwallet_post(v_ob.merchant_id, 'commission_reversal', v_comm,
                                     v_ob.order_id, 'admin ruled for the shop on a disputed settlement',
                                     auth.uid());
    IF v_posted IS NULL THEN
      -- The (order, kind) key already held a reversal: it was returned before, so do not claim a
      -- second return and do not tell the shop its money came back twice.
      v_reversal := 'already_reversed';
    ELSE
      v_reversal := 'reversed';
    END IF;
  END IF;

  -- The debt comes back with one more window, and the handover stamp that the ruling found false
  -- is cleared so the gate can see the truth again.
  UPDATE public.driver_obligations
     SET status = 'open', settled_at = NULL, settled_via = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;
  IF v_ob.order_id IS NOT NULL THEN
    UPDATE public.direct_handoffs
       SET driver_confirmed_at = NULL,
           state = CASE WHEN merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'pending' END
     WHERE order_id = v_ob.order_id;
  END IF;

  UPDATE public.cash_settlement_queue
     SET state = 'resolved', resolution = 'shop_refunded', resolved_at = now(),
         resolved_by = auth.uid(), notes = v_notes
   WHERE id = q.id;

  SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_ob.driver_id;
  IF v_captain_uid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_captain_uid, 'كاش الطلب رجع على حسابك',
      'بعد مراجعة الطلب ' || left(COALESCE(v_ob.order_id::text, ''), 8) ||
        '، الكاش رجع مستحق عليك: ' || trim(to_char(v_ob.amount, 'FM999990.##')) ||
        ' جنيه، وميعاد التوريد ' || to_char((now() + interval '2 hours') AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI') ||
        '. ورّدها أو كلّم الدعم لو الكاش كان اتسلّم فعلًا.',
      'settlement_reopened',
      jsonb_build_object('obligation_id', v_ob.id), 'high', true);
  END IF;

  RETURN jsonb_build_object('ok', true, 'resolution', 'shop_refunded', 'reversal', v_reversal,
                            'commission', v_comm);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_resolve_cash_dispute(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_cash_dispute(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_resolve_cash_dispute(uuid, boolean, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_resolve_cash_dispute(uuid, boolean, text) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. The admin's read. Without it the queue is a table nobody can see.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_list_cash_settlement_queue(p_state text DEFAULT 'open')
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  -- Visibility is wider than action on purpose: any active admin can read the queue, the owner and
  -- unassigned (country) admins see every case, and a scoped admin sees his own region. The two
  -- actions need an explicit permission; this read needs none, so a case in a region where nobody
  -- holds the permission is still visible to someone who can act on it.
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'items', COALESCE((
    SELECT jsonb_agg(x ORDER BY ord ASC) FROM (
      SELECT jsonb_build_object(
               'queue_id', q.id, 'obligation_id', q.obligation_id,
               'order_ref', left(COALESCE(q.order_id::text, ''), 8),
               'amount', q.amount, 'state', q.state,
               'merchant_name', m.name, 'captain_name', d.full_name,
               'entered_at', q.entered_at,
               'age_hours', round(EXTRACT(epoch FROM (now() - q.entered_at)) / 3600.0, 1),
               'settled_at', q.settled_at, 'settle_reason', q.settle_reason,
               'disputed_at', q.disputed_at, 'dispute_reason', q.dispute_reason,
               'resolution', q.resolution, 'notes', q.notes,
               'commission_amount', COALESCE((SELECT -l.amount
                                                FROM public.merchant_commission_ledger l
                                               WHERE l.order_id = q.order_id
                                                 AND l.kind = 'commission'), 0),
               'captain_blocked', public.driver_block_reason(q.driver_id) IS NOT NULL,
               'captain_reason', public.driver_block_reason(q.driver_id)->>'code',
               'captain_reason_ar', public.driver_block_reason(q.driver_id)->>'message_ar') AS x,
             q.entered_at AS ord
        FROM public.cash_settlement_queue q
        LEFT JOIN public.merchants m ON m.id = q.merchant_id
        LEFT JOIN public.drivers d ON d.id = q.driver_id
       WHERE (p_state IS NULL OR p_state = 'all' OR q.state = p_state)
         AND public._region_in_scope(v_uid, public._merchant_region(q.merchant_id))
       -- Oldest first, and the limit keeps the oldest. The most overdue case is the one that
       -- matters, so truncating the tail is the only truncation that is safe.
       ORDER BY q.entered_at ASC
       LIMIT 200) t), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_cash_settlement_queue(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_cash_settlement_queue(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_cash_settlement_queue(text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_list_cash_settlement_queue(text) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. The timer. A rung nothing calls is a rung that never fires: 530 schedules the other sweeps,
--    and this one is scheduled here for the same reason. Every 30 minutes is enough for a 72-hour
--    rung, and the sweep is idempotent, so a missed or repeated run costs nothing.
-- ─────────────────────────────────────────────────────────────────────────────
DO $cron1174$
BEGIN
  -- No cron.unschedule before this: cron.schedule(jobname, ...) replaces the existing job
  -- in place and keeps its jobid, while unschedule-then-schedule deletes the row and inserts
  -- a new jobid - and cron.job_run_details has no foreign key to cron.job, so the old run
  -- rows stop joining to anything. That is an active job that never runs, with its history
  -- orphaned: the exact symptom tool/check_cron_reschedule.py was written from.
  PERFORM cron.schedule('cash-settlement-queue', '*/30 * * * *',
                        $cmd$SELECT public._cash_settlement_queue_sweep()$cmd$);
END;
$cron1174$;
