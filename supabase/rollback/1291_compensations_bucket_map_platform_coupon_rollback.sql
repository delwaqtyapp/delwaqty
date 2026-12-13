-- Rollback for 1291_compensations_bucket_map_platform_coupon.sql (which is 851's body).
--
-- NOTE ON PRODUCTION, which no other rollback in this tree needs: 1285 has no file in the tree, so
-- the objects this rollback removes are objects production already had before 1291 ever ran, and
-- rolling 1291 back there removes 1285's effect with it. There is no migration to re-apply to put
-- them back: the file is on branch `feat/1285-compensations-bucket-map` at `5292e075c` and 1291 is
-- its only route into the tree. Run this on production only as a deliberate removal of 851's wallet
-- accounting, not as a tidy-up of 1291.
-- Removes the core hook line, the helper, the RPCs and views, and the bucket columns, and
-- restores the merchant_cash_ledger kind CHECK without 'gift_cover'.
-- Compensation rows already written (type 'cancellation_compensation') are real money
-- movements and are NOT deleted.

DO $r$
DECLARE d text; call constant text := E'  PERFORM public._pay_shop_cancel_compensation(p_order_id);\n\n';
BEGIN
  -- The kind CHECK is restored without gift_cover AND without platform_coupon, so a row
  -- carrying either would be rejected by the restored constraint. Say that, by name, rather
  -- than assuming there are none: a rollback that cannot restore cleanly refuses and says
  -- why, and a person then decides what to do with the money rows.
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE kind = 'gift_cover') THEN
    RAISE EXCEPTION '1291 rollback refused: gift_cover rows exist in merchant_cash_ledger, and the restored kind CHECK would not allow them';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE kind = 'platform_coupon') THEN
    RAISE EXCEPTION '1291 rollback refused: platform_coupon rows exist in merchant_cash_ledger (%). The restored kind CHECK does not allow platform_coupon, and these are platform-funded shop credits - real money. Decide what to do with them before rolling back.', (SELECT count(*) FROM public.merchant_cash_ledger WHERE kind = 'platform_coupon');
  END IF;
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF position('_pay_shop_cancel_compensation' IN d) > 0 THEN
    IF (length(d) - length(replace(d, call, ''))) / length(call) <> 1 THEN
      RAISE EXCEPTION '1291 rollback: hook line not found exactly once in the core';
    END IF;
    EXECUTE replace(d, call, '');
  END IF;
END
$r$;

DROP FUNCTION IF EXISTS public._pay_shop_cancel_compensation(uuid);
DROP FUNCTION IF EXISTS public.my_wallet_summary(text, uuid);
DROP FUNCTION IF EXISTS public.my_day_movement(text, uuid, date);
DROP FUNCTION IF EXISTS public._wallet_resolve_account(text, uuid);
DROP VIEW IF EXISTS public.account_wallet_balances;
DROP VIEW IF EXISTS public.account_day_totals;

ALTER TABLE public.merchant_ledger            DROP CONSTRAINT IF EXISTS merchant_ledger_bucket_known;
ALTER TABLE public.merchant_cash_ledger       DROP CONSTRAINT IF EXISTS merchant_cash_ledger_bucket_known;
ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_bucket_known;
ALTER TABLE public.driver_earnings            DROP CONSTRAINT IF EXISTS driver_earnings_bucket_known;
ALTER TABLE public.driver_commission_ledger   DROP CONSTRAINT IF EXISTS driver_commission_ledger_bucket_known;
ALTER TABLE public.merchant_ledger            DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.merchant_cash_ledger       DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.merchant_commission_ledger DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.driver_earnings            DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.driver_commission_ledger   DROP COLUMN IF EXISTS bucket;

-- Restore the kind CHECK from the LIVE list minus gift_cover (never a retyped list: 749's
-- 'payout' and anything added since must survive).
DO $k$
DECLARE c text; def text; kinds text[];
BEGIN
  SELECT conname, pg_get_constraintdef(oid) INTO STRICT c, def FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%';
  SELECT array_agg(t.m[1] ORDER BY t.ord) INTO kinds
    FROM regexp_matches(def, '''([^'']+)''::text', 'g') WITH ORDINALITY AS t(m, ord)
   WHERE t.m[1] <> 'gift_cover';
  IF kinds IS NULL OR NOT ('payout' = ANY(kinds)) THEN
    RAISE EXCEPTION '1291 rollback: kind CHECK not read as expected: %', def;
  END IF;
  EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c);
  EXECUTE format('ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT %I CHECK (kind IN (%s))',
                 c, (SELECT string_agg(quote_literal(k), ',') FROM unnest(kinds) k));
END
$k$;

DO $post$
BEGIN
  IF to_regprocedure('public._pay_shop_cancel_compensation(uuid)') IS NOT NULL
     OR position('_pay_shop_cancel_compensation' IN
          pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure)) > 0
     OR EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema='public' AND column_name='bucket'
                   AND table_name IN ('merchant_ledger','merchant_cash_ledger','merchant_commission_ledger','driver_earnings','driver_commission_ledger')) THEN
    RAISE EXCEPTION '1291 rollback postcheck: something was left behind';
  END IF;
END
$post$;
