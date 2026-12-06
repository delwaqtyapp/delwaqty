-- 928 rollback: restore 851's account_wallet_balances exactly as it stood.
--
-- Guarded, not blind. It creates 928's definition in pg_temp, deparses it with
-- pg_get_viewdef and compares that with the live view; unless they are the same
-- definition it refuses and changes nothing. So it cannot restore 851 over a view
-- somebody changed after 928, and it cannot fire in a database that never had
-- 928.
--
-- It then restores 851's definition from the pinned text - the same text the
-- migration pins as its predecessor - and re-issues the grant 928 re-issued.
-- 928 changed nothing else, so nothing else is restored.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ── the successor, pinned: 928's definition, whole ────────────────────────
-- >>> pin:928
CREATE TEMP VIEW _928_pin_928 AS
SELECT 'merchant'::text AS account_type,
       m.id AS account_id,
       m.owner_user_id,
       COALESCE(el.s, 0)::numeric(14,2)                                  AS earnings,
       COALESCE(cb.balance, 0)::numeric(14,2)                            AS compensations,
       (COALESCE(el.s, 0) + COALESCE(cb.balance, 0))::numeric(14,2)      AS owed_to_you,
       GREATEST(-COALESCE(ca.balance, 0), 0)::numeric(14,2)              AS dues,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(COALESCE(el.s, 0) + COALESCE(cb.balance, 0)
                          - GREATEST(-COALESCE(ca.balance, 0), 0), 0)::numeric(14,2)
       END                                                               AS available,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(GREATEST(-COALESCE(ca.balance, 0), 0)
                          - (COALESCE(el.s, 0) + COALESCE(cb.balance, 0)), 0)::numeric(14,2)
       END                                                               AS shortfall,
       GREATEST(COALESCE(ca.balance, 0), 0)::numeric(14,2)               AS prepaid_credit,
       COALESCE(dr.s, 0)::numeric(14,2)                                  AS earnings_direct,
       NULL::numeric(14,2)                                               AS cash_goods_held,
       NULL::timestamptz                                                 AS cash_goods_due_at,
       COALESCE(pend.n, 0)::integer                                      AS pending_commission_orders,
       (COALESCE(pend.n, 0) = 0)                                         AS dues_known,
       (el.s IS NOT NULL OR cb.balance IS NOT NULL OR ca.merchant_id IS NOT NULL
        OR dr.s IS NOT NULL)                                             AS has_activity,
       now()                                                             AS as_of,
       COALESCE(po.s, 0)::numeric(14,2)                                  AS payouts
  FROM public.merchants m
  LEFT JOIN (SELECT merchant_id,
                    sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END) AS s
               FROM public.merchant_ledger GROUP BY merchant_id) el ON el.merchant_id = m.id
  -- The cash side is the balance the money path keeps, not the sum of the ledger:
  -- merchant_borne_excess rows are memos written beside the balance, with
  -- balance_after copied and merchant_cash_balances untouched, so summing them
  -- showed a merchant his own uncovered insurance loss as money he could take.
  LEFT JOIN public.merchant_cash_balances cb ON cb.merchant_id = m.id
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
                -- An order whose own rate makes the commission zero is settled with
                -- no row to show for it: _mwallet_post returns early on a zero amount
                -- and both ledgers carry CHECK (amount <> 0), so absence of a row
                -- cannot mean unsettled when there was never an amount to post.
                -- The rate is the one the posting path would use for this order.
                AND round(COALESCE(o.subtotal, 0) * COALESCE(
                      public._resolve_commission_rate('merchant', o.merchant_id,
                                                      public._merchant_region(o.merchant_id)), 0)
                      / 100, 2) <> 0
                -- ... and only when that rate was already in force when the order
                -- was created. If a rate row changed afterwards, the rate this
                -- order settled under cannot be read from the current rows, so a
                -- missing commission stays pending (unknown) instead of being read
                -- as settled at zero. A rate cut must not be able to turn a debit
                -- nobody posted into a settled order.
                AND NOT EXISTS (
                      SELECT 1 FROM public.commission_rates cr
                       WHERE cr.entity_type = 'merchant'
                         AND ((cr.scope = 'individual' AND cr.entity_id = o.merchant_id)
                           OR (cr.scope = 'governorate' AND cr.entity_id =
                                 public._region_governorate_id(public._merchant_region(o.merchant_id)))
                           OR (cr.scope = 'platform' AND cr.entity_id IS NULL))
                         AND cr.set_at > o.created_at)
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
-- <<< pin:928

DO $guard$
DECLARE
  v_live text;
  v_pin  text;
BEGIN
  IF to_regclass('public.account_wallet_balances') IS NULL THEN
    RAISE EXCEPTION '928 rollback: account_wallet_balances is not in this database; nothing has been changed by this attempt.';
  END IF;
  v_live := pg_get_viewdef('public.account_wallet_balances'::regclass, true);
  v_pin  := pg_get_viewdef('pg_temp._928_pin_928'::regclass, true);
  IF btrim(v_live) <> btrim(v_pin) THEN
    RAISE EXCEPTION '928 rollback: the live view is not 928''s definition, so this rollback is aimed at the wrong state and changes nothing. Live definition: %', v_live;
  END IF;
END $guard$;

DROP VIEW pg_temp._928_pin_928;

-- >>> view:851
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
  LEFT JOIN (SELECT merchant_id, sum(amount) AS s
               FROM public.merchant_cash_ledger GROUP BY merchant_id) cl ON cl.merchant_id = m.id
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
-- <<< view:851

REVOKE ALL ON public.account_wallet_balances FROM PUBLIC, anon, authenticated;

-- ── postcheck: the definition the rollback exists to restore ──────────────
DO $post$
DECLARE v_def text;
BEGIN
  v_def := pg_get_viewdef('public.account_wallet_balances'::regclass, true);
  IF position('merchant_cash_ledger' IN v_def) = 0 THEN
    RAISE EXCEPTION '928 rollback postcheck: the cash side does not sum merchant_cash_ledger, so 851 is not restored';
  END IF;
  IF position('merchant_cash_balances' IN v_def) > 0 THEN
    RAISE EXCEPTION '928 rollback postcheck: the balance read survived the rollback';
  END IF;
  IF has_table_privilege('authenticated', 'public.account_wallet_balances', 'SELECT')
     OR has_table_privilege('anon', 'public.account_wallet_balances', 'SELECT') THEN
    RAISE EXCEPTION '928 rollback postcheck: account_wallet_balances is readable by authenticated or anon directly';
  END IF;
END $post$;
