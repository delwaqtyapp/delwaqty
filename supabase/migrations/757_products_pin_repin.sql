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
--   * The products surface itself is NOT compromised: 704 grants nothing
--     on public.products and changes no products policy or RLS flag
--     (repo 704 §F comment). The drift is the column-privilege entries
--     for the three added columns only. The A0 below proves the security
--     invariants before re-pinning, so this migration blesses no
--     weakened surface.
--
-- WHAT THIS MIGRATION DOES:
--   A0. Prove the security invariants on products (RLS on; anon has no
--       privilege on products at all; authenticated has SELECT on id
--       only and no write privilege). Refuse on any violation.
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
  -- anon must have NO table privilege on products at all.
  IF has_table_privilege('anon', 'public.products', 'SELECT')
     OR has_table_privilege('anon', 'public.products', 'INSERT')
     OR has_table_privilege('anon', 'public.products', 'UPDATE')
     OR has_table_privilege('anon', 'public.products', 'DELETE') THEN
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
  -- authenticated: SELECT on id only, no write privilege.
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
  SELECT string_agg(a.attname, ',') INTO v_bad
    FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND (has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'INSERT')
       OR has_column_privilege('authenticated', 'public.products'::regclass, a.attnum, 'UPDATE'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '757 A0: authenticated has a column write privilege on public.products (%); refusing to re-pin', v_bad;
  END IF;
  IF has_table_privilege('authenticated', 'public.products', 'INSERT')
     OR has_table_privilege('authenticated', 'public.products', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.products', 'DELETE') THEN
    RAISE EXCEPTION '757 A0: authenticated has a table write privilege on public.products; refusing to re-pin';
  END IF;
  -- Log the current products policy set + drift list for the apply record.
  RAISE NOTICE '757 A0: products policies: %',
    (SELECT COALESCE(string_agg(policyname || ':' || cmd, ', ' ORDER BY policyname, cmd), '<none>')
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
