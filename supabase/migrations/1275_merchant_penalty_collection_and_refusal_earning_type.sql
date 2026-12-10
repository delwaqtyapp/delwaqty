-- 1275: the merchant's 20 becomes collectable, a penalty can be contested, and a
-- refusal stops being booked as a trip.
--
-- Rulings by Main, 9 Dec 2026 20:45 EET and 10 Dec 2026 10:21 EET, on 1274 as it
-- stands at 6da9e531.
--
-- 1. THE MERCHANT'S 20 BECOMES COLLECTABLE, AND CONTESTABLE.
--    1274 wrote the debt correctly and left it with nowhere to go: a row in
--    merchant_penalties with state 'outstanding' that nothing could move, no
--    platform-side surface that could see it, and one reader - merchant_my_penalties -
--    that shows a merchant what he owes and gives him, an admin, and an appeal
--    nowhere to stand. The debt shape is not changed here and no insurance balance
--    is invented: the collection draws on the merchant's own insurance balance,
--    which is the route the owner named on 9 December.
--
--    This file adds:
--      * the way to find an outstanding penalty: a partial index on the state, and
--        a view that carries the shop's name, the order, the reason and how long
--        the row has waited;
--      * admin_merchant_penalties_outstanding(), the platform-side list across
--        merchants, so the queue the view describes has a caller;
--      * _merchant_penalty_debit(), the debit itself: it takes the amount from
--        merchant_insurance_accounts and writes a merchant_insurance_ledger row of
--        its own kind, so the money that left has a row that names itself;
--      * admin_settle_merchant_penalty(), the door: it moves the row to
--        'collected' with collected_from, collected_at and collected_by, and it
--        runs the debit before any state change, so a refused debit cannot leave a
--        row reading as paid;
--      * merchant_appeal_penalty() and admin_waive_merchant_penalty(), the appeal
--        the owner accepted on 6 December: a merchant can contest, an admin can
--        cancel, and cancelling moves the row to 'waived' with the reason recorded
--        and the merchant told.
--
--    WHAT THIS REPLACES. The first version of this file shipped the debit as a stub
--    that raised INSURANCE_NOT_LIVE, on the 20:45 instruction that the debit could
--    "be a stub that refuses until insurance is live". That instruction is
--    superseded: 10 Dec 10:21, "he wants insurance satisfiable before it is ever
--    switched on, not after". A stub that refuses until the switch is a debt that
--    only becomes collectable on the day the switch is flipped, which is the
--    optimism this is meant to remove. The stub is gone; the debit debits.
--
--    THE SWITCH IS NOT THE GATE HERE, AND THAT IS DELIBERATE. Every other merchant
--    insurance money path reads _merchant_insurance_enabled() (1227, 1235), and
--    this one does not. The reason is that the switch governs whether the platform
--    offers the merchant cover; it does not govern whether the merchant owes 20 for
--    cancelling after a captain had arrived, an event with nothing to do with
--    insurance. The gate that applies here is the balance: no money in the account,
--    no collection, and the row stays outstanding with the shortfall named. In
--    practice no merchant carries a balance while the switch is off - top-ups are
--    blocked by 1227's trigger - so nothing is bypassed by this choice; what it
--    buys is that turning the switch on is not the precondition for a debt to be
--    payable.
--
--    THE PLATFORM'S 5 IS RECOGNISED WHEN THE 20 IS COLLECTED, AND NOT BEFORE.
--    The owner decided the 20 splits 15 to the captain and 5 to the platform. The
--    captain's 15 is paid at the cancel, by 1274. The 5 was recorded only as a column
--    on the debt row, so the platform was out the 15 with no receivable anywhere and a
--    collected penalty could not be told from a refund in the balance ledger. This file
--    writes the 5 as a platform_commissions row of its own reference_type,
--    'merchant_penalty', in the same transaction as the debit: at collection, not at
--    the cancel, because until the money is taken the platform has earned nothing and a
--    computed commission on an outstanding debt is a receivable that may never be paid.
--    currency is passed explicitly as 'EGP' rather than left to the column default: the
--    default was 'SAR' until 227 changed it to EGP, and a revenue row that depends on a
--    default is one migration away from booking riyals on Egyptian money.
--
--    WHAT IS NOT AUTOMATIC. Nothing collects a penalty when the insurance switch is
--    turned on. There is no trigger, no sweep and no job. The row becomes payable the
--    moment a balance exists, the queue makes it visible, and an admin collects it from
--    that queue. "Debited from the insurance balance once insurance is live" reads as
--    automatic and it is not, so this paragraph exists to keep the build and the
--    expectation the same sentence.
--
-- 2. A REFUSAL IS NOT A TRIP.
--    1274 booked the cash-collected door refusal as driver_earnings.type = 'trip',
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
--        missing before 1275 - the platform-borne refusal has never appeared in a
--        captain's today total - and leaving the two branches on different sides of
--        the same screen was the tell. Anchored replace, pinned to the body 231
--        leaves (5d38c1c6 / 2395).
--      * 231 get_driver_performance - sums every driver_earnings row for the day,
--        week, month and balance with no type filter, so it needs nothing. Read
--        and left alone; that is why it is not in the patch list below.
--      * 851 driver_earnings.bucket (generated) - ELSE 'earnings', so
--        'refusal_fee' lands in 'earnings', which is right: he holds the cash.
--        Nothing to change; the test proves the bucket rather than assuming it.
--      * 1274 captain_report_customer_refused(uuid,text,boolean) - the write
--        itself, 'trip' to 'refusal_fee'. Anchored replace, pinned to the body
--        1274 leaves (e9e02622 / 11931).
--      * 1274's pgTAP file asserted type = 'trip' for that row. The assertion
--        moves to 'refusal_fee' with this file, because the behaviour is what
--        changed.
--      * lib/features/driver/presentation/pages/driver_earnings_page.dart labels
--        an unknown type 'Adjustment'; the app patch that ships with this file
--        gives the row its own label in both languages.
--
-- THE TEST HAS NOT RUN. There is no Postgres in the lane's sandbox, so nothing in
-- supabase/tests/1275_* has executed. The guards below prove the files parse and
-- that the anchored replaces match the bodies they were written against; the pgTAP
-- job is the first execution.
--
-- Agent: arrival-penalty lane

