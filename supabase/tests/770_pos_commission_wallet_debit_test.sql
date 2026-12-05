-- pgTAP for migration 770: a POS sale charges the merchant commission
-- wallet, and a void gives it back. Synthetic fixtures only
-- (@example.invalid), everything rolls back.
BEGIN;
SELECT plan(18);

SELECT lives_ok($setup$
DO $do$
DECLARE
  mo uuid := gen_random_uuid(); cw uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,cw]) z;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT z, z::text||'@example.invalid','770 fixture','customer' FROM unnest(ARRAY[mo,cw]) z
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
    VALUES (m1,mo,'770 till shop','grocery','active',true,0,0,15);
  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,total_amount,payment_method,idempotency_key)
    VALUES (s1,m1,cw,'[]'::jsonb,100,0,100,'cash','770-op-1'),
           (s2,m1,cw,'[]'::jsonb,40,0,40,'cash','770-op-2');
  CREATE TEMP TABLE _770_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _770_fx VALUES ('mo',mo),('cw',cw),('m1',m1),('s1',s1),('s2',s2);
END $do$;
$setup$, '770 SETUP');

-- t1: recording a POS commission row debits the wallet, keyed by the sale
SELECT lives_ok($t1$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s1 uuid := (SELECT v FROM _770_fx WHERE k='s1');
  cw uuid := (SELECT v FROM _770_fx WHERE k='cw');
  v_bal numeric; r public.merchant_commission_ledger%ROWTYPE; v_n int;
BEGIN
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  SELECT u.id, 'pos_sale', s1, 100, 3, 3.00, 97.00, 'EGP', 'computed'
    FROM public.merchants m JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = m1;

  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -3.00 THEN
    RAISE EXCEPTION '770: wallet after a 3.00 till commission is %, expected -3.00', v_bal;
  END IF;

  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE pos_sale_id = s1 AND kind = 'commission';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: expected exactly 1 commission ledger row for the sale, found %', v_n;
  END IF;

  SELECT * INTO r FROM public.merchant_commission_ledger WHERE pos_sale_id = s1 AND kind = 'commission';
  IF r.amount <> -3.00 OR r.order_id IS NOT NULL OR r.balance_after <> -3.00
     OR r.actor_id IS DISTINCT FROM cw THEN
    RAISE EXCEPTION '770: commission ledger row wrong: %', r;
  END IF;
END $do$;
$t1$, '770 till commission debits the wallet once, keyed by the sale');

-- t2: the posting itself is idempotent for the same sale and kind
SELECT lives_ok($t2$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s1 uuid := (SELECT v FROM _770_fx WHERE k='s1');
  v_ret numeric; v_bal numeric; v_n int;
BEGIN
  v_ret := public._mwallet_post(m1, 'commission', -3.00, NULL, 'pos sale replay', NULL, s1);
  IF v_ret IS NOT NULL THEN
    RAISE EXCEPTION '770: a replay posted again, returned %', v_ret;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -3.00 THEN
    RAISE EXCEPTION '770: a replay moved the balance to %', v_bal;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id = s1;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: a replay wrote a second ledger row (% rows)', v_n;
  END IF;
END $do$;
$t2$, '770 a replayed posting for the same sale changes nothing');

-- t3: a second commission row for one sale cannot exist
SELECT lives_ok($t3$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s1 uuid := (SELECT v FROM _770_fx WHERE k='s1');
  mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
BEGIN
  BEGIN
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES (mo, 'pos_sale', s1, 100, 3, 3.00, 97.00, 'EGP', 'computed');
    RAISE EXCEPTION '770: a duplicate commission row for one sale was accepted';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;
END $do$;
$t3$, '770 one commission row per sale (the debit cannot be doubled by a second row)');

