-- Suite for migration 449 (customer surface hardening, phase 2a).
-- Applied by supabase/harness/449_harness.sh AFTER 439..449 + 449_seed.sql
-- on a throwaway clone of h435_template. Synthetic fixtures only.
-- DISPOSABLE-DB-ONLY.
--
-- Covers the NEW surface only (the equal-behavior battery covers the
-- re-pointed policies):
--   1. views: shape, owner, security_barrier, active-only, no sensitive
--      columns, anon+authenticated SELECT, nothing but SELECT.
--   2. get_my_merchant_profile: owner gets full row (incl. email/
--      owner_user_id), stranger gets NULL, anon is refused.
--   3. get_my_products: owner and active staff read full rows (barcode/
--      stock included), stranger refused, anon refused.
--   4. admin RPCs: non-admin gets empty, anon refused, seeded admin
--      positive (contact row incl. email/phone, products list), 100-id cap.
--   5. owner-update guard: owner changes name OK; status / delivery_fee /
--      owner_user_id / email / type rejected.
--   6. DML trims + sweep: no authenticated INSERT/DELETE/TRUNCATE on
--      merchants, no anon grants on merchant_profiles, owner upsert on
--      merchant_profiles still works, sweep counts zero.
--   7. campaigns trigger new body md5 + creator flip still works.
--   8. base-table SELECT untouched in 449 (revokes are 450): anon
--      wildcard reads of merchants/products still work.
--   9. the merchant-owner row gate, absolutely: the owner sees his merchant's
--      order, a signed-in stranger sees none, a guest is refused rather than
--      shown an empty set. This REPLACES what 426's battery asserted - that
--      file forced a 426-era pre-state that the chain no longer has, so it was
--      retired, and the absolute went with it unless it lives here.

BEGIN;

-- ─── 1. views ─────────────────────────────────────────────────────────
DO $$
BEGIN
  -- 673: merchants_public gained fulfillment_type on top of the live 22
  -- columns (the 22nd is busy_until): 22 -> 23.
  ASSERT (SELECT count(*) FROM information_schema.columns
          WHERE table_schema='public' AND table_name='merchants_public') = 23;
    -- 704: products_public gained base_unit_kind, min_money_amount and
    -- selling_units (flexible selling units): 16 -> 19.
  ASSERT (SELECT count(*) FROM information_schema.columns
          WHERE table_schema='public' AND table_name='products_public') = 19;
  ASSERT (SELECT c.reloptions::text FROM pg_class c
          WHERE c.oid='public.merchants_public'::regclass) LIKE '%security_barrier=true%';
  ASSERT (SELECT c.reloptions::text FROM pg_class c
          WHERE c.oid='public.products_public'::regclass) LIKE '%security_barrier=true%';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.role_table_grants
          WHERE table_schema='public' AND table_name IN ('merchants_public','products_public')
            AND grantee IN ('anon','authenticated') AND privilege_type <> 'SELECT'),
    'view grants beyond SELECT';
END $$;

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true) \g /dev/null
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.merchants_public
          WHERE id = (select shop from zz449)) = 1, 'active merchant missing from view';
  ASSERT (SELECT count(*) FROM public.merchants_public
          WHERE id = (select shop_suspended from zz449)) = 0, 'suspended merchant in view';
  ASSERT (SELECT count(*) FROM public.products_public
          WHERE merchant_id = (select shop_suspended from zz449)) = 0, 'suspended shop products in view';
  ASSERT (SELECT count(*) FROM public.products_public
          WHERE id = (select product1 from zz449)) = 1, 'active product missing from view';
END $$;
RESET ROLE;

-- ─── 2. get_my_merchant_profile ───────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
DECLARE v jsonb;
BEGIN
  v := public.get_my_merchant_profile();
  ASSERT v IS NOT NULL, 'owner profile null';
  ASSERT v->>'id' = (select shop from zz449)::text, 'wrong merchant row';
  ASSERT (v ? 'email') AND (v ? 'owner_user_id'), 'owner row incomplete';
END $$;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select customer from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  ASSERT public.get_my_merchant_profile() IS NULL, 'stranger got a merchant profile';
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true) \g /dev/null
DO $$
BEGIN
  PERFORM public.get_my_merchant_profile();
  RAISE EXCEPTION 'zz449 sentinel: anon got merchant profile';
