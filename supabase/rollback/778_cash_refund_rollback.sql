-- Rollback for 778: the cash-refund feature comes out whole.
--
-- WARNING - what is open again after this runs:
-- * A cash order cannot be refunded at all. request_refund, merchant_review_refund,
--   admin_review_refund and the settle path are gone, so a customer who paid cash
--   and got nothing has no in-app route to their money.
-- * The escalation sweep stops, so a merchant who ignores a refund request no
--   longer escalates to admin on its own.
-- * merchant_statement goes back to 777's body: no per-order refund line, no
--   reversed-commission handling, no goods-cash side (cash_entries, cash_balance,
--   cash_owed), no refunds / commission_reversed / net_after_refunds totals.
-- * _merchant_cash_credit goes back to the body 749 leaves: a credit no longer
--   pays down refund debt first, because nothing can create that debt any more.
--
-- WHAT THIS ROLLBACK WILL NOT DO:
-- * It does not reverse money that was already refunded. Customer credits and
--   merchant cash-ledger rows written by 778 stay where they are; the ledger is
--   an audit record, and deleting it would hide money that actually moved.
-- * It does not narrow the widened CHECK constraints (merchant_cash_ledger_kind_check,
--   platform_credit_ledger_kind_check, refund_requests_status_check) or drop the
--   partial unique indexes 778 installed. Rows already written carry the new kinds
--   and statuses, so narrowing would fail on live data; the wider checks are
--   harmless once the code that writes those kinds is gone. It also keeps the
--   refund_requests audit columns (funded_by, credited_at, commission_reversed, ...)
--   and merchant_cash_balances.owed for the same reason: they record refunds that
--   really happened.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.
--
-- The two restored bodies below were spliced verbatim from their sources, not
-- retyped: _merchant_cash_credit from supabase/migrations/749_settlement_fix.sql
-- and merchant_statement from 777_statement_paging.sql (the 5-argument body that
-- already carries 652's region-aware guard and 655's write-scope guard).

-- ─── 1. stop the escalation sweep ─────────────────────────────────────────
DO $rb$
BEGIN
  IF to_regproc('cron.schedule') IS NOT NULL
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'refund-escalation-sweep') THEN
    PERFORM cron.unschedule('refund-escalation-sweep');
  END IF;
END
$rb$;

