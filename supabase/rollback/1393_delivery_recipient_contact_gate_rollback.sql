-- Rollback for 1393: the one write comes back out, and the certification has
-- nothing to restore.
--
-- 1393 wrote exactly one body: it stripped the users.contact_phone term out of
-- _cashier_order_dispatch_core's ride write (788's patch, carried by 1092's first
-- divergence) and certified every other gate body by digest. This rollback reverses
-- that strip by the same anchors in the other direction, pinned on both ends: it
-- runs only on the stripped body 1393 installed (5826 / cfa64719) and refuses -
-- with the measured digest - on anything else, including the pre-image itself,
-- because a rollback that "restores" a body already restored is a second strip
-- wearing the wrong name.
--
-- WHAT THIS GIVES BACK, stated rather than buried. After this rollback a pre-788
-- order with no stored and no profile recipient phone again dispatches with the
-- customer's sign-up number on rides.recipient_phone, where the assigned captain
-- reads it (581:36-37, 653:174-183). That is the leak 1393 closed; undoing the
-- carrier reopens it by definition, and no narrower undo exists - the gate bodies
-- 1393 certified are 788's, 941's, 1374's and 1383's to roll back, not this
-- carrier's. orders.recipient_name and order_recipient_phones are untouched in
-- both directions: they hold real recipient details, and neither file destroys
-- customer data to undo a constraint.
--
-- Idempotent only in refusal: a second run finds the pre-image digest and refuses
-- by name. No top-level BEGIN/COMMIT. Run as the migration owner (postgres).

SET LOCAL lock_timeout = '10s';

DO $rollback1393$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_src text;
  v_def text;
  v_new text;
  v_len int;
  v_md5 text;
  v_hits int;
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
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1393 rollback: _cashier_order_dispatch_core(uuid) is missing - refusing rather than guessing';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len = 5636 AND v_md5 = '6b8f834e989c3c9b5f450ec62807bad0' THEN
    RAISE EXCEPTION '1393 rollback: dispatch is already the pre-1393 body (5636 / 6b8f834e) - the strip is not installed here, so there is nothing to reverse';
  END IF;
  IF v_len <> 5826 OR v_md5 <> 'cfa647196ce96939ec79d5dd42408b62' THEN
    RAISE EXCEPTION '1393 rollback pins the stripped body at 5826 / cfa647196ce96939ec79d5dd42408b62; the installed body is stripped length %, md5 %. Read the difference before rolling anything back', v_len, v_md5;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_cust_new, ''))) / length(v_cust_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1393 rollback: the stripped customer-select anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1393 rollback: the stripped recipient block appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_cust_new, v_788_sel);
  v_new := replace(v_new, v_rep, v_788_rep);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1393 rollback: dispatch body was not changed';
  END IF;
  EXECUTE v_new;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 5636 OR v_md5 <> '6b8f834e989c3c9b5f450ec62807bad0' THEN
    RAISE EXCEPTION '1393 rollback: the restored body is stripped length %, md5 %, not the pre-image 5636 / 6b8f834e989c3c9b5f450ec62807bad0', v_len, v_md5;
  END IF;
  RAISE NOTICE '1393 rollback: dispatch restored to the 788-patched body (5636 / 6b8f834e); the sign-up number reaches rides.recipient_phone again, as the header states';
END
$rollback1393$;

NOTIFY pgrst, 'reload schema';
