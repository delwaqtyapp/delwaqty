-- Rollback 707: drop the three non-negative price CHECKs (the pre-707 state
-- had no price validation at all).
--
-- WARNING: after this rollback a -5 product or addon price is writable
-- again and create_order will fold it into the invoice as a hidden
-- discount (R4-M01). That is the pre-707 behaviour, restored deliberately.
-- No data is changed by this rollback: rows repaired to 0 by the 707
-- backfill stay at 0.
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_price_check;
ALTER TABLE public.product_modifier_options DROP CONSTRAINT IF EXISTS product_modifier_options_price_adjustment_check;
ALTER TABLE public.product_modifiers DROP CONSTRAINT IF EXISTS product_modifiers_price_adjustment_check;
