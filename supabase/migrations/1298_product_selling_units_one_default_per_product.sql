-- 1298: one default selling unit per product, enforced by the database, under the name production
-- already carries: product_selling_units_one_default_idx.
--
-- WHY THIS FILE EXISTS. Production enforces "at most one is_default row per product" and a database
-- built from this repository does not. The repository's nearest rule is uq_product_selling_units_default,
-- created by 704 as
--   CREATE UNIQUE INDEX ... ON public.product_selling_units (product_id) WHERE (is_default AND is_active)
-- and that predicate leaves a hole: a product may hold one inactive default and one active default at
-- the same time, and the inactive row becomes a second default the moment is_active is set back to
-- true. Production's index has the wider predicate, WHERE is_default, and closes it.
--
-- MEASURED, NOT ASSUMED (production bttnlkmwhorjamzemwda, read-only, 2026-12-10 09:33 and 09:37 EET):
--   pg_get_indexdef: CREATE UNIQUE INDEX product_selling_units_one_default_idx
--     ON public.product_selling_units USING btree (product_id) WHERE is_default
--   indisunique true, indisvalid true, no comment on the index
--   rows 15, is_default rows 15, products holding more than one default 0
--   the table's only policy, product_selling_units_owner_manage (cmd '*'), tests
--     is_merchant_owner(_product_merchant_id(product_id)) per row and depends on no uniqueness
--
-- WHY THE SAME NAME. Production already has this index; it came from the 704 that production ran,
-- which was a substituted file and not the repository's 704 (see 1299's header for the evidence).
-- Creating it under the production name makes this file a no-op there and a converging change on
-- every database built from the tree. A second, differently named index would leave two databases
-- enforcing one rule under two names, which is the state this file exists to end.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO. It does not drop uq_product_selling_units_default. The
-- stricter predicate makes the weaker index redundant, but redundancy is not harm, and removing an
-- index another lane may be reading is not this migration's business.
--
-- THE GUARD. The index build is preceded by a check that refuses, naming the products, when a
-- database already holds more than one default for a product; without it the failure is a bare
-- unique violation from CREATE INDEX and the operator has to reconstruct which rows caused it. The
-- post-check then asserts that what exists afterwards is the object this file meant.
--
-- Nothing here writes data. The index is built by PostgreSQL from rows already present.

DO $guard$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'REFUSED_1298: public.product_selling_units is absent, so there is nothing to constrain';
  END IF;

  SELECT count(*),
         string_agg(product_id::text || ' (' || n::text || ' defaults)', ', ' ORDER BY product_id)
    INTO v_count, v_dupes
    FROM (
      SELECT product_id, count(*) AS n
        FROM public.product_selling_units
       WHERE is_default
       GROUP BY product_id
      HAVING count(*) > 1
    ) d;

  IF v_count > 0 THEN
    RAISE EXCEPTION 'REFUSED_1298: % product(s) already hold more than one is_default row: %. A database cannot be given this rule while its data breaks it, and this migration will not choose which default to keep. Resolve those products by hand, then re-run.', v_count, v_dupes;
  END IF;
END
$guard$;

CREATE UNIQUE INDEX IF NOT EXISTS product_selling_units_one_default_idx
  ON public.product_selling_units (product_id)
  WHERE is_default;

-- What exists afterwards is what this file meant, or this migration fails here rather than leaving a
-- database that believes it has the rule.
DO $post$
DECLARE
  v_ok boolean;
BEGIN
  SELECT EXISTS (
    SELECT 1
      FROM pg_index x
      JOIN pg_class i ON i.oid = x.indexrelid
      JOIN pg_namespace n ON n.oid = i.relnamespace
     WHERE n.nspname = 'public'
       AND i.relname = 'product_selling_units_one_default_idx'
       AND x.indrelid = 'public.product_selling_units'::regclass
       AND x.indisunique
       AND x.indisvalid
       AND pg_get_expr(x.indpred, x.indrelid) = 'is_default'
  ) INTO v_ok;

  IF NOT v_ok THEN
    RAISE EXCEPTION 'REFUSED_1298: product_selling_units_one_default_idx is not, afterwards, a valid unique index on (product_id) WHERE is_default';
  END IF;
END
$post$;
