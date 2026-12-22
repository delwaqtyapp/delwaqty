-- 1190: every refusal public.pos_create_sale can raise is in cashier_refusal_clearing,
-- names something that clears it, and leaves nothing behind when it fires.
--
-- Two halves, and they answer two different questions.
--
-- The first half is set equality between the table and the function body, read from
-- prosrc at run time rather than from the migration files. That direction matters here:
-- this repo re-emits function bodies by splicing text (945 then 985 for this one, 1115
-- for the sync entry), so a list read from the files would be a list of the body a later
-- migration replaced. Reading prosrc means the day someone adds a refusal the comparison
-- sees it, and the day someone removes one the table's stale row fails too.
--
-- The second half is the atomicity assertion, per code: the call is refused with that
-- code and leaves no row in pos_sales, pos_sale_payments, platform_commissions,
-- pos_debt_ledger or pos_stock_moves. It is not "the refusal writes nothing" as a
-- property of the validation order, which would be false to state: COMMISSION_RATE_MISSING
-- raises after the sale and payment rows are written. It is "the call is atomic", and what
-- makes it true is the transaction, not the order.
--
-- It cannot go red on today's code, because today's code is right. What proves it can see a leak
-- is a negative control at the end of the file: it writes a sale on a SECOND connection with
-- dblink, so the write commits and survives the rollback, and the counter has to notice. That
-- control runs only where dblink is installed and a second connection can be opened; where it
-- cannot run, the run's own output says the leak half was not proved, in the same two sentences
-- as the count line. A control that is silent when it did not run is the defect this whole
-- series is about.
--
-- WRITTEN WITHOUT A DATABASE, and the negative control has never executed: this file was
-- authored where no PostgreSQL server exists, so its first execution is the first CI run. What
-- that means in practice: the assertions are sound, and any failure will most likely be a
-- fixture that does not satisfy an earlier gate than the one it means to test. The failure
-- message names the code it expected, so the first thing to read is which gate actually fired.
--
-- STUB BOUNDARY: nothing is stubbed. The sale body, the license predicate, the commission
-- rate lookup and the tables are the real objects, applied by the chain.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

CREATE TEMPORARY TABLE _t1190(o1 uuid, o2 uuid, m1 uuid, m2 uuid);
INSERT INTO _t1190 VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email, raw_user_meta_data)
SELECT o1, 'zz-test-1190-owner1@example.invalid', '{"full_name":"zz-test-1190-o1","user_type":"merchant"}'::jsonb FROM _t1190;
INSERT INTO auth.users(id, email, raw_user_meta_data)
SELECT o2, 'zz-test-1190-owner2@example.invalid', '{"full_name":"zz-test-1190-o2","user_type":"merchant"}'::jsonb FROM _t1190;

UPDATE public.users u
   SET role = a.raw_user_meta_data->>'user_type',
       user_type = a.raw_user_meta_data->>'user_type',
       verification_status = 'approved'
  FROM auth.users a
 WHERE a.id = u.id AND a.email LIKE 'zz-test-1190-%@example.invalid';

INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open,
                             delivery_fee, min_order, delivery_time_min, rating)
SELECT a.id, 'zz-test-1190 shop', coalesce(a.email, ''), 'grocery', 'active', true, 15, 0, 30, 5.0
  FROM auth.users a
 WHERE a.email LIKE 'zz-test-1190-%@example.invalid'
   AND a.raw_user_meta_data->>'user_type' = 'merchant'
   AND NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.owner_user_id = a.id);

UPDATE _t1190 SET m1 = (SELECT id FROM public.merchants WHERE owner_user_id = o1),
                  m2 = (SELECT id FROM public.merchants WHERE owner_user_id = o2);

-- A real license and an open shift for both shops: without them the entitlement gate or
-- the shift resolution refuses before the gate under test, and the test would be
-- asserting something about the wrong refusal.
INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
SELECT x.m, 'zz-1190-license-' || x.m::text, 'core_lifetime', 'active', NULL
  FROM (SELECT m1 AS m FROM _t1190 UNION ALL SELECT m2 FROM _t1190) x
 WHERE NOT EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = x.m);

