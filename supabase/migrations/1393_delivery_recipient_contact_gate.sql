-- 1393: the delivery recipient contact gate, certified on today's bodies - re-cut of
-- 1092 (PR #1782) above the 1392 high-water, on master e0b56610.
--
-- WHY A RE-CUT, AND WHY IT CERTIFIES INSTEAD OF INSTALLING. 1092 carried 788's gate
-- (twelve-argument create_order, orders.recipient_name, order_recipient_phones with its
-- party policy, delivery_contact_reason, the dispatch recipient patch, the two
-- direct-delivery RPC guards) on the premise that 788 had never applied on production.
-- That premise is extinct, measured 2026-12-15 (resume-0644): production's registry
-- carries 788, 941, 942, 1374 and 1383, its create_order is the twelve-argument body
-- (stripped 16648 / 72c83606) with the recipient guard, the table and its one policy
-- stand with the grants 788 wrote, and both direct-delivery RPCs carry 788's marker.
-- The chain reaches the same state by construction - 788 runs at its own number - and
-- the two worlds were proven byte-identical before this file was written, by
-- simulating the files' own anchor patches: dispatch 632 -> 788 -> 1383 reproduces
-- production's body exactly (5636 / 6b8f834e), request_delivery and
-- request_courier_delivery reproduce theirs from 465 + 788's block 5, the two helpers
-- match 788's file text, and create_order reverse-simulated from production through
-- 1383, 1374 and 941 lands on 941's chain-measured pre-image pin (15741 / 7f210adc).
-- What remains undelivered from 1092 is therefore not the gate. It is 1092's first
-- divergence, and it is live.
--
-- THE ONE WRITE THIS FILE MAKES. 788's dispatch patch puts users.contact_phone at the
-- end of the coalesce that fills rides.recipient_phone for an order with no stored and
-- no profile recipient phone (788:332, :344-350). Production's
-- _cashier_order_dispatch_core carries that patch verbatim today - the 788 select
-- anchor matches once, contact_phone occurs three times - and the captain assigned to
-- the ride reads rides.recipient_phone directly through the "rides participant read"
-- policy (581:36-37) and through the deliveries view (653:174-183). A sign-up number
-- the customer never gave for that order therefore reaches a driver with no
-- relationship to them. This file removes that term, by 1092's own strip anchors
-- re-measured on today's body (1383's fare line stands outside both anchors and is
-- preserved), and asserts the end state: stripped 5826 / cfa64719, no contact_phone
-- anywhere in the body, the stored order_recipient_phones number still the first
-- coalesce term and the profile phone still the fallback, so an order created after
-- 788 dispatches with its number exactly as before. What the strip costs, plainly: an
-- order created before 788 with no stored recipient phone and no profile phone now
-- dispatches with an empty recipient number. populate_ride_recipient_info was read
-- line by line for the same term and does not carry it - it fills from the rider's
-- profile phone only - and the postcheck below asserts it stays that way, because a
-- second fill path is where this leak would regrow.
--
-- THE SECOND DIVERGENCE, RETAINED. 788's absence guard at 788:301 tests the raw
-- create_order body for 'recipient_name, recipient_phone', a needle that cannot match
-- a body writing one INSERT column per line - a guard that can never fire. 1092
-- normalised the body's whitespace before testing, and this file keeps that
-- normalisation in its postcheck, so the refusal can fail when it should. A reader
-- who reverts it to the raw test restores a guard that never refuses.
--
-- THE STATES, AND WHY EACH NON-GREEN ONE REFUSES INSTEAD OF BEING REPAIRED HERE.
--   * Today's state (788 applied; dispatch pre-image 5636 / 6b8f834e): the contact
--     term is stripped, everything else is certified by digest. The only state the
--     chain or production can be in, by the simulation proof above.
--   * Already stripped (5826 / cfa64719): certified, nothing written. A re-run, or a
--     database 1092 already healed.
--   * 788's objects missing (no twelve-argument create_order, no table): refused by
--     name. Installing the gate is 788's work at its own number; a database in this
--     state is missing more than a carrier can name, and 1092's install path - with
--     its 941/942 ordering trap - is not revived here, because the facts that made
--     it necessary (788 absent from production's registry) no longer hold anywhere
--     this file can run.
--   * Any other digest: refused with the measured length and md5. A drifted money or
--     contact body is read by a person, never spliced by a carrier that cannot name
--     what drifted.
--
-- WHAT IT DOES NOT DO: it changes no signature, grant, policy or table privilege, and
-- it does not touch orders.recipient_name or order_recipient_phones, which hold real
-- recipient details. The creation-time fallback in create_order (typed value, then
-- profile phone, then the sign-up contact phone) is untouched on purpose: there the
-- sign-up number becomes the order's own recipient phone, stored in
-- order_recipient_phones, which is the number the customer gave the order to be
-- reached at - the boundary is that a captain reaches the number belonging to the
-- order he carries, and nothing else.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1393_delivery_recipient_contact_gate_rollback.sql
-- Depends on 788 (the gate this file certifies), 941 and 1374 (create_order patches
-- inside the pinned body) and 1383 (the fee line inside both pinned bodies).
-- Number issued by the acting DB keeper 2026-12-15 (#1933 comment 7723834664).

SET LOCAL lock_timeout = '10s';

-- ─── 1. create_order: the pinned twelve-argument body, certified ───────────
DO $certify1393co$
DECLARE
  v_src text;
  v_len int;
  v_md5 text;
  v_norm text;
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1393: the 10-arg create_order exists - 788 has not run here, so this carrier certifies nothing. Apply 788 at its own number first; nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393: the 12-arg create_order is missing - 788 has not run here, so this carrier certifies nothing. Apply 788 at its own number first; nothing has been changed';
  END IF;

  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1393 create_order pre-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 16648 OR v_md5 <> '72c8360657853540be1e8ff3f58b5595' THEN
    RAISE EXCEPTION '1393: create_order is not the body this carrier certifies (live stripped length %, md5 %; the certified body is 16648 / 72c8360657853540be1e8ff3f58b5595 - 788''s gate as patched by 941, 1374 and 1383) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  -- The digest names the exact body; the tokens below say what the digest is
  -- certifying, so a future re-pin has to re-earn each one rather than inherit it.
  IF position('RECIPIENT_PHONE_REQUIRED' in v_src) = 0
     OR position('RECIPIENT_NAME_REQUIRED' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order lost the recipient guard';
  END IF;
  IF position('^\+201[0125][0-9]{8}$' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: the reachability check no longer requires an Egyptian mobile prefix';
  END IF;
  IF position('order_recipient_phones' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order does not store the recipient phone in its own table';
  END IF;
  IF position('recipient_name' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order does not store the recipient name on the order';
  END IF;
  -- Divergence two, kept: the absence needle is tested on the whitespace-normalised
  -- body, because on the raw body (one INSERT column per line) it can never match
  -- and the refusal would be a guard that never refuses - 788:301 has that shape.
  v_norm := regexp_replace(v_src, '[[:space:]]+', ' ', 'g');
  IF position('recipient_name, recipient_phone' in v_norm) > 0 THEN
    RAISE EXCEPTION '1393: create_order writes the phone onto the order row, where the shop can read it';
  END IF;
  IF position('672: platform-wide fallback' in v_src) = 0
     OR position('DELIVERY_OUT_OF_ZONE' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order lost the 672 reach gate';
  END IF;
  IF position('checkout_group_id' in v_src) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order lost the 673 group / 566 key guards';
  END IF;
  IF position('MERCHANT_LOCATION_MISSING' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order lost the 1374 merchant-location refusal inside the pinned body';
  END IF;
  IF position('public._delivery_charge_fee(' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: create_order lost the 1383 quote-capped charge fee inside the pinned body';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1393: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1393: create_order is executable by anon';
  END IF;
  RAISE NOTICE '1393: create_order certified (788 gate + 941/1374/1383 composition, stripped 16648 / 72c83606)';
END
$certify1393co$;

-- ─── 2. dispatch: strip the sign-up number out of the ride write ───────────
DO $strip1393$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_src text;
  v_def text;
  v_new text;
  v_len int;
  v_md5 text;
  v_hits int;
  -- 788's own patch, which both the chain and production carry today.
  v_788_sel text := E'  -- 788: contact_phone is the sign-up fallback the recipient gate accepts too,\n  -- so a rider approved by the gate always leaves with a number.\n  SELECT full_name, phone, contact_phone INTO v_customer\n';
  v_788_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
                 || E'      -- for orders created before this migration.\n'
                 || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
                 || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
                 || E'                  where p.order_id = v_order.id),\n'
                 || E'               nullif(btrim(v_customer.phone), \'\'),\n'
                 || E'               nullif(btrim(v_customer.contact_phone), \'\')),\n';
  -- what this file installs
  v_cust_new text := E'  -- 788: the recipient on the order wins; the profile is the fallback for orders\n  -- created before this migration. The account phone is deliberately absent from both: the\n  -- captain assigned to the ride reads rides.recipient_phone (581:36-37, 653:174-183), so a\n  -- sign-up number the customer never gave for this order must not be written into it.\n  SELECT full_name, phone INTO v_customer\n';
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration. No account-phone term: see\n'
             || E'      -- the header of 1393.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
             || E'                  where p.order_id = v_order.id),\n'
             || E'               nullif(btrim(v_customer.phone), \'\')),\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1393: _cashier_order_dispatch_core(uuid) is missing - nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1393 dispatch pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len = 5826 AND v_md5 = 'cfa647196ce96939ec79d5dd42408b62' THEN
    RAISE NOTICE '1393: dispatch is already stripped of the account phone (5826 / cfa64719). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 5636 OR v_md5 <> '6b8f834e989c3c9b5f450ec62807bad0' THEN
    RAISE EXCEPTION '1393: _cashier_order_dispatch_core is not a body this carrier can strip (live stripped length %, md5 %; the 788-patched, 1383-fared body is 5636 / 6b8f834e989c3c9b5f450ec62807bad0, the stripped body 5826 / cfa647196ce96939ec79d5dd42408b62) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_788_sel, ''))) / length(v_788_sel);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1393: 788''s dispatch customer-select anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_788_rep, ''))) / length(v_788_rep);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1393: 788''s dispatch recipient block appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_788_sel, v_cust_new);
  v_new := replace(v_new, v_788_rep, v_rep);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1393: dispatch body was not changed';
  END IF;
  EXECUTE v_new;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1393 dispatch post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 5826 OR v_md5 <> 'cfa647196ce96939ec79d5dd42408b62' THEN
    RAISE EXCEPTION '1393: the stripped dispatch body is stripped length %, md5 %, not 5826 / cfa647196ce96939ec79d5dd42408b62 - the strip did not land as measured', v_len, v_md5;
  END IF;
END
$strip1393$;

-- ─── 3. the helpers and the direct-delivery RPCs, certified by digest ──────
DO $certify1393helpers$
DECLARE
  v_src text;
  v_len int;
  v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.delivery_contact_reason(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393: delivery_contact_reason(uuid) is missing - 788 has not run here; nothing has been changed';
  END IF;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 844 OR v_md5 <> '238f50fb5da71efcbed34a41490044de' THEN
    RAISE EXCEPTION '1393: delivery_contact_reason is not 788''s body (live stripped length %, md5 %; certified 844 / 238f50fb5da71efcbed34a41490044de) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF has_function_privilege('authenticated', 'public.delivery_contact_reason(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1393: authenticated can probe delivery_contact_reason for any account id';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_recipient_phone_visible(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393: _order_recipient_phone_visible(uuid) is missing - 788 has not run here; nothing has been changed';
  END IF;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 464 OR v_md5 <> 'b89ee812450d75d8127818af09ef8d77' THEN
    RAISE EXCEPTION '1393: _order_recipient_phone_visible is not 788''s body (live stripped length %, md5 %; certified 464 / b89ee812450d75d8127818af09ef8d77) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393: request_delivery is missing in its 788 signature - nothing has been changed';
  END IF;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 3026 OR v_md5 <> '68cc6ee67e96d8b189a22673b0e709d4' THEN
    RAISE EXCEPTION '1393: request_delivery is not the 788-patched body (live stripped length %, md5 %; certified 3026 / 68cc6ee67e96d8b189a22673b0e709d4) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF position('788: these paths deliver to the rider' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: request_delivery lost the recipient guard';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393: request_courier_delivery is missing in its 788 signature - nothing has been changed';
  END IF;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len <> 4171 OR v_md5 <> '069410a084bc3c05a3f293a7fc3505f5' THEN
    RAISE EXCEPTION '1393: request_courier_delivery is not the 788-patched body (live stripped length %, md5 %; certified 4171 / 069410a084bc3c05a3f293a7fc3505f5) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF position('788: these paths deliver to the rider' in v_src) = 0 THEN
    RAISE EXCEPTION '1393: request_courier_delivery lost the recipient guard';
  END IF;
  RAISE NOTICE '1393: helpers and direct-delivery RPCs certified at 788''s digests';
END
$certify1393helpers$;

-- ─── 4. postcheck: the installed end state, read in both directions ────────
-- One direction is the leak: no account-phone term may reach rides.recipient_phone
-- through either fill path. The other is the gate still working: the stored order
-- number still reaches the ride first, the profile fallback stands, and the data
-- surface 788 confined is still confined. A postcheck reading only the first
-- direction would pass a dispatch that writes no number at all.
DO $post1393$
DECLARE
  v_src text;
  v_norm text;
BEGIN
  -- dispatch, end state
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._cashier_order_dispatch_core(uuid)'::regprocedure;
  IF length(rtrim(v_src, E'\n')) <> 5826
     OR md5(rtrim(v_src, E'\n')) <> 'cfa647196ce96939ec79d5dd42408b62' THEN
    RAISE EXCEPTION '1393 postcheck: dispatch is stripped length %, md5 %, not the stripped body 5826 / cfa647196ce96939ec79d5dd42408b62',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;
  IF position('contact_phone' in v_src) > 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch still carries the account phone - the captain would read it';
  END IF;
  IF position('788: the recipient on the order wins' in v_src) = 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch lost the order recipient';
  END IF;
  IF position('select p.phone from public.order_recipient_phones p' in v_src) = 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch no longer puts the stored order number on the ride first';
  END IF;
  IF position('nullif(btrim(v_customer.phone), '''')' in v_src) = 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch lost the profile-phone fallback for pre-788 orders';
  END IF;
  IF position('public.resolve_delivery_fee(' in v_src) = 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch lost the 1383 fare fallback';
  END IF;
  IF position('v_merchant.delivery_fee' in v_src) > 0 THEN
    RAISE EXCEPTION '1393 postcheck: dispatch reads merchants.delivery_fee again (1383 retired it)';
  END IF;
  IF position('_cashier_order_dispatch_core' in pg_get_functiondef('public.merchant_dispatch_order_driver(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1393 postcheck: merchant_dispatch_order_driver no longer calls the core';
  END IF;

  -- the second fill path: the trigger that backfills rides.recipient_phone must
  -- stay free of the account phone too, or the leak regrows behind the strip.
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.populate_ride_recipient_info()'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1393 postcheck: populate_ride_recipient_info() is missing, so the second fill path cannot be read';
  END IF;
  IF position('contact_phone' in v_src) > 0 THEN
    RAISE EXCEPTION '1393 postcheck: populate_ride_recipient_info fills rides.recipient_phone from the account phone - the captain would read it';
  END IF;

  -- create_order, end state (digest first, then the normalised absence guard)
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  IF length(rtrim(v_src, E'\n')) <> 16648
     OR md5(rtrim(v_src, E'\n')) <> '72c8360657853540be1e8ff3f58b5595' THEN
    RAISE EXCEPTION '1393 postcheck: create_order is stripped length %, md5 %, not the certified body 16648 / 72c8360657853540be1e8ff3f58b5595',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;
  v_norm := regexp_replace(v_src, '[[:space:]]+', ' ', 'g');
  IF position('recipient_name, recipient_phone' in v_norm) > 0 THEN
    RAISE EXCEPTION '1393 postcheck: create_order writes the phone onto the order row, where the shop can read it';
  END IF;

  -- the data surface 788 confined
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'recipient_name' AND NOT attisdropped) THEN
    RAISE EXCEPTION '1393 postcheck: orders.recipient_name is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.orders'::regclass
                AND attname = 'recipient_phone' AND NOT attisdropped) THEN
    RAISE EXCEPTION '1393 postcheck: orders.recipient_phone exists - the shop could read a customer number';
  END IF;
  IF to_regclass('public.order_recipient_phones') IS NULL THEN
    RAISE EXCEPTION '1393 postcheck: order_recipient_phones is missing';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.order_recipient_phones'::regclass) THEN
    RAISE EXCEPTION '1393 postcheck: order_recipient_phones has no row level security';
  END IF;
  IF (SELECT count(*) FROM pg_policy WHERE polrelid = 'public.order_recipient_phones'::regclass) <> 1 THEN
    RAISE EXCEPTION '1393 postcheck: order_recipient_phones carries an unexpected policy set';
  END IF;
  -- A count is not a check: one USING (true) policy passes the count and opens the
  -- table this gate exists to confine, so the qual itself is asserted (788's block 6).
  IF NOT EXISTS (
       SELECT 1 FROM pg_policy
        WHERE polrelid = 'public.order_recipient_phones'::regclass
          AND polcmd = 'r'
          AND position('_order_recipient_phone_visible' in pg_get_expr(polqual, polrelid)) > 0) THEN
    RAISE EXCEPTION '1393 postcheck: the one policy on order_recipient_phones is not the visibility predicate (found: %)',
      COALESCE((SELECT pg_get_expr(polqual, polrelid) FROM pg_policy
                 WHERE polrelid = 'public.order_recipient_phones'::regclass), 'nothing');
  END IF;
  IF has_table_privilege('anon', 'public.order_recipient_phones', 'SELECT') THEN
    RAISE EXCEPTION '1393 postcheck: anon can read order_recipient_phones';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.order_recipient_phones', 'SELECT') THEN
    RAISE EXCEPTION '1393 postcheck: authenticated lost SELECT on order_recipient_phones - this file changes no grant';
  END IF;
  IF has_table_privilege('authenticated', 'public.order_recipient_phones', 'INSERT')
     OR has_table_privilege('authenticated', 'public.order_recipient_phones', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.order_recipient_phones', 'DELETE') THEN
    RAISE EXCEPTION '1393 postcheck: a client can write order_recipient_phones';
  END IF;
  RAISE NOTICE '1393: the recipient gate is certified on today''s bodies and the sign-up number no longer reaches rides.recipient_phone through dispatch; the stored order number still does';
END
$post1393$;

NOTIFY pgrst, 'reload schema';
