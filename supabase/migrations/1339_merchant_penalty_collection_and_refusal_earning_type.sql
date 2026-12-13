-- 1339: the merchant's 20 gets a way to be collected, and a refusal stops being
-- booked as a trip.
--
-- Two rulings by Main, 9 Dec 2026 20:45 EET, on 1338 as it stands at 6da9e531.
--
-- 1. THE MERCHANT'S 20 GETS A WAY TO BE COLLECTED.
--    The debt shape is right and this file does not change it: merchant_penalties
--    holds an outstanding row until insurance exists, and no insurance balance is
--    invented here to debit. What was missing is any path that could ever collect
--    it - no list, no index, no admin door - and a debt nobody can see is not a
--    debt, it is a row. This file adds the way to see it: a partial index on the
--    outstanding state, and a view that carries the merchant's name and how long
--    the row has waited, oldest first. It adds one admin door that settles a named
--    penalty and records who settled it and when.
--
--    The wallet debit behind that door is a stub that refuses: it raises
--    INSURANCE_NOT_LIVE and names the list and the door in the message, so the
--    door exists before the balance does and the refusal is honest rather than a
--    silent no-op. Insurance must not be switched on before this path exists; that
--    is the same condition, not a later one.
--
--    Since the owner's 2026-12-12 11:26 decision («معلقة لحد إقرار التاجر،
--    واعتراضه لمراجعة أدمن»), 'outstanding' is reached only by execution - the
--    merchant's acknowledgement or an admin's accept after his objection
--    (1338). This file adds that review surface beside the collection door:
--    a disputed queue, an admin list, and admin_decide_merchant_penalty. A
--    pending or disputed row is refused by the settlement door
--    (NOT_OUTSTANDING), so nothing here can collect a claim the merchant
--    has not acknowledged and no admin has accepted.
--
-- 2. A REFUSAL IS NOT A TRIP.
--    1338 booked the cash-collected door refusal as driver_earnings.type = 'trip',
--    so a refusal reads as a trip everywhere earnings are counted by type: the
--    captain's own screen overstates his trips and the platform's trip count is
--    wrong. It gets its own type, 'refusal_fee', and every place that groups by
--    type is taught what it is in this same file - a new type that nothing groups
--    on is the same problem with a different name.
--
--    The places that group by driver_earnings.type, and what this file does:
--      * 617 get_driver_earnings_summary - trip_net (type = 'trip') stays trips
--        only; 'refusal_fee' joins 'total' and 'count'; a 'refusal_fees' line is
--        added so the money is visible on its own, and 'trip_count' so a screen
--        that wants a trip number has an honest one. Anchored replace, pinned to
--        the body 617 leaves (4444fa07 / 1520).
--      * 231 driver_dashboard_stats - today's and this week's earnings counted
--        type IN ('trip','bonus','tip'). Both refusal branches join them:
--        'refusal_fee' and 'cancellation_compensation'. The second one was already
--        missing before 1339 - the platform-borne refusal has never appeared in a
--        captain's today total - and leaving the two branches on different sides of
--        the same screen was the tell. Anchored replace, pinned to the body the
--        chain leaves at this point (ddb12ef9 / 2705), which is 231's body after
--        749's two anchored patches - not 231's body itself.
--      * 231 get_driver_performance - sums every driver_earnings row for the day,
--        week, month and balance with no type filter, so it needs nothing. Read
--        and left alone; that is why it is not in the patch list below.
--      * 851 driver_earnings.bucket (generated) - ELSE 'earnings', so
--        'refusal_fee' lands in 'earnings', which is right: he holds the cash.
--        Nothing to change; the test proves the bucket rather than assuming it.
--      * 1338 captain_report_customer_refused(uuid,text,boolean) - the write
--        itself, 'trip' to 'refusal_fee'. Anchored replace, pinned to the body
--        1338 leaves (a5937e2b / 12312).
--      * 1338's pgTAP file asserted type = 'trip' for that row. The assertion
--        moves to 'refusal_fee' with this file, because the behaviour is what
--        changed.
--      * 749 _driver_withdrawable_balance - the one function every balance
--        reader calls. It subtracts cash trip rows because the captain already
--        holds that money; a collected refusal_fee is the same shape (the
--        branch exists only when he took the cash at the door), so it is
--        subtracted unconditionally. Without this the rename alone made the
--        fee withdrawable on top of the cash in his hand - paid twice, less
--        only the commission debt. Anchored replace, pinned to the body 749
--        leaves (3414f4d1 / 406).
--      * 851 account_day_totals as 919 leaves it - its in_hand flag is the
--        same judgement for the day view, and it only knew cash trips. The
--        view is re-emitted with 919's sixth branch intact and refusal_fee
--        marked in_hand, guarded on the columns and branches 919 left.
--      * lib/features/driver/presentation/pages/driver_earnings_page.dart labels
--        an unknown type 'Adjustment'; the app patch that ships with this file
--        gives the row its own label in both languages.
--
-- Agent: arrival-penalty lane

