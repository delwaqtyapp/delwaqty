-- Migration 704: flexible selling units — table + product columns + view + RPC.
--
-- Source: ~/workspace/delwaqty-selling-units/MARKET_STUDY.md.
-- Golden rule: every product has ONE base unit (usually price per kilo);
-- all other units convert from it. `products.price` is the price of ONE
-- base unit (per kilo for weight, per liter for liter, per carton for
-- carton, per piece/bundle/pack otherwise).
--
-- Numbering: first free on master is 676, but the overnight exhaustive
-- patch set claims 676-703 (unmerged); 704/705 avoid a collision with it.
-- If that set is abandoned, a renumber to 676/677 is a search-replace.
--
-- What this migration does (all additive; nothing redefined):
--   1. New table `product_selling_units` — one row per unit a product
--      sells by (weight rung, money amount, bundle, piece, pack, carton,
--      liter). A row is the ONLY thing the client sends to the server
--      (`{"unit": {"unit_id": <row id>}}`); the server prices from it.
--   2. `products.base_unit_kind` / `min_money_amount` / `stock_grams` —
--      the base unit, the per-product money minimum, and stock in grams
--      for weight/money lines.
--   3. `products_public` is recreated with three new columns
--      (`base_unit_kind`, `min_money_amount`, `selling_units` jsonb) so
--      the customer app can render the picker. Same WHERE (active
--      merchants only) and the same column exclusions as 449 — no stock,
--      no sku/barcode, no cost data.
--   4. `get_my_product_units(p_product_id)` RPC — the merchant's own
--      read of the units for one of their products.
--   5. RLS: only the merchant owner (or their staff, via
--      `is_merchant_owner`) can write a product's units. Customers read
--      units only through `products_public` (active rows only).
--   6. The old `products_public` body is kept byte-for-byte inside this
--      file (section C, marked) so the rollback is a plain restore.
--   7. Re-pin products in cashier_policy_pins (§F): the §B columns add
--      column-privilege entries to the 471 snapshot; the pin is retaken
--      after the columns land (no products grant/policy change in 704).
--
-- Write path (CODE review round 2, B1/B2): the §D policy first used a
-- subquery on products.merchant_id evaluated as the caller — 556
-- grants authenticated SELECT (id) only on products, so every owner
-- got 42501. The policy now uses public._product_merchant_id() (449
-- definer helper), the exact fix 449:504-512 and 556 applied to the
-- modifier and lead-time policies. And 704 grants SELECT/INSERT/
-- UPDATE/DELETE explicitly: 667's default ACL gives authenticated
-- only rxtm on a new table, so without the grant the owner-write
-- design has no write path. The 641 RPC-only shape was NOT used:
-- 704's design is direct owner writes gated by the RLS policy (the
-- pgTAP test exercises INSERT/UPDATE/DELETE as authenticated), and
-- there is no set_* RPC to route writes through.
--
-- Open-question defaults encoded here (flagged, owner sign-off still open
-- on #5):
--   (1) fish by the piece: NOT included (kilo only).
--   (2) الوقية: covered by the weight ladder as 1250 g ("كيلو وربع");
--       no separate "وقية" label.
--   (3) half egg carton (15): NOT included (carton 30, pack 6/10, single).
--   (4) whole chicken: v1 sells it as a fixed-price piece with a declared
--       approx weight; final-weight settlement is NOT built.
--   (5) bundle weight: merchant sets price + optional indicative weight;
--       the app never computes bundle weight.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh). Idempotent: the
-- table/columns/indexes use IF NOT EXISTS; the view + RPC use
-- CREATE OR REPLACE.

-- ─── A. product_selling_units table ───
CREATE TABLE IF NOT EXISTS public.product_selling_units (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  unit_kind text NOT NULL CHECK (unit_kind IN
    ('weight', 'money', 'bundle', 'piece', 'pack', 'carton', 'liter')),
  grams int CHECK (grams > 0),
  amount_egp numeric(10,2) CHECK (amount_egp > 0),
  item_count int CHECK (item_count > 0),
  liters numeric(10,3) CHECK (liters > 0),
  fixed_price_egp numeric(10,2) CHECK (fixed_price_egp > 0),
  approx_weight_grams int CHECK (approx_weight_grams > 0),
  label_ar text CHECK (label_ar IS NULL OR btrim(label_ar) <> ''),
  is_default boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  -- One row per (product, kind, value): a merchant cannot enable the same
  -- 500 g rung twice. The value column differs per kind, so the uniqueness
  -- is enforced per-kind by partial unique indexes below (a single unique
  -- index across all value columns would allow duplicates where the other
  -- columns are NULL).
  CHECK (
    (unit_kind = 'weight' AND grams IS NOT NULL
      AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'money' AND amount_egp IS NOT NULL
      AND grams IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'bundle'
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'piece'
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'pack' AND item_count IS NOT NULL
      AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'carton' AND item_count IS NOT NULL AND item_count = 30
      AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'liter' AND liters IS NOT NULL
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL)
  )
);