-- t4: voiding the sale gives the merchant his money back
SELECT lives_ok($t4$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s1 uuid := (SELECT v FROM _770_fx WHERE k='s1');
  v_bal numeric; v_n int; v_amt numeric;
BEGIN
  UPDATE public.platform_commissions SET status = 'reversed'
   WHERE reference_type = 'pos_sale' AND reference_id = s1;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM 0.00 THEN
    RAISE EXCEPTION '770: wallet after the void is %, expected 0.00', v_bal;
  END IF;
  SELECT count(*), max(amount) INTO v_n, v_amt FROM public.merchant_commission_ledger
   WHERE pos_sale_id = s1 AND kind = 'commission_reversal';
  IF v_n <> 1 OR v_amt <> 3.00 THEN
    RAISE EXCEPTION '770: reversal rows %, amount % (expected 1 row of +3.00)', v_n, v_amt;
  END IF;
END $do$;
$t4$, '770 voiding the sale credits the commission back once');

-- t5: re-saving the same reversed status does not credit twice
SELECT lives_ok($t5$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s1 uuid := (SELECT v FROM _770_fx WHERE k='s1');
  v_bal numeric; v_n int;
BEGIN
  UPDATE public.platform_commissions SET status = 'reversed'
   WHERE reference_type = 'pos_sale' AND reference_id = s1;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM 0.00 THEN
    RAISE EXCEPTION '770: a repeated reversed status moved the balance to %', v_bal;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id = s1;
  IF v_n <> 2 THEN
    RAISE EXCEPTION '770: expected 2 ledger rows for the sale (debit + credit), found %', v_n;
  END IF;
END $do$;
$t5$, '770 a repeated void status does not credit twice');

-- t6: a sale that was never charged is never credited
SELECT lives_ok($t6$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); s2 uuid := (SELECT v FROM _770_fx WHERE k='s2');
  mo uuid := (SELECT v FROM _770_fx WHERE k='mo'); v_bal numeric; v_n int;
BEGIN
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (mo, 'pos_sale', s2, 40, 3, 1.20, 38.80, 'EGP', 'reversed');
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM 0.00 THEN
    RAISE EXCEPTION '770: an already-reversed row moved the balance to %', v_bal;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id = s2;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '770: an already-reversed row wrote % ledger rows', v_n;
  END IF;
END $do$;
$t6$, '770 a sale that was never charged is never credited');

-- t7: only pos_sale rows move the till wallet
SELECT lives_ok($t7$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  v_bal numeric; o uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (mo, 'order', o, 100, 3, 3.00, 97.00, 'EGP', 'computed');
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM 0.00 THEN
    RAISE EXCEPTION '770: an order commission row moved the till wallet to %', v_bal;
  END IF;
END $do$;
$t7$, '770 order commission rows are left to the delivery path');

-- t8: the shared posting still behaves for order-keyed posts
SELECT lives_ok($t8$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); o uuid := gen_random_uuid();
  v_ret numeric; v_ret2 numeric; v_bal numeric; v_n int;
BEGIN
  v_ret := public._mwallet_post(m1, 'commission', -1.00, o, 'order delivered', NULL);
  IF v_ret IS DISTINCT FROM -1.00 THEN
    RAISE EXCEPTION '770: order posting returned %, expected -1.00', v_ret;
  END IF;
  v_ret2 := public._mwallet_post(m1, 'commission', -1.00, o, 'order delivered', NULL);
  IF v_ret2 IS NOT NULL THEN
    RAISE EXCEPTION '770: a replayed order posting returned %, expected NULL', v_ret2;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -1.00 THEN
    RAISE EXCEPTION '770: order posting balance is %, expected -1.00', v_bal;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE order_id = o;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: order posting wrote % ledger rows, expected 1', v_n;
  END IF;
END $do$;
$t8$, '770 _mwallet_post keeps its order-keyed contract');

-- t9: a zero commission charges nothing
SELECT lives_ok($t9$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  s3 uuid := gen_random_uuid(); v_bal numeric; v_n int;
BEGIN
  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,total_amount,payment_method,idempotency_key)
    VALUES (s3,m1,(SELECT v FROM _770_fx WHERE k='cw'),'[]'::jsonb,10,0,10,'cash','770-op-3');
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (mo, 'pos_sale', s3, 10, 0, 0.00, 10.00, 'EGP', 'computed');
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -1.00 THEN
    RAISE EXCEPTION '770: a zero commission moved the balance to % (expected -1.00)', v_bal;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id = s3;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '770: a zero commission wrote % ledger rows', v_n;
  END IF;