-- ─────────── 1a. the way to find an outstanding penalty ───────────
-- The queue reads oldest first, and only the rows that are still owed. A partial
-- index is what keeps that read off a table that grows with every cancellation.
CREATE INDEX IF NOT EXISTS merchant_penalties_outstanding_idx
  ON public.merchant_penalties (state, created_at)
  WHERE state = 'outstanding';

COMMENT ON INDEX public.merchant_penalties_outstanding_idx IS
  '1339: the outstanding queue, oldest first. Without it an unpaid penalty is a row nobody can find, which is what a debt is not.';

-- Who settled it and why, beside the collected_at and collected_from that 1338
-- already left. Null until the row is settled.
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS collected_by uuid,
  ADD COLUMN IF NOT EXISTS settle_note text;

COMMENT ON COLUMN public.merchant_penalties.collected_by IS
  '1339: auth.uid() of the admin who settled this penalty, written by admin_settle_merchant_penalty. Null while outstanding.';
COMMENT ON COLUMN public.merchant_penalties.settle_note IS
  '1339: the admin''s note on the settlement, if any.';

-- security_invoker = true on purpose: the view can never be a way around the
-- table's own RLS. The table has no policies, so only the owner and service_role
-- read through it - which is who works the queue. An admin settles by id through
-- the door below, which is SECURITY DEFINER and guards itself.
CREATE OR REPLACE VIEW public.merchant_penalties_outstanding
WITH (security_invoker = true) AS
SELECT p.id,
       p.merchant_id,
       m.name AS merchant_name,
       m.owner_user_id,
       p.order_id,
       p.ride_id,
       p.driver_id,
       d.user_id AS driver_user_id,
       p.kind,
       p.amount,
       p.captain_share,
       p.platform_share,
       p.currency,
       p.reason,
       p.accepted_distance_km,
       p.created_at,
       (now() - p.created_at) AS outstanding_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
  LEFT JOIN public.drivers d ON d.id = p.driver_id
 WHERE p.state = 'outstanding';

COMMENT ON VIEW public.merchant_penalties_outstanding IS
  '1339: every merchant penalty still owed, with the merchant''s name and how long it has waited. Oldest first is the queue order; order by created_at.';

REVOKE ALL ON public.merchant_penalties_outstanding FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_outstanding TO service_role;

-- ─────────── 1b. the debit, which refuses until insurance is live ───────────
-- A stub that refuses is honest; a stub that returns quietly is a settlement that
-- did not happen. This is the one line that changes when the insurance wallet
-- exists, and until then it names what unblocks it, because a server rule that
-- blocks a person must name the surface that unblocks them.
CREATE OR REPLACE FUNCTION public._merchant_penalty_debit(p_penalty public.merchant_penalties)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'INSURANCE_NOT_LIVE: the merchant penalty debit has no balance to draw on yet, so % % for order % stays outstanding. It is listed in public.merchant_penalties_outstanding and settled through public.admin_settle_merchant_penalty; when the insurance wallet exists, this function is the one place that changes.',
    p_penalty.amount, p_penalty.currency, left(p_penalty.order_id::text, 8)
    USING ERRCODE = 'P0001';
END;
$function$;

COMMENT ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) IS
  '1339: the merchant penalty debit. A stub that refuses with INSURANCE_NOT_LIVE until the insurance balance exists - it never invents one.';

REVOKE ALL ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) FROM PUBLIC, anon, authenticated;

