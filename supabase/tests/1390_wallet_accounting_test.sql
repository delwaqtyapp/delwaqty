-- 1390 on both worlds: the chain it was written into, and production's shape.
--
-- The carrier has to be correct twice. On a fresh chain 851 already built every object here, so
-- each statement in 1390 has to be a no-op; on production 851 never ran, so the same statements
-- have to do the work. A test that only sees the first world proves the no-op and nothing else.
--
-- World 2 makes this transaction look like production: it drops the two views and the five `bucket`
-- columns (which takes their five constraints with them) and leaves the merchant_cash_ledger kind
-- CHECK as production has it, gift_cover and platform_coupon included, because 1168 re-added both.
-- Then it runs the carrier with \i and asserts every object came back, that the columns are the
-- generated ones and not plain text, and that the hook in _cashier_cancel_delivery_core is there
-- exactly once. Then it runs the carrier a third time and asserts nothing moved, including that the
-- hook did not double.
--
-- Nothing here asks whether a body is byte-identical to the one 851 wrote. That question has the
-- right answer for a pin and the wrong answer for "did this change land": the bodies here are
-- re-emitted by later files, and a hash test would report a live change as missing.
--
-- Everything is inside one transaction that rolls back, so the chain is untouched afterwards.

BEGIN;

-- ── world 1: the fresh chain ────────────────────────────────────────────────
DO $w1$
DECLARE
  t   text;
  v_n int;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    ASSERT EXISTS (SELECT 1 FROM pg_attribute
                    WHERE attrelid = ('public.' || t)::regclass AND attname = 'bucket'
                      AND NOT attisdropped AND attgenerated = 's'),
      format('1390: %s.bucket is not the generated column after the chain', t);
    ASSERT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid = ('public.' || t)::regclass AND conname = t || '_bucket_known'),
      format('1390: %s_bucket_known is missing after the chain', t);
  END LOOP;

  ASSERT (SELECT pg_get_constraintdef(oid) FROM pg_constraint
           WHERE conrelid = 'public.merchant_cash_ledger'::regclass
             AND conname = 'merchant_cash_ledger_kind_check') LIKE '%gift_cover%',
    '1390: gift_cover is not in the merchant_cash_ledger kind CHECK after the chain';
  ASSERT (SELECT pg_get_constraintdef(oid) FROM pg_constraint
           WHERE conrelid = 'public.merchant_cash_ledger'::regclass
             AND conname = 'merchant_cash_ledger_kind_check') LIKE '%platform_coupon%',
    '1390: platform_coupon is not in the merchant_cash_ledger kind CHECK after the chain';

  ASSERT to_regclass('public.account_day_totals') IS NOT NULL, '1390: account_day_totals is missing';
  ASSERT to_regclass('public.account_wallet_balances') IS NOT NULL, '1390: account_wallet_balances is missing';
  ASSERT to_regprocedure('public.my_wallet_summary(text,uuid)') IS NOT NULL, '1390: my_wallet_summary is missing';
  ASSERT to_regprocedure('public.my_day_movement(text,uuid,date)') IS NOT NULL, '1390: my_day_movement is missing';
  -- The finals, not 851's: the day view reads direct payments and the movement reports
  -- them as direct_added (919, re-stated by 1285). A carrier that installs 851's bodies
  -- passes every existence assert above and fails these two.
  ASSERT position('order_direct_payments' in pg_get_viewdef('public.account_day_totals'::regclass)) > 0,
    '1390: account_day_totals does not read order_direct_payments - 851''s view was installed over 919''s final';
  ASSERT position('direct_added' in (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.my_day_movement(text,uuid,date)'))) > 0,
    '1390: my_day_movement does not report direct_added - 851''s body was installed over 919''s final';
  ASSERT position('refusal_fee' in pg_get_viewdef('public.account_day_totals'::regclass)) > 0,
    '1390: account_day_totals does not mark a collected refusal_fee in hand - 1285''s view was installed over 1339''s final';
  ASSERT to_regprocedure('public._pay_shop_cancel_compensation(uuid)') IS NOT NULL,
    '1390: the shop-cancel compensation function is missing';

  -- the hook, exactly once, and after the finalizer it depends on
  SELECT (length(d) - length(replace(d, '_pay_shop_cancel_compensation(p_order_id)', '')))
           / length('_pay_shop_cancel_compensation(p_order_id)') INTO v_n
    FROM (SELECT pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure) AS d) x;
  ASSERT v_n = 1, format('1390: the compensation hook appears %s times in the cancel core', v_n);

  -- the buckets partition the rows: no row sits in a bucket its ledger does not own
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_ledger WHERE bucket IS DISTINCT FROM 'earnings')
     AND NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE bucket IS DISTINCT FROM 'compensations')
     AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE bucket IS DISTINCT FROM 'dues')
     AND NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE bucket IS NULL OR bucket NOT IN ('earnings','compensations'))
     AND NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE bucket IS DISTINCT FROM 'dues'),
    '1390: a ledger row carries a bucket its ledger does not own';
