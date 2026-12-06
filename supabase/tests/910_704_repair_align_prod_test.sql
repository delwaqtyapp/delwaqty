-- Test for migration 910: 704 repair — prod aligned with repo 704.
-- Run after migration 910. Fixtures and rows roll back.
-- Verifies the repair end state (repo 704 parity): the 15
-- product_selling_units columns (no label_en), the 3 products columns
-- (no selling_unit_default / allows_kg / allows_piece), the per-kind
-- CHECK + ladders + unit_kind CHECK, all 8 indexes, the 19-column
-- products_public view, the RLS policy + get_my_product_units RPC,
-- backfill validity (no row violates the repo rules), the 471 pin,
-- and functional inserts + uniqueness + view aggregation.
-- NOTE: this test runs in CI, where 704 is already correct (repo), so
-- the repair is a no-op there. The backfill of wrong-state rows is only
-- exercised on prod; a successful migration application IS the proof the
-- backfill worked (the per-kind CHECK would fail the migration if any
-- row were left un-backfilled). The DB holder verifies the backfill
-- counts from the migration RAISE NOTICE output at apply time.
BEGIN;
SELECT plan(9);

-- SETUP: fixtures shared via temp table _910_fx.
SELECT lives_ok($s1$
  DO $do$
BEGIN
    CREATE TEMP TABLE _910_fx (k text PRIMARY KEY, v uuid);
    INSERT INTO _910_fx(k, v) VALUES
      ('cu', gen_random_uuid()),
      ('stranger', gen_random_uuid()),
      ('m', gen_random_uuid()),
      ('m_susp', gen_random_uuid()),
      ('p1', gen_random_uuid()),
      ('p2', gen_random_uuid()),
      ('p_susp', gen_random_uuid());
    INSERT INTO auth.users(id, email)
      SELECT v, v::text || '@example.invalid' FROM _910_fx WHERE k IN ('cu', 'stranger');
    INSERT INTO public.users(id, email, role)
      SELECT v, v::text || '@example.invalid', 'customer' FROM _910_fx WHERE k IN ('cu', 'stranger')
      ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
      VALUES ((SELECT v FROM _910_fx WHERE k = 'm'),
              (SELECT v FROM _910_fx WHERE k = 'cu'),
              'T910-SHOP', 'restaurant', 'active',30.0444,31.2357);
    INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
      VALUES ((SELECT v FROM _910_fx WHERE k = 'm_susp'),
              (SELECT v FROM _910_fx WHERE k = 'cu'),
              'T910-SUSPENDED', 'restaurant', 'suspended',30.0444,31.2357);
    INSERT INTO public.products(id, merchant_id, category, name, price, is_available)
      VALUES ((SELECT v FROM _910_fx WHERE k = 'p1'),
              (SELECT v FROM _910_fx WHERE k = 'm'),
              'vegetables', 'T910-TOMATO', 200, true);
    INSERT INTO public.products(id, merchant_id, category, name, price, is_available)
      VALUES ((SELECT v FROM _910_fx WHERE k = 'p2'),
              (SELECT v FROM _910_fx WHERE k = 'm'),
              'dairy', 'T910-EGGS', 160, true);
    INSERT INTO public.products(id, merchant_id, category, name, price, is_available)
      VALUES ((SELECT v FROM _910_fx WHERE k = 'p_susp'),
              (SELECT v FROM _910_fx WHERE k = 'm_susp'),
              'vegetables', 'T910-HIDDEN', 100, true);
  END $do$;
  $s1$, 'SETUP: fixtures (merchant, products) shared via _910_fx');

-- §1: columns — repo shape, wrong columns gone.
SELECT lives_ok($s2$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      -- product_selling_units has exactly the 15 repo columns.
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'product_selling_units';
      IF v_cnt <> 15 THEN
        RAISE EXCEPTION 'product_selling_units: expected 15 columns after 910, got %', v_cnt;
      END IF;
      -- No label_en (prod-only wrong column).
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'product_selling_units'
         AND column_name = 'label_en';
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'product_selling_units still has label_en after 910';
      END IF;
      -- The 9 repaired columns exist.
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'product_selling_units'
         AND column_name IN ('grams','amount_egp','item_count','liters','fixed_price_egp','approx_weight_grams','is_active','sort_order','updated_at');
      IF v_cnt <> 9 THEN
        RAISE EXCEPTION 'product_selling_units missing repaired columns, found % of 9', v_cnt;
      END IF;
      -- products has the 3 repo columns and NOT the 3 wrong columns.
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products'
         AND column_name IN ('base_unit_kind','min_money_amount','stock_grams');
      IF v_cnt <> 3 THEN
        RAISE EXCEPTION 'products missing repaired columns, found % of 3', v_cnt;
      END IF;
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products'
         AND column_name IN ('selling_unit_default','selling_unit_allows_kg','selling_unit_allows_piece');
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'products still has wrong selling_unit_* columns after 910';
      END IF;
    END;
  END $do$;
  $s2$, '910 §1: columns are repo shape, wrong columns gone');