-- ─────────── 1a. the way to find an outstanding penalty ───────────
-- The queue reads oldest first, and only the rows that are still owed. A partial
-- index is what keeps that read off a table that grows with every cancellation.
CREATE INDEX IF NOT EXISTS merchant_penalties_outstanding_idx
  ON public.merchant_penalties (state, created_at)
  WHERE state = 'outstanding';

COMMENT ON INDEX public.merchant_penalties_outstanding_idx IS
  '1275: the outstanding queue, oldest first. Without it an unpaid penalty is a row nobody can find, which is what a debt is not.';

-- Who settled it, and what the merchant said when he contested it. 1274 already
-- left collected_at and collected_from; these are the rest of the record.
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS collected_by uuid,
  ADD COLUMN IF NOT EXISTS settle_note text,
  ADD COLUMN IF NOT EXISTS appealed_at timestamptz,
  ADD COLUMN IF NOT EXISTS appeal_reason text,
  ADD COLUMN IF NOT EXISTS waived_at timestamptz,
  ADD COLUMN IF NOT EXISTS waived_by uuid,
  ADD COLUMN IF NOT EXISTS waive_reason text;

COMMENT ON COLUMN public.merchant_penalties.collected_by IS
  '1275: auth.uid() of the admin who collected this penalty. Null until collected.';
COMMENT ON COLUMN public.merchant_penalties.settle_note IS
  '1275: the admin''s note on the collection, if any.';
COMMENT ON COLUMN public.merchant_penalties.appealed_at IS
  '1275: when the merchant contested this penalty, written by merchant_appeal_penalty. Null if he never did.';
COMMENT ON COLUMN public.merchant_penalties.appeal_reason IS
  '1275: what the merchant said, in his words.';
COMMENT ON COLUMN public.merchant_penalties.waived_at IS
  '1275: when an admin cancelled this penalty, written by admin_waive_merchant_penalty.';
COMMENT ON COLUMN public.merchant_penalties.waived_by IS
  '1275: auth.uid() of the admin who cancelled it.';
COMMENT ON COLUMN public.merchant_penalties.waive_reason IS
  '1275: why it was cancelled, required by the door that cancels it.';

