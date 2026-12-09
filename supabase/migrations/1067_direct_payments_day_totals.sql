-- 1067 is 919, renumbered. Production's registry high-water is 1023 and 919 has no
-- row there, so 919 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 919's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 10 of 18 in the renumber block; see the plan.
-- 919: the day view learns about direct payments.
--
-- WHY
--   851's account_day_totals unions the five ledgers. A merchant's direct-transfer sale
--   (528) is not a ledger row: the shop took the money itself and the platform only records
--   that it happened, so it appeared in أرباح (account_wallet_balances.earnings_direct) and
--   was missing from حركة اليوم. Two figures on one screen, disagreeing by exactly the direct
--   sales of the day. This adds the sixth branch that closes that gap.
--
-- THE ONE RULE THIS FILE IS BUILT AROUND
--   The predicate and the amount are the same expression earnings_direct uses:
--   sum(o.subtotal) over order_direct_payments joined to orders
--   WHERE d.state = 'confirmed' AND o.status = 'delivered'. If either view ever changes its
--   expression, the other must change in the same breath. The test in
--   supabase/tests/919_direct_payments_day_totals_test.sql pins the two to each other.
--
-- WHAT IT DOES NOT DO
--   * No table, no column, no new money. It reads 528's rows.
--   * It does not net a refund. A delivered order that is later refunded keeps its confirmed
--     direct row: order_direct_payments has no 'refunded' state, and the only closer
--     (_trg_direct_order_cancelled) cannot fire on a delivered order because
--     _finalize_order_cancel returns early on 'delivered'. That is 528's gap, tracked
--     separately. A guard here and not in earnings_direct would re-split the two figures,
--     which is the defect this migration exists to remove.
--   * It does not touch any 881 function.
--   * earned keeps meaning "the day's slice of أرباح", so the direct line is excluded from it
--     and reported as direct_added. Each figure then has exactly one counterpart on the wallet
--     screen, and none of them can disagree.
--
-- ROLLBACK: supabase/rollback/919_direct_payments_day_totals_rollback.sql
--   restores both objects to their 851 bodies, verbatim.

-- ───────────────────── A0: preconditions ─────────────────────────────────
DO $a0$
DECLARE def text; cols text; t text; n int;
BEGIN
  IF to_regclass('public.account_day_totals') IS NULL THEN
    RAISE EXCEPTION '919 A0: account_day_totals is missing';
  END IF;
  IF to_regclass('public.order_direct_payments') IS NULL THEN
    RAISE EXCEPTION '919 A0: order_direct_payments is missing';
  END IF;
  IF to_regprocedure('public.my_day_movement(text,uuid,date)') IS NULL THEN
    RAISE EXCEPTION '919 A0: my_day_movement(text,uuid,date) is missing';
  END IF;

  -- the live view must still be the ten columns 851 created, in that order: CREATE OR
  -- REPLACE VIEW cannot change them, and this proves nobody else already reshaped it
  SELECT string_agg(column_name, ',' ORDER BY ordinal_position) INTO cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'account_day_totals';
  IF cols IS DISTINCT FROM 'account_type,account_id,day,bucket,kind,in_hand,added,deducted,net,entries' THEN
    RAISE EXCEPTION '919 A0: account_day_totals has unexpected columns: %', cols;
  END IF;

  def := pg_get_viewdef('public.account_day_totals'::regclass);
  IF position('order_direct_payments' IN def) > 0 THEN
    RAISE EXCEPTION '919 A0: account_day_totals already reads order_direct_payments';
  END IF;
  -- and it must be the five-ledger view we are extending, not something else wearing the name
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    IF position(t IN def) = 0 THEN
      RAISE EXCEPTION '919 A0: account_day_totals does not read % - refusing to replace a view I do not recognise', t;
    END IF;
  END LOOP;

  FOR t IN SELECT unnest(ARRAY['order_direct_payments.order_id','order_direct_payments.merchant_id',
                               'order_direct_payments.state','order_direct_payments.confirmed_at',
                               'order_direct_payments.created_at','orders.subtotal','orders.status']) LOOP
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public' AND table_name = split_part(t,'.',1)
                      AND column_name = split_part(t,'.',2)) THEN
      RAISE EXCEPTION '919 A0: column % is missing', t;
    END IF;
  END LOOP;

  SELECT count(*) INTO n FROM public.order_direct_payments WHERE state = 'confirmed';
  RAISE NOTICE '919: % confirmed direct payment rows are about to appear in the day view', n;
END
$a0$;