-- ─────────── 1c. the door ───────────
-- Settles one named penalty, records who and when, and refuses with a code the
-- screen can show instead of an error page. The debit runs first: if it refuses,
-- nothing is marked settled, so the row is never collected by a path that did not
-- collect anything.
CREATE OR REPLACE FUNCTION public.admin_settle_merchant_penalty(p_penalty_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- A party to the penalty does not settle it (security HOLD F1-a on
  -- #1899): the penalty's driver settling his own claim, or the shop's
  -- owner settling his own debt, is self-dealing in the money path. The
  -- check sits under the row lock, before any state answer, so a party
  -- learns nothing about the penalty's progress either. It moves no money
  -- today only because the debit stub refuses; the check must exist
  -- before that stub is replaced.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- Authority (owner ruling 2026-12-05, recorded in 1174): is_admin() alone
  -- is not authority to settle a shop's debt. Settling requires the
  -- financial permission scoped to the shop's region, plus the write scope
  -- every other admin money action uses; a scoped admin settles only
  -- inside his region (code-review HOLD H2 on #1899).
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;
  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  BEGIN
    PERFORM public._merchant_penalty_debit(v_row);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'INSURANCE_NOT_LIVE%' THEN
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'INSURANCE_NOT_LIVE',
        'penalty_id', v_row.id,
        'amount', v_row.amount,
        'currency', v_row.currency,
        'state', v_row.state,
        'detail', SQLERRM);
    END IF;
    RAISE;
  END;

  -- The UPDATE restates the state it read (security HOLD non-blocking
  -- note on #1899): the FOR UPDATE lock already serialises writers, and
  -- the restated guard keeps the collected stamp tied to an outstanding
  -- row even if a future edit loosens the lock.
  UPDATE public.merchant_penalties
     SET state = 'collected',
         collected_at = now(),
         collected_by = v_uid,
         collected_from = 'insurance_wallet',
         settle_note = p_note
   WHERE id = v_row.id AND state = 'outstanding';

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'SETTLED',
    'penalty_id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'amount', v_row.amount,
    'currency', v_row.currency,
    'settled_by', v_uid,
    'settled_at', now());
END;
$function$;

COMMENT ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) IS
  '1339: the admin door for one outstanding merchant penalty. Records who settled it and when; refuses with INSURANCE_NOT_LIVE while the debit has no balance, and leaves the row outstanding when it does.';

REVOKE ALL ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 1d. the admin review of a disputed penalty ───────────
-- The owner's 2026-12-12 11:26 decision: «واعتراضه لمراجعة أدمن» - the
-- merchant's objection goes to admin review. A disputed penalty is not in
-- the outstanding queue above and the settlement door refuses it
-- (NOT_OUTSTANDING): it becomes a collectible debt only if the admin
-- accepts, through the same one-time execution the merchant's own
-- acknowledgement uses (1338's _execute_merchant_penalty). A reject is
-- terminal and moves no money. The admin decides only what was objected
-- to: an un-objected penalty is the merchant's to acknowledge, and this
-- door answers NOT_DISPUTED rather than executing it over his silence.
CREATE INDEX IF NOT EXISTS merchant_penalties_disputed_idx
  ON public.merchant_penalties (state, objected_at)
  WHERE state = 'disputed';

COMMENT ON INDEX public.merchant_penalties_disputed_idx IS
  '1339: the admin review queue, oldest objection first.';

CREATE OR REPLACE VIEW public.merchant_penalties_pending_review
WITH (security_invoker = true) AS
SELECT p.id,
       p.merchant_id,
       m.name AS merchant_name,
       m.owner_user_id,
       p.order_id,
       p.ride_id,
       p.driver_id,
       d.user_id AS driver_user_id,
       p.kind,
       p.amount,
       p.captain_share,
       p.platform_share,
       p.currency,
       p.reason,
       p.accepted_distance_km,
       p.arrival_distance_m,
       p.objection_note,
       p.objected_at,
       p.created_at,
       (now() - p.objected_at) AS waiting_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
  LEFT JOIN public.drivers d ON d.id = p.driver_id
 WHERE p.state = 'disputed';

COMMENT ON VIEW public.merchant_penalties_pending_review IS
  '1339: every merchant penalty under admin review after the merchant objected, with his objection and how long it has waited. Oldest objection first is the queue order; order by objected_at.';

REVOKE ALL ON public.merchant_penalties_pending_review FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_pending_review TO service_role;

CREATE OR REPLACE FUNCTION public.admin_list_merchant_penalties(
  p_state text DEFAULT 'disputed', p_limit integer DEFAULT 50)
 RETURNS TABLE (id uuid, merchant_id uuid, merchant_name text, order_id uuid,
                driver_id uuid, amount numeric, captain_share numeric,
                platform_share numeric, currency text, state text, reason text,
                accepted_distance_km numeric, arrival_distance_m numeric,
                objection_note text, objected_at timestamptz, created_at timestamptz,
                owner_user_id uuid, driver_user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN;
  END IF;
  -- Visibility follows 1174's read: any active admin may read the queue,
  -- but a scoped admin sees his own region only - the split and the
  -- objection notes in these rows are not every region's to read (H2).
  -- owner_user_id and driver_user_id ride along so the reviewing admin can
  -- see a circular claim (both sides one user) before deciding it (F1-b).
  RETURN QUERY
    SELECT p.id, p.merchant_id, m.name, p.order_id, p.driver_id, p.amount,
           p.captain_share, p.platform_share, p.currency, p.state, p.reason,
           p.accepted_distance_km, p.arrival_distance_m, p.objection_note,
           p.objected_at, p.created_at, m.owner_user_id, d.user_id
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN public.drivers d ON d.id = p.driver_id
     WHERE p.state = p_state
       AND public._region_in_scope(auth.uid(), public._merchant_region(p.merchant_id))
     ORDER BY COALESCE(p.objected_at, p.created_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_merchant_penalties(text, integer) IS
  '1339: the admin penalty queue by state (disputed by default), with the evidence and the merchant objection the decision rests on. Non-admins see an empty list.';

REVOKE ALL ON FUNCTION public.admin_list_merchant_penalties(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_penalties(text, integer) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.admin_decide_merchant_penalty(
  p_penalty_id uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_short text;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- NULL is named explicitly: `p_decision NOT IN (...)` is NULL for a NULL
  -- decision, so the guard was bypassed and execution fell through to the
  -- reject branch - a malformed call terminally rejected the claim
  -- (code-review HOLD H1 on #1899).
  IF p_decision IS NULL OR p_decision NOT IN ('accept', 'reject') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION',
                              'decision', p_decision);
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- A party to the penalty does not decide it (security HOLD F1-a on
  -- #1899). An admin who is the penalty's driver accepting his own
  -- disputed claim is the self-execution the acknowledgement door refuses,
  -- returning through the decision door for anyone holding both roles; an
  -- admin who owns the shop deciding his own penalty is the same conflict
  -- from the other side. Under the row lock, before any state answer.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- Authority (owner ruling 2026-12-05, recorded in 1174): ruling on a
  -- captain's debt requires the resolve permission scoped to the shop's
  -- region, plus the write scope; is_admin() alone is not authority (H2).
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('ESCALATION_RESOLVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'ESCALATION_RESOLVE');
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'executed_at', v_row.executed_at);
  END IF;
  IF v_row.state = 'rejected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_DECIDED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'decided_by', v_row.decided_by, 'decided_at', v_row.decided_at);
  END IF;
  IF v_row.state = 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  IF p_decision = 'accept' THEN
    RETURN public._execute_merchant_penalty(v_row.id, v_uid, 'admin_accept', p_note);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'rejected', decided_at = now(), decided_by = v_uid,
         decision_note = p_note
   WHERE id = v_row.id AND state = 'disputed';

  v_short := right(v_row.order_id::text, 6);
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         'اعتراضك على الغرامة اتقبل',
         'الإدارة راجعت غرامة الطلب ' || v_short || ' وقررت رفضها. مفيش مبلغ مستحق عليك في الغرامة دي.',
         'order',
         jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_rejected',
                            'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                            'state', 'rejected'),
         'normal', true
    FROM public.merchants m WHERE m.id = v_row.merchant_id;

  IF v_row.driver_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT d.user_id,
           'قرار الإدارة في تعويض الطلب',
           'الإدارة راجعت غرامة الطلب ' || v_short || ' وقررت رفضها، فمفيش تعويض هيتحسب على الطلب ده.',
           'order',
           jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_rejected',
                              'penalty_id', v_row.id, 'amount', v_row.captain_share,
                              'state', 'rejected'),
           'normal', true
      FROM public.drivers d WHERE d.id = v_row.driver_id;
  END IF;

  PERFORM public.write_audit('MERCHANT_PENALTY_REJECTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'decided_by', v_uid,
                       'decision_note', p_note));

  RETURN jsonb_build_object('ok', true, 'code', 'REJECTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'amount', v_row.amount, 'currency', v_row.currency,
                            'state', 'rejected', 'decided_by', v_uid,
                            'decided_at', now());
END;
$function$;

COMMENT ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) IS
  '1339: the admin decision on a disputed merchant penalty. Accept executes it exactly once (captain credited, debt outstanding); reject records the decision and moves no money. Refuses non-admins, un-objected penalties, and second decisions by name.';

REVOKE ALL ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_merchant_penalty(uuid, text, text) TO authenticated, postgres, service_role;

-- ─────────── 2a. the type ───────────
-- The full 849 set plus one. 849 already widened this check once for
-- cancellation_compensation; re-adding that set with 'refusal_fee' appended keeps
-- it a superset, so no row that exists today can fail the new constraint.
ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
  CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                           'withdrawal'::text, 'adjustment'::text,
                           'cancellation_compensation'::text, 'refusal_fee'::text]));

-- ─────────── 2b. the four bodies that group by type or subtract cash in hand ───────────
-- Anchored replaces, each pinned to the body the chain leaves, each refusing
-- unless the anchor occurs exactly once, each postchecked by re-reading the
-- installed body. A body that does not match the pin is a body this file was not
-- written against, and patching it anyway is how a rollback lands on the wrong
-- text later.
--
-- THE PIN IS THE BODY THE CHAIN HAS HERE, NOT THE BODY THE FILE THAT DEFINED THE
-- FUNCTION LEFT. For (b) those are two different bodies: 231 defines it and 749
-- patches it, so the chain's body at 1339 is 749's. A pin taken from the defining
-- file refuses on every head - correctly, and uselessly - and the refusal reads
-- like a broken database instead of a wrong ancestor. When a body is patched
-- between its definition and this file, the pin comes from the last patcher.
DO $patch$
DECLARE
  v_def text;
  v_new text;
  v_md5 text;
  v_len integer;
  v_n integer;
  -- the cash-collected refusal, which 1338 books as a trip
  c_old constant text := $lit$(v_driver, v_ride, p_order_id, 'trip', v_fee - v_commission, 'EGP',$lit$;
  c_new constant text := $lit$(v_driver, v_ride, p_order_id, 'refusal_fee', v_fee - v_commission, 'EGP',$lit$;
  -- the captain's dashboard: today and this week
  d_old constant text := $lit$IN ('trip','bonus','tip')$lit$;
  d_new constant text := $lit$IN ('trip','bonus','tip','refusal_fee','cancellation_compensation')$lit$;
  -- the earnings summary: the two lists that make up total and count
  s_old constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment')$lit$;
  s_new constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment', 'refusal_fee')$lit$;
  s_net constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),$lit$;
  s_net_new constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),
    'refusal_fees', COALESCE(sum(amount) FILTER (WHERE type = 'refusal_fee'), 0),
    'trip_count', count(*) FILTER (WHERE type = 'trip'),$lit$;
  -- the withdrawable balance: cash already in hand is not withdrawable again
  w_old constant text := $lit$       - COALESCE(SUM(CASE WHEN de.type = 'trip'
                            AND (o.payment_method = 'cash' OR r.payment_method = 'cash')
                           THEN de.amount ELSE 0 END), 0)$lit$;
  w_new constant text := $lit$       - COALESCE(SUM(CASE WHEN de.type = 'refusal_fee'
                            OR (de.type = 'trip'
                                AND (o.payment_method = 'cash' OR r.payment_method = 'cash'))
                           THEN de.amount ELSE 0 END), 0)$lit$;
BEGIN
  -- (a) 1338's 3-arg refusal report: the write itself
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312 THEN
    RAISE EXCEPTION '1339: captain_report_customer_refused is md5 % length %, not the body 1338 leaves (a5937e2b / 12312); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339: the trip booking for a collected refusal occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  v_new := replace(v_def, c_old, c_new);
  EXECUTE v_new;

  -- (b) driver_dashboard_stats, 231's body as 749 leaves it: today's and this
  --     week's earnings
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ddb12ef98f88a6397a031e6b0c3c5c25' OR v_len IS DISTINCT FROM 2705 THEN
    RAISE EXCEPTION '1339: driver_dashboard_stats is md5 % length %, not the body 749 leaves (ddb12ef9 / 2705 = 231''s body after 749''s patches); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, d_old, ''))) / length(d_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339: the today/week earnings filter occurs % times in driver_dashboard_stats, expected exactly 2', v_n;
  END IF;
  v_new := replace(v_def, d_old, d_new);
  EXECUTE v_new;

  -- (c) 617 get_driver_earnings_summary: total and count, plus its own lines
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4444fa07682ff31a89d27c53ab57139a' OR v_len IS DISTINCT FROM 1520 THEN
    RAISE EXCEPTION '1339: get_driver_earnings_summary is md5 % length %, not the body 617 leaves (4444fa07 / 1520); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, s_old, ''))) / length(s_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339: the total/count type list occurs % times in get_driver_earnings_summary, expected exactly 2', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, s_net, ''))) / length(s_net);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339: the trip_net line occurs % times in get_driver_earnings_summary, expected exactly 1', v_n;
  END IF;
  v_new := replace(replace(v_def, s_old, s_new), s_net, s_net_new);
  EXECUTE v_new;

  -- (d) 749 _driver_withdrawable_balance: a collected refusal fee is cash in
  --     the captain's hand, exactly like a cash trip fare. The refusal_fee
  --     row is only written on the collected branch, so it is subtracted
  --     unconditionally - the order's payment_method says how the order was
  --     priced, not whether he took this fee at the door. The amount
  --     subtracted is the earning row itself (fee less commission), so the
  --     collected refusal contributes zero to the withdrawable balance and
  --     the commission debt posted beside it is the only thing that moves.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '3414f4d1430f2ca5bb158f1e8e2b3e53' OR v_len IS DISTINCT FROM 406 THEN
    RAISE EXCEPTION '1339: _driver_withdrawable_balance is md5 % length %, not the body 749 leaves (3414f4d1 / 406); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, w_old, ''))) / length(w_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339: the cash-in-hand subtraction occurs % times in _driver_withdrawable_balance, expected exactly 1', v_n;
  END IF;
  v_new := replace(v_def, w_old, w_new);
  EXECUTE v_new;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '61c70576438b5ee38d455f2f57c78f23' OR v_len IS DISTINCT FROM 467 THEN
    RAISE EXCEPTION '1339: the patched _driver_withdrawable_balance is md5 % length %, not the body this file installs (61c70576 / 467)', v_md5, v_len;
  END IF;