-- security_invoker = true on purpose: the view can never be a way around the
-- table's own RLS. The table has no policies, so only the owner and service_role
-- read through it. Admins read the queue through admin_merchant_penalties_outstanding()
-- below, which is SECURITY DEFINER and guards itself.
CREATE OR REPLACE VIEW public.merchant_penalties_outstanding
WITH (security_invoker = true) AS
SELECT p.id,
       p.merchant_id,
       m.name AS merchant_name,
       m.owner_user_id,
       p.order_id,
       p.ride_id,
       p.driver_id,
       p.kind,
       p.amount,
       p.captain_share,
       p.platform_share,
       p.currency,
       p.reason,
       p.accepted_distance_km,
       p.appealed_at,
       p.appeal_reason,
       p.created_at,
       (now() - p.created_at) AS outstanding_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
 WHERE p.state = 'outstanding';

COMMENT ON VIEW public.merchant_penalties_outstanding IS
  '1275: every merchant penalty still owed, with the merchant''s name, the order, the reason, the appeal if there is one, and how long it has waited. Oldest first is the queue order.';

REVOKE ALL ON public.merchant_penalties_outstanding FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_outstanding TO service_role;

-- ─────────── 1b. the ledger learns a debit that names itself ───────────
-- A penalty taken from the insurance balance must not read as an 'adjust'. 749's
-- four kinds are topup, withdraw, refund_payout and adjust; a penalty is none of
-- them, and a row that says 'adjust' cannot be told from a correction. This is the
-- same rule the owner gave for the refusal fee: give it its own type rather than
-- filing it under one that means something else.
--
-- The check is dropped by definition rather than by name, because the name is
-- Postgres's to choose and a wrong name here would leave the old check in place and
-- fail on the first collection instead of at apply time.
DO $kind$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname
             FROM pg_constraint
            WHERE conrelid = 'public.merchant_insurance_ledger'::regclass
              AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%topup%'
  LOOP
    EXECUTE format('ALTER TABLE public.merchant_insurance_ledger DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$kind$;

ALTER TABLE public.merchant_insurance_ledger
  ADD CONSTRAINT merchant_insurance_ledger_kind_check
  CHECK (kind = ANY (ARRAY['topup'::text, 'withdraw'::text, 'refund_payout'::text,
                           'adjust'::text, 'penalty'::text]));

-- ─────────── 1c. the platform's 5 gets a home ───────────
-- The reference_type check names five kinds and a penalty is not one of them. It is
-- widened here rather than written into an existing kind, for the same reason the
-- refusal fee got its own earning type: a row that says 'order' when it is a penalty
-- cannot be told from a commission on an order, and every report that groups by
-- reference_type would count it as one.
ALTER TABLE public.platform_commissions
  DROP CONSTRAINT IF EXISTS platform_commissions_reference_type_check;
ALTER TABLE public.platform_commissions
  ADD CONSTRAINT platform_commissions_reference_type_check
  CHECK (reference_type = ANY (ARRAY['order'::text, 'order_driver'::text, 'ride'::text,
                                     'service_booking'::text, 'pos_sale'::text,
                                     'merchant_penalty'::text]));

-- ─────────── 1d. the debit ───────────
-- The one place the money leaves. It refuses with a named code and moves nothing:
-- a debit that half-happens is worse than one that refuses, because the penalty row
-- would then say collected while the balance still holds the money.
--
-- The order_id on the ledger row is what makes this collectable once and only once:
-- merchant_insurance_ledger_order_kind_uidx is UNIQUE on (order_id, kind) where
-- order_id is not null. The guard below reads that row before touching the balance,
-- because ON CONFLICT DO NOTHING on the insert would otherwise let a second call
-- debit the balance with no second ledger row - the exact defect 749's F2 fix
-- removed from the refund path.
CREATE OR REPLACE FUNCTION public._merchant_penalty_debit(p_penalty public.merchant_penalties)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_balance numeric(12,2);
  v_after numeric(12,2);
  v_owner uuid;
BEGIN
  IF p_penalty.state <> 'outstanding' THEN
    RAISE EXCEPTION 'NOT_OUTSTANDING: penalty % is %, so there is nothing to debit',
      p_penalty.id, p_penalty.state USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
              WHERE order_id = p_penalty.order_id AND kind = 'penalty') THEN
    RAISE EXCEPTION 'ALREADY_COLLECTED: order % already carries a penalty debit, so a second one would take the money twice',
      left(p_penalty.order_id::text, 8) USING ERRCODE = 'P0001';
  END IF;

  SELECT balance INTO v_balance
    FROM public.merchant_insurance_accounts
   WHERE merchant_id = p_penalty.merchant_id
     FOR UPDATE;
  v_balance := COALESCE(v_balance, 0);

  IF v_balance < p_penalty.amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_INSURANCE_BALANCE: the shop''s insurance balance is % %, the penalty is % %, short by % %',
      v_balance, p_penalty.currency, p_penalty.amount, p_penalty.currency,
      round(p_penalty.amount - v_balance, 2), p_penalty.currency
      USING ERRCODE = 'P0001';
  END IF;

  v_after := v_balance - p_penalty.amount;

  UPDATE public.merchant_insurance_accounts
     SET balance = v_after, updated_at = now()
   WHERE merchant_id = p_penalty.merchant_id;

  INSERT INTO public.merchant_insurance_ledger
    (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES
    (p_penalty.merchant_id, 'penalty', p_penalty.order_id, -p_penalty.amount, v_after,
     'merchant penalty ' || p_penalty.kind || ' - order ' || left(p_penalty.order_id::text, 8),
     auth.uid());

  -- The platform's share, recognised here because here is where the money is taken.
  -- gross is the whole 20 the merchant paid, commission is the platform's 5, net is
  -- the 15 that had already gone to the captain at the cancel. member_id is the
  -- merchant's owner, the user the money came from, which is what that column holds
  -- on the door-refusal path too. The unique (reference_type, reference_id) is what
  -- makes this once per penalty rather than once per call.
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = p_penalty.merchant_id;
  IF v_owner IS NOT NULL THEN
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES
      (v_owner, 'merchant_penalty', p_penalty.id, p_penalty.amount,
       round(100 * p_penalty.platform_share / NULLIF(p_penalty.amount, 0), 2),
       p_penalty.platform_share, p_penalty.amount - p_penalty.platform_share,
       p_penalty.currency, 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;

  RETURN v_after;
END;
$function$;

COMMENT ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) IS
  '1275: takes a merchant penalty out of the merchant''s insurance balance and returns the balance after. Refuses with INSUFFICIENT_INSURANCE_BALANCE or ALREADY_COLLECTED and moves nothing.';

REVOKE ALL ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) FROM PUBLIC, anon, authenticated;