EXCEPTION WHEN OTHERS THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'not authenticated' OR SQLSTATE = '42501',
    'wrong error: ' || SQLERRM || '/' || SQLSTATE;
END $$;
RESET ROLE;

-- ─── 3. get_my_products ───────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
DECLARE v record;
BEGIN
  SELECT * INTO v FROM public.get_my_products((select shop from zz449)) LIMIT 1;
  ASSERT v.id = (select product1 from zz449), 'owner product missing';
  ASSERT v.barcode = '6224490001' AND v.stock_quantity = 7 AND v.sku = 'ZZ449SKU',
    'owner row missing ops columns';
END $$;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select cashier from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.get_my_products((select shop from zz449))) = 1,
    'active staff cannot read shop products';
END $$;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select customer from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  PERFORM public.get_my_products((select shop from zz449));
  RAISE EXCEPTION 'zz449 sentinel: stranger read products';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'not authorized', 'wrong error: ' || SQLERRM;
END $$;
RESET ROLE;

-- ─── 4. admin RPCs ────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select customer from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.admin_get_merchant_contacts(ARRAY[(select shop from zz449)])) = 0,
    'non-admin got merchant contacts';
  ASSERT (SELECT count(*) FROM public.admin_get_merchant_products((select shop from zz449))) = 0,
    'non-admin got merchant products';
END $$;
-- positive: the seeded platform-owner admin passes the gate, sees the
-- contact row incl. email/phone, and the products list
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select admin_user from zz449))::text, true) \g /dev/null
DO $$
DECLARE v record;
BEGIN
  SELECT * INTO v FROM public.admin_get_merchant_contacts(ARRAY[(select shop from zz449)]);
  ASSERT v.id = (select shop from zz449), 'admin contact row missing';
  ASSERT v.email IS NOT NULL AND v.phone IS NOT NULL, 'admin contact row incomplete';
  ASSERT (SELECT count(*) FROM public.admin_get_merchant_products((select shop from zz449))) = 1,
    'admin product read failed';
END $$;
-- cap: 101 ids rejected
DO $$
BEGIN
  PERFORM public.admin_get_merchant_contacts(ARRAY(SELECT gen_random_uuid() FROM generate_series(1, 101)));
  RAISE EXCEPTION 'zz449 sentinel: cap not enforced';
EXCEPTION WHEN OTHERS THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'merchant id list too long', 'wrong error: ' || SQLERRM;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true) \g /dev/null
DO $$
BEGIN
  PERFORM public.admin_get_merchant_contacts(ARRAY[(select shop from zz449)]);
  RAISE EXCEPTION 'zz449 sentinel: anon used admin RPC';
EXCEPTION WHEN OTHERS THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'not authenticated' OR SQLSTATE = '42501', 'wrong error: ' || SQLERRM || '/' || SQLSTATE;
END $$;
RESET ROLE;

-- ─── 5. owner-update guard ────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  UPDATE public.merchants SET name = 'zz449-cafe-renamed' WHERE id = (select shop from zz449);
  UPDATE public.merchants SET is_open = false, phone = '01000000449' WHERE id = (select shop from zz449);
END $$;
DO $$
BEGIN
  UPDATE public.merchants SET status = 'active' WHERE id = (select shop_suspended from zz449);
  RAISE EXCEPTION 'zz449 sentinel: owner set status';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'status is managed by the admin RPCs', 'wrong error: ' || SQLERRM;
END $$;
DO $$
BEGIN
  UPDATE public.merchants SET delivery_fee = 0 WHERE id = (select shop from zz449);
  RAISE EXCEPTION 'zz449 sentinel: owner set fee';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'delivery_fee is managed by the admin RPCs', 'wrong error: ' || SQLERRM;
END $$;
DO $$
BEGIN
  UPDATE public.merchants SET owner_user_id = (select customer from zz449) WHERE id = (select shop from zz449);
  RAISE EXCEPTION 'zz449 sentinel: owner transferred ownership';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'owner_user_id is immutable', 'wrong error: ' || SQLERRM;
