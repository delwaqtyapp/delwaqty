-- Rollback for 912 (the refusal reason, the customer debt, the order block, the
-- merchant charge and the refusal reversal).
--
-- This file removes money records, so it is careful in the same way 849's
-- rollback is: nothing that holds a real fact is dropped or narrowed under real
-- rows.
--
-- WHAT STAYS, AND WHY
--   * delivery_incidents.refusal_reason_code / refusal_photo_path and the two
--     merchant_dispute_* columns stay. They hold what a captain and a merchant
--     actually recorded while 912 was live; dropping them would destroy facts to
--     undo a rule.
--   * captain_report_customer_refused keeps its 3-arg shape. The third argument
--     defaults to null, so a 2-argument call still works; reverting to the exact
--     2-arg body would mean rewriting 849's function blind inside a rollback,
--     which is how a rollback becomes a second, unreviewed change.
--     CONSEQUENCE, stated plainly: after this rollback a merchant-fault refusal
--     still refunds the customer the fee as well as the goods. Nothing charges
--     the merchant for it any more, so the platform carries that fee until 912
--     is re-applied.
--   * driver_earnings.reversed_order_id stays when reversal rows exist (below).
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

-- the triggers first: without them the functions are unreachable, but an order
-- insert must not fail on a table that is about to disappear
DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;
DROP TRIGGER IF EXISTS trg_capture_customer_refusal_debt ON public.orders;

DROP FUNCTION IF EXISTS public.get_my_order_block();
DROP FUNCTION IF EXISTS public.admin_settle_customer_debt(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public.admin_write_off_customer_debt(uuid, text);
DROP FUNCTION IF EXISTS public.admin_reject_customer_refusal(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_refusal_charges(integer);
DROP FUNCTION IF EXISTS public.merchant_dispute_refusal_fee(uuid, text);
DROP FUNCTION IF EXISTS public._orders_refuse_while_indebted();
DROP FUNCTION IF EXISTS public._capture_customer_refusal_debt();

-- 533's lock state, restored exactly: the refusal-fee subtraction goes away with
-- the charge it was written for.
CREATE OR REPLACE FUNCTION public._merchant_lock_state(p_merchant uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  s public.merchant_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);
  v_end := a.grace_started_at + make_interval(hours => v_grace);
  IF s.lock_enabled IS NOT TRUE OR (a.override_until IS NOT NULL AND a.override_until > now()) THEN
    v_state := 'grace';
  ELSIF v_debt <= 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says
  ELSIF now() >= v_end OR v_debt >= v_cap THEN
    v_state := 'locked';
  ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN
    v_state := 'warning';
  ELSE
    v_state := 'grace';
  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_lock_state(uuid) FROM PUBLIC, anon, authenticated;

DO $post$
DECLARE
  v_rows bigint;
BEGIN
  IF to_regprocedure('public.admin_reject_customer_refusal(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.get_my_order_block()') IS NOT NULL
     OR to_regprocedure('public.merchant_refusal_charges(integer)') IS NOT NULL THEN
    RAISE EXCEPTION '912 rollback: a debt, charge or reversal function still exists';
  END IF;

  -- The reversal column goes only when no reversal row used it. Under real
  -- reversals the column stays: dropping it would orphan money the platform
  -- took back and leave an 'adjustment' row nobody can tie to an order.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE reversed_order_id IS NOT NULL) THEN
    RAISE NOTICE '912 rollback: reversal rows exist, driver_earnings.reversed_order_id left in place';
  ELSE
    DROP INDEX IF EXISTS public.driver_earnings_reversed_order_uidx;
    ALTER TABLE public.driver_earnings DROP COLUMN IF EXISTS reversed_order_id;
  END IF;

  -- Refuse to drop debts. A row here is a customer who owes the platform money.
  SELECT count(*) INTO v_rows FROM public.customer_delivery_debts;
  IF v_rows > 0 THEN
    RAISE EXCEPTION '912 rollback: % customer debt row(s) exist - settle or export them before rolling back', v_rows;
  END IF;
  DROP TABLE IF EXISTS public.customer_delivery_debts;

  IF EXISTS (SELECT 1 FROM public.delivery_incidents WHERE status = 'rejected') THEN
    RAISE NOTICE '912 rollback: rejected refusals exist, delivery_incidents_status_check left widened';
  ELSE
    ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_status_check;
    ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_status_check
      CHECK (status = ANY (ARRAY['open'::text, 'resolved'::text]));
  END IF;

  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
              WHERE kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')) THEN
    RAISE NOTICE '912 rollback: merchant refusal charges exist, the ledger kind check is left widened';
  ELSE
    ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_kind_check;
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_kind_check
      CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                               'commission_reversal'::text, 'delivery_commission_reversal'::text,
                               'adjust'::text]));
  END IF;

  IF EXISTS (SELECT 1 FROM public.financial_permissions
              WHERE permission IN ('reverse_captain_compensation',
                                   'settle_customer_debt',
                                   'write_off_customer_debt')) THEN
    RAISE NOTICE '912 rollback: the new permissions are granted to someone, financial_permissions_permission_check left widened';
  ELSE
    ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
    ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
      CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
        'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund']));
  END IF;

  -- the paths 912 depends on must still be there
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '912 rollback: the captain refusal path disappeared';
  END IF;
  IF to_regclass('public.driver_earnings_order_uidx') IS NULL
     OR to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION '912 rollback: a driver_earnings unique index disappeared';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '912 rollback: the lock still excludes refusal fees';
  END IF;
  RAISE NOTICE '912 rollback: the debt, the block, the merchant charge and the reversal are gone; 849''s guarantee is intact';
END $post$;