END $w1$;

-- ── world 2: production's shape, where 851 never ran ────────────────────────
CREATE TEMP TABLE zz1390_pre ON COMMIT DROP AS
SELECT 'merchant_ledger'::text AS src, count(*)::bigint AS n, COALESCE(sum(amount),0)::numeric AS total FROM public.merchant_ledger
UNION ALL SELECT 'merchant_cash_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
UNION ALL SELECT 'merchant_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_commission_ledger
UNION ALL SELECT 'driver_earnings', count(*), COALESCE(sum(amount),0) FROM public.driver_earnings
UNION ALL SELECT 'driver_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.driver_commission_ledger;

DROP VIEW public.account_wallet_balances;
DROP VIEW public.account_day_totals;
ALTER TABLE public.merchant_ledger            DROP COLUMN bucket;
ALTER TABLE public.merchant_cash_ledger       DROP COLUMN bucket;
ALTER TABLE public.merchant_commission_ledger DROP COLUMN bucket;
ALTER TABLE public.driver_earnings            DROP COLUMN bucket;
ALTER TABLE public.driver_commission_ledger   DROP COLUMN bucket;

DO $w2a$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND column_name = 'bucket'
                        AND table_name IN ('merchant_ledger','merchant_cash_ledger',
                                           'merchant_commission_ledger','driver_earnings',
                                           'driver_commission_ledger')),
    '1390: a bucket column survived the drop, so the production half of this test proves nothing';
  ASSERT to_regclass('public.account_day_totals') IS NULL,
    '1390: the view survived the drop';
END $w2a$;

\i supabase/migrations/1390_wallet_accounting.sql

DO $w2b$
DECLARE
  t   text;
  v_n int;
  v_bad int;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    ASSERT EXISTS (SELECT 1 FROM pg_attribute
                    WHERE attrelid = ('public.' || t)::regclass AND attname = 'bucket'
                      AND NOT attisdropped AND attgenerated = 's'),
      format('1390: the carrier did not recreate %s.bucket as a generated column - the production path is the one that matters', t);
    ASSERT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid = ('public.' || t)::regclass AND conname = t || '_bucket_known'),
      format('1390: the carrier did not recreate %s_bucket_known', t);
  END LOOP;

  ASSERT to_regclass('public.account_day_totals') IS NOT NULL,
    '1390: the carrier did not recreate account_day_totals';
  ASSERT to_regclass('public.account_wallet_balances') IS NOT NULL,
    '1390: the carrier did not recreate account_wallet_balances';
  ASSERT to_regprocedure('public._pay_shop_cancel_compensation(uuid)') IS NOT NULL,
    '1390: the carrier did not recreate the compensation function';

  SELECT (length(d) - length(replace(d, '_pay_shop_cancel_compensation(p_order_id)', '')))
           / length('_pay_shop_cancel_compensation(p_order_id)') INTO v_n
    FROM (SELECT pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure) AS d) x;
  ASSERT v_n = 1, format('1390: the compensation hook appears %s times in the cancel core after the carrier', v_n);

  -- the reconcile the carrier runs is its own proof; this is the same question asked from outside
  SELECT count(*) INTO v_bad FROM (
    SELECT src, n, total FROM zz1390_pre
    EXCEPT
    SELECT src, n, total FROM (
      SELECT 'merchant_ledger'::text AS src, count(*)::bigint AS n, COALESCE(sum(amount),0)::numeric AS total FROM public.merchant_ledger
      UNION ALL SELECT 'merchant_cash_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
      UNION ALL SELECT 'merchant_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_commission_ledger
      UNION ALL SELECT 'driver_earnings', count(*), COALESCE(sum(amount),0) FROM public.driver_earnings
      UNION ALL SELECT 'driver_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.driver_commission_ledger
    ) post
  ) d;
  ASSERT v_bad = 0,
    format('1390: %s ledger(s) changed row count or total while the carrier rebuilt the buckets', v_bad);