END
$patch$;

-- ─────────── 2c. the day view: refusal_fee is money in hand ───────────
-- 851's account_day_totals, as 919 re-emitted it with the direct-payment
-- branch, flags a captain row in_hand only for a cash trip. A collected
-- refusal_fee is the same money in the same hand, so the day view must say
-- so or حركة اليوم and the withdrawable balance disagree by the fee. The
-- view is re-emitted whole (a viewdef anchor would be written against
-- Postgres's normalised text, not 919's), guarded first on the shape 919
-- left: the ten columns in order, all six branches, and no refusal_fee yet.
DO $view_guard$
DECLARE v_def text; v_cols text; v_t text;
BEGIN
  IF to_regclass('public.account_day_totals') IS NULL THEN
    RAISE EXCEPTION '1339: account_day_totals is missing; 851 and 919 must land before this file';
  END IF;
  SELECT string_agg(column_name, ',' ORDER BY ordinal_position) INTO v_cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'account_day_totals';
  IF v_cols IS DISTINCT FROM 'account_type,account_id,day,bucket,kind,in_hand,added,deducted,net,entries' THEN
    RAISE EXCEPTION '1339: account_day_totals has unexpected columns: %; refusing to replace a view this file does not recognise', v_cols;
  END IF;
  v_def := pg_get_viewdef('public.account_day_totals'::regclass);
  FOREACH v_t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                             'order_direct_payments','driver_earnings','driver_commission_ledger'] LOOP
    IF position(v_t IN v_def) = 0 THEN
      RAISE EXCEPTION '1339: account_day_totals does not read % - not the view 919 leaves; refusing to replace it', v_t;
    END IF;
  END LOOP;
  IF position('refusal_fee' IN v_def) > 0 THEN
    RAISE EXCEPTION '1339: account_day_totals already knows refusal_fee; refusing to re-emit a view another file already taught';
  END IF;