-- Ladder enforcement (market study): weight rows must be one of the
-- 12 rungs; money rows one of the 7 amounts. A merchant cannot invent a
-- 300 g rung or a 7 EGP amount — the ladder is the market.
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_weight_ladder_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_weight_ladder_chk
  CHECK (unit_kind <> 'weight' OR grams IN
    (50, 100, 125, 250, 500, 750, 1000, 1250, 1500, 2000, 3000, 5000));

ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_money_ladder_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_money_ladder_chk
  CHECK (unit_kind <> 'money' OR amount_egp IN
    (5, 10, 15, 20, 25, 50, 100));

CREATE INDEX IF NOT EXISTS idx_product_selling_units_product
  ON public.product_selling_units (product_id, sort_order, id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_weight
  ON public.product_selling_units (product_id, grams) WHERE unit_kind = 'weight';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_money
  ON public.product_selling_units (product_id, amount_egp) WHERE unit_kind = 'money';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_pack
  ON public.product_selling_units (product_id, item_count) WHERE unit_kind = 'pack';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_liter
  ON public.product_selling_units (product_id, liters) WHERE unit_kind = 'liter';
-- A carton is always 30 items, so one carton row per product (the
-- product_id-only key is the carton analogue of the per-kind indexes).
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_carton
  ON public.product_selling_units (product_id) WHERE unit_kind = 'carton';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_bundle_piece
  ON public.product_selling_units (product_id, unit_kind)
  WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL;
-- A merchant may have several named bundles ("ربطة كزبرة", "ربطة بقدونس")
-- but only one unnamed bundle row and one unnamed piece row per product.

-- One default per product: the picker opens on it.
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_default
  ON public.product_selling_units (product_id) WHERE is_default AND is_active;

COMMENT ON TABLE public.product_selling_units IS
  '704: one row per unit a product sells by. The client sends only the row id; the server prices from it.';
COMMENT ON COLUMN public.product_selling_units.grams IS
  '704: weight rows only — grams in this unit (ladder rung).';
COMMENT ON COLUMN public.product_selling_units.amount_egp IS
  '704: money rows only — the EGP amount; grams derive from price per kilo, rounded to 10 g.';
COMMENT ON COLUMN public.product_selling_units.fixed_price_egp IS
  '704: bundle/piece/pack/carton rows — merchant price for one unit. NULL means the product base price.';
COMMENT ON COLUMN public.product_selling_units.approx_weight_grams IS
  '704: bundle/piece rows — indicative weight for display only; never used in pricing.';

-- ─── B. products columns ───
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS base_unit_kind text NOT NULL DEFAULT 'piece'
  CHECK (base_unit_kind IN ('weight', 'piece', 'liter', 'carton', 'bundle'));
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS min_money_amount numeric(10,2)
  CHECK (min_money_amount IS NULL OR min_money_amount > 0);
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS stock_grams int
  CHECK (stock_grams IS NULL OR stock_grams >= 0);

COMMENT ON COLUMN public.products.base_unit_kind IS
  '704: the ONE base unit of this product; products.price is the price of one base unit (per kilo for weight, per liter for liter).';
COMMENT ON COLUMN public.products.min_money_amount IS
  '704: minimum money-amount purchase for this product (EGP); NULL = study default 10 EGP. Enforced server-side in 705.';
COMMENT ON COLUMN public.products.stock_grams IS
  '704: stock in grams for weight/money lines; NULL = unlimited (same rule as stock_quantity).';

-- ─── C. products_public view (recreate with the three new columns) ───
-- The body below is the 449 body (449_customer_surface_hardening.sql:296,
-- byte-for-byte) with three columns added at the end of the select list:
-- base_unit_kind, min_money_amount, selling_units. Same WHERE (active
-- merchants only, status = 'active' via the IN subquery), same
-- security_barrier, same grants. No stock_quantity, no sku/barcode
-- (449's exclusion rule, enforced by the redteam gate).
-- The 449 pgTAP test asserts 16 columns; batch 1 updates that assertion
-- to 19 (see batch1/449_test_update.diff — 673 precedent in the same file).
CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at,
       p.base_unit_kind,
       p.min_money_amount,
       coalesce(
         (SELECT jsonb_agg(
            jsonb_build_object(
              'id', u.id,
              'unit_kind', u.unit_kind,
              'grams', u.grams,
              'amount_egp', u.amount_egp,
              'item_count', u.item_count,
              'liters', u.liters,
              'fixed_price_egp', u.fixed_price_egp,
              'approx_weight_grams', u.approx_weight_grams,
              'label_ar', u.label_ar,
              'is_default', u.is_default,
              'sort_order', u.sort_order)
            ORDER BY u.sort_order, u.id)
          FROM public.product_selling_units u
          WHERE u.product_id = p.id AND u.is_active),
         '[]'::jsonb) AS selling_units
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active');

COMMENT ON VIEW public.products_public IS
  '704: + base_unit_kind, min_money_amount, selling_units (active rows only). Same active-merchants-only rule as 449.';

-- Grants unchanged (449: SELECT to anon + authenticated).
GRANT SELECT ON public.products_public TO anon, authenticated;

-- ─── D. RLS on product_selling_units ───
ALTER TABLE public.product_selling_units ENABLE ROW LEVEL SECURITY;

-- The merchant lookup runs through public._product_merchant_id()
-- (449, SECURITY DEFINER): a policy expression is evaluated as the
-- caller, and 556 grants authenticated SELECT (id) only on products,
-- so a subquery on products.merchant_id raises 42501 for every caller
-- (449:504-512 and 556 fixed the same anti-pattern for modifiers and
-- product_lead_times).
DROP POLICY IF EXISTS product_selling_units_owner_manage
  ON public.product_selling_units;
CREATE POLICY product_selling_units_owner_manage
  ON public.product_selling_units
  FOR ALL
  TO authenticated
  USING (public.is_merchant_owner(public._product_merchant_id(product_id)))
  WITH CHECK (public.is_merchant_owner(public._product_merchant_id(product_id)));

-- Write grants (B2): 667's default ACL on a new table gives
-- authenticated only rxtm (no INSERT/UPDATE/DELETE), so the owner
-- write path needs explicit grants; the §D policy gates them. This
-- is the direct-write shape, NOT the 641 RPC-only shape (see
-- header): product_selling_units has no set_* RPC, and the test
-- exercises direct INSERT/UPDATE/DELETE as authenticated.
REVOKE ALL ON public.product_selling_units FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_selling_units TO authenticated;

-- Customers never touch this table directly; they read units through
-- products_public. No SELECT policy for other roles: the default-deny
-- (no policy = no rows) applies, same as the products table's own RLS.

-- ─── E. get_my_product_units RPC (merchant's own read) ───
CREATE OR REPLACE FUNCTION public.get_my_product_units(p_product_id uuid)
 RETURNS SETOF public.product_selling_units
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.products WHERE id = p_product_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF NOT public.is_merchant_owner(v_merchant_id) THEN
    RAISE EXCEPTION 'NOT_YOUR_PRODUCT';
  END IF;
  RETURN QUERY
    SELECT * FROM public.product_selling_units
     WHERE product_id = p_product_id
     ORDER BY sort_order, id;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_product_units(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_product_units(uuid) TO authenticated;

-- ─── F. 471 pin: re-pin products after the §B column additions ───
-- The three new columns (base_unit_kind, min_money_amount, stock_grams)
-- add column-privilege entries to the pinned snapshot (471 hashes the
-- per-column privileges of anon/authenticated), so the 471 snapshot
-- drifts. 704 grants nothing on public.products and changes no products
-- policy or RLS flag, so the new columns carry the table's inherited
-- privileges only: anon has no SELECT on products at all and
-- authenticated has SELECT on id only (556: REVOKE SELECT, then GRANT
-- SELECT (id)) — nothing on the new columns for either role. A pin
-- update is a deliberate, reviewed act (556/563/604 pattern); without
-- it cashier_policy_pin_drift() reports products forever and the 471
-- pgTAP test fails at '471 r'.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- Postcheck: no 471 pin drifts after this migration.
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '704: a 471 policy pin drifted (re-pin missing or incomplete)';
END $$;