END $w2b$;

-- ── world 3 (red): 851's day body installed over the final ──────────────────
-- The regression this re-cut fixes, built with the real body: 851's my_day_movement,
-- verbatim below, is what 1347 installed. Installed over the chain final it reads red on
-- the same assertion world 1 makes (no direct_added); the carrier then has to put the
-- 919 final back. The figures themselves are 919's test's subject; this world proves the
-- carrier delivers the final body, which is the delivery 1347 got wrong.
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
  SELECT COALESCE(sum(added) FILTER (WHERE bucket = 'earnings'), 0)       AS earned,
         COALESCE(sum(added) FILTER (WHERE bucket = 'compensations'), 0)  AS comp_added,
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
    'added', v_t.added, 'deducted', v_t.deducted, 'net', v_t.net,
    'lines', v_lines, 'currency', 'EGP');
END;
$function$;

DO $red1390$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.my_day_movement(text,uuid,date)');
  ASSERT position('direct_added' in v_src) = 0,
    '1390: 851''s body carries direct_added, so the red state is not red and this world proves nothing';
  RAISE NOTICE '1390: red proven - 851''s my_day_movement is installed and the day figures have no direct line';
END $red1390$;

\i supabase/migrations/1390_wallet_accounting.sql

DO $green1390$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.my_day_movement(text,uuid,date)');
  ASSERT position('direct_added' in v_src) > 0,
    '1390: the carrier did not restore the 919 final my_day_movement body over 851''s';
  ASSERT position('order_direct_payments' in pg_get_viewdef('public.account_day_totals'::regclass)) > 0,
    '1390: account_day_totals lost order_direct_payments after the carrier';
  ASSERT position('refusal_fee' in pg_get_viewdef('public.account_day_totals'::regclass)) > 0,
    '1390: account_day_totals lost the refusal_fee in_hand rule after the carrier';
END $green1390$;

-- ── and the third run, which has to change nothing ──────────────────────────
CREATE TEMP TABLE zz1390_before ON COMMIT DROP AS
SELECT 'merchant_ledger'::text AS src, count(*)::bigint AS n, COALESCE(sum(amount),0)::numeric AS total FROM public.merchant_ledger
UNION ALL SELECT 'merchant_cash_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
UNION ALL SELECT 'merchant_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_commission_ledger
UNION ALL SELECT 'driver_earnings', count(*), COALESCE(sum(amount),0) FROM public.driver_earnings
UNION ALL SELECT 'driver_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.driver_commission_ledger;

\i supabase/migrations/1390_wallet_accounting.sql

DO $w3$
DECLARE
  v_bad int;
  v_n int;
BEGIN
  SELECT count(*) INTO v_bad FROM (
    SELECT src, n, total FROM zz1390_before
    EXCEPT
    SELECT src, n, total FROM (
      SELECT 'merchant_ledger'::text AS src, count(*)::bigint AS n, COALESCE(sum(amount),0)::numeric AS total FROM public.merchant_ledger
      UNION ALL SELECT 'merchant_cash_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
      UNION ALL SELECT 'merchant_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.merchant_commission_ledger
      UNION ALL SELECT 'driver_earnings', count(*), COALESCE(sum(amount),0) FROM public.driver_earnings
      UNION ALL SELECT 'driver_commission_ledger', count(*), COALESCE(sum(amount),0) FROM public.driver_commission_ledger
    ) post
  ) d;
  ASSERT v_bad = 0, format('1390: re-applying the carrier changed %s ledger(s)', v_bad);

  -- the one statement in this file that could double on a replay is the splice into the cancel core
  SELECT (length(d) - length(replace(d, '_pay_shop_cancel_compensation(p_order_id)', '')))
           / length('_pay_shop_cancel_compensation(p_order_id)') INTO v_n
    FROM (SELECT pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure) AS d) x;
  ASSERT v_n = 1, format('1390: the third run left the compensation hook %s times in the cancel core; it is not idempotent', v_n);
END $w3$;

ROLLBACK;