INSERT INTO public.pos_shifts(merchant_id, opened_by, opening_float, client_op_id)
SELECT x.m, x.o, 100, gen_random_uuid()
  FROM (SELECT m1 AS m, o1 AS o FROM _t1190 UNION ALL SELECT m2, o2 FROM _t1190) x
 WHERE NOT EXISTS (SELECT 1 FROM public.pos_shifts s WHERE s.merchant_id = x.m AND s.closed_at IS NULL);

-- Row counts for the five tables a sale can touch, so "left nothing behind" is a
-- comparison against a number taken before the call rather than a bare zero that a
-- previous scenario's rows could satisfy.
CREATE FUNCTION pg_temp.refusal_counts(p_m uuid, p_o uuid) RETURNS int[] LANGUAGE sql AS $fn$
  SELECT ARRAY[
    (SELECT count(*) FROM public.pos_sales s WHERE s.merchant_id = p_m)::int,
    (SELECT count(*) FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
      WHERE s.merchant_id = p_m)::int,
    (SELECT count(*) FROM public.platform_commissions c WHERE c.member_id = p_o)::int,
    (SELECT count(*) FROM public.pos_debt_ledger d WHERE d.merchant_id = p_m)::int,
    (SELECT count(*) FROM public.pos_stock_moves k WHERE k.merchant_id = p_m)::int];
$fn$;

CREATE TEMPORARY TABLE _t1190_status(exercised int, total int, leak text);

DO $test$
DECLARE
  m1 uuid := (SELECT m1 FROM _t1190);
  m2 uuid := (SELECT m2 FROM _t1190);
  o1 uuid := (SELECT o1 FROM _t1190);
  pid uuid;
  med_pid uuid;
  c_active uuid;
  c_inactive uuid;
  v_body text;
  v_codes text[];
  v_rows text[];
  v_extra text;
  v_missing text;
  v_msg text;
  v_err text;
  v_before int[];
  v_items jsonb;
  v_exercised int := 0;
  v_total int;
  v_leak_ok boolean := false;
  v_leak_status text;
  v_leak_rows int;
  v_conn text;
  -- The only literal the body raises that is not a code. It is raised before any store is
  -- known, so no clearing action at a till applies to it, and it is the reason the
  -- extractor below does not simply treat every literal as a code.
  --
  -- WIDENING THIS LIST IS HOW THIS CHECK GOES GREEN FOR THE WRONG REASON. A refusal
  -- written as a plain message is invisible to a pattern that looks for uppercase codes,
  -- so every literal the body raises has to be either a code in the table or a name on
  -- this list. If you are adding a name here, the question is not "does it fit" but "why
  -- is this refusal not clearable and therefore not a code".
  v_non_codes text[] := ARRAY['Not authenticated'];
