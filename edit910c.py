import io, sys

MIG = 'supabase/migrations/910_704_repair_align_prod.sql'
RB  = 'supabase/rollback/910_704_repair_align_prod_rollback.sql'
T   = 'supabase/tests/910_704_repair_align_prod_rehearsal_test.sql'

def sub(path, old, new, count=1):
    s = io.open(path, encoding='utf-8').read()
    n = s.count(old)
    if n != count:
        sys.exit('FAIL %s: expected %d, found %d\n---\n%s' % (path, count, n, old[:300]))
    s = s.replace(old, new)
    io.open(path, 'w', encoding='utf-8').write(s)
    print('ok', path, '->', old.splitlines()[0][:60])

# ------------------------------------------------------------------ migration
sub(MIG, """  -- The objects 910 creates beside the columns. The apply creates the eight
  -- indexes with IF NOT EXISTS and replaces the four constraints, the policy,
  -- the RPC and the views, so on a database that already carried them 910
  -- created none of them. Recording which were there is the same rule the
  -- columns already follow: the rollback drops only what 910 created.
  had_psu_indexes text[] NOT NULL DEFAULT '{}',
  had_psu_constraints text[] NOT NULL DEFAULT '{}',
  had_policy boolean NOT NULL DEFAULT false,
  had_rpc boolean NOT NULL DEFAULT false,
  had_products_public boolean NOT NULL DEFAULT false,
  had_product_images_public boolean NOT NULL DEFAULT false
);
-- A marker written by an earlier version of this file keeps the defaults,
-- which say "910 created all of it" - the behaviour those rows were written
-- under, and the safe direction: drop what the record cannot vouch for.
ALTER TABLE public.migration_910_marker
  ADD COLUMN IF NOT EXISTS had_psu_indexes text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS had_psu_constraints text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS had_policy boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS had_rpc boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS had_products_public boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS had_product_images_public boolean NOT NULL DEFAULT false;""",
"""  -- The objects 910 creates beside the columns. The apply creates the eight
  -- indexes with IF NOT EXISTS and replaces the four constraints, the policy,
  -- the RPC and the views, so on a database that already carried them 910
  -- created none of them. Recording which were there is the same rule the
  -- columns already follow: the rollback drops only what 910 created.
  --
  -- These six are deliberately NULLABLE with NO default, and the difference
  -- between absent and false is the whole point:
  --   NULL       the record is absent - a marker written before this file
  --              recorded these objects. Unknown, so the rollback does not
  --              drop: a leftover object is a cleanup, a dropped one is an
  --              outage.
  --   '{}'/false recorded: none of them was there, so 910 created them all
  --              and the rollback removes them.
  --   array/true recorded: these were there, and the rollback leaves them.
  -- A default of '{}'/false would make every pre-existing marker claim 910
  -- created all sixteen, which is the defect this record exists to close.
  had_psu_indexes text[],
  had_psu_constraints text[],
  had_policy boolean,
  had_rpc boolean,
  had_products_public boolean,
  had_product_images_public boolean
);
-- A marker written before this file has no object record, and these ALTERs
-- leave it NULL rather than filling it in: NULL means unknown, and unknown
-- means the rollback keeps its hands off.
ALTER TABLE public.migration_910_marker
  ADD COLUMN IF NOT EXISTS had_psu_indexes text[],
  ADD COLUMN IF NOT EXISTS had_psu_constraints text[],
  ADD COLUMN IF NOT EXISTS had_policy boolean,
  ADD COLUMN IF NOT EXISTS had_rpc boolean,
  ADD COLUMN IF NOT EXISTS had_products_public boolean,
  ADD COLUMN IF NOT EXISTS had_product_images_public boolean;""")

# ------------------------------------------------------------------ rollback
sub(RB, """DO $rpc$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_rpc INTO v_had FROM public.migration_910_marker WHERE id;
  IF NOT coalesce(v_had, false) THEN
    EXECUTE 'DROP FUNCTION IF EXISTS public.get_my_product_units(uuid)';
  END IF;
END $rpc$;""",
"""DO $rpc$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_rpc INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the RPC is left standing';
  ELSIF NOT v_had THEN
    EXECUTE 'DROP FUNCTION IF EXISTS public.get_my_product_units(uuid)';
  END IF;
END $rpc$;""")

