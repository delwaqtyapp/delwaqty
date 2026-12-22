-- Test for migration 757: products policy pin re-pin (unblocks 692/693).
-- Run after migration 757. No fixtures needed (the test inspects the
-- products pin + access surface only); nothing is written except a
-- re-pin inside the rolled-back transaction (§4). Verifies: no 471 pin
-- drifts, the products pin row equals the live md5, the security
-- invariants the A0 guards (RLS on, FORCE RLS off, the exact 7-policy
-- set (the 5 marketplace policies plus 1355's two restrictive
-- medicine policies) + each policy body carrying its
-- owner-restriction predicate
-- (DT-28 substring body assertion), anon nothing incl.
-- TRUNCATE/REFERENCES/TRIGGER, authenticated SELECT(id) only;
-- authenticated INSERT/UPDATE/DELETE are the intended
-- marketplace surface and are NOT refused — the owner-restricted write
-- policies must exist instead; refused: TRUNCATE table privilege for
-- both roles; authenticated REFERENCES (column + table) and TRIGGER
-- (table) are INTENDED per DT-28, not refused), and that re-pinning
-- is idempotent. §3 mirrors A0 exactly (same checks, same order);
-- any A0 change must be mirrored in §3, and vice versa.
-- NOTE: this test runs in CI, where 704 is the repo 704 (correct) and
-- 757 is a no-op re-pin. The wrong-704 drift it fixes exists only on
-- prod; a successful migration application IS the proof the re-pin
-- landed (the A0 would refuse a weakened surface and the postcheck
-- would fail on any remaining drift). The DB holder verifies the A0
-- NOTICE lines (products policies + drift list) at apply time.
-- NOTE (fix 2026-12-05 ~12:05 EET, CodeRabbit): every lives_ok block
-- is a DO block (DO $do$ DECLARE ... BEGIN ... END $do$;) — the 749
-- pattern. The original file passed bare BEGIN ... END; strings,
-- which are INVALID payloads: lives_ok EXECUTEs the string, and BEGIN
-- starts a transaction (IF/DECLARE after it are syntax errors 42601).
-- Only the block WRAPPING changed; every check is byte-identical to
-- the original §3 (which mirrors A0 exactly). A0 itself is UNCHANGED.
BEGIN;
SELECT plan(5);

-- SETUP: pin machinery exists.
SELECT lives_ok($s1$
DO $do$
BEGIN
  IF to_regprocedure('public._cashier_policy_set_md5(text)') IS NULL THEN
    RAISE EXCEPTION 'SETUP: _cashier_policy_set_md5(text) is missing';
  END IF;
  IF to_regprocedure('public.cashier_policy_pin_drift()') IS NULL THEN
    RAISE EXCEPTION 'SETUP: cashier_policy_pin_drift() is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.tables
                  WHERE table_schema = 'public' AND table_name = 'cashier_policy_pins') THEN
    RAISE EXCEPTION 'SETUP: cashier_policy_pins table is missing';
  END IF;
END $do$;
$s1$, 'SETUP: pin machinery (functions + pins table) exists');

-- §1: no 471 pin drifts after 757.
SELECT lives_ok($s2$
DO $do$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(x, ', ') INTO v_drift FROM public.cashier_policy_pin_drift() AS x;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '§1: pinned tables still drift after 757: %', v_drift;
  END IF;
END $do$;
$s2$, '§1: no 471 pin drifts after 757');

-- §2: the products pin row exists and equals the live md5.
SELECT lives_ok($s3$
DO $do$
DECLARE
  v_pin text;
  v_live text;
BEGIN
  SELECT pin INTO v_pin FROM public.cashier_policy_pins WHERE table_name = 'products';
  IF v_pin IS NULL THEN
    RAISE EXCEPTION '§2: no products pin row in cashier_policy_pins';
  END IF;
  v_live := public._cashier_policy_set_md5('products');
  IF v_pin <> v_live THEN
    RAISE EXCEPTION '§2: products pin (%) does not equal the live md5 (%)', v_pin, v_live;
  END IF;
END $do$;
$s3$, '§2: products pin row equals the live md5');

