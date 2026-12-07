-- 1057: a shop can read the receipts that prove money reached it.
--
-- WHY THIS EXISTS
--   The supply wallet screen lists "الفلوس اللي وصلت المحل فعلاً": one row per
--   receipt, each with a method, an amount, an order reference and a time, under a
--   total its own footer says is "محسوب من الإيصالات وقت القراءة - مش رصيد مخزّن".
--   Nothing on master returns those rows. The wallet reads answer "how much"; a
--   merchant asking whether one specific payment arrived cannot use them, and there
--   is no way to prove a single transfer to support.
--
-- WHERE EACH ROW COMES FROM, and there is no third source.
--   cash        public.driver_obligations, owed_to = 'merchant' and status =
--               'settled'. That row is the handover record, and settled_at is when
--               the money reached the shop - NOT the order time. A receipt dated to
--               the order tells a merchant the wrong thing about when they were paid.
--               The amount is what the captain actually handed over:
--               coalesce(actual_amount, settled_amount, amount). 749's settle
--               primitive writes actual_amount on every path it owns, and it can be
--               less than the obligation (a stop-remittance settlement for a partial
--               handover). Reading amount first would report money the shop never
--               received. The two older columns are the fallback for rows settled
--               before 749 added them.
--   instapay    public.order_direct_payments, state = 'confirmed', joined to
--   vodafone_   public.orders. The label comes from orders.payment_method, not from
--   cash        order_direct_payments.method_kind: method_kind's check allows only
--               'instapay' and 'wallet' and cannot tell the two apart, while 528's
--               start_direct_payment refuses any order whose payment_method is not
--               'instapay' or 'vodafone_cash'. Reading the column that can carry the
--               distinction beats widening the one that cannot, because a constraint
--               widened for a purpose it was not written for is wrong the next time a
--               method is added. The amount is agreed_total - what the customer
--               agreed to transfer and the shop confirmed receiving - and never
--               orders.total_amount, which is the same figure only until a quote moves
--               the delivery fee.
--
--   The "لسه مع الكابتن" block on the same screen is merchant_list_open_obligations
--   (854): this same table filtered to status = 'open'. One table, two states, which
--   is why nothing here needs subtracting: money still with the captain is open, so it
--   was never counted in this list, and the footer's "the total is the receipts" holds
--   without a single operation in Dart.
--
--   NOT IN THIS LIST, deliberately: an obligation settled from the captain's insurance
--   (749's insurance_guarantee path) writes actual_amount = 0, because the captain
--   handed over nothing; that credit lands in the merchant's cash wallet and is part
--   of the balance 851 reports. Listing it here as a receipt would put the same money
--   in two places on one screen. Rows settled that way are excluded by the amount > 0
--   test below, not by name, so no future path has to remember a list.
--
-- THE REFERENCE IS DERIVED, AND THAT IS A FACT ABOUT THE SCHEMA, NOT A CHOICE.
--   No table on either path holds a ticket or receipt number. What 854 already shows
--   as order_ref is upper(left(order_id::text, 8)); this function reproduces it
--   exactly so one order does not wear two reference shapes across two screens. It is
--   a label for the row, not a number a merchant can quote to support.
--
-- TOTALS ARE READ-TIME BY CONSTRUCTION. sum() runs in the database over the rows this
--   call returns, in the same statement that builds the list, so the figure cannot
--   drift from the rows under it and no client adds anything up. A method with no
--   confirmed receipt in the range contributes nothing: it is simply absent, and the
--   total is the sum of what is there, not of a fixed set of methods.
--
-- A COUNTER SALE IS A RECEIPT TOO. The approved screen shows a cashier sale beside the
--   order receipts, and leaving it out would make the footer's "the total is the receipts"
--   false for any shop that sells over the counter. So public.pos_sales is the third
--   source, with three conditions that each say something different:
--     deferred    excluded by name. It is credit the customer owes, not money that reached
--                 the shop; listing it would tell a merchant he was paid for goods he gave
--                 on account, which is the worst lie this list could tell.
--     card, mixed listed with method 'unknown'. 347 allows both as the primary label, but
--                 the platform has no card gateway at all, and a mixed sale's rails live in
--                 pos_sale_payments, so this column cannot prove one method for either. The
--                 money is never hidden and the method is never guessed.
--     split       counted by its rails, not by its label. A till sale records its legs in
--                 pos_sale_payments (cash + InstaPay + Vodafone Cash + deferred, 340), and a
--                 cash-plus-deferred split is stored with the primary label 'mixed' (442).
--                 Reporting total_amount for such a sale tells the merchant he received the
--                 deferred part too: 500 with 300 cash and 200 on account would read 500.
--                 So a sale that has payment rows is received to the sum of its non-deferred
--                 legs, and a sale with no rows - every web-POS sale - is received to its
--                 single payment_method, which is the only thing it has. Summing legs for
--                 those would report zero for a day that was paid in full, which is the
--                 quiet-day lie this whole file exists to avoid.
--     returned    netted, not dropped. A completed sale that has since been returned still
--                 reads status 'completed'; the refunds live in public.pos_returns (984).
--                 The receipt is what stayed: total_amount minus the refunds still in
--                 effect, and a return_undo carries a negative total so the sum nets the
--                 undo out by itself. A fully refunded sale contributes nothing at all
--                 rather than a row claiming the money stayed - a shop that sold 500 and
--                 refunded 500 must not show 500 received.
--   Two consequences worth knowing. A refund entered today changes what an older day's
--   total says, which is what "computed at read time, not a stored balance" means. And a
--   counter sale has no invoice number anywhere in the schema, so its reference is the same
--   derived label the order rows use - a way to point at the row, not a document.

-- THE DELIVERY FEE IS ITS OWN FIELD, AND IT IS READ, NEVER SUBTRACTED. A direct receipt
--   is the whole total the customer transferred, which includes the captain's delivery fee
--   that the shop is now holding for him. Returning only the total leaves a merchant
--   comparing this list against أرباح (919's earnings_direct, which counts the goods
--   subtotal) with two numbers that disagree and no way to tell which is wrong. So each
--   direct row carries delivery_fee as well, from order_direct_payments.agreed_fee: 528
--   records agreed_fee and agreed_total together in the statement that computes
--   `total_amount - delivery_fee + fee`, so the fee is a component the row already holds.
--   It is NOT computed as agreed_total - subtotal here: an order can carry tax or a
--   discount as well, and a subtraction would quietly turn that third component into
--   "delivery fee". A cash receipt carries no fee component at all - the captain keeps his
--   fee and hands over the goods money - so its delivery_fee is null, not zero.

-- THE GRAND FEE IS ALSO THE SERVER'S. `fee_total` is returned beside `total`, on the same
--   rule: it is present only when the range holds one currency, and it is null when no
--   receipt in the range carries a fee at all (a cash-only day). Summing the per-method
--   fees in the app instead would be a money figure computed in Dart, which is the one
--   thing this path does not do - and on a cash-only day it would produce a 0 that reads
--   as "you were charged nothing for delivery" instead of "there is no fee here".

-- CURRENCIES ARE NOT ADDED TOGETHER. totals is grouped by method and currency, and the
--   single grand total is returned only when every row shares one currency. Otherwise
--   'total' is null and totals carries one entry per currency: a number that adds two
--   currencies is wrong in a way nobody notices until it is spent.
--   orders has no currency column at all, so a direct receipt is EGP by construction -
--   InstaPay and Vodafone Cash are EGP rails - and that literal is written here rather
--   than invented per row.
--
-- DATES ARE CAIRO DAYS. p_from and p_to are dates in Africa/Cairo, the way 919 dates
--   the day view, so a receipt at 23:30 Cairo belongs to that Cairo day and not to the
--   next UTC one. Both null is everything (الكل); p_from = p_to is one day, which is
--   the degenerate case of the same range and not a separate path.
--
-- NO RECEIPTS IS NOT ZERO. With an empty range 'count' is 0 and 'total' is null, so a
--   screen can show its empty state. A zero would claim the shop was paid nothing.
--
-- NOT AN ORACLE. The merchant id is resolved with 854's single predicate, so an id
--   that does not exist and an id that is not the caller's raise the identical
--   not_authorized, and the call cannot be used to enumerate shops.
--
-- ROLLBACK: supabase/rollback/1057_merchant_receipts_rollback.sql drops the function.
-- DEPENDS ON: 528 (order_direct_payments, orders.payment_method), 749 (actual_amount,
--   settled_amount on driver_obligations), 984 (pos_returns, the refunds a counter sale is
--   netted by), 854 (the open list this sits beside and the order_ref shape), 851 (the
--   wallet reads it sits under).

CREATE OR REPLACE FUNCTION public.merchant_receipts(
  p_merchant_id uuid DEFAULT NULL,
  p_from date DEFAULT NULL,
  p_to date DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m uuid;
  v_rows jsonb;
  v_held jsonb := '[]'::jsonb;
  v_held_total numeric := 0;
  v_totals jsonb;
  v_count integer := 0;
  v_total numeric;
  v_fee_total numeric;
  v_ccy text;
  v_ccy_count integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  -- ONE predicate, deliberately: a merchant id that does not exist and one that is
  -- not the caller's both fail here, so the call cannot be used to enumerate shops.
  IF p_merchant_id IS NULL THEN
    SELECT m.id INTO v_m
      FROM public.merchants m
     WHERE m.owner_user_id = v_uid
        OR EXISTS (SELECT 1 FROM public.merchant_profiles p
                    WHERE p.merchant_id = m.id AND p.user_id = v_uid)
     ORDER BY (m.owner_user_id = v_uid) DESC, m.created_at
     LIMIT 1;
    IF v_m IS NULL THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM public.merchants m
       WHERE m.id = p_merchant_id
         AND (m.owner_user_id = v_uid
              OR EXISTS (SELECT 1 FROM public.merchant_profiles p
                          WHERE p.merchant_id = m.id AND p.user_id = v_uid))
    ) THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
    v_m := p_merchant_id;
  END IF;

  IF p_from IS NOT NULL AND p_to IS NOT NULL AND p_to < p_from THEN
    RAISE EXCEPTION 'invalid_range';
  END IF;

  WITH receipts AS (
    -- cash: the captain handed the shop that order's money.
    SELECT 'cash'::text AS method,
           coalesce(ob.actual_amount, ob.settled_amount, ob.amount) AS amount,
           ob.currency,
           CASE WHEN ob.order_id IS NULL THEN NULL
                ELSE upper(left(ob.order_id::text, 8)) END AS order_ref,
           ob.order_id,
           ob.settled_at AS occurred_at,
           'cash_handover'::text AS source,
           ob.settled_via,
           ob.shortfall,
           NULL::numeric AS delivery_fee,
           -- whose hands the money came out of. The screen prints "نقدي — كابتن
           -- أحمد"; without this it can only print the method, and a receipt
           -- with no payer reads as anonymous money.
           d.full_name AS payer_name
      FROM public.driver_obligations ob
      LEFT JOIN public.drivers d ON d.id = ob.driver_id
     WHERE ob.merchant_id = v_m
       AND ob.owed_to = 'merchant'
       AND ob.status = 'settled'
       AND ob.settled_at IS NOT NULL
       AND coalesce(ob.actual_amount, ob.settled_amount, ob.amount) > 0
       AND (p_from IS NULL
            OR (ob.settled_at AT TIME ZONE 'Africa/Cairo')::date >= p_from)
       AND (p_to IS NULL
            OR (ob.settled_at AT TIME ZONE 'Africa/Cairo')::date <= p_to)
    UNION ALL
    -- counter sale at the cashier: money that arrived across the shop's own counter.
    SELECT CASE WHEN s.payment_method IN ('cash', 'instapay', 'vodafone_cash')
                THEN s.payment_method ELSE 'unknown' END,
           -- what actually reached the shop: the non-deferred rails when the till recorded
           -- them, the single label when it did not (web POS has no payment rows at all)
           (CASE WHEN pay.legs > 0 THEN pay.received ELSE s.total_amount END)
             - coalesce(r.refunded, 0),
           'EGP'::text,
           upper(left(s.id::text, 8)),
           s.id,
           s.created_at,
           'pos_sale'::text,
           NULL::text,
           NULL::numeric,
           NULL::numeric,
           NULL::text
      FROM public.pos_sales s
      LEFT JOIN LATERAL (
        SELECT sum(x.total_refund) AS refunded
          FROM public.pos_returns x
         WHERE x.sale_id = s.id
      ) r ON true
      LEFT JOIN LATERAL (
        SELECT count(*) AS legs,
               coalesce(sum(y.amount) FILTER (WHERE y.method <> 'deferred'), 0) AS received
          FROM public.pos_sale_payments y
         WHERE y.sale_id = s.id
      ) pay ON true
     WHERE s.merchant_id = v_m
       AND s.status = 'completed'
       AND s.voided_at IS NULL
       AND s.payment_method <> 'deferred'
       AND (CASE WHEN pay.legs > 0 THEN pay.received ELSE s.total_amount END)
             - coalesce(r.refunded, 0) > 0
       AND (p_from IS NULL
            OR (s.created_at AT TIME ZONE 'Africa/Cairo')::date >= p_from)
       AND (p_to IS NULL
            OR (s.created_at AT TIME ZONE 'Africa/Cairo')::date <= p_to)
    UNION ALL
    -- direct transfer: the shop confirmed the money arrived. The method is the rail
    -- orders.payment_method records, and 'unknown' where it records something that is
    -- not a direct rail - a confirmed direct row on a non-direct order is contradictory
    -- data (528's start_direct_payment refuses to start on anything but these two), and
    -- the one thing this list must never do is call a transfer cash. The screen shows
    -- 'unknown' as its own line; it is not a fourth method.
    SELECT CASE WHEN o.payment_method IN ('instapay', 'vodafone_cash')
                THEN o.payment_method ELSE 'unknown' END,
           d.agreed_total,
           'EGP'::text,
           upper(left(o.id::text, 8)),
           o.id,
           d.confirmed_at,
           'direct_payment'::text,
           NULL::text,
           NULL::numeric,
           d.agreed_fee,
           NULL::text
      FROM public.order_direct_payments d
      JOIN public.orders o ON o.id = d.order_id
     WHERE d.merchant_id = v_m
       AND d.state = 'confirmed'
       AND d.confirmed_at IS NOT NULL
       AND d.agreed_total IS NOT NULL
       AND (p_from IS NULL
            OR (d.confirmed_at AT TIME ZONE 'Africa/Cairo')::date >= p_from)
       AND (p_to IS NULL
            OR (d.confirmed_at AT TIME ZONE 'Africa/Cairo')::date <= p_to)
  ),
  listed AS (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'method', r.method,
             'amount', r.amount,
             'currency', r.currency,
             'order_ref', r.order_ref,
             'order_id', r.order_id,
             'occurred_at', r.occurred_at,
             'source', r.source,
             'settled_via', r.settled_via,
             'shortfall', r.shortfall,
             'delivery_fee', r.delivery_fee,
             'payer_name', r.payer_name) ORDER BY r.occurred_at DESC, r.order_ref),
           '[]'::jsonb) AS rows,
           count(*) AS n
      FROM receipts r
  ),
  summed AS (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'method', t.method, 'currency', t.currency,
             'amount', t.amount, 'count', t.n, 'fee', t.fee) ORDER BY t.currency, t.method),
           '[]'::jsonb) AS totals,
           sum(t.amount) AS total,
           sum(t.fee) AS fee_total,
           count(DISTINCT t.currency) AS ccy_count,
           (array_agg(DISTINCT t.currency))[1] AS ccy
      FROM (SELECT method, currency, sum(amount) AS amount, count(*) AS n,
                   sum(delivery_fee) AS fee
              FROM receipts GROUP BY method, currency) t
  )
  SELECT l.rows, l.n, s.totals, s.total, s.fee_total, s.ccy_count, s.ccy
    INTO v_rows, v_count, v_totals, v_total, v_fee_total, v_ccy_count, v_ccy
    FROM listed l CROSS JOIN summed s;

  -- What the captain is still holding: money he collected from a customer and
  -- has not handed the shop. It is NOT in the total above and it is not a
  -- receipt - the screen shows it in its own block, under its own heading, so
  -- a merchant cannot add it to the figure and believe he is short.
  WITH held AS (
    SELECT ob.order_id,
           CASE WHEN ob.order_id IS NULL THEN NULL
                ELSE upper(left(ob.order_id::text, 8)) END AS order_ref,
           d.full_name AS payer_name,
           o.cash_collected_at AS collected_at,
           ob.amount AS amount,
           ob.currency
      FROM public.driver_obligations ob
      LEFT JOIN public.drivers d ON d.id = ob.driver_id
      LEFT JOIN public.orders o ON o.id = ob.order_id
     WHERE ob.merchant_id = v_m
       AND ob.owed_to = 'merchant'
       AND ob.status <> 'settled'
       AND ob.amount > 0
       -- The same window every other branch honours. A held row with no collection
       -- date is kept whatever the window: it is money the captain is holding, and
       -- hiding it because nobody recorded when would be the one error this block
       -- cannot make. A row that has a date is filtered by it like everything else.
       AND (p_from IS NULL
            OR o.cash_collected_at IS NULL
            OR (o.cash_collected_at AT TIME ZONE 'Africa/Cairo')::date >= p_from)
       AND (p_to IS NULL
            OR o.cash_collected_at IS NULL
            OR (o.cash_collected_at AT TIME ZONE 'Africa/Cairo')::date <= p_to)
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'order_ref', h.order_ref,
           'order_id', h.order_id,
           'payer_name', h.payer_name,
           'collected_at', h.collected_at,
           'amount', h.amount,
           'currency', h.currency) ORDER BY h.collected_at DESC NULLS LAST, h.order_ref),
         '[]'::jsonb),
         -- A total is a number with a unit. Obligations carry their own currency, so a
         -- shop holding EGP and USD at once has no single total: null, never a sum of
         -- two different monies, and never 0. Null renders as "not shown" on the screen,
         -- which is the truth; a cross-currency sum would render as a figure.
         CASE WHEN count(DISTINCT h.currency) <= 1
              THEN coalesce(sum(h.amount), 0) END
    INTO v_held, v_held_total
    FROM held h;

  RETURN jsonb_build_object(
    'ok', true,
    'merchant_id', v_m,
    'pending', v_held,
    'pending_total', v_held_total,
    'from', p_from,
    'to', p_to,
    'receipts', v_rows,
    'count', v_count,
    -- One currency: a grand total. More than one: no grand total, because adding them
    -- is a number nobody can spend. The per-currency rows are always present.
    'total', CASE WHEN v_ccy_count = 1 THEN v_total ELSE NULL END,
    -- sum() over an all-null column is null, so a cash-only range has no fee total to
    -- show rather than a zero.
    'fee_total', CASE WHEN v_ccy_count = 1 THEN v_fee_total ELSE NULL END,
    'currency', CASE WHEN v_ccy_count = 1 THEN v_ccy ELSE NULL END,
    'totals', v_totals,
    'as_of', now());
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_receipts(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_receipts(uuid, date, date) TO authenticated;