-- ─── 2. restore _merchant_cash_credit to the pre-778 body ─────────────────
CREATE OR REPLACE FUNCTION public._merchant_cash_credit(p_merchant uuid, p_amount numeric, p_order uuid, p_kind text, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_new numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_cash_balances (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT balance INTO v_new FROM public.merchant_cash_balances WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := COALESCE(v_new, 0) + p_amount;
  INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, public._749_clean_text(p_reason), p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.merchant_cash_balances SET balance = v_new, updated_at = now() WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_cash_credit(uuid, numeric, uuid, text, text, uuid) FROM PUBLIC, anon, authenticated;

-- ─── 3. restore merchant_statement to 777's body ──────────────────────────
-- 778 dropped the 3-argument form and owns the 5-argument one; restoring 777's
-- body puts the refund line and the goods-cash side back out of the statement.
CREATE OR REPLACE FUNCTION public.merchant_statement(
  p_merchant_id uuid, p_from date, p_to date, p_limit integer DEFAULT 200, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_from timestamptz;
  v_to timestamptz;
  v_rows jsonb;
  v_tot jsonb;
  v_pay jsonb;
  v_led jsonb;
  v_limit integer;
  v_offset integer;
  v_total integer;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 366 THEN
    RAISE EXCEPTION 'INVALID_RANGE';
  END IF;
  IF NOT (public._is_merchant_owner_only(p_merchant_id)
          -- 652's guard, kept: the permission is checked against the
          -- merchant's own region, so a grant scoped to another region cannot
          -- read this merchant's money. The write-scope check stays as the
          -- second half of the gate.
          OR (public.admin_has_row_permission('FINANCIAL_VIEW',
                                             public._merchant_region_id(p_merchant_id)) /* 652 */
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_limit := least(greatest(COALESCE(p_limit, 200), 1), 500);
  v_offset := greatest(COALESCE(p_offset, 0), 0);
  v_from := p_from::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_to + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  WITH base AS (
    SELECT o.id, o.created_at, o.payment_method, o.payment_status,
           COALESCE(c.gross_amount, o.subtotal, 0) AS goods, COALESCE(o.delivery_fee, 0) AS delivery_fee,
           c.commission_amount, c.net_amount, c.status AS commission_status,
           (o.payment_status = 'refunded') AS refunded
      FROM public.orders o
      LEFT JOIN LATERAL (SELECT pc.* FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id AND pc.status <> 'reversed'
                          ORDER BY pc.created_at DESC LIMIT 1) c ON true
     WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
       AND o.created_at >= v_from AND o.created_at < v_to
  )
  SELECT COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'order_id', b.id, 'date', b.created_at, 'payment_method', b.payment_method,
                     'goods', b.goods, 'delivery_fee', b.delivery_fee,
                     'commission', b.commission_amount, 'net', b.net_amount,
                     'commission_status', COALESCE(b.commission_status, 'pending'),
                     'refunded', b.refunded) ORDER BY b.created_at, b.id)
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT v_limit OFFSET v_offset) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base WHERE NOT refunded),
                            'goods', (SELECT COALESCE(sum(goods), 0) FROM base WHERE NOT refunded),
                            'delivery_fee', (SELECT COALESCE(sum(delivery_fee), 0) FROM base WHERE NOT refunded),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base WHERE NOT refunded),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base WHERE NOT refunded),
                            'orders_without_commission', (SELECT count(*) FROM base WHERE NOT refunded AND commission_amount IS NULL),
                            'refunded_orders', (SELECT count(*) FROM base WHERE refunded),
                            'truncated', (SELECT count(*)::bigint > v_offset::bigint + v_limit::bigint FROM base)),
         (SELECT count(*) FROM base)
    INTO v_rows, v_tot, v_total;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'created_at', r.created_at)
                            ORDER BY r.created_at), '[]'::jsonb)
    INTO v_pay FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id AND r.created_at >= v_from AND r.created_at < v_to;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'order_id', l.order_id, 'entry_type', l.entry_type,
                            'amount', l.amount, 'description', l.description, 'created_at', l.created_at)
                            ORDER BY l.created_at), '[]'::jsonb)
    INTO v_led FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.created_at >= v_from AND l.created_at < v_to;

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'from', p_from, 'to', p_to, 'currency', 'EGP',
                            'kind', 'sales_report', 'orders', v_rows, 'totals', v_tot,
                            'page', jsonb_build_object(
                              'limit', v_limit, 'offset', v_offset,
                              'returned', COALESCE(jsonb_array_length(v_rows), 0),
                              'total', COALESCE(v_total, 0),
                              'has_more', COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint,
                              -- bigint on purpose: p_offset may be up to 2^31-1,
                              -- and integer addition of it plus a limit overflows.
                              'next_offset', CASE WHEN COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint
                                                  THEN (v_offset::bigint + v_limit::bigint)::integer ELSE NULL END),
                            'payout_requests', v_pay, 'ledger_entries', v_led);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) TO authenticated;

-- ─── 4. drop the functions 778 created ────────────────────────────────────
-- Order matters only for readability: none of these is called by another one
-- through a dependency PostgreSQL tracks.
DROP FUNCTION IF EXISTS public.admin_review_refund(uuid, boolean, text, numeric);
DROP FUNCTION IF EXISTS public.merchant_review_refund(uuid, boolean, text, numeric);
DROP FUNCTION IF EXISTS public.request_refund(uuid, text, text, numeric);
DROP FUNCTION IF EXISTS public._refund_settle(uuid, numeric, uuid, text, text);
DROP FUNCTION IF EXISTS public._refund_reverse_commission(uuid, uuid);
DROP FUNCTION IF EXISTS public._refund_debit_merchant(uuid, uuid, numeric, uuid, text);
DROP FUNCTION IF EXISTS public._refund_credit_customer(uuid, uuid, numeric, uuid);
DROP FUNCTION IF EXISTS public._refund_escalation_sweep();
DROP FUNCTION IF EXISTS public.admin_platform_refund_losses(date, date);
DROP FUNCTION IF EXISTS public._order_cash_settled(uuid);
DROP FUNCTION IF EXISTS public._order_goods_paid(uuid);

