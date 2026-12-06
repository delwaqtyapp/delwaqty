-- Run after 929. Fixtures rolled back.
-- Verifies the one-place balance arithmetic and the two ways it is read:
--   A. a charge is a positive balance;
--   B. a payment reduces it;
--   C. a reversal (the void of a credit sale, 442) reduces it too, so a voided
--      credit sale leaves the customer at zero - the sign rule that three separate
--      copies of the expression would eventually disagree about;
--   D. an inactive customer keeps its balance and is still listed (a shop does not
--      lose the debt when it hides a customer);
--   E. pos_customers_list returns the balance, owner only, and refuses another owner;
--   F. cashier_sync_pull's customers array still carries 'balance', and carries the
--      same number as the list - the two readers cannot drift apart;
--   G. the view is not readable by a client role. This is the whole reason it is a
--      definer-rights view: if it is ever granted to authenticated, every shop's
--      debts are readable by any signed-in user.
--   H. pos_create_customer is the owner's write: it creates under the same gate as the
--      list, answers with the row and a zero balance, and the new row shows up in the
--      list at once;
--   I. another owner cannot create a customer in this shop;
--   J. a nameless customer is refused rather than written with an empty name.

BEGIN;

DO $$
DECLARE
  own  uuid := gen_random_uuid();
  oth  uuid := gen_random_uuid();
  mer  uuid := gen_random_uuid();
  c1   uuid := gen_random_uuid();
  c2   uuid := gen_random_uuid();
  v_res jsonb;
  v_bal numeric;
  v_pull_bal numeric;
  v_err text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own, oth]) z;
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active'),
    (oth, oth::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role, account_status = excluded.account_status;
  INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
    VALUES (mer, own, '929 test shop', 'grocery', 'active',30.0444,31.2357);
  INSERT INTO public.pos_customers(id, merchant_id, name, phone, is_active) VALUES
    (c1, mer, '929 owes',   '01000000001', true),
    (c2, mer, '929 hidden', '01000000002', false);

  -- A. charge 250
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount, created_by)
    VALUES (mer, c1, 'charge', 250, own);
  SELECT balance INTO v_bal FROM public.pos_customer_balances WHERE id = c1;
  ASSERT v_bal = 250, '929 A: a 250 charge must read as 250, got ' || coalesce(v_bal::text,'null');

  -- B. pay 100
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount, created_by)
    VALUES (mer, c1, 'payment', 100, own);
  SELECT balance INTO v_bal FROM public.pos_customer_balances WHERE id = c1;
  ASSERT v_bal = 150, '929 B: 250 charged and 100 paid must read 150, got ' || coalesce(v_bal::text,'null');

  -- C. reversal 50 (what 442 writes when a credit sale is voided)
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, kind, amount, created_by)
    VALUES (mer, c1, 'reversal', 50, own);
  SELECT balance INTO v_bal FROM public.pos_customer_balances WHERE id = c1;
  ASSERT v_bal = 100, '929 C: a 50 reversal must read as -50, got ' || coalesce(v_bal::text,'null');

  -- D. an inactive customer with no ledger rows reads zero and is still there
  SELECT balance INTO v_bal FROM public.pos_customer_balances WHERE id = c2;
  ASSERT v_bal = 0, '929 D: a customer with no ledger rows must read 0, got ' || coalesce(v_bal::text,'null');
  ASSERT (SELECT count(*) FROM public.pos_customer_balances WHERE merchant_id = mer) = 2,
    '929 D: both customers must be listed, active or not';

  PERFORM set_config('request.jwt.claim.sub', own::text, true);

  -- E. the list RPC
  v_res := public.pos_customers_list(mer);
  ASSERT (v_res->>'ok')::boolean, '929 E: pos_customers_list must answer ok';
  SELECT (e->>'balance')::numeric INTO v_bal
    FROM jsonb_array_elements(v_res->'customers') e WHERE e->>'id' = c1::text;
  ASSERT v_bal = 100, '929 E: the list must carry the same 100, got ' || coalesce(v_bal::text,'null');
  ASSERT (v_res->'customers'->0->>'id') = c1::text,
    '929 E: the list is sorted by balance descending, so the 100 must come first';

  PERFORM set_config('request.jwt.claim.sub', oth::text, true);
  BEGIN
    PERFORM public.pos_customers_list(mer);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'Not authorized',
    '929 E: another owner must not read this shop''s customers, got ' || coalesce(v_err, 'no error');

  -- F. the pull still carries the balance, and the same one
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  v_res := public.cashier_sync_pull(mer);
  SELECT (e->>'balance')::numeric INTO v_pull_bal
    FROM jsonb_array_elements(v_res->'customers') e WHERE e->>'id' = c1::text;
  ASSERT v_pull_bal = 100,
    '929 F: cashier_sync_pull must carry the view''s balance, got ' || coalesce(v_pull_bal::text,'null');
  ASSERT (SELECT e ? 'updated_at' FROM jsonb_array_elements(v_res->'customers') e WHERE e->>'id' = c1::text),
    '929 F: the pull''s customer keys are unchanged; PullApplier reads updated_at';

  -- G. no client role may read the view directly
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    ASSERT NOT has_table_privilege('authenticated', 'public.pos_customer_balances', 'SELECT'),
      '929 G: authenticated must not have SELECT on pos_customer_balances - the view bypasses RLS';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    ASSERT NOT has_table_privilege('anon', 'public.pos_customer_balances', 'SELECT'),
      '929 G: anon must not have SELECT on pos_customer_balances';
  END IF;
  -- H. the owner creates a customer through the RPC, not a bare insert
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  v_res := public.pos_create_customer(mer, '929 new', '01000000003', NULL);
  ASSERT (v_res->>'ok')::boolean, '929 H: pos_create_customer must answer ok';
  ASSERT (v_res->'customer'->>'balance')::numeric = 0,
    '929 H: a new customer must answer with a zero balance';
  ASSERT (v_res->'customer'->>'name') = '929 new',
    '929 H: the RPC must answer with the row it wrote';
  v_res := public.pos_customers_list(mer);
  ASSERT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_res->'customers') e
     WHERE e->>'name' = '929 new' AND (e->>'balance')::numeric = 0),
    '929 H: the customer the RPC created must be in the list';

  -- I. another owner cannot create in this shop
  PERFORM set_config('request.jwt.claim.sub', oth::text, true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_customer(mer, '929 intruder', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'Not authorized',
    '929 I: another owner must not create a customer here, got ' || coalesce(v_err, 'no error');
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_customers WHERE name = '929 intruder'),
    '929 I: the refused create must not have written a row';

  -- J. a nameless customer is refused
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_customer(mer, '   ', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'A customer needs a name',
    '929 J: a blank name must be refused, got ' || coalesce(v_err, 'no error');
END
$$;


ROLLBACK;
