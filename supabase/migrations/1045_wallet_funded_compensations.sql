-- 1045: compensations counts funded money only, so a merchant is not offered a
--       payout against a loss he already accepted.
--
-- WHAT THIS CHANGES. 851 defines compensations as sum(amount) over
-- merchant_cash_ledger with no kind filter, so every row of that ledger counts -
-- including merchant_borne_excess, which is not money the merchant can take. 749
-- writes that row with a bare INSERT and copies the current balance into
-- balance_after (749:2180-2186, twin at :2286): nothing was credited, the merchant
-- accepted an under-insured captain and the excess is his loss. Counting it inflated
-- owed_to_you and therefore available, so the payout cap offered money that does not
-- exist. This file excludes exactly that kind.
--
-- THE TEST FOR "FUNDED", so the next reader can re-run it rather than trust a table
-- of names: a kind is funded if and only if its row is written by
-- _merchant_cash_credit, because that function is the only thing in the repository
-- that both inserts the merchant_cash_ledger row and updates merchant_cash_balances
-- (749, its body: insert, then UPDATE merchant_cash_balances SET balance = v_new). A
-- bare INSERT writes balance_after and moves nothing.
--   funded:        stop_remittance_shortfall, guarantee_payout, customer_refusal,
--                  adjust, payout (negative), and gift_cover when 881 posts it
--   informational: merchant_borne_excess, and nothing else today
--
-- WHAT DOES NOT CHANGE.
--   * earnings_direct: computed from delivered orders with a confirmed
--     order_direct_payments row, never from merchant_cash_ledger. 919's
--     account_day_totals matching branch reads that figure and is untouched.
--   * the captain branch of this view: a different UNION branch reading
--     driver_earnings and driver_commission_accounts. A merchant-side kind filter
--     cannot reach it.
--   * the payouts column: a separate sum over kind = 'payout', unchanged.
--
-- THE DIRECTION OF THE CHANGE. available can only fall, and only for merchants who
-- hold an informational row. A merchant whose compensations included money he cannot
-- withdraw was reading a number that lied to him; the wallet screen will now show the
-- smaller figure. That is the intended change, not a regression.
--
-- NEW KINDS ABORT. 851 refuses to run over a kind it has not classified; this file
-- keeps that discipline in the other direction - it refuses to run if the live CHECK
-- allows a kind that is neither on the funded list nor on the named informational
-- list, so a kind added later cannot silently land on either side.

CREATE OR REPLACE VIEW public.account_wallet_balances AS
SELECT 'merchant'::text AS account_type,
       m.id AS account_id,
       m.owner_user_id,
       COALESCE(el.s, 0)::numeric(14,2)                                  AS earnings,
       COALESCE(cl.s, 0)::numeric(14,2)                                  AS compensations,
       (COALESCE(el.s, 0) + COALESCE(cl.s, 0))::numeric(14,2)            AS owed_to_you,
       GREATEST(-COALESCE(ca.balance, 0), 0)::numeric(14,2)              AS dues,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(COALESCE(el.s, 0) + COALESCE(cl.s, 0)
                          - GREATEST(-COALESCE(ca.balance, 0), 0), 0)::numeric(14,2)
       END                                                               AS available,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(GREATEST(-COALESCE(ca.balance, 0), 0)
                          - (COALESCE(el.s, 0) + COALESCE(cl.s, 0)), 0)::numeric(14,2)
       END                                                               AS shortfall,
       GREATEST(COALESCE(ca.balance, 0), 0)::numeric(14,2)               AS prepaid_credit,
       COALESCE(dr.s, 0)::numeric(14,2)                                  AS earnings_direct,
       NULL::numeric(14,2)                                               AS cash_goods_held,
       NULL::timestamptz                                                 AS cash_goods_due_at,
       COALESCE(pend.n, 0)::integer                                      AS pending_commission_orders,
       (COALESCE(pend.n, 0) = 0)                                         AS dues_known,
       (el.s IS NOT NULL OR cl.s IS NOT NULL OR ca.merchant_id IS NOT NULL
        OR dr.s IS NOT NULL)                                             AS has_activity,
       now()                                                             AS as_of,
       COALESCE(po.s, 0)::numeric(14,2)                                  AS payouts
  FROM public.merchants m
  LEFT JOIN (SELECT merchant_id,
                    sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END) AS s
               FROM public.merchant_ledger GROUP BY merchant_id) el ON el.merchant_id = m.id
  -- 1045: funded compensation only. A row counts if its writer moved money into
  -- merchant_cash_balances, and the only thing that does that is
  -- _merchant_cash_credit (it inserts the ledger row AND updates the balance);
  -- merchant_borne_excess is a bare INSERT that copies the current balance into
  -- balance_after and moves nothing. 'payout' stays IN: it is the same function
  -- with a negative amount, and excluding it would make every past cash payout
  -- reappear as money the merchant still has - a fix that manufactures the lie it
  -- was meant to remove.
  LEFT JOIN (SELECT merchant_id, sum(amount) AS s
               FROM public.merchant_cash_ledger
              WHERE kind <> 'merchant_borne_excess'
              GROUP BY merchant_id) cl ON cl.merchant_id = m.id
  -- Cash already paid out (kind = payout, a negative row of the same ledger), shown as its
  -- own figure so a merchant sees why compensations dropped. Same rows, no new table.
  LEFT JOIN (SELECT merchant_id, sum(-amount) AS s
               FROM public.merchant_cash_ledger WHERE kind = 'payout' GROUP BY merchant_id) po ON po.merchant_id = m.id
  LEFT JOIN public.merchant_commission_accounts ca ON ca.merchant_id = m.id
  LEFT JOIN (SELECT o.merchant_id, sum(o.subtotal) AS s
               FROM public.orders o
               JOIN public.order_direct_payments d ON d.order_id = o.id
              WHERE o.status = 'delivered' AND d.state = 'confirmed'
              GROUP BY o.merchant_id) dr ON dr.merchant_id = m.id
  -- A delivered cash or direct-transfer order since the reconcile date with no commission row
  -- yet: the merchant's dues are not final, so the headline is unknown, not a number.
  LEFT JOIN (SELECT o.merchant_id, count(*) AS n
               FROM public.orders o
              WHERE o.status = 'delivered'
                AND o.merchant_id IS NOT NULL
                AND o.created_at >= (SELECT reconcile_from FROM public.merchant_wallet_settings WHERE id = 1)
                AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                     OR EXISTS (SELECT 1 FROM public.order_direct_payments d WHERE d.order_id = o.id))
                AND NOT EXISTS (SELECT 1 FROM public.order_direct_payments d
                                 WHERE d.order_id = o.id AND d.state IN ('cancelled', 'closed_unpaid'))
                AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                                 WHERE l.order_id = o.id AND l.kind = 'commission')
              GROUP BY o.merchant_id) pend ON pend.merchant_id = m.id
