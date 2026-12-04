-- 707: R4-M01 — a negative product or addon price is a hidden discount.
--
-- Live evidence (Round 4, merchant team, 2026-12-04, prod demo data):
-- a product saved with price -5 was accepted (204) and read back as -5.0;
-- a mixed cart (product 50 + product -5) checked out at 60 EGP instead of
-- 65 (order 4cfe5f5b, cancelled at once); an addon priced -5 did the same
-- (order f1767df7). No server validation exists anywhere on the path.
--
-- Where the server accepts prices (all three are direct PostgREST writes,
-- so no RPC gate can cover them — only table CHECKs can):
--   * public.products.price — read by create_order (226) as the unit price.
--   * public.product_modifier_options.price_adjustment — the addon price,
--     added to the unit price by create_order (226/229).
--   * public.product_modifiers.price_adjustment — the legacy flat-modifier
--     table, same shape, still writable by authenticated users.
-- create_order itself needs no change: it ignores client-supplied prices
-- and re-prices from these stored values (226), so once the stored values
-- cannot be negative the invoice cannot go negative through this hole.
-- This is a different check from the money track's fix 700 (overpay /
-- discount guards at order time): no shared files, no shared functions.
--
-- Backfill, not abort (deliberate deviation from the 598 pattern): prod
-- holds one known violating row, the Round 4 test product "R4 NEG PRICE"
-- (price -5, hidden, stock 0, demo data). Aborting would block the fix on
-- a test row; the repair sets every negative price / adjustment to 0 and
-- reports the counts. A price of 0 keeps the test product hidden and
-- harmless; the open Round 4 question (DB-delete it or leave it hidden)
-- is unaffected — this migration neither deletes nor unhides anything.
--
-- Side effect, fail-closed on purpose: cashier_sync_push bulk_price_pct
-- (615) computes price * (1 + pct/100) with no clamp, so a pct below -100
-- used to write negative prices. After this migration that op fails with
-- a check violation instead of writing them. A pct of -100 (clearance to
-- zero) still succeeds; anything lower is nonsense and must not apply.
--
-- Out of scope on purpose: products.compare_at_price (display-only
-- strikethrough price, never read by create_order) and order_items
-- variant_name (a label, not a price; there is no product_variants table
-- and create_order never prices variants). A client-side guard in the
-- merchant product form is a follow-up, not this fix: the server must
-- refuse, whatever the client sends.
--
-- Rollback: supabase/rollback/707_negative_price_rejected_rollback.sql
-- drops the three CHECKs. Re-runnable. No top-level BEGIN/COMMIT.

DO $backfill$
DECLARE
  v_products int;
  v_options int;
  v_modifiers int;
BEGIN
  UPDATE public.products SET price = 0 WHERE price < 0;
  GET DIAGNOSTICS v_products = ROW_COUNT;
  UPDATE public.product_modifier_options SET price_adjustment = 0 WHERE price_adjustment < 0;
  GET DIAGNOSTICS v_options = ROW_COUNT;
  UPDATE public.product_modifiers SET price_adjustment = 0 WHERE price_adjustment < 0;
  GET DIAGNOSTICS v_modifiers = ROW_COUNT;
  RAISE NOTICE '707: repaired % negative product prices, % modifier-option adjustments, % legacy modifier adjustments (set to 0)', v_products, v_options, v_modifiers;
END $backfill$;

ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_price_check;
ALTER TABLE public.products ADD CONSTRAINT products_price_check CHECK (price >= 0);
ALTER TABLE public.product_modifier_options DROP CONSTRAINT IF EXISTS product_modifier_options_price_adjustment_check;
ALTER TABLE public.product_modifier_options ADD CONSTRAINT product_modifier_options_price_adjustment_check CHECK (price_adjustment >= 0);
ALTER TABLE public.product_modifiers DROP CONSTRAINT IF EXISTS product_modifiers_price_adjustment_check;
ALTER TABLE public.product_modifiers ADD CONSTRAINT product_modifiers_price_adjustment_check CHECK (price_adjustment >= 0);