-- ─────────── 1e. the door that collects ───────────
-- 557/601 rule, the same one every merchant insurance money decision carries: an
-- admin inside the region the money leaves, holding the financial-settlement
-- approve permission. The owner passes both. A captain or a merchant reaching this
-- door is a raised FORBIDDEN rather than a returned code, because a money door that
-- answers politely to a caller who should never have called it reads as a refusal
-- the client can drop.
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
  v_after numeric(12,2);
  v_owner uuid;
BEGIN
  IF v_uid IS NULL OR NOT public._is_country_admin_uid(v_uid) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;

  v_region := public._749_order_merchant_region(v_row.order_id);
  IF v_region IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the penalty''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  -- The debit runs before any state change. If it refuses, the row is untouched:
  -- a penalty that reads collected with the money still in the balance is the
  -- defect this whole file exists to remove.
  BEGIN
    v_after := public._merchant_penalty_debit(v_row);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'INSUFFICIENT_INSURANCE_BALANCE%' THEN
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'INSUFFICIENT_INSURANCE',
        'penalty_id', v_row.id,
        'amount', v_row.amount,
        'currency', v_row.currency,
        'balance', COALESCE((SELECT balance FROM public.merchant_insurance_accounts
                              WHERE merchant_id = v_row.merchant_id), 0),
        'detail', SQLERRM);
    END IF;
    IF SQLERRM LIKE 'ALREADY_COLLECTED%' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_COLLECTED',
                                'penalty_id', v_row.id, 'detail', SQLERRM);
    END IF;
    IF SQLERRM LIKE 'NOT_OUTSTANDING%' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                                'penalty_id', v_row.id, 'state', v_row.state);
    END IF;
    RAISE;
  END;

  UPDATE public.merchant_penalties
     SET state = 'collected',
         collected_at = now(),
         collected_by = v_uid,
         collected_from = 'insurance_balance',
         settle_note = left(p_note, 300)
   WHERE id = v_row.id;

  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_row.merchant_id;
  IF v_owner IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'اتخصمت غرامة من فلوس تأمين المحل',
            'اتخصم ' || v_row.amount::text || ' ' || v_row.currency ||
            ' من فلوس تأمين المحل - غرامة إلغاء بعد وصول الكابتن. الرصيد بعد الخصم: ' ||
            v_after::text || ' ' || v_row.currency || '.',
            'merchant_penalty_collected',
            jsonb_build_object('penalty_id', v_row.id, 'order_id', v_row.order_id,
                               'amount', v_row.amount, 'balance_after', v_after),
            'high', true);
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'SETTLED',
    'penalty_id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'order_id', v_row.order_id,
    'amount', v_row.amount,
    'currency', v_row.currency,
    'balance_after', v_after,
    'collected_from', 'insurance_balance',
    'settled_by', v_uid,
    'settled_at', now(),
    'appealed', v_row.appealed_at IS NOT NULL);