END $do$;
$t9$, '770 a zero commission charges nothing');

-- t10: a commission charged long after the sale says so, in the row and in
-- the ledger reason (a merchant who cannot explain a charge disputes it)
SELECT lives_ok($t10$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  cw uuid := (SELECT v FROM _770_fx WHERE k='cw');
  s4 uuid := gen_random_uuid(); v_r jsonb; v_n int; v_reason text; v_after jsonb;
BEGIN
  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,
                               total_amount,payment_method,idempotency_key,status,created_at)
    VALUES (s4,m1,cw,'[]'::jsonb,40,0,40,'cash','770-op-late','completed', now() - interval '3 days');
  INSERT INTO public.audit_log(action, resource, resource_id, reason)
    VALUES ('COMMISSION_MISSING','pos_sale', s4::text, 'no rule at sale time');

  UPDATE public.users SET role = 'owner' WHERE id = mo;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions(ARRAY[s4]);
  PERFORM set_config('role','none',true);
  IF v_r->'backfilled' IS NULL OR jsonb_array_length(v_r->'backfilled') <> 1 THEN
    RAISE EXCEPTION '770: the late sale was not backfilled: %', v_r::text;
  END IF;

  SELECT count(*) INTO v_n FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = s4 AND status = 'computed';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: expected 1 computed commission row for the late sale, found %', v_n;
  END IF;

  SELECT count(*), max(reason) INTO v_n, v_reason FROM public.merchant_commission_ledger
   WHERE pos_sale_id = s4 AND kind = 'commission';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: the late commission wrote % ledger rows, expected 1', v_n;
  END IF;
  IF v_reason IS NULL OR v_reason NOT LIKE '%priced late%'
     OR v_reason NOT LIKE '%' || to_char(now() - interval '3 days','YYYY-MM-DD') || '%' THEN
    RAISE EXCEPTION '770: the ledger reason does not explain the late charge: %', v_reason;
  END IF;

  SELECT after INTO v_after FROM public.audit_log
   WHERE action = 'COMMISSION_BACKFILLED' AND resource = 'pos_sale' AND resource_id = s4::text
   ORDER BY created_at DESC LIMIT 1;
  IF v_after IS NULL OR v_after->>'priced_late' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '770: the backfill audit row does not record the late pricing: %', v_after;
  END IF;
END $do$;
$t10$, '770 a commission priced after the sale records why it appeared');