END
$view_guard$;

CREATE OR REPLACE VIEW public.account_day_totals AS
WITH rows_ AS (
  SELECT 'merchant'::text AS account_type, l.merchant_id AS account_id, l.created_at, l.bucket,
         l.entry_type AS kind,
         CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END AS amt,
         false AS in_hand
    FROM public.merchant_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_cash_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_commission_ledger l
  UNION ALL
  -- 919's sixth branch, carried verbatim: a confirmed direct payment on a
  -- delivered order, the same predicate and amount earnings_direct uses.
  SELECT 'merchant', d.merchant_id, COALESCE(d.confirmed_at, d.created_at), 'earnings',
         'direct_payment', o.subtotal, false
    FROM public.order_direct_payments d
    JOIN public.orders o ON o.id = d.order_id
   WHERE d.state = 'confirmed' AND o.status = 'delivered'
  UNION ALL
  -- 1339: a refusal_fee row exists only when the captain collected the fee in
  -- cash at the door, so it is in hand unconditionally, like a cash trip.
  SELECT 'captain', e.driver_id, COALESCE(e.created_at, now()), e.bucket, e.type, e.amount,
         (e.type = 'refusal_fee'
          OR (e.type = 'trip' AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                               OR lower(COALESCE(r.payment_method, '')) = 'cash')))
    FROM public.driver_earnings e
    LEFT JOIN public.orders o ON o.id = e.order_id
    LEFT JOIN public.rides  r ON r.id = e.ride_id
  UNION ALL
  SELECT 'captain', l.driver_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.driver_commission_ledger l
)
SELECT account_type,
       account_id,
       (created_at AT TIME ZONE 'Africa/Cairo')::date AS day,
       bucket,
       kind,
       in_hand,
       COALESCE(sum(amt) FILTER (WHERE amt > 0), 0)::numeric(14,2)  AS added,
       COALESCE(-sum(amt) FILTER (WHERE amt < 0), 0)::numeric(14,2) AS deducted,
       COALESCE(sum(amt), 0)::numeric(14,2)                         AS net,
       count(*)::integer                                            AS entries
  FROM rows_
 GROUP BY account_type, account_id, (created_at AT TIME ZONE 'Africa/Cairo')::date, bucket, kind, in_hand;