UNION ALL
SELECT 'captain'::text,
       d.id,
       d.user_id,
       (w.bal - COALESCE(c.s, 0))::numeric(14,2)                         AS earnings,
       COALESCE(c.s, 0)::numeric(14,2)                                   AS compensations,
       w.bal::numeric(14,2)                                              AS owed_to_you,
       GREATEST(-COALESCE(da.balance, 0), 0)::numeric(14,2)              AS dues,
       GREATEST(w.bal - GREATEST(-COALESCE(da.balance, 0), 0), 0)::numeric(14,2) AS available,
       GREATEST(GREATEST(-COALESCE(da.balance, 0), 0) - w.bal, 0)::numeric(14,2) AS shortfall,
       GREATEST(COALESCE(da.balance, 0), 0)::numeric(14,2)               AS prepaid_credit,
       0::numeric(14,2)                                                  AS earnings_direct,
       COALESCE(ob.s, 0)::numeric(14,2)                                  AS cash_goods_held,
       ob.due                                                            AS cash_goods_due_at,
       0                                                                 AS pending_commission_orders,
       true                                                              AS dues_known,
       (e.n IS NOT NULL OR da.driver_id IS NOT NULL OR ob.s IS NOT NULL) AS has_activity,
       now()                                                             AS as_of,
       NULL::numeric(14,2)                                               AS payouts
  FROM public.drivers d
  CROSS JOIN LATERAL (SELECT COALESCE(public._driver_withdrawable_balance(d.id), 0) AS bal) w
  LEFT JOIN (SELECT driver_id, sum(amount) AS s FROM public.driver_earnings
              WHERE bucket = 'compensations' GROUP BY driver_id) c ON c.driver_id = d.id
  LEFT JOIN (SELECT driver_id, count(*) AS n FROM public.driver_earnings GROUP BY driver_id) e ON e.driver_id = d.id
  LEFT JOIN public.driver_commission_accounts da ON da.driver_id = d.id
  LEFT JOIN (SELECT driver_id, sum(amount) AS s, min(due_at) AS due
               FROM public.driver_obligations
              WHERE kind = 'goods' AND status IN ('open', 'disputed')
              GROUP BY driver_id) ob ON ob.driver_id = d.id;

-- Postcheck: the filter is in the live view, not only in this file's text.
DO $post$
BEGIN
  IF position('merchant_borne_excess' in pg_get_viewdef('public.account_wallet_balances'::regclass)) = 0 THEN
    RAISE EXCEPTION '1045: account_wallet_balances does not exclude merchant_borne_excess';
  END IF;
END
$post$;

-- Every kind the live CHECK allows must be classified. gift_cover is listed as funded
-- ahead of 881: a kind meant to cover a merchant's loss is money, and the burden of
-- proof belongs on whoever posts it.
DO $kinds$
DECLARE
  v_kind text;
  v_funded text[] := ARRAY['stop_remittance_shortfall','guarantee_payout','customer_refusal',
                           'adjust','payout','gift_cover'];
  v_informational text[] := ARRAY['merchant_borne_excess'];
BEGIN
  FOR v_kind IN
    SELECT DISTINCT m[1]
      FROM pg_constraint c,
           regexp_matches(pg_get_constraintdef(c.oid), '''([^'']+)''::text', 'g') m
     WHERE c.conrelid = 'public.merchant_cash_ledger'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) ~ '\(kind = ANY'
  LOOP
    IF NOT (v_kind = ANY (v_funded) OR v_kind = ANY (v_informational)) THEN
      RAISE EXCEPTION '1045: merchant_cash_ledger kind % is neither funded nor informational here; decide which and add it to this file', v_kind;
    END IF;
  END LOOP;
END
$kinds$;
