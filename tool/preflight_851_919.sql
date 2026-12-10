-- preflight_851_919.sql — read-only preflight for migrations 851 and 919.
--
-- WHAT THIS IS FOR
--   851 and 919 both carry an A0 guard that aborts on the first missing object.
--   That is right for applying, and useless for a rehearsal: you learn one
--   missing thing per attempt. This file runs the same checks as a report.
--   It prints PASS or MISSING for every dependency and then raises once, at the
--   end, naming all of them. Nothing is created, altered or dropped.
--
-- HOW TO RUN
--   Before 851 (checks 851's prerequisites):
--     psql "$DB" -v ON_ERROR_STOP=1 -v after_851=0 -f preflight_851_919.sql
--   After 851, before 919 (checks 919's prerequisites):
--     psql "$DB" -v ON_ERROR_STOP=1 -v after_851=1 -f preflight_851_919.sql
--   Exit status 0 means every check in the section that ran passed.
--
-- WHAT IT DOES NOT PROVE
--   It proves the objects and columns exist with the shapes the migrations read.
--   It does not prove the data in them is consistent, and it is not a substitute
--   for applying the migrations and running supabase/tests/851_* and 919_*.

-- ON_ERROR_STOP is set on: the only statement that can raise is the final verdict,
-- so one run reports everything and the shell still sees a nonzero exit.
\set ON_ERROR_STOP on
\if :after_851
\else
\set after_851 0
\endif

CREATE TEMP TABLE IF NOT EXISTS preflight_miss (section text, item text) ON COMMIT PRESERVE ROWS;
TRUNCATE preflight_miss;

-- ───────────────────────── section 1: before 851 ─────────────────────────
DO $pre$
DECLARE
  t text;
  f text;
  miss text[] := ARRAY[]::text[];
  n int;
  applied int;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'merchant_ledger','merchant_cash_ledger','merchant_cash_balances',
    'merchant_commission_ledger','merchant_commission_accounts',
    'driver_earnings','driver_commission_ledger','driver_commission_accounts',
    'driver_obligations','merchants','drivers','orders','rides',
    'order_direct_payments','merchant_wallet_settings'
  ] LOOP
    IF to_regclass('public.' || t) IS NULL THEN
      miss := array_append(miss, 'table public.' || t);
      RAISE NOTICE 'MISSING  table public.%', t;
    ELSE
      RAISE NOTICE 'PASS     table public.%', t;
    END IF;
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public._driver_withdrawable_balance(uuid)',
    'public._merchant_cash_credit(uuid,numeric,uuid,text,text,uuid)',
    'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)',
    'public._dwallet_post(uuid,text,numeric,uuid,text,uuid)',
    'public._is_owner_uid(uuid)'
  ] LOOP
    IF to_regprocedure(f) IS NULL THEN
      miss := array_append(miss, 'function ' || f);
      RAISE NOTICE 'MISSING  function %', f;
    ELSE
      RAISE NOTICE 'PASS     function %', f;
    END IF;
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='merchant_wallet_settings'
                    AND column_name='reconcile_from') THEN
    miss := array_append(miss, 'column merchant_wallet_settings.reconcile_from');
    RAISE NOTICE 'MISSING  column merchant_wallet_settings.reconcile_from';
  ELSE
    RAISE NOTICE 'PASS     column merchant_wallet_settings.reconcile_from';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='status') THEN
    miss := array_append(miss, 'column driver_obligations.status');
    RAISE NOTICE 'MISSING  column driver_obligations.status';
  ELSE
    RAISE NOTICE 'PASS     column driver_obligations.status';
  END IF;

  IF to_regclass('public.merchant_cash_ledger') IS NOT NULL THEN
    SELECT count(*) INTO n FROM pg_constraint
     WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%';
    IF n <> 1 THEN
      miss := array_append(miss, format('merchant_cash_ledger kind CHECK found %s times, needs exactly 1', n));
      RAISE NOTICE 'MISSING  merchant_cash_ledger kind CHECK found % times, needs exactly 1', n;
    ELSE
      RAISE NOTICE 'PASS     merchant_cash_ledger kind CHECK found exactly once';
    END IF;
  END IF;

  -- Informational, never a failure: is 851 already in this database?
  SELECT (to_regclass('public.account_day_totals') IS NOT NULL)::int
       + (to_regclass('public.account_wallet_balances') IS NOT NULL)::int
       + (SELECT count(*) FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
           WHERE ns.nspname='public' AND p.proname IN ('my_wallet_summary','my_day_movement',
                 '_wallet_resolve_account','_pay_shop_cancel_compensation'))::int
    INTO applied;
  RAISE NOTICE 'INFO     851 objects present: % of 6 (0 = clean, 6 = already applied)', applied;

  IF array_length(miss, 1) > 0 THEN
    INSERT INTO preflight_miss SELECT '851', unnest(miss);
    RAISE NOTICE '851 PREFLIGHT: % missing object(s)', array_length(miss,1);
  ELSE
    RAISE NOTICE '851 PREFLIGHT: all prerequisites present';
  END IF;