-- ───────────────────── the view, with the sixth branch ─────────────────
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
  -- 919: money the shop took directly (a confirmed direct payment on a delivered order).
  -- The predicate and the amount are the same expression account_wallet_balances uses for
  -- earnings_direct, on purpose: أرباح and this day line must not be able to disagree. The
  -- day is the confirmation date, because that is when the money reached the shop, not the
  -- day the order was placed. A confirmed payment later refunded is NOT netted here: no
  -- state can express it (528), and a guard on this view alone would split the two figures.
  SELECT 'merchant', d.merchant_id, COALESCE(d.confirmed_at, d.created_at), 'earnings',
         'direct_payment', o.subtotal, false
    FROM public.order_direct_payments d
    JOIN public.orders o ON o.id = d.order_id
   WHERE d.state = 'confirmed' AND o.status = 'delivered'
  UNION ALL
  SELECT 'captain', e.driver_id, COALESCE(e.created_at, now()), e.bucket, e.type, e.amount,
         (e.type = 'trip' AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                               OR lower(COALESCE(r.payment_method, '')) = 'cash'))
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

-- ───────────────────── the RPC: one more figure ─────────────────────────
-- direct_added is the part of the day's earnings the shop received itself. The screen says so
-- in Arabic; the database keeps English and one number.
CREATE OR REPLACE FUNCTION public.my_day_movement(p_account_type text DEFAULT NULL, p_account_id uuid DEFAULT NULL,
                                                  p_day date DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; v_day date; v_lines jsonb; v_t record;
BEGIN
  SELECT * INTO r FROM public._wallet_resolve_account(p_account_type, p_account_id);
  IF r.o_code IS DISTINCT FROM 'OK' THEN
    RETURN jsonb_build_object('ok', false, 'code', COALESCE(r.o_code, 'NOT_FOUND'));
  END IF;
  v_day := COALESCE(p_day, (now() AT TIME ZONE 'Africa/Cairo')::date);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'bucket', bucket, 'kind', kind, 'in_hand', in_hand,
           'added', added, 'deducted', deducted, 'net', net, 'entries', entries)
           ORDER BY bucket, kind), '[]'::jsonb)
    INTO v_lines
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  -- earned stays the day's slice of أرباح (the ledger); the direct money is reported as
  -- direct_added instead. Counting it in both would put a third number on the screen that
  -- disagrees with أرباح by exactly the direct sales of the day.
  SELECT COALESCE(sum(added) FILTER (WHERE bucket = 'earnings'
                                       AND kind <> 'direct_payment'), 0)  AS earned,
         COALESCE(sum(added) FILTER (WHERE bucket = 'compensations'), 0)  AS comp_added,
         COALESCE(sum(added) FILTER (WHERE kind = 'direct_payment'), 0)   AS direct_added,
         COALESCE(sum(added), 0)                                          AS added,
         COALESCE(sum(deducted), 0)                                       AS deducted,
         COALESCE(sum(net), 0)                                            AS net,
         COALESCE(sum(entries), 0)                                        AS entries
    INTO v_t
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'account_type', r.o_type, 'account_id', r.o_id, 'day', v_day,
    'has_movement', v_t.entries > 0,
    'earned', v_t.earned, 'compensations_added', v_t.comp_added,
    'direct_added', v_t.direct_added,
    'added', v_t.added, 'deducted', v_t.deducted, 'net', v_t.net,
    'lines', v_lines, 'currency', 'EGP');
END;
$function$;

-- ───────────────────── postcheck ─────────────────────────────────────────
DO $post$
DECLARE def text; fdef text;
BEGIN
  def := pg_get_viewdef('public.account_day_totals'::regclass);
  IF (length(def) - length(replace(def, 'order_direct_payments', ''))) / length('order_direct_payments') <> 1 THEN
    RAISE EXCEPTION '919 postcheck: order_direct_payments is not read exactly once by the day view';
  END IF;
  fdef := pg_get_functiondef('public.my_day_movement(text,uuid,date)'::regprocedure);
  IF position('direct_added' IN fdef) = 0 THEN
    RAISE EXCEPTION '919 postcheck: my_day_movement does not return direct_added';
  END IF;
  IF has_function_privilege('anon', 'public.my_day_movement(text,uuid,date)', 'EXECUTE') THEN
    RAISE EXCEPTION '919 postcheck: anon can execute my_day_movement';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.my_day_movement(text,uuid,date)', 'EXECUTE') THEN
    RAISE EXCEPTION '919 postcheck: authenticated lost execute on my_day_movement';
  END IF;
  IF has_table_privilege('anon', 'public.account_day_totals', 'SELECT')
     OR has_table_privilege('authenticated', 'public.account_day_totals', 'SELECT') THEN
    RAISE EXCEPTION '919 postcheck: a client role can select the day view';
  END IF;
  RAISE NOTICE '919 postcheck: OK';
END
$post$;