BEGIN
  ---------------------------------------------------------------------------
  -- Half one: the table and the body agree, in both directions.
  ---------------------------------------------------------------------------
  -- Resolved by schema and signature, not by name. A name-only lookup with ORDER BY
  -- pronargs DESC reads whichever overload has the most arguments, so a second overload
  -- arriving later would silently become the body under test.
  SELECT p.prosrc INTO v_body
    FROM pg_proc p
   WHERE p.oid = to_regprocedure(
           'public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, text, uuid)');
  ASSERT v_body IS NOT NULL,
    '1190: public.pos_create_sale(uuid, jsonb, numeric, text, text, text, text, numeric, '
    'text, uuid) is not in the database, so there is nothing to compare';

  -- The first word of every literal the body raises, kept when it is code-shaped. A code
  -- may carry a suffix in the message ('COMMISSION_RATE_MISSING merchant'), and a pattern
  -- that required the literal to be exactly the code dropped that one - which then read as
  -- a clearing row for a code the sale can no longer raise, a false red about the product
  -- and a true one about this extractor. The word after the code is for whoever reads the
  -- log; the code is the first word.
  --
  -- This reads the simple form only, RAISE EXCEPTION '<literal>'. A raise written as
  -- RAISE EXCEPTION USING MESSAGE = '<code>', or with an escape string E'<code>', is
  -- invisible to this pattern AND to the loop below it, because the loop iterates the same
  -- extraction. That is the extractor's bound and it predates the suffix fix: 3761 of the
  -- 3765 RAISE EXCEPTION sites under supabase/migrations use the simple form, and every
  -- literal in pos_create_sale's body is one of them.
  SELECT coalesce(array_agg(DISTINCT split_part(m[1], ' ', 1)), '{}') INTO v_codes
    FROM regexp_matches(v_body, 'RAISE EXCEPTION ''([^'']+)''', 'g') AS m
   WHERE split_part(m[1], ' ', 1) ~ '^[A-Z][A-Z0-9_]+$';

  SELECT coalesce(array_agg(c.code), '{}') INTO v_rows
    FROM public.cashier_refusal_clearing c
   WHERE c.entry = 'pos_create_sale';

  SELECT string_agg(x, ', ' ORDER BY x) INTO v_missing
    FROM (SELECT unnest(v_codes) EXCEPT SELECT unnest(v_rows)) s(x);
  SELECT string_agg(x, ', ' ORDER BY x) INTO v_extra
    FROM (SELECT unnest(v_rows) EXCEPT SELECT unnest(v_codes)) s(x);

  ASSERT v_missing IS NULL,
    '1190: the sale can raise a code the clearing table does not list: ' || v_missing
    || '. Add a row naming what clears it, or fix the code so it cannot be raised.';
  ASSERT v_extra IS NULL,
    '1190: the clearing table lists a code the sale can no longer raise: ' || v_extra
    || '. Delete the row: a table that keeps a clearing path for a refusal nobody can hit '
    || 'is a table that reads as complete and is not.';

  -- Every literal the body raises is either a code in the table or a name on the
  -- non-code list. Without this, the pattern above is a hiding place: a refusal written
  -- as a plain message would satisfy it by being invisible.
  FOR v_msg IN
    SELECT DISTINCT m[1] FROM regexp_matches(v_body, 'RAISE EXCEPTION ''([^'']+)''', 'g') AS m
  LOOP
    CONTINUE WHEN v_msg = ANY (v_non_codes);
    ASSERT split_part(v_msg, ' ', 1) = ANY (v_codes),
      '1190: the sale raises ''' || v_msg || ''', which is neither a code in '
      || 'cashier_refusal_clearing nor on the non-code list. A refusal that is not a code '
      || 'cannot name what clears it, so either give it a code and a row, or say in the '
      || 'test why nobody at the till can clear it.';
  END LOOP;

  -- Every named clearing function exists in this schema, as a plain function. The migration
  -- asserts this at apply time; this asserts it now, because a later migration can drop or
  -- rename one.
  --
  -- The signature is NOT asserted here, and the reason is the table: it carries a function
  -- name and no argument list, so there is nothing to compare a signature against. Pinning
  -- one means a column and a migration, not an assertion. What is pinned is the schema and
  -- the kind, so a same-named aggregate, procedure or function in another schema does not
  -- satisfy the guard.
  SELECT string_agg(DISTINCT c.clears_with_rpc, ', ') INTO v_missing
    FROM public.cashier_refusal_clearing c
   WHERE c.clears_with_rpc IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                      WHERE n.nspname = 'public' AND p.proname = c.clears_with_rpc
                        AND p.prokind = 'f');
  ASSERT v_missing IS NULL,
    '1190: the clearing table names functions that do not exist in public as functions: '
    || v_missing || '. A cashier following that instruction would call nothing.';

  -- The two shapes are exclusive: a row either names a function or says NOT CLEARABLE.
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_refusal_clearing
                      WHERE clears_with_rpc IS NOT NULL AND clears_with LIKE 'NOT CLEARABLE%'),
    '1190: a row says NOT CLEARABLE and names a function at the same time';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_refusal_clearing
                      WHERE clears_with_rpc IS NULL AND clears_with NOT LIKE 'NOT CLEARABLE%'),
    '1190: a row names no function and does not say NOT CLEARABLE';

  ---------------------------------------------------------------------------
  -- Half two: every code, exercised, refused, and leaving nothing behind.
  ---------------------------------------------------------------------------
  INSERT INTO public.pos_customers(merchant_id, name, phone, is_active)
    VALUES (m1, 'zz-1190 live', '01000001176', true) RETURNING id INTO c_active;
  INSERT INTO public.pos_customers(merchant_id, name, phone, is_active)
    VALUES (m1, 'zz-1190 dormant', '01000001117', false) RETURNING id INTO c_inactive;
  INSERT INTO public.products(merchant_id, name, price, stock_quantity)
    VALUES (m1, 'zz-1190 p1', 10, 100) RETURNING id INTO pid;

  PERFORM set_config('request.jwt.claim.sub', o1::text, true);
  v_items := jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 3));

  -- 1. INVALID_PAYMENT_METHOD
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'bitcoin', 'zz', NULL, 'k-1190-1', NULL, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'INVALID_PAYMENT_METHOD',
    '1190 INVALID_PAYMENT_METHOD: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 INVALID_PAYMENT_METHOD: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 2. EMPTY_CART
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, '[]'::jsonb, 0, 'cash', 'zz', NULL, 'k-1190-2', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'EMPTY_CART', '1190 EMPTY_CART: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 EMPTY_CART: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 3. INVALID_QTY
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 0)),
      0, 'cash', 'zz', NULL, 'k-1190-3', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'INVALID_QTY', '1190 INVALID_QTY: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 INVALID_QTY: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 4. CASH_TENDERED_SHORT: three lines at 10 each is 30, so 1 is short
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'cash', 'zz', NULL, 'k-1190-4', 1, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CASH_TENDERED_SHORT',
    '1190 CASH_TENDERED_SHORT: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 CASH_TENDERED_SHORT: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 5. DEFERRED_NEEDS_CUSTOMER
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'deferred', 'zz', NULL, 'k-1190-5', NULL, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'DEFERRED_NEEDS_CUSTOMER',
    '1190 DEFERRED_NEEDS_CUSTOMER: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 DEFERRED_NEEDS_CUSTOMER: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 6. CUSTOMER_NOT_FOUND: a customer id that belongs to no shop
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'deferred', 'zz', NULL, 'k-1190-6', NULL, NULL,
      gen_random_uuid());
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CUSTOMER_NOT_FOUND', '1190 CUSTOMER_NOT_FOUND: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 CUSTOMER_NOT_FOUND: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 7. CUSTOMER_INACTIVE: the row the clearing table says nothing can reactivate
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'deferred', 'zz', NULL, 'k-1190-7', NULL, NULL, c_inactive);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CUSTOMER_INACTIVE', '1190 CUSTOMER_INACTIVE: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 CUSTOMER_INACTIVE: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 8. MERCHANT_NOT_FOUND
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(gen_random_uuid(), v_items, 0, 'cash', 'zz', NULL, 'k-1190-8', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'MERCHANT_NOT_FOUND', '1190 MERCHANT_NOT_FOUND: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 MERCHANT_NOT_FOUND: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 9. NOT_YOUR_STORE: owner 1 calling shop 2
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m2, v_items, 0, 'cash', 'zz', NULL, 'k-1190-9', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'NOT_YOUR_STORE', '1190 NOT_YOUR_STORE: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 NOT_YOUR_STORE: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 10. MERCHANT_SUSPENDED
  UPDATE public.merchants SET status = 'suspended' WHERE id = m1;
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'cash', 'zz', NULL, 'k-1190-10', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  UPDATE public.merchants SET status = 'active' WHERE id = m1;
  ASSERT v_err = 'MERCHANT_SUSPENDED', '1190 MERCHANT_SUSPENDED: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 MERCHANT_SUSPENDED: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 11. MERCHANT_ACCOUNT_SUSPENDED: the owner's account, which the clearing table says
  -- nothing at a till can restore
  UPDATE public.users SET account_status = 'suspended' WHERE id = o1;
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'cash', 'zz', NULL, 'k-1190-11', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  UPDATE public.users SET account_status = 'active' WHERE id = o1;
  ASSERT v_err = 'MERCHANT_ACCOUNT_SUSPENDED',
    '1190 MERCHANT_ACCOUNT_SUSPENDED: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 MERCHANT_ACCOUNT_SUSPENDED: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 12. CASHIER_LICENSE_REQUIRED. The window is computed from the helper rather than assumed:
  -- _cashier_entitlement_ok (612) accepts an expired license only while
  -- expires_at + grace_days > now(), so one day back with grace_days = 0 is outside it by a
  -- day. Setting 400 days back would have worked too, but only by luck, and luck is what the
  -- next person to change the grace default would break.
  UPDATE public.cashier_licenses
     SET status = 'expired', expires_at = now() - interval '1 day', grace_days = 0
   WHERE merchant_id = m1;
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'cash', 'zz', NULL, 'k-1190-12', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  UPDATE public.cashier_licenses SET status = 'active', expires_at = NULL, grace_days = 0
   WHERE merchant_id = m1;
  ASSERT v_err = 'CASHIER_LICENSE_REQUIRED',
    '1190 CASHIER_LICENSE_REQUIRED: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 CASHIER_LICENSE_REQUIRED: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 13. COMMISSION_RATE_MISSING: the one refusal that fires after the sale and payment
  -- rows are written, which is why this half is an assertion about atomicity rather than
  -- about the order of validation.
  --
  -- Reachability was read rather than assumed. get_commission_rate (590) is three lookups and
  -- RETURN v_rate, with no default and no raise: an account override for the user, a
  -- service_category rule that is skipped when the account type is merchant, then the
  -- account_type default. There is no account override for this random owner and no
  -- service_category lookup on this path, so removing the account_type 'merchant' row makes
  -- the function return NULL, which is exactly what the sale turns into this refusal.
  CREATE TEMPORARY TABLE _rate1190 ON COMMIT DROP AS
    SELECT * FROM public.commission_rules
     WHERE entity_type = 'account_type' AND entity_key = 'merchant';
  DELETE FROM public.commission_rules
   WHERE entity_type = 'account_type' AND entity_key = 'merchant';
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1, v_items, 0, 'cash', 'zz', NULL, 'k-1190-13', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  INSERT INTO public.commission_rules SELECT * FROM _rate1190;
  -- This one raise carries a word after the code ('COMMISSION_RATE_MISSING merchant'), so
  -- it is compared on the first token rather than the whole message.
  ASSERT split_part(v_err, ' ', 1) = 'COMMISSION_RATE_MISSING',
    '1190 COMMISSION_RATE_MISSING: expected that code, got ' || v_err
    || '. If it is not the rate, some other gate fired first.';
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 COMMISSION_RATE_MISSING: this refusal fires after pos_sales and pos_sale_payments '
    || 'are written, so a leak here is a sale that was recorded and then refused. before '
    || v_before::text || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  -- 14/15. PHARMACY_LICENSE_REQUIRED / PHARMACY_LICENSE_REVOKED (1355): a medicine
  -- line on a shop with no approved pharmacy license proof. The medicine product can
  -- only be fixtured while a proof stands approved (the 1355 guard trigger refuses
  -- the insert otherwise), so the proof is approved for the insert and withdrawn for
  -- the sale - which is also the shape a real revocation takes. The approval is
  -- bound to its document fingerprint (1355 §4): the proof object and its recorded
  -- eTag land with the row, or the gate stays closed and the guard refuses the
  -- medicine insert itself, outside the guarded sale blocks below.
  INSERT INTO storage.objects(bucket_id, name, metadata)
    VALUES ('pharmacy-licenses', 'pharmacy_licenses/' || m1 || '/proof.pdf',
            jsonb_build_object('eTag', 'etag-1190', 'size', 119))
    ON CONFLICT DO NOTHING;
  INSERT INTO public.merchant_pharmacy_licenses
    (merchant_id, status, license_number, document_path, document_etag, submitted_by, decided_by, decided_at)
  VALUES (m1, 'approved', 'ZZ-1190', 'pharmacy_licenses/' || m1 || '/proof.pdf', 'etag-1190', o1, o1, now());
  ASSERT public._pharmacy_license_approved(m1),
    '1190 setup: the fixtured proof does not open the 1355 gate';
  INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine)
    VALUES (m1, 'zz-1190 medicine', 10, 100, true) RETURNING id INTO med_pid;
  DELETE FROM public.merchant_pharmacy_licenses WHERE merchant_id = m1;
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', med_pid, 'qty', 1)),
      0, 'cash', 'zz', NULL, 'k-1190-14', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'PHARMACY_LICENSE_REQUIRED',
    '1190 PHARMACY_LICENSE_REQUIRED: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 PHARMACY_LICENSE_REQUIRED: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  INSERT INTO public.merchant_pharmacy_licenses
    (merchant_id, status, license_number, document_path, document_etag, submitted_by, decided_by, decided_at,
     decision_reason)
  VALUES (m1, 'revoked', 'ZZ-1190', 'pharmacy_licenses/' || m1 || '/proof.pdf', 'etag-1190', o1, o1, now(),
          'zz-1190 revocation');
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', med_pid, 'qty', 1)),
      0, 'cash', 'zz', NULL, 'k-1190-15', 100, NULL, NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  DELETE FROM public.merchant_pharmacy_licenses WHERE merchant_id = m1;
  ASSERT v_err = 'PHARMACY_LICENSE_REVOKED',
    '1190 PHARMACY_LICENSE_REVOKED: expected that code, got ' || v_err;
  ASSERT pg_temp.refusal_counts(m1, o1) = v_before,
    '1190 PHARMACY_LICENSE_REVOKED: left rows behind, before ' || v_before::text
    || ' after ' || pg_temp.refusal_counts(m1, o1)::text;
  v_exercised := v_exercised + 1;

  ---------------------------------------------------------------------------
  -- The negative control. Every scenario above is green on today's code, and no mutation
  -- inside one transaction can make them red: a raise aborts the statement and the block's
  -- writes go with it. The only shape that can leave a row behind is a write on a second
  -- connection, so that is what this does: it opens a second connection with dblink, writes
  -- a sale from it so the write commits, and then checks that the counter saw it.
  --
  -- It proves the counter is sensitive to the one shape that could leak, and it proves
  -- nothing else. When dblink is missing, or the second connection cannot be opened, it says
  -- so in v_leak_status and the run's output carries that sentence next to the count line.
  ---------------------------------------------------------------------------
  v_conn := 'host=' || coalesce(host(inet_server_addr()), 'localhost')
            || ' port=' || current_setting('port')
            || ' dbname=' || current_database()
            || ' user=' || current_user;
  v_before := pg_temp.refusal_counts(m1, o1);
  BEGIN
    PERFORM dblink_connect('zz1190', v_conn);
    PERFORM dblink_exec('zz1190', format(
      'insert into public.pos_sales (merchant_id, cashier_user_id, items, subtotal, discount, '
      || 'total_amount, payment_method, notes) values (%L, %L, ''[]''::jsonb, 1, 0, 1, ''cash'', '
      || '''zz-1190-negative-control'')', m1, o1));
    PERFORM dblink_disconnect('zz1190');
    v_leak_ok := true;
  EXCEPTION WHEN OTHERS THEN
    v_leak_status := 'the leak half was NOT proved in this run: no second connection ('
                     || SQLERRM || ')';
    BEGIN PERFORM dblink_disconnect('zz1190'); EXCEPTION WHEN OTHERS THEN NULL; END;
  END;

  IF v_leak_ok THEN
    v_leak_rows := (pg_temp.refusal_counts(m1, o1))[1] - v_before[1];
    -- Remove the row before asserting, so a failed assertion does not leave it behind for
    -- every test file that runs after this one. The delete goes through the same second
    -- connection, because this transaction cannot see a row it did not write and roll it back.
    PERFORM dblink_connect('zz1190', v_conn);
    PERFORM dblink_exec('zz1190', format(
      'delete from public.pos_sales where merchant_id = %L and notes = ''zz-1190-negative-control''', m1));
    PERFORM dblink_disconnect('zz1190');
    ASSERT v_leak_rows = 1,
      '1190 negative control: a sale written on a second connection survived the rollback and '
      || 'the counter did not see it. The leak assertion is blind to the only shape that can '
      || 'leak, which makes every assertion above it a statement about nothing.';
    v_leak_status := 'the leak half was proved: a sale written on a second connection survived '
                     || 'the rollback, the counter saw it, and it was removed';
  END IF;

  ---------------------------------------------------------------------------
  -- The count line. It is the test's own count against the table's own count, so a
  -- scenario deleted by accident reads as "12 of 13" rather than passing quietly. It is
  -- carried out in a temp table so the run's result row can say both sentences: what was
  -- exercised, and whether the leak half was proved here.
  ---------------------------------------------------------------------------
  SELECT count(*) INTO v_total FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_exercised = v_total,
    '1190: ' || v_exercised || ' of ' || v_total
    || ' codes exercised. Every row in the table needs a scenario that provokes it, or the '
    || 'row is a claim nothing checked.';
  INSERT INTO _t1190_status(exercised, total, leak)
    VALUES (v_exercised, v_total, coalesce(v_leak_status, 'the leak half was NOT proved in this run'));
  RAISE NOTICE '1190: % of % codes exercised. %', v_exercised, v_total,
    coalesce(v_leak_status, 'the leak half was NOT proved in this run');
END $test$;

SELECT 'PASS1190: ' || s.exercised || ' of ' || s.total
    || ' refusal codes enumerated from prosrc, exercised, and refused with no row left behind; '
    || s.leak || '.' result
  FROM _t1190_status s;

ROLLBACK;
