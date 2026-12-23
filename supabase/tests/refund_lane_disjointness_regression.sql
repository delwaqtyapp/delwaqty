-- refund_lane_disjointness_regression.sql
--
-- WHY THIS FILE IS A DISJOINTNESS TEST AND NOT A BOUND.
--
-- A refund at the till and a refund on the platform are two ledgers, and nothing joins them:
--
--   * a cashier return names a TILL sale: pos_returns.sale_id uuid NOT NULL REFERENCES
--     public.pos_sales(id) (984), and cashier_return_sale resolves its sale from pos_sales and
--     reads no order (1001);
--   * pos_sales carries no order column - 340 adds shift_id, pos_customer_id, created_offline_at,
--     442 adds branch_id, staff_id, request_hash - and no migration in the tree reads a pos_sales
--     row by an order id;
--   * the till's customer is a merchant-scoped row in pos_customers (name, phone, notes) with no
--     user_id and no wallet, so not even the person is shared;
--   * the platform side is orders, refund_requests, wallet_transactions and
--     merchant_insurance_ledger, which is what refundable_remaining(uuid) (1024) reads;
--   * 856's own header says it: a till sale "has no order, no customer wallet", and a till return
--     must not call the platform refund path because "it would invent money".
--
-- So the two lanes cannot both be refunding one invoice, and a test that tried to bound them
-- together would have to build an invoice that exists in both - which means inventing the join key
-- first. The guard that can be written today is that the ledgers stay apart. The day a migration
-- adds the link, this file goes red and whoever added it has to answer what bounds the pair before
-- it ships. That is the point: the absence of the key is the invariant, and an invariant nobody
-- asserts is one a future migration can quietly break.
--
-- What this file does NOT prove: that either lane is bounded. 1234 (on master) bounds the
-- platform writers through _order_refund_credited, 1024 (PR #1102, still open) would bound
-- them through refundable_remaining, and 1001 bounds the till's per-line arithmetic
-- (QTY_EXCEEDS_REFUNDABLE per line, cumulative amount); those are their own files' tests.
-- This one only keeps the two from becoming one. Re-cut 2026-12-12 from PR #1219
-- (head ac4b43e, 824 commits behind master 5dbfff7) with the 1234 helper and
-- request_refund added to the writer list, because neither existed in the list then.
--
-- Read-only on purpose: every assertion is a question to the catalog or to a function body, with
-- no fixtures and no writes, so it runs on whatever database the chain built and cannot itself
-- create the state it is looking for.
--
-- platform_commissions is deliberately in neither family: it carries an 'order' and a 'pos_sale'
-- reference_type by design, it is a commission record rather than a purchase or a refund, and
-- nothing in it hands customer money back.

BEGIN;
SELECT plan(14);

-- The tables this file is about. Asked first and separately, because "no edge between them" is
-- also the answer an empty database gives, and a missing table must not read as a pass.
SELECT ok(to_regclass('public.pos_sales') IS NOT NULL,
          'pos_sales exists (a missing table must not pass as "no link")');
SELECT ok(to_regclass('public.pos_returns') IS NOT NULL,
          'pos_returns exists');
SELECT ok(to_regclass('public.pos_customers') IS NOT NULL,
          'pos_customers exists');
SELECT ok(to_regclass('public.orders') IS NOT NULL,
          'orders exists');
SELECT ok(to_regclass('public.refund_requests') IS NOT NULL,
          'refund_requests exists');

-- A cashier return names a till sale.
SELECT ok(EXISTS (
         SELECT 1 FROM pg_constraint c
          WHERE c.contype = 'f'
            AND c.conrelid = 'public.pos_returns'::regclass
            AND c.confrelid = 'public.pos_sales'::regclass),
       'a cashier return names a till sale: pos_returns -> pos_sales');

-- No column names the other lane, in either direction. The FK sweep below only sees edges somebody
-- declared as a foreign key; this one sees the plain uuid column that is the usual first step.
SELECT is_empty($q$
  SELECT c.relname || '.' || a.attname AS offending_column
    FROM pg_attribute a
    JOIN pg_class c ON c.oid = a.attrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND a.attnum > 0 AND NOT a.attisdropped
     AND (   (c.relname IN ('pos_sales','pos_returns','pos_return_lines','pos_sale_payments',
                            'pos_debt_ledger','pos_stock_moves','pos_customers')
              AND a.attname IN ('order_id','orders_id'))
          OR (c.relname IN ('orders','refund_requests','wallet_transactions',
                            'merchant_insurance_ledger')
              AND a.attname IN ('sale_id','pos_sale_id','pos_return_id')))
$q$, 'no till record carries an order column and no platform refund record carries a till-sale column');

-- No foreign key joins the two families, in either direction.
SELECT is_empty($q$
  WITH till(t) AS (VALUES ('pos_sales'),('pos_returns'),('pos_return_lines'),('pos_sale_payments'),
                          ('pos_debt_ledger'),('pos_stock_moves'),('pos_customers')),
       plat(t) AS (VALUES ('orders'),('refund_requests'),('wallet_transactions'),
                          ('merchant_insurance_ledger'))
  SELECT cl.relname || '.' || c.conname || ' -> ' || fl.relname AS offending_fk
    FROM pg_constraint c
    JOIN pg_class cl ON cl.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = cl.relnamespace
    JOIN pg_class fl ON fl.oid = c.confrelid
    JOIN pg_namespace fn ON fn.oid = fl.relnamespace
   WHERE c.contype = 'f' AND n.nspname = 'public' AND fn.nspname = 'public'
     AND (   (cl.relname IN (SELECT t FROM till) AND fl.relname IN (SELECT t FROM plat))
          OR (cl.relname IN (SELECT t FROM plat) AND fl.relname IN (SELECT t FROM till)))
$q$, 'no foreign key joins a till record to a platform order or a platform refund record');

-- The three columns that would carry the link, named so a red line says which one appeared.
SELECT ok(NOT EXISTS (SELECT 1 FROM pg_attribute
                       WHERE attrelid = 'public.pos_returns'::regclass
                         AND attname = 'order_id' AND NOT attisdropped),
          'pos_returns has no order_id');
SELECT ok(NOT EXISTS (SELECT 1 FROM pg_attribute
                       WHERE attrelid = 'public.pos_sales'::regclass
                         AND attname = 'order_id' AND NOT attisdropped),
          'pos_sales has no order_id');
SELECT ok(NOT EXISTS (SELECT 1 FROM pg_attribute
                       WHERE attrelid = 'public.pos_customers'::regclass
                         AND attname = 'user_id' AND NOT attisdropped),
          'pos_customers has no user_id: the till customer is not a platform user');

-- The bodies agree with the schema. A column nobody reads cannot move money, and this half is what
-- catches a body that reaches across even if the column sweep above were ever satisfied by a
-- differently-named key.
SELECT ok(
  (SELECT prosrc FROM pg_proc
    WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)')) IS NOT NULL
  AND (SELECT prosrc FROM pg_proc
        WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'))
      !~* 'public\.(orders|refund_requests|wallet_transactions)',
  'cashier_return_sale exists and its body reads no platform order/refund/wallet table');

SELECT ok(
  (SELECT prosrc FROM pg_proc
    WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)')) IS NOT NULL
  AND (SELECT prosrc FROM pg_proc
        WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)'))
      !~* 'public\.(orders|refund_requests|wallet_transactions)',
  'cashier_return_undo exists and its body reads no platform order/refund/wallet table');

-- The platform writers: _order_refund_credited is 1234's helper on master and request_refund
-- is the customer's door into the same bound; refundable_remaining does not exist until 1024
-- (PR #1102) lands, and an absent function cannot reach across, so it is tolerated here and
-- its own file pins it. At least one writer must exist, or this assertion would be vacuous.
SELECT ok(
  EXISTS (SELECT 1 FROM (VALUES
            ('public.refundable_remaining(uuid)'),
            ('public._order_refund_credited(uuid)'),
            ('public.request_refund(uuid,text,text,numeric)'),
            ('public.admin_review_refund(uuid,boolean,text,numeric)'),
            ('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'),
            ('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'),
            ('public.captain_report_customer_refused(uuid,text)')) v(sig)
           WHERE to_regprocedure(v.sig) IS NOT NULL)
  AND NOT EXISTS (SELECT 1 FROM (VALUES
            ('public.refundable_remaining(uuid)'),
            ('public._order_refund_credited(uuid)'),
            ('public.request_refund(uuid,text,text,numeric)'),
            ('public.admin_review_refund(uuid,boolean,text,numeric)'),
            ('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'),
            ('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'),
            ('public.captain_report_customer_refused(uuid,text)')) v(sig)
           WHERE (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure(v.sig))
                 ~* 'pos_(returns|sales|customers)'),
  'the platform refund writers exist and none of them reads the till lane');

SELECT * FROM finish();
ROLLBACK;