-- §2: constraints — per-kind CHECK, ladders, unit_kind CHECK exist.
SELECT lives_ok($s3$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      SELECT count(*) INTO v_cnt FROM pg_constraint
       WHERE conrelid = 'public.product_selling_units'::regclass
         AND conname IN ('product_selling_units_kind_value_chk',
                         'product_selling_units_unit_kind_chk',
                         'product_selling_units_weight_ladder_chk',
                         'product_selling_units_money_ladder_chk');
      IF v_cnt <> 4 THEN
        RAISE EXCEPTION 'product_selling_units missing repair constraints, found % of 4', v_cnt;
      END IF;
    END;
  END $do$;
  $s3$, '910 §2: per-kind CHECK, ladders, unit_kind CHECK exist');

-- §3: indexes — all 8 repo indexes exist.
SELECT lives_ok($s4$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      SELECT count(*) INTO v_cnt FROM pg_indexes
       WHERE schemaname = 'public' AND tablename = 'product_selling_units'
         AND indexname IN ('idx_product_selling_units_product',
                           'uq_product_selling_units_weight',
                           'uq_product_selling_units_money',
                           'uq_product_selling_units_pack',
                           'uq_product_selling_units_liter',
                           'uq_product_selling_units_carton',
                           'uq_product_selling_units_bundle_piece',
                           'uq_product_selling_units_default');
      IF v_cnt <> 8 THEN
        RAISE EXCEPTION 'product_selling_units missing indexes, found % of 8', v_cnt;
      END IF;
    END;
  END $do$;
  $s4$, '910 §3: all 8 repo indexes exist');

-- §4: view — products_public has 19 columns, security_barrier, no stock.
SELECT lives_ok($s5$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
      v_ok boolean;
    BEGIN
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products_public';
      IF v_cnt <> 19 THEN
        RAISE EXCEPTION 'products_public: expected 19 columns after 910, got %', v_cnt;
      END IF;
      SELECT (reloptions::text LIKE '%security_barrier=true%') INTO v_ok
        FROM pg_class WHERE oid = 'public.products_public'::regclass;
      IF NOT coalesce(v_ok, false) THEN
        RAISE EXCEPTION 'products_public lost security_barrier in 910';
      END IF;
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products_public'
         AND column_name IN ('stock_quantity', 'stock_grams');
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'products_public exposes stock columns';
      END IF;
      SELECT count(*) INTO v_cnt FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products_public'
         AND column_name IN ('base_unit_kind', 'min_money_amount', 'selling_units');
      IF v_cnt <> 3 THEN
        RAISE EXCEPTION 'products_public missing 910 columns, found % of 3', v_cnt;
      END IF;
    END;
  END $do$;
  $s5$, '910 §4: products_public has 19 columns, security_barrier, no stock');

-- §5: RLS policy + RPC exist, ACL is authenticated-only.
SELECT lives_ok($s6$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      SELECT count(*) INTO v_cnt FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'product_selling_units'
         AND policyname = 'product_selling_units_owner_manage';
      IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'RLS policy product_selling_units_owner_manage missing after 910';
      END IF;
      SELECT count(*) INTO v_cnt FROM information_schema.routines
       WHERE routine_schema = 'public' AND routine_name = 'get_my_product_units';
      IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'get_my_product_units RPC missing after 910';
      END IF;
      IF NOT has_function_privilege(
           'authenticated', 'public.get_my_product_units(uuid)', 'EXECUTE') THEN
        RAISE EXCEPTION 'ACL: authenticated lost EXECUTE on get_my_product_units';
      END IF;
      IF has_function_privilege(
           'anon', 'public.get_my_product_units(uuid)', 'EXECUTE') THEN
        RAISE EXCEPTION 'ACL: get_my_product_units is executable by anon';
      END IF;
    END;
  END $do$;
  $s6$, '910 §5: RLS policy and RPC exist, ACL authenticated-only');