END;
$function$;

COMMENT ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) IS
  '1275: collects one outstanding merchant penalty from the merchant''s insurance balance and records who, when and from where. Refuses INSUFFICIENT_INSURANCE and leaves the row outstanding when the balance cannot cover it.';

REVOKE ALL ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 1f. the merchant's appeal ───────────
-- The owner accepted on 6 December that a merchant can appeal a penalty. This is
-- the merchant's half: it records what he said and tells the owners, and it does
-- not move the money. Only the shop's own owner may appeal his own row; another
-- merchant's penalty answers NOT_FOUND rather than FORBIDDEN, so the door cannot be
-- used to learn which ids exist.
CREATE OR REPLACE FUNCTION public.merchant_appeal_penalty(p_penalty_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant uuid;
  v_row public.merchant_penalties%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT m.id INTO v_merchant FROM public.merchants m WHERE m.owner_user_id = v_uid LIMIT 1;
  IF v_merchant IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND OR v_row.merchant_id IS DISTINCT FROM v_merchant THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING', 'state', v_row.state);
  END IF;
  IF v_row.appealed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_APPEALED', 'appealed_at', v_row.appealed_at);
  END IF;

  UPDATE public.merchant_penalties
     SET appealed_at = now(), appeal_reason = left(btrim(p_reason), 300)
   WHERE id = v_row.id;

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'اعتراض تاجر على غرامة',
         'تاجر اعترض على غرامة ' || v_row.amount::text || ' ' || v_row.currency ||
         ' على الطلب. السبب: ' || left(btrim(p_reason), 300),
         'merchant_penalty_appeal',
         jsonb_build_object('penalty_id', v_row.id, 'merchant_id', v_row.merchant_id,
                            'amount', v_row.amount),
         'normal', true
    FROM public.users u WHERE u.role = 'owner';

  RETURN jsonb_build_object('ok', true, 'code', 'APPEALED',
                            'penalty_id', v_row.id,
                            'amount', v_row.amount,
                            'currency', v_row.currency,
                            'appealed_at', now());
END;
$function$;

COMMENT ON FUNCTION public.merchant_appeal_penalty(uuid, text) IS
  '1275: a merchant contests his own outstanding penalty. Records what he said and notifies the owners; moves no money.';

REVOKE ALL ON FUNCTION public.merchant_appeal_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_appeal_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 1g. the admin's cancel ───────────
-- The other half of the 6 December rule: an admin can cancel a penalty, and the
-- cancellation moves the row to 'waived' with its reason recorded. Same money gate
-- as the collection, because forgiving a debt is a money decision in the same way
-- taking it is. It does not require an appeal first: an admin may cancel on his own
-- reading of the case, and the appeal is recorded beside the cancellation when
-- there is one.
CREATE OR REPLACE FUNCTION public.admin_waive_merchant_penalty(p_penalty_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_region uuid;
  v_owner uuid;
  v_reason text := left(btrim(COALESCE(p_reason, '')), 300);
BEGIN
  IF v_uid IS NULL OR NOT public._is_country_admin_uid(v_uid) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;

  v_region := public._749_order_merchant_region(v_row.order_id);
  IF v_region IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the penalty''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF char_length(v_reason) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'waived',
         waived_at = now(),
         waived_by = v_uid,
         waive_reason = v_reason
   WHERE id = v_row.id;

  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_row.merchant_id;
  IF v_owner IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'اتلغت غرامة على المحل',
            'اتلغت غرامة ' || v_row.amount::text || ' ' || v_row.currency || ' على المحل. السبب: ' || v_reason,
            'merchant_penalty_waived',
            jsonb_build_object('penalty_id', v_row.id, 'order_id', v_row.order_id,
                               'amount', v_row.amount, 'reason', v_reason),
            'high', true);
  END IF;

  RETURN jsonb_build_object('ok', true, 'code', 'WAIVED',
                            'penalty_id', v_row.id,
                            'merchant_id', v_row.merchant_id,
                            'amount', v_row.amount,
                            'currency', v_row.currency,
                            'reason', v_reason,
                            'waived_by', v_uid,
                            'waived_at', now());
END;
$function$;

COMMENT ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) IS
  '1275: cancels one outstanding merchant penalty, moves it to waived with its reason, and tells the merchant. Moves no money.';

