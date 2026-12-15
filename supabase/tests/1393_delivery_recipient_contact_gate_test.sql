-- 1393: the sign-up number stays off the ride, and the gate it was stripped
-- behind still stands.
--
-- The defect is one term: 788's dispatch patch ends the coalesce filling
-- rides.recipient_phone with users.contact_phone, and the assigned captain reads
-- that column (581:36-37, 653:174-183). A test that only reads the end state
-- proves the term is absent today and nothing about the carrier - so this file
-- also rebuilds the leak by hand (world 2), proves the leak predicate reads it
-- red, re-runs the carrier, and proves the same predicate green. The
-- normalised-absence guard (divergence two) gets the same treatment: the raw
-- needle is shown unable to match a one-column-per-line body, and the
-- normalised needle is shown able to.
--
-- Behavioural confinement of order_recipient_phones (merchant 0 rows, customer
-- 1, assigned captain 1, captain 0 after cancel) is 788's test, section F; this
-- file pins the bodies and the leak 1393 exists to close. Everything runs in
-- one transaction that rolls back.
BEGIN;

-- ── world 1: the chain's end state ──────────────────────────────────────────
DO $$
DECLARE
  v_src text;
  v_norm text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._cashier_order_dispatch_core(uuid)'::regprocedure;
  ASSERT v_src IS NOT NULL, '1393: _cashier_order_dispatch_core is missing';
  ASSERT length(rtrim(v_src, E'\n')) = 5826
     AND md5(rtrim(v_src, E'\n')) = 'cfa647196ce96939ec79d5dd42408b62',
    format('1393: dispatch is stripped length %s, md5 %s, not the stripped body 5826 / cfa64719',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('contact_phone' in v_src) = 0,
    '1393: dispatch carries the account phone - the captain would read a sign-up number';
  ASSERT position('select p.phone from public.order_recipient_phones p' in v_src) > 0,
    '1393: dispatch no longer puts the stored order number on the ride first';
  ASSERT position('nullif(btrim(v_customer.phone), '''')' in v_src) > 0,
    '1393: dispatch lost the profile-phone fallback';
  ASSERT position('public.resolve_delivery_fee(' in v_src) > 0,
    '1393: dispatch lost the 1383 fare fallback';
  ASSERT position('v_merchant.delivery_fee' in v_src) = 0,
    '1393: dispatch reads merchants.delivery_fee again (1383 retired it)';

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.populate_ride_recipient_info()'::regprocedure;
  ASSERT v_src IS NOT NULL, '1393: populate_ride_recipient_info is missing';
  ASSERT position('contact_phone' in v_src) = 0,
    '1393: the backfill trigger fills rides.recipient_phone from the account phone';

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, '1393: the 12-arg create_order is missing';
  ASSERT length(rtrim(v_src, E'\n')) = 16648
     AND md5(rtrim(v_src, E'\n')) = '72c8360657853540be1e8ff3f58b5595',
    format('1393: create_order is stripped length %s, md5 %s, not the certified body 16648 / 72c83606',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_src) > 0
     AND position('RECIPIENT_NAME_REQUIRED' in v_src) > 0,
    '1393: create_order lost the recipient guard';
  -- Divergence two, proven able to fire: on the raw body the needle cannot
  -- match (one INSERT column per line), so 788:301's raw test refuses nothing;
  -- on the normalised body the same needle matches a body that writes the
  -- phone onto the order, and the live body passes the normalised test.
  ASSERT position('recipient_name, recipient_phone' in v_src) = 0,
    '1393: the raw needle matched the live body - the layout assumption behind divergence two moved';
  ASSERT position('recipient_name, recipient_phone' in
           regexp_replace(E'      recipient_name,\n      recipient_phone', '[[:space:]]+', ' ', 'g')) > 0,
    '1393: the normalised needle cannot match a one-column-per-line body - the guard still cannot fire';
  v_norm := regexp_replace(v_src, '[[:space:]]+', ' ', 'g');
  ASSERT position('recipient_name, recipient_phone' in v_norm) = 0,
    '1393: create_order writes the phone onto the order row, where the shop can read it';

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.delivery_contact_reason(uuid)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 844
     AND md5(rtrim(v_src, E'\n')) = '238f50fb5da71efcbed34a41490044de',
    '1393: delivery_contact_reason is not 788''s body';
  ASSERT NOT has_function_privilege('authenticated', 'public.delivery_contact_reason(uuid)', 'EXECUTE'),
    '1393: authenticated can probe delivery_contact_reason for any account id';

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 3026
     AND md5(rtrim(v_src, E'\n')) = '68cc6ee67e96d8b189a22673b0e709d4',
    '1393: request_delivery is not the 788-patched body';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 4171
     AND md5(rtrim(v_src, E'\n')) = '069410a084bc3c05a3f293a7fc3505f5',
    '1393: request_courier_delivery is not the 788-patched body';

  ASSERT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'recipient_name' AND NOT attisdropped),
    '1393: orders.recipient_name is missing';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'recipient_phone' AND NOT attisdropped),
    '1393: orders.recipient_phone exists - the shop could read a customer number';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.order_recipient_phones'::regclass),
    '1393: order_recipient_phones has no row level security';
  ASSERT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid = 'public.order_recipient_phones'::regclass
                    AND polcmd = 'r'
                    AND position('_order_recipient_phone_visible' in pg_get_expr(polqual, polrelid)) > 0),
    '1393: the one policy on order_recipient_phones is not the visibility predicate';
  ASSERT NOT has_table_privilege('anon', 'public.order_recipient_phones', 'SELECT'),
    '1393: anon can read order_recipient_phones';
  ASSERT NOT has_table_privilege('authenticated', 'public.order_recipient_phones', 'INSERT'),
    '1393: a client can write order_recipient_phones';
END $$;

-- ── world 2 (red): 788's leak, rebuilt by hand ──────────────────────────────
-- Splice the account-phone term back into the ride write exactly as 788 left
-- it, prove the leak predicate reads red, then run the carrier and prove the
-- same predicate green. A carrier whose strip anchors had quietly moved would
-- refuse here instead of healing, and this world would say so.
DO $$
DECLARE
  v_def text;
  v_new text;
  v_cust_new text := E'  -- 788: the recipient on the order wins; the profile is the fallback for orders\n  -- created before this migration. The account phone is deliberately absent from both: the\n  -- captain assigned to the ride reads rides.recipient_phone (581:36-37, 653:174-183), so a\n  -- sign-up number the customer never gave for this order must not be written into it.\n  SELECT full_name, phone INTO v_customer\n';
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration. No account-phone term: see\n'
             || E'      -- the header of 1393.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
             || E'                  where p.order_id = v_order.id),\n'
             || E'               nullif(btrim(v_customer.phone), \'\')),\n';
  v_788_sel text := E'  -- 788: contact_phone is the sign-up fallback the recipient gate accepts too,\n  -- so a rider approved by the gate always leaves with a number.\n  SELECT full_name, phone, contact_phone INTO v_customer\n';
  v_788_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
                 || E'      -- for orders created before this migration.\n'
                 || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
                 || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
                 || E'                  where p.order_id = v_order.id),\n'
                 || E'               nullif(btrim(v_customer.phone), \'\'),\n'
                 || E'               nullif(btrim(v_customer.contact_phone), \'\')),\n';
BEGIN
  v_def := pg_get_functiondef('public._cashier_order_dispatch_core(uuid)'::regprocedure);
  ASSERT (length(v_def) - length(replace(v_def, v_cust_new, ''))) / length(v_cust_new) = 1,
    '1393: the stripped select anchor is not unique, so the red world cannot be built';
  ASSERT (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep) = 1,
    '1393: the stripped recipient block is not unique, so the red world cannot be built';
  v_new := replace(v_def, v_cust_new, v_788_sel);
  v_new := replace(v_new, v_rep, v_788_rep);
  EXECUTE v_new;
END $$;

DO $$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._cashier_order_dispatch_core(uuid)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 5636
     AND md5(rtrim(v_src, E'\n')) = '6b8f834e989c3c9b5f450ec62807bad0',
    format('1393: the rebuilt leak is stripped length %s, md5 %s, not 788''s body 5636 / 6b8f834e - the red world is not the state the carrier strips',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('contact_phone' in v_src) > 0,
    '1393: the red state did not read as red - dispatch carries no account phone, so this test cannot prove the carrier strips it';
  ASSERT position('nullif(btrim(v_customer.contact_phone), '''')' in v_src) > 0,
    '1393: the red state carries contact_phone outside the ride write, which is not the leak';
  RAISE NOTICE '1393: red proven - dispatch fills rides.recipient_phone from the sign-up number';
END $$;

\i supabase/migrations/1393_delivery_recipient_contact_gate.sql

DO $$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._cashier_order_dispatch_core(uuid)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 5826
     AND md5(rtrim(v_src, E'\n')) = 'cfa647196ce96939ec79d5dd42408b62',
    format('1393: after the carrier, dispatch is stripped length %s, md5 %s, not the stripped body 5826 / cfa64719',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('contact_phone' in v_src) = 0,
    '1393: the carrier left the account phone in dispatch';
  ASSERT position('select p.phone from public.order_recipient_phones p' in v_src) > 0,
    '1393: the carrier stripped the stored-number path with the leak';
END $$;

-- ── and the second run, which has to change nothing ─────────────────────────
CREATE TEMP TABLE zz1393_before ON COMMIT DROP AS
SELECT md5(rtrim(prosrc, E'\n')) AS digest FROM pg_proc
 WHERE oid IN ('public._cashier_order_dispatch_core(uuid)'::regprocedure,
               'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure,
               'public.delivery_contact_reason(uuid)'::regprocedure,
               'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)'::regprocedure,
               'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'::regprocedure);

\i supabase/migrations/1393_delivery_recipient_contact_gate.sql

DO $$
DECLARE
  v_diff int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM (SELECT * FROM zz1393_before
          EXCEPT
          SELECT md5(rtrim(prosrc, E'\n')) FROM pg_proc
           WHERE oid IN ('public._cashier_order_dispatch_core(uuid)'::regprocedure,
                         'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure,
                         'public.delivery_contact_reason(uuid)'::regprocedure,
                         'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)'::regprocedure,
                         'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'::regprocedure)) d;
  ASSERT v_diff = 0,
    format('1393: re-applying the carrier changed %s body digest(s); it is not idempotent', v_diff);
END $$;

ROLLBACK;