-- §6: backfill validity — no row violates the repo rules.
SELECT lives_ok($s7$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      -- No unrecognized unit_kind.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind NOT IN ('weight','money','bundle','piece','pack','carton','liter');
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % rows with unrecognized unit_kind', v_cnt;
      END IF;
      -- No weight row without a ladder gram.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind = 'weight'
         AND (grams IS NULL OR grams NOT IN (50,100,125,250,500,750,1000,1250,1500,2000,3000,5000));
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % weight rows without a ladder gram', v_cnt;
      END IF;
      -- No money row without a ladder amount.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind = 'money'
         AND (amount_egp IS NULL OR amount_egp NOT IN (5,10,15,20,25,50,100));
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % money rows without a ladder amount', v_cnt;
      END IF;
      -- No pack/carton row without an item count; no carton with count <> 30.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind = 'pack' AND item_count IS NULL;
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % pack rows without item_count', v_cnt;
      END IF;
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind = 'carton' AND (item_count IS NULL OR item_count <> 30);
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % carton rows without item_count 30', v_cnt;
      END IF;
      -- No liter row without a volume.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind = 'liter' AND liters IS NULL;
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % liter rows without liters', v_cnt;
      END IF;
      -- No bundle/piece row carrying a value column.
      SELECT count(*) INTO v_cnt FROM public.product_selling_units
       WHERE unit_kind IN ('bundle','piece')
         AND (grams IS NOT NULL OR amount_egp IS NOT NULL OR item_count IS NOT NULL OR liters IS NOT NULL);
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'backfill left % bundle/piece rows carrying a value', v_cnt;
      END IF;
    END;
  END $do$;
  $s7$, '910 §6: backfill validity, no row violates repo rules');

-- §7: 471 pin — no drift after the repair.
SELECT lives_ok($s8$
  DO $do$
BEGIN
    DECLARE
      v_cnt int;
    BEGIN
      SELECT count(*) INTO v_cnt FROM public.cashier_policy_pin_drift();
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION '471 pin drifted after 910, % rows', v_cnt;
      END IF;
    END;
  END $do$;
  $s8$, '910 §7: 471 pin has no drift after repair');

-- §8: functional — valid rows insert, uniqueness enforced, view aggregates.
SELECT lives_ok($s9$
  DO $do$
BEGIN
    DECLARE
      p1 uuid; p2 uuid; p_susp uuid;
      v_cnt int; v_txt text;
    BEGIN
      SELECT v INTO p1 FROM _910_fx WHERE k = 'p1';
      SELECT v INTO p2 FROM _910_fx WHERE k = 'p2';
      SELECT v INTO p_susp FROM _910_fx WHERE k = 'p_susp';
      -- Defaults: piece base, no stock_grams.
      SELECT base_unit_kind, stock_grams INTO v_txt, v_cnt
        FROM public.products WHERE id = p1;
      IF v_txt <> 'piece' THEN
        RAISE EXCEPTION 'default base_unit_kind is not piece, got %', v_txt;
      END IF;
      IF v_cnt IS NOT NULL THEN
        RAISE EXCEPTION 'stock_grams should default to NULL (unlimited)';
      END IF;
      -- Valid rows insert.
      INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams, is_default, sort_order)
        VALUES (gen_random_uuid(), p1, 'weight', 500, true, 1);
      INSERT INTO public.product_selling_units(id, product_id, unit_kind, amount_egp, sort_order)
        VALUES (gen_random_uuid(), p1, 'money', 10, 2);
      INSERT INTO public.product_selling_units(id, product_id, unit_kind, item_count, fixed_price_egp, sort_order)
        VALUES (gen_random_uuid(), p2, 'carton', 30, 160, 1);
      -- Uniqueness: duplicate 500 g rejected.
      BEGIN
        INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams)
          VALUES (gen_random_uuid(), p1, 'weight', 500);
        RAISE EXCEPTION 'duplicate 500 g row was accepted';
      EXCEPTION WHEN unique_violation THEN NULL;
      END;
      -- Ladder: 300 g rejected.
      BEGIN
        INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams)
          VALUES (gen_random_uuid(), p1, 'weight', 300);
        RAISE EXCEPTION '300 g row was accepted';
      EXCEPTION WHEN check_violation THEN NULL;
      END;
      -- View shows the units for the active shop, none for suspended.
      SELECT count(*) INTO v_cnt FROM public.products_public
       WHERE id = p1 AND jsonb_array_length(selling_units) = 2;
      IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'active product does not show its 2 units in the view';
      END IF;
      SELECT count(*) INTO v_cnt FROM public.products_public
       WHERE id = p_susp;
      IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'suspended shop product leaked into products_public';
      END IF;
    END;
  END $do$;
  $s9$, '910 §8: functional inserts, uniqueness, view aggregation');

SELECT * FROM finish();
ROLLBACK;