END $$;
DO $$
BEGIN
  UPDATE public.merchants SET email = 'zz449-new@example.test' WHERE id = (select shop from zz449);
  RAISE EXCEPTION 'zz449 sentinel: owner set email';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'email is managed by the admin RPCs', 'wrong error: ' || SQLERRM;
END $$;
DO $$
BEGIN
  UPDATE public.merchants SET type = 'restaurant' WHERE id = (select shop from zz449);
  RAISE EXCEPTION 'zz449 sentinel: owner set type';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  ASSERT SQLERRM = 'type is managed by the admin RPCs', 'wrong error: ' || SQLERRM;
END $$;
RESET ROLE;

-- ─── 6. trims + sweep + merchant_profiles ─────────────────────────────
DO $$
DECLARE
  v_bad      text;
  v_expected text[];
  v_residue  text[];
BEGIN
  ASSERT NOT has_table_privilege('authenticated', 'public.merchants', 'INSERT');
  ASSERT NOT has_table_privilege('authenticated', 'public.merchants', 'DELETE');
  ASSERT NOT has_table_privilege('authenticated', 'public.merchants', 'TRUNCATE');
  ASSERT has_table_privilege('authenticated', 'public.merchants', 'UPDATE');
  -- 449 itself did not touch base-table SELECT - that was 450's job, and 450's
  -- package is what 556 ported. So the claim here is the final one: no
  -- table-level SELECT on merchants, and the id column 556 re-granted is the
  -- whole of what authenticated keeps. Both halves are asserted, because either
  -- one moving is a change somebody should read.
  -- 449's own harness chain applies 439..448 and stops before 556 and 587/588,
  -- so the post-556 surface these two assertions describe does not exist there.
  -- The marker is the same one 442 uses; the assertions are limited to the chain
  -- that has 556 in it rather than weakened.
  IF to_regclass('public._556_revoked_grants') IS NOT NULL THEN
    ASSERT NOT has_table_privilege('authenticated', 'public.merchants', 'SELECT'),
      'table-level SELECT on merchants came back; 556 revoked it';
    ASSERT has_column_privilege('authenticated', 'public.merchants', 'id', 'SELECT'),
      'authenticated lost the id column 556 re-granted on merchants';
  END IF;
  ASSERT NOT has_table_privilege('anon', 'public.merchant_profiles', 'SELECT');
  ASSERT NOT has_table_privilege('anon', 'public.merchant_profiles', 'REFERENCES');
  ASSERT NOT has_table_privilege('authenticated', 'public.merchant_profiles', 'TRUNCATE');
  ASSERT NOT has_table_privilege('authenticated', 'public.merchant_profiles', 'TRIGGER');
  ASSERT NOT has_table_privilege('authenticated', 'public.merchant_profiles', 'REFERENCES');
  -- anon REFERENCES/TRIGGER: five relations are named residue, and the list is
  -- checked in BOTH directions. A sixth name appearing fails, and a name dropping
  -- off fails too, because a shrinking list is also a change someone should read.
  --
  --   geography_columns, geometry_columns, spatial_ref_sys, tap_funky,
  --   pg_all_foreign_keys
  --     All five are extension objects owned by supabase_admin, and no migration
  --     can revoke them. Measured, not assumed (CI run 47575602813, the temporary
  --     diagnostic): current_user is postgres with is_superuser off, and every one
  --     of the five reports owner supabase_admin - including the two pgtap views,
  --     which are extension objects in the same image and were expected to be
  --     reachable. The applier is not the owner, not a member of the owner role
  --     and not a superuser, so REVOKE prints WARNING: no privileges could be
  --     revoked, exits 0 and changes nothing. 864 measured the same wall for the
  --     three PostGIS relations.
  --
  --     What the surviving grant can do is bounded: geography_columns and
  --     spatial_ref_sys refuse the write outright (55000 and 42501), and
  --     geometry_columns accepts it and is still inert because PostGIS defines its
  --     write rules as DO INSTEAD NOTHING (864's row-count diagnostic measures
  --     that on every run). TRIGGER on a view is the part that is not inert: it is
  --     what would let a client role add an INSTEAD OF trigger, which is why this
  --     list should shrink the day someone with supabase_admin can run the
  --     revokes, and why it is written down here rather than filtered out.
  --
  --   service_reviews_public was the sixth name and it was ours: a view from
  --   587/588 owned by the applier, which 892 closed. Every sweep in this repo
  --   audits INSERT, UPDATE, DELETE, TRUNCATE and MAINTAIN and stops; REFERENCES
  --   and TRIGGER are the two nobody ever looked at, which is why it survived.
  SELECT array_agg(n ORDER BY n) INTO v_expected
    FROM unnest(ARRAY['geography_columns','geometry_columns','spatial_ref_sys',
                      'tap_funky','pg_all_foreign_keys']) n
   WHERE to_regclass('public.' || n) IS NOT NULL;

  SELECT array_agg(DISTINCT g.table_name ORDER BY g.table_name) INTO v_residue
    FROM information_schema.role_table_grants g
   WHERE g.table_schema = 'public' AND g.grantee = 'anon'
     AND g.privilege_type IN ('REFERENCES','TRIGGER')
     AND g.table_name = ANY (ARRAY['geography_columns','geometry_columns',
                                   'spatial_ref_sys','tap_funky','pg_all_foreign_keys']);

  ASSERT v_residue IS NOT DISTINCT FROM v_expected,
    'the named anon REFERENCES/TRIGGER residue changed: expected '
    || coalesce(v_expected::text, '{}') || ', found ' || coalesce(v_residue::text, '{}');

  SELECT string_agg(g.table_name || ':' || g.privilege_type, ', ' ORDER BY g.table_name)
    INTO v_bad
    FROM information_schema.role_table_grants g
   WHERE g.table_schema = 'public' AND g.grantee = 'anon'
     AND g.privilege_type IN ('REFERENCES','TRIGGER')
     AND NOT (g.table_name = ANY (ARRAY['geography_columns','geometry_columns',
                                        'spatial_ref_sys','tap_funky','pg_all_foreign_keys']));
  ASSERT v_bad IS NULL,
    'anon holds REFERENCES/TRIGGER in public outside the named residue: ' || v_bad;

  -- authenticated TRUNCATE: the same five relations, the same reason, and the
  -- same rule - named, checked in both directions, with the measurement above.
  -- This sweep is the one that caught them next: with the anon REFERENCES/TRIGGER
  -- residue named and 892 closing the sixth name, the run moved on to TRUNCATE and
  -- found the same five, which is what a residue list is for.
  SELECT array_agg(DISTINCT g.table_name ORDER BY g.table_name) INTO v_residue
    FROM information_schema.role_table_grants g
   WHERE g.table_schema = 'public' AND g.grantee = 'authenticated'
     AND g.privilege_type = 'TRUNCATE'
     AND g.table_name = ANY (ARRAY['geography_columns','geometry_columns',
                                   'spatial_ref_sys','tap_funky','pg_all_foreign_keys']);
  ASSERT v_residue IS NOT DISTINCT FROM v_expected,
    'the named authenticated TRUNCATE residue changed: expected '
    || coalesce(v_expected::text, '{}') || ', found ' || coalesce(v_residue::text, '{}');

  SELECT string_agg(g.table_name || ':' || g.privilege_type, ', ' ORDER BY g.table_name)
    INTO v_bad
    FROM information_schema.role_table_grants g
   WHERE g.table_schema = 'public' AND g.grantee = 'authenticated'
     AND g.privilege_type = 'TRUNCATE'
     AND NOT (g.table_name = ANY (ARRAY['geography_columns','geometry_columns',
                                        'spatial_ref_sys','tap_funky','pg_all_foreign_keys']));
  ASSERT v_bad IS NULL,
    'authenticated holds TRUNCATE in public outside the named residue: ' || v_bad;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  INSERT INTO public.merchant_profiles(merchant_id, user_id)
  VALUES ((select shop from zz449), (select owner from zz449))
  ON CONFLICT (merchant_id) DO UPDATE SET updated_at = now();