END
$pre$;

-- ─────────────────── section 2: after 851, before 919 ────────────────────
\if :after_851
DO $pre919$
DECLARE
  def text;
  cols text;
  t text;
  miss text[] := ARRAY[]::text[];
BEGIN
  IF to_regclass('public.account_day_totals') IS NULL THEN
    miss := array_append(miss, 'view account_day_totals (851 not applied?)');
    RAISE NOTICE 'MISSING  view account_day_totals (851 not applied?)';
  END IF;
  IF to_regclass('public.order_direct_payments') IS NULL THEN
    miss := array_append(miss, 'table order_direct_payments (528)');
    RAISE NOTICE 'MISSING  table order_direct_payments (528)';
  END IF;
  IF to_regprocedure('public.my_day_movement(text,uuid,date)') IS NULL THEN
    miss := array_append(miss, 'function my_day_movement(text,uuid,date) (851)');
    RAISE NOTICE 'MISSING  function my_day_movement(text,uuid,date) (851)';
  END IF;

  IF to_regclass('public.account_day_totals') IS NOT NULL THEN
    SELECT string_agg(column_name, ',' ORDER BY ordinal_position) INTO cols
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'account_day_totals';
    IF cols IS DISTINCT FROM 'account_type,account_id,day,bucket,kind,in_hand,added,deducted,net,entries' THEN
      miss := array_append(miss, 'account_day_totals columns are ' || coalesce(cols,'(none)'));
      RAISE NOTICE 'MISSING  account_day_totals has unexpected columns: %', cols;
    ELSE
      RAISE NOTICE 'PASS     account_day_totals has the ten 851 columns in order';
    END IF;

    def := pg_get_viewdef('public.account_day_totals'::regclass);
    IF position('order_direct_payments' IN def) > 0 THEN
      RAISE NOTICE 'INFO     account_day_totals already reads order_direct_payments (919 looks applied)';
    ELSE
      RAISE NOTICE 'PASS     account_day_totals does not yet read order_direct_payments';
    END IF;
    FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                             'driver_earnings','driver_commission_ledger'] LOOP
      IF position(t IN def) = 0 THEN
        miss := array_append(miss, 'account_day_totals does not read ' || t);
        RAISE NOTICE 'MISSING  account_day_totals does not read %', t;
      ELSE
        RAISE NOTICE 'PASS     account_day_totals reads %', t;
      END IF;
    END LOOP;
  END IF;

  FOREACH t IN ARRAY ARRAY['order_direct_payments.order_id','order_direct_payments.merchant_id',
                           'order_direct_payments.state','order_direct_payments.confirmed_at',
                           'order_direct_payments.created_at','orders.subtotal','orders.status'] LOOP
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public'
                      AND table_name  = split_part(t,'.',1)
                      AND column_name = split_part(t,'.',2)) THEN
      miss := array_append(miss, 'column ' || t);
      RAISE NOTICE 'MISSING  column %', t;
    ELSE
      RAISE NOTICE 'PASS     column %', t;
    END IF;
  END LOOP;

  IF array_length(miss, 1) > 0 THEN
    INSERT INTO preflight_miss SELECT '919', unnest(miss);
    RAISE NOTICE '919 PREFLIGHT: % missing object(s)', array_length(miss,1);
  ELSE
    RAISE NOTICE '919 PREFLIGHT: all prerequisites present';
  END IF;
END
$pre919$;
\endif

-- ───────────────────────────── final verdict ─────────────────────────────
DO $verdict$
DECLARE
  n851 int;
  n919 int;
  items text;
BEGIN
  SELECT count(*) FILTER (WHERE section='851'), count(*) FILTER (WHERE section='919'),
         string_agg(section || ': ' || item, E'\n' ORDER BY section, item)
    INTO n851, n919, items
    FROM preflight_miss;
  IF coalesce(n851,0) + coalesce(n919,0) = 0 THEN
    RAISE NOTICE 'PREFLIGHT: OK - nothing missing';
    RETURN;
  END IF;
  RAISE EXCEPTION E'PREFLIGHT FAILED: % missing before 851, % missing before 919\n%', coalesce(n851,0), coalesce(n919,0), items;
END
$verdict$;