REVOKE ALL ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 1h. the platform-side queue ───────────
-- The view alone was a surface with no caller: nothing in the tree could read it,
-- and service_role is not a person. This is the list an admin screen will render -
-- the order, the shop, the reason, the appeal - and it is a list only: it moves no
-- money, so it needs an admin and not the financial-settlement grant that the two
-- doors require. A region-scoped admin sees the national queue here because a debt
-- is not a regional object; the door that collects one re-checks the region, so
-- seeing a row is not the same as being able to take it.
CREATE OR REPLACE FUNCTION public.admin_merchant_penalties_outstanding(p_merchant_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 100)
 RETURNS TABLE (penalty_id uuid, merchant_id uuid, merchant_name text, order_id uuid,
                kind text, amount numeric, currency text, reason text,
                accepted_distance_km numeric, appealed_at timestamptz, appeal_reason text,
                created_at timestamptz, outstanding_for interval)
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN QUERY
    SELECT p.id, p.merchant_id, m.name, p.order_id, p.kind, p.amount, p.currency, p.reason,
           p.accepted_distance_km, p.appealed_at, p.appeal_reason, p.created_at,
           (now() - p.created_at)
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
     WHERE p.state = 'outstanding'
       AND (p_merchant_id IS NULL OR p.merchant_id = p_merchant_id)
     ORDER BY p.created_at ASC
     LIMIT greatest(least(COALESCE(p_limit, 100), 500), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_merchant_penalties_outstanding(uuid, integer) IS
  '1275: every merchant penalty still owed, oldest first, with the shop, the order, the reason and the appeal. Admin only; moves no money.';

REVOKE ALL ON FUNCTION public.admin_merchant_penalties_outstanding(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_merchant_penalties_outstanding(uuid, integer) TO authenticated, postgres, service_role;

-- ─────────── 2a. the type ───────────
-- The full 849 set plus one. 849 already widened this check once for
-- cancellation_compensation; re-adding that set with 'refusal_fee' appended keeps
-- it a superset, so no row that exists today can fail the new constraint.
ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
  CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                           'withdrawal'::text, 'adjustment'::text,
                           'cancellation_compensation'::text, 'refusal_fee'::text]));