-- t10b: one sale the resolver cannot price does not lose the run. It is
-- skipped, listed with its reason, and the rest of the sales still charge
SELECT lives_ok($t10b$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  cw uuid := (SELECT v FROM _770_fx WHERE k='cw');
  mo2 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  s_bad uuid := gen_random_uuid(); s_ok uuid := gen_random_uuid();
  v_r jsonb; v_n int; v_reason text;
BEGIN
  -- a second merchant priced by an individual rule, so it resolves without
  -- the platform row
  INSERT INTO auth.users(id,email) VALUES (mo2, mo2::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
    VALUES (mo2, mo2::text||'@example.invalid','770 fixture 2','customer')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
    VALUES (m2,mo2,'770 till shop 2','grocery','active',true,0,0,15);
  -- the individual rule the resolver reads: an 'account' rule keyed by the
  -- owner's user id, the highest-specificity level get_commission_rate checks
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active, description)
    VALUES ('account', mo2::text, 3, 'EGP', CURRENT_DATE, true, '770 test individual rule');

  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,
                               total_amount,payment_method,idempotency_key,status,created_at)
    VALUES (s_bad,m1,cw,'[]'::jsonb,50,0,50,'cash','770-op-norate','completed', now() - interval '2 hours'),
           (s_ok, m2,cw,'[]'::jsonb,50,0,50,'cash','770-op-rate',  'completed', now() - interval '1 hour');
  INSERT INTO public.audit_log(action,resource,resource_id,reason)
    VALUES ('COMMISSION_MISSING','pos_sale',s_bad::text,'no rule at sale time'),
           ('COMMISSION_MISSING','pos_sale',s_ok::text, 'no rule at sale time');

  -- take the platform merchant rate away. This is the row the resolver reads:
  -- get_commission_rate('merchant', type, owner) checks the owner's own
  -- 'account' rule first, then the 'account_type'/'merchant' default. The
  -- backfill resolves through 749's _resolve_commission_rate where that is
  -- applied (it raises when no platform rate exists) and through
  -- get_commission_rate where it is not (it returns NULL). Deactivating the
  -- default is what makes the sale unpriceable on both paths, and the three
  -- checks below prove the fixture reached the resolver rather than assuming it.
  IF public.get_commission_rate('merchant','grocery',mo) IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '770: the platform merchant rate the resolver reads is %, not 3; this test needs it on to prove it is the row that prices a sale',
      public.get_commission_rate('merchant','grocery',mo);
  END IF;
  CREATE TEMP TABLE _770_rate AS
    SELECT id, is_active FROM public.commission_rules
     WHERE entity_type='account_type' AND entity_key='merchant';
  UPDATE public.commission_rules SET is_active=false
   WHERE entity_type='account_type' AND entity_key='merchant';
  IF public.get_commission_rate('merchant','grocery',mo) IS NOT NULL THEN
    RAISE EXCEPTION '770: the platform rate is still reachable after deactivating it (%)',
      public.get_commission_rate('merchant','grocery',mo);
  END IF;
  IF public.get_commission_rate('merchant','grocery',mo2) IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '770: the individual rule did not price the second merchant (%)',
      public.get_commission_rate('merchant','grocery',mo2);
  END IF;

  UPDATE public.users SET role='owner' WHERE id=mo;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions(ARRAY[s_bad,s_ok]);
  PERFORM set_config('role','none',true);

  -- the sale that could be priced went through in the same run
  IF v_r->'backfilled' IS NULL OR NOT (v_r->'backfilled' @> to_jsonb(s_ok)) THEN
    RAISE EXCEPTION '770: the run stopped at the sale with no rate instead of continuing: %', v_r::text;
  END IF;

  -- the unpriced sale is reported: in no_platform_rate with its reason when
  -- 749's resolver is in this database, and in still_missing when it is not
  -- (770 falls back to the 590 source there, which returns NULL rather than
  -- raising, so the sale is simply still missing)
  IF to_regprocedure('public._resolve_commission_rate(text, uuid, uuid)') IS NULL THEN
    IF NOT (COALESCE(v_r->'still_missing','[]'::jsonb) @> to_jsonb(s_bad)) THEN
      RAISE EXCEPTION '770: the sale with no rate is reported nowhere: %', v_r::text;
    END IF;
  ELSE
    SELECT e->>'reason' INTO v_reason
      FROM jsonb_array_elements(COALESCE(v_r->'no_platform_rate','[]'::jsonb)) e
     WHERE e->>'sale_id' = s_bad::text LIMIT 1;
    IF v_reason IS NULL OR v_reason NOT LIKE '%no platform commission rate%' THEN
      RAISE EXCEPTION '770: the skipped sale is not listed with a reason: %', v_r::text;
    END IF;
  END IF;

  -- and it was not charged, in the commission table or the wallet
  SELECT count(*) INTO v_n FROM public.platform_commissions
   WHERE reference_type='pos_sale' AND reference_id=s_bad;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '770: a sale with no rate got a commission row anyway (% rows)', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id=s_bad;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '770: a sale with no rate moved the wallet (% ledger rows)', v_n;
  END IF;

  -- the priced sale in the same run was charged exactly once
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE pos_sale_id=s_ok AND kind='commission';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: the priced sale in the same run wrote % ledger rows, expected 1', v_n;
  END IF;

  -- put the platform rate back for whatever follows
  UPDATE public.commission_rules c SET is_active = r.is_active
    FROM _770_rate r WHERE r.id = c.id;