END $$;
RESET ROLE;

-- ─── 7. campaigns trigger post-image + creator flip ───────────────────
DO $$
BEGIN
  ASSERT md5(pg_get_functiondef('public.campaigns_guard_status_change()'::regprocedure))
         = 'e8b5b249f50311c28eea712a7de69714', 'campaigns trigger post-image drifted';
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  UPDATE public.campaigns SET status = 'pending_review' WHERE id = (select campaign1 from zz449);
END $$;
RESET ROLE;

-- ─── 8. the guest surface 556 left ─────────────────────────────────────
-- 449 kept base-table reads open on purpose, because the revoke was 450's and
-- 450 had not landed. It has landed now - 556 is its port - so anon reads the
-- two views instead of the two tables. The point of this section is unchanged:
-- a guest can still browse a merchant and its menu.
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true) \g /dev/null
DO $$
BEGIN
  -- 449's harness chain stops at 448, before 556 and the two guest views 587/588
  -- created, so this section describes a surface that chain does not have. The
  -- guard is the view's presence, not a skip: on the full chain the assertions
  -- below run unchanged.
  IF to_regclass('public.merchants_public') IS NULL THEN
    RETURN;
  END IF;
  BEGIN
    PERFORM m.* FROM public.merchants m LIMIT 1;
    RAISE EXCEPTION 'zz449 sentinel: anon read the merchants base table';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM p.* FROM public.products p LIMIT 1;
    RAISE EXCEPTION 'zz449 sentinel: anon read the products base table';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  END;
  PERFORM m.* FROM public.merchants_public m LIMIT 1;
  PERFORM p.* FROM public.products_public p LIMIT 1;