-- ─────────── 2b. the three bodies that group by type ───────────
-- Anchored replaces, each pinned to the body the chain leaves, each refusing
-- unless the anchor occurs exactly once, each postchecked by re-reading the
-- installed body. A body that does not match the pin is a body this file was not
-- written against, and patching it anyway is how a rollback lands on the wrong
-- text later.
DO $patch$
DECLARE
  v_def text;
  v_new text;
  v_md5 text;
  v_len integer;
  v_n integer;
  -- the cash-collected refusal, which 1274 books as a trip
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
BEGIN
  -- (a) 1274's 3-arg refusal report: the write itself
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'e9e02622745088bb41de38548ae9a37b' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1275: captain_report_customer_refused is md5 % length %, not the body 1274 leaves (e9e02622 / 11931); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1275: the trip booking for a collected refusal occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  v_new := replace(v_def, c_old, c_new);
  EXECUTE v_new;

  -- (b) 231 driver_dashboard_stats: today's and this week's earnings
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5d38c1c61151b329c21d8a777b47a67c' OR v_len IS DISTINCT FROM 2395 THEN
    RAISE EXCEPTION '1275: driver_dashboard_stats is md5 % length %, not the body 231 leaves (5d38c1c6 / 2395); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, d_old, ''))) / length(d_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1275: the today/week earnings filter occurs % times in driver_dashboard_stats, expected exactly 2', v_n;
  END IF;
  v_new := replace(v_def, d_old, d_new);
  EXECUTE v_new;

  -- (c) 617 get_driver_earnings_summary: total and count, plus its own lines
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4444fa07682ff31a89d27c53ab57139a' OR v_len IS DISTINCT FROM 1520 THEN
    RAISE EXCEPTION '1275: get_driver_earnings_summary is md5 % length %, not the body 617 leaves (4444fa07 / 1520); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, s_old, ''))) / length(s_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1275: the total/count type list occurs % times in get_driver_earnings_summary, expected exactly 2', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, s_net, ''))) / length(s_net);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1275: the trip_net line occurs % times in get_driver_earnings_summary, expected exactly 1', v_n;
  END IF;
  v_new := replace(replace(v_def, s_old, s_new), s_net, s_net_new);
  EXECUTE v_new;
END
$patch$;

-- ─────────── 3. postcheck: the file proves what it did ───────────
DO $post$
DECLARE
  v_def text;
  v_bucket text;
  v_kind text;
  v_t text;