END $do$;
$t10b$, '770 a sale with no platform rate is skipped and reported while the run continues');

-- t11: every existing 6-argument caller still reaches the one posting function
SELECT lives_ok($t11$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); o uuid := gen_random_uuid();
  v_bal_before numeric; v_bal_after numeric; v_ret numeric;
  r public.merchant_commission_ledger%ROWTYPE;
BEGIN
  SELECT balance INTO v_bal_before FROM public.merchant_commission_accounts WHERE merchant_id = m1;

  v_ret := public._mwallet_post(m1, 'adjust', -2.00, o, 'six-argument caller', NULL);
  IF v_ret IS DISTINCT FROM v_bal_before - 2.00 THEN
    RAISE EXCEPTION '770: a 6-argument call returned %, expected %', v_ret, v_bal_before - 2.00;
  END IF;

  SELECT balance INTO v_bal_after FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal_after IS DISTINCT FROM v_bal_before - 2.00 THEN
    RAISE EXCEPTION '770: a 6-argument call moved the balance to %, expected %', v_bal_after, v_bal_before - 2.00;
  END IF;

  SELECT * INTO r FROM public.merchant_commission_ledger
   WHERE order_id = o AND kind = 'adjust';
  IF r.id IS NULL OR r.pos_sale_id IS NOT NULL THEN
    RAISE EXCEPTION '770: the 6-argument ledger row is wrong: %', r;
  END IF;
END $do$;
$t11$, '770 a 6-argument call still posts through the single _mwallet_post');

-- t12: a void credits what the ledger took, not the row's current figure
SELECT lives_ok($t12$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  cw uuid := (SELECT v FROM _770_fx WHERE k='cw');
  s5 uuid := gen_random_uuid(); v_before numeric; v_after numeric; v_amt numeric; v_n int;
BEGIN
  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,
                               total_amount,payment_method,idempotency_key)
    VALUES (s5,m1,cw,'[]'::jsonb,100,0,100,'cash','770-op-5');
  SELECT balance INTO v_before FROM public.merchant_commission_accounts WHERE merchant_id = m1;

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (mo, 'pos_sale', s5, 100, 3, 3.00, 97.00, 'EGP', 'computed');

  -- the row is corrected after it was charged: 3.00 was taken, 5.00 is now
  -- what it says
  UPDATE public.platform_commissions SET commission_amount = 5.00
   WHERE reference_type = 'pos_sale' AND reference_id = s5;

  UPDATE public.platform_commissions SET status = 'reversed'
   WHERE reference_type = 'pos_sale' AND reference_id = s5;

  SELECT balance INTO v_after FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_after IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '770: after debit and void the balance is %, expected %', v_after, v_before;
  END IF;

  SELECT count(*), max(amount) INTO v_n, v_amt FROM public.merchant_commission_ledger
   WHERE pos_sale_id = s5 AND kind = 'commission_reversal';
  IF v_n <> 1 OR v_amt <> 3.00 THEN
    RAISE EXCEPTION '770: the reversal credited % rows / %, expected 1 row of 3.00 (what was charged)', v_n, v_amt;
  END IF;
END $do$;
$t12$, '770 voiding credits what the ledger charged, not the commission row''s current figure');

-- t13: 749's grace snapshot survives the wallet rewrite
SELECT lives_ok($t13$
DO $do$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)'::regprocedure);
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_commission_accounts'
                AND column_name = 'grace_hours_at_start') THEN
    IF position('grace_hours_at_start' in v_def) = 0 THEN
      RAISE EXCEPTION '770: _mwallet_post no longer snapshots the grace hours 749 added';
    END IF;
  ELSE
    RAISE NOTICE '770: 749 is not applied here, so there is no grace snapshot to protect';
  END IF;
END $do$;
$t13$, '770 the grace snapshot 749 adds survives the wallet rewrite');

