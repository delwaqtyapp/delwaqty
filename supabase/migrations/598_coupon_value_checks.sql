-- 598: coupons had only a discount_type CHECK. A zero/negative discount_value, a percentage over 100, or a
-- negative minimum_order / maximum_discount / usage_limit could be written by an admin or a merchant (coupons
-- are merchant-writable) and create_order would apply it: a negative fixed value RAISES the order total
-- (v_discount < 0 is never clamped). Live check (prod 592): coupons is empty, so no data to fix.
-- Precondition aborts if rows exist that would violate the new rules, instead of silently changing them.
-- Re-runnable. No top-level BEGIN/COMMIT.
DO $a0$
DECLARE v_bad int;
BEGIN
  SELECT count(*) INTO v_bad FROM public.coupons
   WHERE NOT (
     discount_value > 0
     AND (discount_type <> 'percentage' OR discount_value <= 100)
     AND (minimum_order IS NULL OR minimum_order >= 0)
     AND (maximum_discount IS NULL OR maximum_discount > 0)
     AND (usage_limit IS NULL OR usage_limit > 0)
     AND (used_count IS NULL OR used_count >= 0)
   );
  IF v_bad > 0 THEN
    RAISE EXCEPTION '594 A0: % coupon rows violate the new rules; fix them first', v_bad;
  END IF;
END $a0$;

ALTER TABLE public.coupons DROP CONSTRAINT IF EXISTS coupons_value_check;
ALTER TABLE public.coupons ADD CONSTRAINT coupons_value_check CHECK (
  discount_value > 0
  AND (discount_type <> 'percentage' OR discount_value <= 100)
  AND (minimum_order IS NULL OR minimum_order >= 0)
  AND (maximum_discount IS NULL OR maximum_discount > 0)
  AND (usage_limit IS NULL OR usage_limit > 0)
  AND (used_count IS NULL OR used_count >= 0)
);