sub(RB, """DO $pol$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_policy INTO v_had FROM public.migration_910_marker WHERE id;
  IF NOT coalesce(v_had, false) THEN
    EXECUTE 'DROP POLICY IF EXISTS product_selling_units_owner_manage
               ON public.product_selling_units';
  END IF;
END $pol$;""",
"""DO $pol$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_policy INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the policy is left standing';
  ELSIF NOT v_had THEN
    EXECUTE 'DROP POLICY IF EXISTS product_selling_units_owner_manage
               ON public.product_selling_units';
  END IF;
END $pol$;""")

sub(RB, """  FOREACH i IN ARRAY ARRAY['uq_product_selling_units_default',
                           'uq_product_selling_units_bundle_piece',
                           'uq_product_selling_units_carton',
                           'uq_product_selling_units_liter',
                           'uq_product_selling_units_pack',
                           'uq_product_selling_units_money',
                           'uq_product_selling_units_weight',
                           'idx_product_selling_units_product'] LOOP
    IF NOT (i = ANY (coalesce(v_had, '{}'::text[]))) THEN
      EXECUTE format('DROP INDEX IF EXISTS public.%I', i);
    END IF;
  END LOOP;""",
"""  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the indexes are left standing';
    RETURN;
  END IF;
  FOREACH i IN ARRAY ARRAY['uq_product_selling_units_default',
                           'uq_product_selling_units_bundle_piece',
                           'uq_product_selling_units_carton',
                           'uq_product_selling_units_liter',
                           'uq_product_selling_units_pack',
                           'uq_product_selling_units_money',
                           'uq_product_selling_units_weight',
                           'idx_product_selling_units_product'] LOOP
    IF NOT (i = ANY (v_had)) THEN
      EXECUTE format('DROP INDEX IF EXISTS public.%I', i);
    END IF;
  END LOOP;""")

sub(RB, """  FOREACH k IN ARRAY ARRAY['product_selling_units_money_ladder_chk',
                           'product_selling_units_weight_ladder_chk',
                           'product_selling_units_unit_kind_chk',
                           'product_selling_units_kind_value_chk'] LOOP
    IF NOT (k = ANY (coalesce(v_had, '{}'::text[]))) THEN
      EXECUTE format('ALTER TABLE public.product_selling_units
                        DROP CONSTRAINT IF EXISTS %I', k);
    END IF;
  END LOOP;""",
"""  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the constraints are left standing';
    RETURN;
  END IF;
  FOREACH k IN ARRAY ARRAY['product_selling_units_money_ladder_chk',
                           'product_selling_units_weight_ladder_chk',
                           'product_selling_units_unit_kind_chk',
                           'product_selling_units_kind_value_chk'] LOOP
    IF NOT (k = ANY (v_had)) THEN
      EXECUTE format('ALTER TABLE public.product_selling_units
                        DROP CONSTRAINT IF EXISTS %I', k);
    END IF;
  END LOOP;""")

sub(RB, """  SELECT had_products_public INTO v_had FROM public.migration_910_marker WHERE id;
  IF NOT coalesce(v_had, false) THEN
    RAISE NOTICE '910 rollback: products_public did not exist before 910, so it is not recreated';
    RETURN;
  END IF;""",
"""  SELECT had_products_public INTO v_had FROM public.migration_910_marker WHERE id;
  -- Recorded absent: 910 created it, so the drop above already removed it and
  -- recreating it here would leave an object the rollback exists to remove.
  -- Recorded present, or unknown because the marker predates the record: put
  -- the known-good 449 view back, because leaving the database without a view
  -- is the loss this rollback is trying to avoid.
  IF v_had IS FALSE THEN
    RAISE NOTICE '910 rollback: products_public did not exist before 910, so it is not recreated';
    RETURN;
  END IF;""")