-- ─── 5. drop the loss table ───────────────────────────────────────────────
DROP TABLE IF EXISTS public.platform_refund_losses;

-- ─── 6. drop the settings 778 added ───────────────────────────────────────
-- Nothing reads them once the functions above are gone.
ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS refund_escalation_hours,
  DROP COLUMN IF EXISTS merchant_cash_warn_threshold,
  DROP COLUMN IF EXISTS merchant_cash_negative_limit;

-- ─── 7. postchecks: fail loudly on any residue ────────────────────────────
DO $pc$
DECLARE
  missing text;
  body text;
BEGIN
  SELECT string_agg(sig, ', ') INTO missing
    FROM (VALUES
      ('public.admin_review_refund(uuid,boolean,text,numeric)'),
      ('public.merchant_review_refund(uuid,boolean,text,numeric)'),
      ('public.request_refund(uuid,text,text,numeric)'),
      ('public._refund_settle(uuid,numeric,uuid,text,text)'),
      ('public._refund_reverse_commission(uuid,uuid)'),
      ('public._refund_debit_merchant(uuid,uuid,numeric,uuid,text)'),
      ('public._refund_credit_customer(uuid,uuid,numeric,uuid)'),
      ('public._refund_escalation_sweep()'),
      ('public.admin_platform_refund_losses(date,date)'),
      ('public._order_cash_settled(uuid)'),
      ('public._order_goods_paid(uuid)')
    ) v(sig)
   WHERE to_regprocedure(sig) IS NOT NULL;
  IF missing IS NOT NULL THEN
    RAISE EXCEPTION '778 rollback left functions behind: %', missing;
  END IF;

  IF to_regclass('public.platform_refund_losses') IS NOT NULL THEN
    RAISE EXCEPTION '778 rollback left public.platform_refund_losses in place';
  END IF;

  SELECT string_agg(column_name, ', ') INTO missing
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'platform_settings'
     AND column_name IN ('refund_escalation_hours', 'merchant_cash_warn_threshold', 'merchant_cash_negative_limit');
  IF missing IS NOT NULL THEN
    RAISE EXCEPTION '778 rollback left platform_settings columns behind: %', missing;
  END IF;

  IF to_regproc('cron.schedule') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'refund-escalation-sweep') THEN
      RAISE EXCEPTION '778 rollback left the refund-escalation-sweep cron job scheduled';
    END IF;
  END IF;

  -- merchant_statement: back to 777's shape.
  IF to_regprocedure('public.merchant_statement(uuid,date,date)') IS NOT NULL THEN
    RAISE EXCEPTION 'the 3-argument merchant_statement is back; 777 dropped it';
  END IF;
  SELECT pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure) INTO body;
  IF body NOT LIKE '%next_offset%' THEN
    RAISE EXCEPTION 'merchant_statement lost 777''s next_offset';
  END IF;
  IF body LIKE '%refunded_amount%' OR body LIKE '%cash_entries%' OR body LIKE '%net_after_refunds%' THEN
    RAISE EXCEPTION 'merchant_statement still carries 778''s refund side';
  END IF;

  -- _merchant_cash_credit: back to the body that does not pay down owed debt.
  SELECT pg_get_functiondef('public._merchant_cash_credit(uuid,numeric,uuid,text,text,uuid)'::regprocedure) INTO body;
  IF body LIKE '%owed refund debt%' THEN
    RAISE EXCEPTION '_merchant_cash_credit still carries 778''s owed-debt paydown';
  END IF;
END
$pc$;
