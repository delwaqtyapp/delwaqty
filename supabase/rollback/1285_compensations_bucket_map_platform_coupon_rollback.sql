-- Rollback for 1285_compensations_bucket_map_platform_coupon.sql (which is 851's body).
-- Removes the core hook line, the helper, the RPCs and views, and the bucket objects 1285
-- created. On this repository's chain 851 created the five bucket columns and their five
-- constraints, so this rollback finds them commented 'pre-existing, created by 851' and
-- leaves them alone: it drops only what its own comments claim. Compensation rows already
-- written (type 'cancellation_compensation') are real money movements and are NOT deleted.
--
-- It does NOT restore merchant_cash_ledger's kind CHECK. 851 adds 'gift_cover' to that
-- CHECK (851:162-179) and 1168 adds 'platform_coupon' (1168:64-76). A rollback that rebuilt
-- the list without gift_cover would undo 851's work on this tree, and on production - where
-- 851 never ran and 1285 itself added gift_cover - it would leave nothing to undo but would
-- still risk dropping a kind another file installed. The refusal below is kept, because
-- leaving platform-funded money rows in a ledger whose file is gone is a decision for a
-- person, not for a rollback.

DO $r$
DECLARE d text; call constant text := E'  PERFORM public._pay_shop_cancel_compensation(p_order_id);\n\n';
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE kind = 'gift_cover') THEN
    RAISE EXCEPTION '1285 rollback refused: gift_cover rows exist in merchant_cash_ledger. This rollback no longer rebuilds the kind CHECK, so those rows would survive it; they are platform-funded shop credits and a person has to decide what happens to them before the file that wrote them goes away';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE kind = 'platform_coupon') THEN
    RAISE EXCEPTION '1285 rollback refused: % platform_coupon rows exist in merchant_cash_ledger. 1168 and 1169 write them and their CHECK stays; these are platform-funded shop credits - real money - and a person has to decide what happens to them before the file that pays them goes away', (SELECT count(*) FROM public.merchant_cash_ledger WHERE kind = 'platform_coupon');
  END IF;
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF position('_pay_shop_cancel_compensation' IN d) > 0 THEN
    IF (length(d) - length(replace(d, call, ''))) / length(call) <> 1 THEN
      RAISE EXCEPTION '1285 rollback: hook line not found exactly once in the core';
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

-- Drop only what 1285 created, by its own comments. Constraints first: dropping a column
-- takes its constraint with it, and then the constraint would be gone before its comment
-- could be read.
DO $drop$
DECLARE r record;
BEGIN
  FOR r IN SELECT conname, conrelid::regclass AS tbl FROM pg_constraint
            WHERE obj_description(oid, 'pg_constraint') = '1285: created here' LOOP
    EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', r.tbl, r.conname);
  END LOOP;
  FOR r IN SELECT c.relname AS tbl FROM pg_attribute a
             JOIN pg_class c ON c.oid = a.attrelid
             JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND a.attname = 'bucket' AND NOT a.attisdropped
              AND col_description(a.attrelid, a.attnum) = '1285: created here' LOOP
    EXECUTE format('ALTER TABLE public.%I DROP COLUMN bucket', r.tbl);
  END LOOP;
END
$drop$;

DO $post$
BEGIN
  IF to_regprocedure('public._pay_shop_cancel_compensation(uuid)') IS NOT NULL
     OR position('_pay_shop_cancel_compensation' IN
          pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure)) > 0
     OR EXISTS (SELECT 1 FROM pg_attribute a
                  JOIN pg_class c ON c.oid = a.attrelid
                  JOIN pg_namespace n ON n.oid = c.relnamespace
                 WHERE n.nspname = 'public' AND a.attname = 'bucket' AND NOT a.attisdropped
                   AND col_description(a.attrelid, a.attnum) = '1285: created here')
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE obj_description(oid, 'pg_constraint') = '1285: created here') THEN
    RAISE EXCEPTION '1285 rollback postcheck: an object 1285 created was left behind';
  END IF;
END
$post$;