sub(RB, """  SELECT had_product_images_public INTO v_had FROM public.migration_910_marker WHERE id;
  IF coalesce(v_had, false)
     AND to_regclass('public.product_images_public') IS NULL
     AND to_regclass('public.product_images') IS NOT NULL THEN""",
"""  SELECT had_product_images_public INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NOT FALSE
     AND to_regclass('public.product_images_public') IS NULL
     AND to_regclass('public.product_images') IS NOT NULL THEN""")

sub(RB, """--   * The same rule covers the objects beside the columns, and it is the rule
--     for every restore in this repo. The marker records which of the eight
--     indexes, the four constraints, the policy, the RPC and the two views were
--     already there when 910 ran, and this rollback removes only the ones 910
--     created. On a database at canonical 704 every one of them was 704's, so
--     the rollback leaves all of them standing; on a database where 910 created
--     them it removes them and does not recreate a view the database never had.""",
"""--   * The same rule covers the objects beside the columns, and it is the rule
--     for every restore in this repo. The marker records which of the eight
--     indexes, the four constraints, the policy, the RPC and the two views were
--     already there when 910 ran, and this rollback removes only the ones 910
--     created. On a database at canonical 704 every one of them was 704's, so
--     the rollback leaves all of them standing; on a database where 910 created
--     them it removes them and does not recreate a view the database never had.
--
--     Absent is not false. A marker written before this record existed has NULL
--     in those six fields, which means unknown, and unknown means this rollback
--     does not drop. It says so with a NOTICE rather than deciding quietly. The
--     asymmetry is deliberate: a leftover index is a cleanup, a dropped index
--     on production is an outage.""")

# ------------------------------------------------------------------ rehearsal
sub(T, """SELECT is(to_regclass('public.product_images_public') IS NULL, true,
  'and does not recreate a view the database never had');

ROLLBACK TO SAVEPOINT r910c;""",
"""SELECT is(to_regclass('public.product_images_public') IS NULL, true,
  'and does not recreate a view the database never had');

ROLLBACK TO SAVEPOINT r910c;

-- 13. A marker written before the object record existed: the six fields are
--     absent, which is not the same as false. Unknown means the rollback keeps
--     its hands off every one of them - leaving something behind is a cleanup,
--     removing something that was already there is an outage.
UPDATE public.migration_910_marker
   SET had_psu_indexes = NULL, had_psu_constraints = NULL,
       had_policy = NULL, had_rpc = NULL,
       had_products_public = NULL, had_product_images_public = NULL
 WHERE id;
SAVEPOINT r910d;
\\i supabase/rollback/910_704_repair_align_prod_rollback.sql

SELECT is(
  (SELECT count(*)::int FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN ('uq_product_selling_units_default',
                        'uq_product_selling_units_bundle_piece',
                        'uq_product_selling_units_carton',
                        'uq_product_selling_units_liter',
                        'uq_product_selling_units_pack',
                        'uq_product_selling_units_money',
                        'uq_product_selling_units_weight',
                        'idx_product_selling_units_product')), 8,
  'an absent object record leaves the eight indexes standing, because absent is unknown');

SELECT is(
  (SELECT count(*)::int FROM pg_constraint
    WHERE conrelid = 'public.product_selling_units'::regclass
      AND conname IN ('product_selling_units_money_ladder_chk',
                      'product_selling_units_weight_ladder_chk',
                      'product_selling_units_unit_kind_chk',
                      'product_selling_units_kind_value_chk')), 4,
  'and the four constraints');

SELECT is(
  (SELECT count(*)::int FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'product_selling_units'
      AND policyname = 'product_selling_units_owner_manage'), 1,
  'and the policy');

SELECT is(
  (SELECT count(*)::int FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_my_product_units'), 1,
  'and the RPC');

SELECT is(to_regclass('public.products_public') IS NOT NULL, true,
  'and restores products_public, because a database without a view is the loss');

SELECT is(to_regclass('public.product_images_public') IS NOT NULL, true,
  'and product_images_public with it');

ROLLBACK TO SAVEPOINT r910d;""")

sub(T, "SELECT plan(62);", "SELECT plan(68);")

print('done')