BEGIN
  IF to_regclass('public.merchant_penalties_outstanding') IS NULL THEN
    RAISE EXCEPTION '1275 postcheck: merchant_penalties_outstanding is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_outstanding_idx') THEN
    RAISE EXCEPTION '1275 postcheck: merchant_penalties_outstanding_idx is missing';
  END IF;

  -- every door the collection and the appeal need
  FOREACH v_t IN ARRAY ARRAY['public.admin_settle_merchant_penalty(uuid,text)',
                             'public.admin_waive_merchant_penalty(uuid,text)',
                             'public.merchant_appeal_penalty(uuid,text)',
                             'public.admin_merchant_penalties_outstanding(uuid,integer)'] LOOP
    IF to_regprocedure(v_t) IS NULL THEN
      RAISE EXCEPTION '1275 postcheck: % is missing, so the debt has nowhere to go', v_t;
    END IF;
  END LOOP;

  -- the columns the collection and the appeal record
  FOREACH v_t IN ARRAY ARRAY['collected_by','settle_note','appealed_at','appeal_reason',
                             'waived_at','waived_by','waive_reason'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_attribute
                    WHERE attrelid = 'public.merchant_penalties'::regclass
                      AND attname = v_t AND NOT attisdropped) THEN
      RAISE EXCEPTION '1275 postcheck: merchant_penalties has no % column', v_t;
    END IF;
  END LOOP;

  -- the debit debits, and it does not carry the old stub's refusal
  v_def := pg_get_functiondef('public._merchant_penalty_debit(public.merchant_penalties)'::regprocedure);
  IF position('INSURANCE_NOT_LIVE' in v_def) > 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty debit still refuses with INSURANCE_NOT_LIVE, so a debt stays uncollectable';
  END IF;
  IF position('UPDATE public.merchant_insurance_accounts' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty debit does not touch the merchant insurance balance';
  END IF;
  IF position('INSUFFICIENT_INSURANCE_BALANCE' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty debit does not refuse a balance it cannot cover';
  END IF;
  IF position('''penalty''' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty debit writes no penalty ledger row, so the money that left has no row naming it';
  END IF;

  -- the ledger accepts the new kind and still refuses an undefined one
  SELECT pg_get_constraintdef(oid) INTO v_kind
    FROM pg_constraint
   WHERE conrelid = 'public.merchant_insurance_ledger'::regclass
     AND conname = 'merchant_insurance_ledger_kind_check';
  IF v_kind IS NULL OR position('penalty' in v_kind) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: merchant_insurance_ledger_kind_check does not accept penalty (%)', COALESCE(v_kind, 'missing');
  END IF;
  IF position('refund_payout' in v_kind) = 0 OR position('topup' in v_kind) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: merchant_insurance_ledger_kind_check lost a kind 749 defines: %', v_kind;
  END IF;

  -- the platform's 5 is written at collection, and the reference_type accepts it
  v_def := pg_get_functiondef('public._merchant_penalty_debit(public.merchant_penalties)'::regprocedure);
  IF position('platform_commissions' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty debit writes no platform_commissions row, so the platform''s 5 is recognised nowhere';
  END IF;
  IF position('''merchant_penalty''' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the penalty commission is not filed under its own reference_type';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_kind
    FROM pg_constraint
   WHERE conrelid = 'public.platform_commissions'::regclass
     AND conname = 'platform_commissions_reference_type_check';
  IF v_kind IS NULL OR position('merchant_penalty' in v_kind) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: platform_commissions_reference_type_check does not accept merchant_penalty (%)', COALESCE(v_kind, 'missing');
  END IF;
  IF position('order_driver' in v_kind) = 0 OR position('pos_sale' in v_kind) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: platform_commissions_reference_type_check lost a kind 000_baseline defines: %', v_kind;
  END IF;

  -- the money doors carry the 557/601 gate, not a bare admin check
  FOREACH v_t IN ARRAY ARRAY['public.admin_settle_merchant_penalty(uuid,text)',
                             'public.admin_waive_merchant_penalty(uuid,text)'] LOOP
    v_def := pg_get_functiondef(v_t::regprocedure);
    IF position('FINANCIAL_SETTLEMENT_APPROVE' in v_def) = 0 THEN
      RAISE EXCEPTION '1275 postcheck: % carries no financial-settlement permission check', v_t;
    END IF;
  END LOOP;

  -- the collection runs the debit before it writes the state
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid,text)'::regprocedure);
  IF position('_merchant_penalty_debit' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the collection door does not call the debit, so it could mark a row collected without collecting';
  END IF;
  IF position('_merchant_penalty_debit' in v_def) > position('SET state = ''collected''' in v_def) THEN
    RAISE EXCEPTION '1275 postcheck: the collection door writes collected before it debits';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'driver_earnings_type_check'
       AND conrelid = 'public.driver_earnings'::regclass
       AND pg_get_constraintdef(oid) LIKE '%refusal_fee%') THEN
    RAISE EXCEPTION '1275 postcheck: driver_earnings_type_check does not accept refusal_fee';
  END IF;

  -- The bucket is generated from the type; if 851's expression ever stops falling
  -- through to 'earnings', a refusal fee would land in a bucket nobody reads.
  SELECT pg_get_expr(adbin, adrelid) INTO v_bucket
    FROM pg_attrdef WHERE adrelid = 'public.driver_earnings'::regclass
     AND adnum = (SELECT attnum FROM pg_attribute
                   WHERE attrelid = 'public.driver_earnings'::regclass AND attname = 'bucket');
  IF v_bucket IS NULL OR position('cancellation_compensation' in v_bucket) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the driver_earnings bucket expression is %, not the one 851 leaves; a new type cannot be shown to land in earnings', COALESCE(v_bucket, 'null');
  END IF;

  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF position('''refusal_fee''' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: the collected-refusal earning is still not refusal_fee';
  END IF;
  IF position('p_order_id, ''trip'', v_fee - v_commission' in v_def) > 0 THEN
    RAISE EXCEPTION '1275 postcheck: the collected-refusal earning is still booked as a trip';
  END IF;

  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  IF position('refusal_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: driver_dashboard_stats does not count refusal_fee, so a fee the captain was paid would vanish from today';
  END IF;
  IF position('cancellation_compensation' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: driver_dashboard_stats does not count cancellation_compensation, so the refusal the platform pays for would still vanish from today';
  END IF;

  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  IF position('refusal_fees' in v_def) = 0 OR position('trip_count' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: get_driver_earnings_summary has no refusal_fees or trip_count line';
  END IF;
  IF position('FILTER (WHERE type = ''trip''), 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1275 postcheck: trip_net no longer counts trips only';
  END IF;
END
$post$;