REVOKE ALL ON public.account_day_totals FROM PUBLIC, anon, authenticated;

-- ─────────── 3. postcheck: the file proves what it did ───────────
DO $post$
DECLARE
  v_def text;
  v_bucket text;
BEGIN
  IF to_regclass('public.merchant_penalties_outstanding') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_outstanding is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_outstanding_idx') THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_outstanding_idx is missing';
  END IF;
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty is missing';
  END IF;
  IF position('INSURANCE_NOT_LIVE' in pg_get_functiondef('public._merchant_penalty_debit(public.merchant_penalties)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the penalty debit no longer refuses with INSURANCE_NOT_LIVE, so a settlement would mark a row collected without collecting it';
  END IF;

  -- the admin review surface of the 2026-12-12 decision: queue, list, decide
  IF to_regclass('public.merchant_penalties_pending_review') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_pending_review is missing, so a disputed penalty has no queue';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_disputed_idx') THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_disputed_idx is missing';
  END IF;
  IF to_regprocedure('public.admin_decide_merchant_penalty(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: admin_decide_merchant_penalty is missing, so an objection has no decision door';
  END IF;
  IF to_regprocedure('public.admin_list_merchant_penalties(text,integer)') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: admin_list_merchant_penalties is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_decide_merchant_penalty(uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_merchant_penalties(text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1339 postcheck: anon can execute an admin penalty door';
  END IF;
  IF has_table_privilege('authenticated', 'public.merchant_penalties_pending_review', 'SELECT')
     OR has_table_privilege('anon', 'public.merchant_penalties_pending_review', 'SELECT') THEN
    RAISE EXCEPTION '1339 postcheck: a client role can select the pending-review view, split included';
  END IF;
  -- the settle door still refuses anything that is not outstanding, which is
  -- what keeps a pending or disputed row uncollectible
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid,text)'::regprocedure);
  IF position('NOT_OUTSTANDING' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty no longer refuses non-outstanding rows, so a pending penalty could be collected';
  END IF;
  -- the admin money doors carry the 1174 authority pair, not bare
  -- is_admin(): a region-scoped admin settling or ruling outside his
  -- region is the failure the 2026-12-05 ruling exists to prevent
  IF position('FINANCIAL_SETTLEMENT_APPROVE' in v_def) = 0
     OR position('_admin_write_scope' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty lost its permission-plus-write-scope authority, so any admin can settle any region''s penalty';
  END IF;
  v_def := pg_get_functiondef('public.admin_decide_merchant_penalty(uuid,text,text)'::regprocedure);
  IF position('ESCALATION_RESOLVE' in v_def) = 0
     OR position('_admin_write_scope' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_decide_merchant_penalty lost its permission-plus-write-scope authority, so any admin can rule on any region''s penalty';
  END IF;
  -- a NULL decision is refused by name: the bare NOT IN guard is NULL for
  -- NULL and falls through to the reject branch
  IF position('p_decision IS NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_decide_merchant_penalty no longer refuses a NULL decision explicitly, so a malformed call can terminally reject a claim';
  END IF;
  v_def := pg_get_functiondef('public.admin_list_merchant_penalties(text,integer)'::regprocedure);
  IF position('_region_in_scope' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_list_merchant_penalties no longer filters by region scope, so a scoped admin reads every region''s splits and objections';
  END IF;
  -- a party to the penalty neither decides nor settles it: the driver
  -- accepting his own claim through the decision door is the
  -- self-execution the acknowledgement door refuses
  v_def := pg_get_functiondef('public.admin_decide_merchant_penalty(uuid,text,text)'::regprocedure);
  IF position('PARTY_FORBIDDEN' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_decide_merchant_penalty no longer refuses a party admin, so a driver-admin can accept his own claim';
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid,text)'::regprocedure);
  IF position('and state = ''outstanding''' in lower(v_def)) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty no longer restates state = outstanding in its final UPDATE, so the collected stamp is not tied to the state it read';
  END IF;
  IF position('PARTY_FORBIDDEN' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty no longer refuses a party admin, so a party can settle his own penalty once the debit goes live';
  END IF;
  -- the review surfaces expose both parties' user ids, so a circular
  -- claim (owner == driver) is visible to the admin asked to decide it
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'merchant_penalties_pending_review'
                    AND column_name = 'driver_user_id') THEN
    RAISE EXCEPTION '1339 postcheck: the pending-review queue no longer exposes driver_user_id, so a circular claim is invisible to its reviewer';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'driver_earnings_type_check'
       AND conrelid = 'public.driver_earnings'::regclass
       AND pg_get_constraintdef(oid) LIKE '%refusal_fee%') THEN
    RAISE EXCEPTION '1339 postcheck: driver_earnings_type_check does not accept refusal_fee';
  END IF;

  -- The bucket is generated from the type; if 851's expression ever stops falling
  -- through to 'earnings', a refusal fee would land in a bucket nobody reads.
  SELECT pg_get_expr(adbin, adrelid) INTO v_bucket
    FROM pg_attrdef WHERE adrelid = 'public.driver_earnings'::regclass
     AND adnum = (SELECT attnum FROM pg_attribute
                   WHERE attrelid = 'public.driver_earnings'::regclass AND attname = 'bucket');
  IF v_bucket IS NULL OR position('cancellation_compensation' in v_bucket) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the driver_earnings bucket expression is %, not the one 851 leaves; a new type cannot be shown to land in earnings', COALESCE(v_bucket, 'null');
  END IF;

  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF position('''refusal_fee''' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the collected-refusal earning is still not refusal_fee';
  END IF;
  IF position('p_order_id, ''trip'', v_fee - v_commission' in v_def) > 0 THEN
    RAISE EXCEPTION '1339 postcheck: the collected-refusal earning is still booked as a trip';
  END IF;

  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  IF position('refusal_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: driver_dashboard_stats does not count refusal_fee, so a fee the captain was paid would vanish from today';
  END IF;
  IF position('cancellation_compensation' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: driver_dashboard_stats does not count cancellation_compensation, so the refusal the platform pays for would still vanish from today';
  END IF;

  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  IF position('refusal_fees' in v_def) = 0 OR position('trip_count' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: get_driver_earnings_summary has no refusal_fees or trip_count line';
  END IF;
  IF position('FILTER (WHERE type = ''trip''), 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: trip_net no longer counts trips only';
  END IF;

  -- The cash-in-hand readers: if either misses refusal_fee, a collected fee
  -- is withdrawable (or shown as not in hand) on top of the cash itself.
  v_def := pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure);
  IF position('''refusal_fee''' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: _driver_withdrawable_balance does not subtract refusal_fee, so a captain could withdraw cash he already holds';
  END IF;
  v_def := pg_get_viewdef('public.account_day_totals'::regclass);
  IF position('refusal_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: account_day_totals does not mark refusal_fee in_hand';
  END IF;
  IF position('order_direct_payments' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: account_day_totals lost 919''s direct-payment branch';
  END IF;
  IF has_table_privilege('anon', 'public.account_day_totals', 'SELECT')
     OR has_table_privilege('authenticated', 'public.account_day_totals', 'SELECT') THEN
    RAISE EXCEPTION '1339 postcheck: a client role can select the day view';
  END IF;
END
$post$;
