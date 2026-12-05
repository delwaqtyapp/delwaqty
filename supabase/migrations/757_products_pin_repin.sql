-- Migration 757: re-pin the products 471 policy pin (unblocks 692/693).
--
-- BACKGROUND (verified live 2026-12-05 EET):
--   * The DB browser task applied 691 (ledger 549 rows) then 692 FAILED:
--     "ERROR: P0001: 692: a pinned table still drifts after the re-pin".
--     692's $post$ check calls public.cashier_policy_pin_drift(), which
--     returns 'products'. 692 touches only pos_sales + pos_create_sale,
--     so the products drift is PRE-EXISTING and unrelated to 692.
--     693 was not attempted (same postcheck).
--   * Root cause: the 704 applied to prod is NOT the repo 704 (divergence
--     confirmed 2026-12-05 09:37 EET). Prod's 704 added three columns to
--     products (selling_unit_default, selling_unit_allows_kg,
--     selling_unit_allows_piece) but did NOT re-pin products. The 471 pin
--     hashes the per-column privileges of anon/authenticated
--     (_cashier_policy_set_md5), so ANY column addition drifts the pin.
--     The repo 704 §F re-pins products after its own column additions
--     for exactly this reason; the wrong 704 evidently lacks that step.
--     The last repo re-pin of products before 704 is 667 (re-pins all 13
--     tables); nothing between 667 and 704 touches products, so the
--     drift was introduced by the wrong 704's column additions.
--   * LIVE PROD VERIFICATION 2026-12-05 11:09–11:16 EET (read-only
--     browser task 45a67579): drift confirmed — stored pin 0ef29c27…
--     vs live md5 cd36277c…, pinned_at 2026-12-03 16:51 (predates the
--     wrong 704, confirming it never re-pinned). RLS on. anon: NO
--     table or column privilege at all. authenticated column SELECT:
--     id ONLY. authenticated HAS column INSERT + UPDATE on ALL
--     columns and table INSERT/UPDATE/DELETE — the INTENDED
--     marketplace surface (merchants manage their own products),
--     enforced by the RLS policies. Products has 25 columns; the
--     three wrong-704 columns are present, no other selling_unit*
--     columns. The FIRST version of this migration's A0 asserted
--     "authenticated has no write privilege" (556's narrow surface)
--     and would have REFUSED on prod; the corrected A0 below verifies
--     the owner-restricted write policies exist instead of refusing
--     the intended writes.
--
-- WHAT THIS MIGRATION DOES:
--   A0. Prove the security invariants on products (RLS on, FORCE RLS
--       off, the exact expected 5-policy set, anon has no privilege
--       on products at all — table or column, incl. TRUNCATE /
--       REFERENCES / TRIGGER — authenticated has SELECT on id only).
--       Authenticated's INSERT/UPDATE/DELETE (table + column) are the
--       INTENDED marketplace surface — merchants manage their own
--       products — and are NOT refused; instead A0 verifies the
--       owner-restricted write policies exist (the exact 5-policy
--       set below). Refused for BOTH roles: TRUNCATE / REFERENCES /
--       TRIGGER table privileges, and REFERENCES column privilege for
--       authenticated — none of those is part of the intended surface.
--       Policy bodies (USING / WITH CHECK) are NOTICEd in full for
--       the DB holder to verify at apply time against
--       VERIFICATIONS.md (byte-exact body assertion is deliberately
--       NOT done: the stored pg_policies text is Postgres's deparsed
--       form, which cannot be reproduced exactly from migration
--       source without a live DB, and a guessed body would risk a
--       false refusal on prod blocking 692/693).
--   A.  Re-pin products (the 752 §H / repo 704 §F pattern).
--   B.  Postcheck: no 471 pin drifts.
--
-- SCOPE NOTE: this re-pins to the CURRENT (wrong-704) surface. It does
-- NOT fix the wrong columns — that is migration 752 (PR #620), which
-- re-pins products again in its §H after fixing the columns. 757 is the
-- bridge that unblocks 692/693 now; 752 keeps the pin correct when it
-- lands. Apply order: 757, then 692, then 693.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

DO $a0$
DECLARE
  v_bad text;
BEGIN
  -- RLS must be enabled on products.
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.products'::regclass) THEN
    RAISE EXCEPTION '757 A0: RLS is OFF on public.products; refusing to re-pin';
  END IF;
  -- FORCE RLS must be OFF on products. The 471 hash includes
  -- relforcerowsecurity, and no repo migration forces RLS on products
  -- (603 forces only the six admin tables; 744 only
  -- admin_appointment_grants), so a forced flag would be a drifted
  -- surface, not the expected one.
  IF (SELECT relforcerowsecurity FROM pg_class WHERE oid = 'public.products'::regclass) THEN
    RAISE EXCEPTION '757 A0: FORCE RLS is ON on public.products; refusing to re-pin';
  END IF;
  -- anon must have NO table privilege on products at all. The 471 hash
  -- covers SELECT/INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER, so
  -- all seven are refused here — a TRUNCATE grant (full-table wipe)
  -- must never be blessed as the new baseline.
  IF has_table_privilege('anon', 'public.products', 'SELECT')
     OR has_table_privilege('anon', 'public.products', 'INSERT')
     OR has_table_privilege('anon', 'public.products', 'UPDATE')
     OR has_table_privilege('anon', 'public.products', 'DELETE')
     OR has_table_privilege('anon', 'public.products', 'TRUNCATE')
     OR has_table_privilege('anon', 'public.products', 'REFERENCES')
     OR has_table_privilege('anon', 'public.products', 'TRIGGER') THEN
    RAISE EXCEPTION '757 A0: anon has a table privilege on public.products; refusing to re-pin';
  END IF;
  -- anon must have NO column privilege on products at all.
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND (has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'SELECT')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'INSERT')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'UPDATE')
       OR has_column_privilege('anon', 'public.products'::regclass, a.attnum, 'REFERENCES'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '757 A0: anon has a column privilege on public.products (%); refusing to re-pin', v_bad;
  END IF;
  -- authenticated: SELECT on id only. (INSERT/UPDATE/DELETE are the
  -- intended marketplace surface — see the note below — and are NOT
  -- refused; only TRUNCATE/REFERENCES/TRIGGER + column REFERENCES are.)
  IF NOT has_column_privilege('authenticated', 'public.products', 'id', 'SELECT') THEN
    RAISE EXCEPTION '757 A0: authenticated lost SELECT(id) on public.products; refusing to re-pin';
  END IF;
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND a.attname <> 'id'
     AND has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '757 A0: authenticated can SELECT extra products columns (%); refusing to re-pin', v_bad;
  END IF;
  -- Authenticated's column INSERT/UPDATE and table INSERT/UPDATE/DELETE
  -- are the INTENDED marketplace surface (merchants manage their own
  -- products, owner-restricted by the policies asserted below) and are
  -- deliberately NOT refused here. The old "no write privilege"
  -- refusal (from 556's narrow surface) would REFUSE on prod, where
  -- authenticated holds INSERT/UPDATE on all products columns plus
  -- table INSERT/UPDATE/DELETE by design (live prod verification
  -- 2026-12-05 11:09–11:16 EET).
  -- authenticated must have NO column REFERENCES privilege either (the
  -- 471 hash covers column REFERENCES for authenticated; merchants do
  -- not need it to manage their own products).
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'REFERENCES');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '757 A0: authenticated has a column REFERENCES privilege on public.products (%); refusing to re-pin', v_bad;
  END IF;
  -- Refused for authenticated: TRUNCATE / REFERENCES / TRIGGER table
  -- privileges — NOT part of the intended surface; a TRUNCATE grant
  -- (full-table wipe) must never be blessed as the new baseline.
  IF has_table_privilege('authenticated', 'public.products', 'TRUNCATE')
     OR has_table_privilege('authenticated', 'public.products', 'REFERENCES')
     OR has_table_privilege('authenticated', 'public.products', 'TRIGGER') THEN
    RAISE EXCEPTION '757 A0: authenticated has a table TRUNCATE/REFERENCES/TRIGGER privilege on public.products; refusing to re-pin';
  END IF;
  -- The products policy set must be exactly the expected five policies
  -- (name + command). This is the policy-EXISTENCE check that makes
  -- the intended write surface safe: the owner-restricted write
  -- policies ("Merchant owners can manage products" ALL, and the
  -- three authenticated merchant write policies) must all be present,
  -- or the re-pin is refused. Repo trace: 002 creates the two base
  -- policies, 232 re-creates the SELECT policy, 359 creates the three
  -- merchant write policies, 367 re-points the SELECT USING, 449
  -- re-points both base policies; 556/588/641/667/704 change no
  -- products policy. A missing/extra/renamed policy or a changed
  -- command refuses the re-pin; bodies are NOTICEd below for the DB
  -- holder to verify. The live prod enumeration (2026-12-05
  -- 11:09–11:16 EET) matches exactly these five policies.
  IF (SELECT COALESCE(string_agg(policyname || ':' || cmd, ',' ORDER BY policyname, cmd), '<none>')
        FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products')
     <> 'Merchant owners can manage products:ALL,Products are viewable by everyone:SELECT,products_delete_merchant:DELETE,products_insert_merchant:INSERT,products_update_merchant:UPDATE' THEN
    RAISE EXCEPTION '757 A0: products policy set differs from the expected 5 policies; refusing to re-pin';
  END IF;
  -- Log the current products policy set WITH FULL BODIES (USING +
  -- WITH CHECK) plus the drift list for the apply record. The DB
  -- holder verifies each body against the expected bodies in
  -- VERIFICATIONS.md before the re-pin below runs.
  RAISE NOTICE '757 A0: products policies (name:cmd:permissive:roles:USING:WITH CHECK): %',
    (SELECT COALESCE(string_agg(policyname || ':' || cmd || ':permissive=' || permissive::text || ':roles=' || roles::text || ':USING=' || COALESCE(qual, '<null>') || ':WITH CHECK=' || COALESCE(with_check, '<null>'), E'\n  ' ORDER BY policyname, cmd), '<none>')
       FROM pg_policies WHERE schemaname = 'public' AND tablename = 'products');
  RAISE NOTICE '757 A0: products pin drift before re-pin: %',
    (SELECT COALESCE(string_agg(x, ', '), '<none>') FROM public.cashier_policy_pin_drift() AS x);
END
$a0$;

-- ─── A. 471 pin: re-pin products ───
-- (repo 704 §F / 752 §H pattern.) The pin is a snapshot of the access
-- surface; retaking it after the wrong-704 column additions restores the
-- invariant that cashier_policy_pin_drift() is empty.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- ─── B. Postcheck: no 471 pin drifts after this migration ───
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '757: a 471 policy pin drifted (re-pin missing or incomplete)';
END $$;