-- t13b: a sale voided after its commission was settled still credits the
-- merchant, because the sale's own status change is the event that happens
SELECT lives_ok($t13b$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); cw uuid := (SELECT v FROM _770_fx WHERE k='cw');
  s5 uuid := gen_random_uuid(); v_before numeric; v_after numeric; v_n int; v_credit numeric;
BEGIN
  INSERT INTO public.pos_sales(id,merchant_id,cashier_user_id,items,subtotal,discount,
                               total_amount,payment_method,idempotency_key,status)
    VALUES (s5,m1,cw,'[]'::jsonb,60,0,60,'cash','770-op-settled','completed');

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  SELECT u.id, 'pos_sale', s5, 60, 3, 1.80, 58.20, 'EGP', 'computed'
    FROM public.merchants m JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = m1;

  SELECT balance INTO v_before FROM public.merchant_commission_accounts WHERE merchant_id = m1;

  -- finalize_driver_earnings settles commission rows; _pos_void_core then
  -- leaves this one alone, because it only reverses 'computed'
  UPDATE public.platform_commissions SET status = 'settled'
   WHERE reference_type = 'pos_sale' AND reference_id = s5;

  PERFORM public._pos_void_core(s5, 'voided after settlement', cw);

  SELECT balance INTO v_after FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_after IS DISTINCT FROM v_before + 1.80 THEN
    RAISE EXCEPTION '770: voiding a settled sale left the wallet at %, expected %', v_after, v_before + 1.80;
  END IF;

  SELECT count(*), max(amount) INTO v_n, v_credit FROM public.merchant_commission_ledger
   WHERE pos_sale_id = s5 AND kind = 'commission_reversal';
  IF v_n <> 1 OR v_credit <> 1.80 THEN
    RAISE EXCEPTION '770: expected one 1.80 reversal for the settled sale, found % rows, credit %', v_n, v_credit;
  END IF;

  -- the commission row keeps the status it had: the void did not invent a
  -- transition it does not make
  IF NOT EXISTS (SELECT 1 FROM public.platform_commissions
                  WHERE reference_type = 'pos_sale' AND reference_id = s5 AND status = 'settled') THEN
    RAISE EXCEPTION '770: the settled commission row changed status';
  END IF;
END $do$;
$t13b$, '770 voiding a sale whose commission was already settled still credits the wallet');

-- t14b: the merchant's statement names the till sale, and says why
SELECT lives_ok($t14b$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _770_fx WHERE k='m1'); mo uuid := (SELECT v FROM _770_fx WHERE k='mo');
  s1 uuid := (SELECT v FROM _770_fx WHERE k='s1'); v_r jsonb; v_row jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.merchant_wallet_status(m1);
  PERFORM set_config('role','none',true);

  SELECT e INTO v_row FROM jsonb_array_elements(COALESCE(v_r->'ledger','[]'::jsonb)) e
   WHERE e->>'order_ref' = left(s1::text, 8) LIMIT 1;
  IF v_row IS NULL THEN
    RAISE EXCEPTION '770: the statement does not name the till sale: %', v_r::text;
  END IF;
  IF v_row->>'reason' IS NULL THEN
    RAISE EXCEPTION '770: the statement line carries no reason: %', v_row::text;
  END IF;
END $do$;
$t14b$, '770 the merchant statement names the till sale and why it was charged');

-- t14: exactly one _mwallet_post, and it is the one carrying the sale key
SELECT lives_ok($t14$
DO $do$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_proc
   WHERE pronamespace = 'public'::regnamespace AND proname = '_mwallet_post';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: % functions named _mwallet_post exist, expected 1', v_n;
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '770: the 6-argument _mwallet_post still exists';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)') IS NULL THEN
    RAISE EXCEPTION '770: the 7-argument _mwallet_post is missing';
  END IF;
END $do$;
$t14$, '770 there is exactly one _mwallet_post and it carries the sale key');

SELECT * FROM finish();
ROLLBACK;