-- §3: the products surface invariants (the 757 A0 guards).
-- Mirrors A0 EXACTLY: same checks, same order, same messages (with the
-- §3: prefix). Any A0 change must be mirrored here, and vice versa.
SELECT lives_ok($s4$
DO $do$
DECLARE
  v_bad text;
BEGIN
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.products'::regclass) THEN
    RAISE EXCEPTION '§3: RLS is OFF on public.products';
  END IF;
  IF (SELECT relforcerowsecurity FROM pg_class WHERE oid = 'public.products'::regclass) THEN
    RAISE EXCEPTION '§3: FORCE RLS is ON on public.products';
  END IF;
  IF has_table_privilege('anon', 'public.products', 'SELECT')
     OR has_table_privilege('anon', 'public.products', 'INSERT')
     OR has_table_privilege('anon', 'public.products', 'UPDATE')
     OR has_table_privilege('anon', 'public.products', 'DELETE')
     OR has_table_privilege('anon', 'public.products', 'TRUNCATE')
     OR has_table_privilege('anon', 'public.products', 'REFERENCES')
     OR has_table_privilege('anon', 'public.products', 'TRIGGER') THEN
    RAISE EXCEPTION '§3: anon has a table privilege on public.products';
  END IF;
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND (has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'SELECT')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'INSERT')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'UPDATE')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'REFERENCES'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '§3: anon has a column privilege on public.products (%)', v_bad;
  END IF;
  IF NOT has_column_privilege('authenticated', 'public.products', 'id', 'SELECT') THEN
    RAISE EXCEPTION '§3: authenticated lost SELECT(id) on public.products';
  END IF;
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND a.attname <> 'id'
     AND has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '§3: authenticated can SELECT extra products columns (%)', v_bad;
  END IF;
  -- Authenticated's column REFERENCES privilege is INTENDED, not
  -- refused (DT-28, 2026-12-05): a baseline grant from the 000
  -- dump, deliberately left by 449, present on 113 tables
  -- schema-wide, blessed by the 667 re-pin, inert via PostgREST,
  -- and hashed by the pin. No check here.
  -- Authenticated's column INSERT/UPDATE and table
  -- INSERT/UPDATE/DELETE are the INTENDED marketplace surface
  -- (merchants manage their own products, owner-restricted by
  -- the policies asserted below) and are deliberately NOT
  -- refused here — the old "no write privilege" refusal would
  -- REFUSE on prod, where authenticated holds them by design
  -- (live prod verification 2026-12-05 11:09–11:16 EET).
  -- Refused for authenticated: TRUNCATE table privilege only.
  -- REFERENCES / TRIGGER table privileges are INTENDED, not
  -- refused (DT-28; present on 112 tables schema-wide).
  IF has_table_privilege('authenticated', 'public.products', 'TRUNCATE') THEN
    RAISE EXCEPTION '§3: authenticated has a table TRUNCATE privilege on public.products';
  END IF;
  -- 1355 added the two restrictive medicine policies to this set: a
  -- medicine row is readable by no customer and by no anon caller,
  -- whatever the permissive SELECT policy says. The set is named in
  -- full here so a policy arriving or leaving still fails by name.
  IF (SELECT COALESCE(string_agg(policyname || ':' || cmd, ',' ORDER BY policyname, cmd), '<none>')
        FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products')
     <> 'Merchant owners can manage products:ALL,Products are viewable by everyone:SELECT,products_delete_merchant:DELETE,products_insert_merchant:INSERT,products_no_medicine_to_anon:SELECT,products_no_medicine_to_customers:SELECT,products_update_merchant:UPDATE' THEN
    RAISE EXCEPTION '§3: products policy set differs from the expected 7 policies';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND policyname = 'products_no_medicine_to_customers' AND permissive = 'RESTRICTIVE'
                  AND qual LIKE '%_pharmacy_merchant_owner%' AND qual LIKE '%is_medicine%') THEN
    RAISE EXCEPTION '§3: products medicine policy body weakened (missing _pharmacy_merchant_owner/is_medicine)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND policyname = 'products_no_medicine_to_anon' AND permissive = 'RESTRICTIVE'
                  AND qual LIKE '%is_medicine%') THEN
    RAISE EXCEPTION '§3: products anon medicine policy body weakened (missing is_medicine)';
  END IF;
  -- Policy BODY assertion (DT-28; closes CodeRabbit NOTE 2 /
  -- CWE-863). Mirrors the A0 body assertion exactly: each
  -- policy's USING / WITH CHECK must contain its expected
  -- owner-restriction predicate (substring, not byte-exact).
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND cmd = 'ALL' AND qual LIKE '%_owns_merchant_row%'
                  AND (with_check IS NULL OR with_check LIKE '%_owns_merchant_row%')) THEN
    RAISE EXCEPTION '§3: products ALL policy body weakened (missing _owns_merchant_row)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND cmd = 'SELECT' AND qual LIKE '%_merchant_is_active%' AND qual LIKE '%is_merchant_owner%') THEN
    RAISE EXCEPTION '§3: products SELECT policy body weakened (missing _merchant_is_active/is_merchant_owner)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND cmd = 'DELETE' AND qual LIKE '%_is_merchant_owner_only%') THEN
    RAISE EXCEPTION '§3: products DELETE policy body weakened (missing _is_merchant_owner_only)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND cmd = 'INSERT' AND with_check LIKE '%_is_merchant_owner_only%') THEN
    RAISE EXCEPTION '§3: products INSERT policy body weakened (missing _is_merchant_owner_only)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products'
                  AND cmd = 'UPDATE' AND qual LIKE '%_is_merchant_owner_only%' AND with_check LIKE '%_is_merchant_owner_only%') THEN
    RAISE EXCEPTION '§3: products UPDATE policy body weakened (missing _is_merchant_owner_only)';
  END IF;
  RAISE NOTICE '§3: products policies (name:cmd:permissive:roles:USING:WITH CHECK): %',
    (SELECT COALESCE(string_agg(policyname || ':' || cmd || ':permissive=' || permissive::text || ':roles=' || roles::text || ':USING=' || COALESCE(qual, '<null>') || ':WITH CHECK=' || COALESCE(with_check, '<null>'), E'\n  ' ORDER BY policyname, cmd), '<none>')
       FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products');
END $do$;
$s4$, '§3: products surface invariants (RLS, force-RLS off, anon none, authenticated id-only, policy set)');

-- §4: re-pinning products again changes nothing (idempotent).
SELECT lives_ok($s5$
DO $do$
DECLARE
  v_before text;
  v_after text;
BEGIN
  v_before := (SELECT pin FROM public.cashier_policy_pins WHERE table_name = 'products');
  INSERT INTO public.cashier_policy_pins(table_name, pin)
  VALUES ('products', public._cashier_policy_set_md5('products'))
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
  v_after := (SELECT pin FROM public.cashier_policy_pins WHERE table_name = 'products');
  IF v_before <> v_after THEN
    RAISE EXCEPTION '§4: re-pinning changed the products pin (% -> %)', v_before, v_after;
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '§4: a pinned table drifts after the second re-pin';
  END IF;
END $do$;
$s5$, '§4: re-pinning products again changes nothing (idempotent)');

SELECT * FROM finish();
ROLLBACK;
