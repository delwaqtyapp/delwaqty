-- Test for migration 757: products policy pin re-pin (unblocks 692/693).
-- Run after migration 757. No fixtures needed (the test inspects the
-- products pin + access surface only); nothing is written except a
-- re-pin inside the rolled-back transaction (§4). Verifies: no 471 pin
-- drifts, the products pin row equals the live md5, the security
-- invariants the A0 guards (RLS on, FORCE RLS off, the exact 5-policy
-- set, anon nothing incl. TRUNCATE/REFERENCES/TRIGGER, authenticated
-- SELECT(id) only; authenticated INSERT/UPDATE/DELETE are the intended
-- marketplace surface and are NOT refused — the owner-restricted write
-- policies must exist instead; refused: TRUNCATE/REFERENCES/TRIGGER
-- table privileges for both roles, REFERENCES column privilege for
-- authenticated), and that re-pinning is idempotent. §3 mirrors A0
-- exactly (same checks, same order); any A0 change must be mirrored
-- in §3, and vice versa.
-- NOTE: this test runs in CI, where 704 is the repo 704 (correct) and
-- 757 is a no-op re-pin. The wrong-704 drift it fixes exists only on
-- prod; a successful migration application IS the proof the re-pin
-- landed (the A0 would refuse a weakened surface and the postcheck
-- would fail on any remaining drift). The DB holder verifies the A0
-- NOTICE lines (products policies + drift list) at apply time.
BEGIN;
SELECT plan(5);

-- SETUP: pin machinery exists.
SELECT lives_ok($s1$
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
  END;
  $s1$, 'SETUP: pin machinery (functions + pins table) exists');

-- §1: no 471 pin drifts after 757.
SELECT lives_ok($s2$
  BEGIN
    DECLARE
      v_drift text;
    BEGIN
      SELECT string_agg(x, ', ') INTO v_drift FROM public.cashier_policy_pin_drift() AS x;
      IF v_drift IS NOT NULL THEN
        RAISE EXCEPTION '§1: pinned tables still drift after 757: %', v_drift;
      END IF;
    END;
  END;
  $s2$, '§1: no 471 pin drifts after 757');

-- §2: the products pin row exists and equals the live md5.
SELECT lives_ok($s3$
  BEGIN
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
    END;
  END;
  $s3$, '§2: products pin row equals the live md5');

-- §3: the products surface invariants (the 757 A0 guards).
-- Mirrors A0 EXACTLY: same checks, same order, same messages (with the
-- §3: prefix). Any A0 change must be mirrored here, and vice versa.
SELECT lives_ok($s4$
  BEGIN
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
      SELECT string_agg(a.attname, ',') INTO v_bad
        FROM pg_attribute a
       WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
         AND has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'REFERENCES');
      IF v_bad IS NOT NULL THEN
        RAISE EXCEPTION '§3: authenticated has a column REFERENCES privilege on public.products (%)', v_bad;
      END IF;
      -- Authenticated's column INSERT/UPDATE and table
      -- INSERT/UPDATE/DELETE are the INTENDED marketplace surface
      -- (merchants manage their own products, owner-restricted by
      -- the policies asserted below) and are deliberately NOT
      -- refused here — the old "no write privilege" refusal would
      -- REFUSE on prod, where authenticated holds them by design
      -- (live prod verification 2026-12-05 11:09–11:16 EET).
      -- Refused for authenticated: TRUNCATE / REFERENCES / TRIGGER
      -- table privileges — NOT part of the intended surface.
      IF has_table_privilege('authenticated', 'public.products', 'TRUNCATE')
         OR has_table_privilege('authenticated', 'public.products', 'REFERENCES')
         OR has_table_privilege('authenticated', 'public.products', 'TRIGGER') THEN
        RAISE EXCEPTION '§3: authenticated has a table TRUNCATE/REFERENCES/TRIGGER privilege on public.products';
      END IF;
      IF (SELECT COALESCE(string_agg(policyname || ':' || cmd, ',' ORDER BY policyname, cmd), '<none>')
            FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products')
         <> 'Merchant owners can manage products:ALL,Products are viewable by everyone:SELECT,products_delete_merchant:DELETE,products_insert_merchant:INSERT,products_update_merchant:UPDATE' THEN
        RAISE EXCEPTION '§3: products policy set differs from the expected 5 policies';
      END IF;
      RAISE NOTICE '§3: products policies (name:cmd:permissive:roles:USING:WITH CHECK): %',
        (SELECT COALESCE(string_agg(policyname || ':' || cmd || ':permissive=' || permissive::text || ':roles=' || roles::text || ':USING=' || COALESCE(qual, '<null>') || ':WITH CHECK=' || COALESCE(with_check, '<null>'), E'\n  ' ORDER BY policyname, cmd), '<none>')
           FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products');
    END;
  END;
  $s4$, '§3: products surface invariants (RLS, force-RLS off, anon none, authenticated id-only, policy set)');

-- §4: re-pinning products again changes nothing (idempotent).
SELECT lives_ok($s5$
  BEGIN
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
    END;
  END;
  $s5$, '§4: re-pinning products again changes nothing (idempotent)');

SELECT * FROM finish();
ROLLBACK;