END $$;
RESET ROLE;

-- ─── 9. the merchant-owner row gate, absolutely ────────────────────────
-- 426's battery was the only file asserting this shape, and it could only do it
-- against a forced 426-era pre-state: a policy reading the merchants subquery,
-- which 449 replaced with _owns_merchant_row and 556 then made unreadable by
-- revoking the columns that subquery reads. The pre-state cannot exist on this
-- chain any more, so 426 retires. What it proved still has to be proved, against
-- the policy that is live now: a merchant owner reaches his own rows, a signed-in
-- stranger reaches none, and a guest is refused rather than handed an empty set.
-- Empty and refused look the same to a reader of a response body and not to a
-- reader of the API, which is why the third case asserts the SQLSTATE.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select owner from zz449))::text, true) \g /dev/null
DO $$
DECLARE
  v_buyer uuid := (select customer from zz449);
  v_owner uuid := (select owner from zz449);
  v_n int;
BEGIN
  -- the order was placed by the customer, not by the owner, so the branches that
  -- can show it to the owner are the merchant-ownership ones - _owns_merchant_row
  -- and _is_merchant_owner_only - and not the user_id branch. The first assert is
  -- what makes the second mean "the merchant gate works" rather than "a buyer can
  -- read his own order".
  ASSERT v_buyer <> v_owner, 'zz449 fixture: the order buyer is the merchant owner, so this section proves nothing';
  v_n := (SELECT count(*) FROM public.orders WHERE id = (select order1 from zz449));
  ASSERT v_n = 1, 'merchant owner cannot see his own merchant''s order through _owns_merchant_row (rows visible: ' || v_n || ')';
  ASSERT (SELECT user_id FROM public.orders WHERE id = (select order1 from zz449)) = v_buyer,
    'the order the owner can see is not the seeded one';
END $$;
-- the same row, as a signed-in stranger: no rows, and no error either
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (select customer2 from zz449))::text, true) \g /dev/null
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.orders WHERE id = (select order1 from zz449)) = 0,
    'a signed-in stranger sees an order that is neither his nor his merchant''s';
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = (select shop from zz449)) = 0,
    'a signed-in stranger sees a sale of a merchant he does not own';
END $$;
RESET ROLE;
-- and a guest is refused, not shown nothing: 42501, not an empty result
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true) \g /dev/null
DO $$
BEGIN
  BEGIN
    PERFORM o.* FROM public.orders o LIMIT 1;
    RAISE EXCEPTION 'zz449 sentinel: anon read the orders base table';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz449 sentinel:%' THEN RAISE; END IF;
  END;
END $$;
RESET ROLE;

DO $$ BEGIN RAISE NOTICE '449 suite OK'; END $$;

ROLLBACK;
