-- Run after 707. Rolled back. A -5 product or addon price must be refused
-- by the table (R4-M01); 0 and valid prices must pass. 598 pattern.
BEGIN;
DO $$
DECLARE
  v_ok boolean;
  v_pid uuid;
  v_oid uuid;
  v_mid uuid;
  v_n int;
BEGIN
  -- The three CHECKs landed.
  SELECT count(*) INTO v_n FROM pg_constraint
   WHERE conname IN ('products_price_check',
                     'product_modifier_options_price_adjustment_check',
                     'product_modifiers_price_adjustment_check')
     AND contype = 'c';
  ASSERT v_n = 3, '707: expected 3 price CHECKs, found ' || v_n;

  -- Product: -5 insert refused (the R4 merchant-save path).
  v_ok := false;
  BEGIN
    INSERT INTO public.products(name, price) VALUES ('Z707NEG', -5);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: product price -5 was accepted on insert';

  -- Product: valid insert, then -5 update refused, then valid updates pass.
  INSERT INTO public.products(name, price) VALUES ('Z707OK', 50) RETURNING id INTO v_pid;
  v_ok := false;
  BEGIN
    UPDATE public.products SET price = -5 WHERE id = v_pid;
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: product price -5 was accepted on update';
  UPDATE public.products SET price = 0 WHERE id = v_pid;
  UPDATE public.products SET price = 60 WHERE id = v_pid;

  -- Addon (modifier option): -5 insert refused, -5 update refused, 0/+5 pass.
  v_ok := false;
  BEGIN
    INSERT INTO public.product_modifier_options(name, price_adjustment) VALUES ('Z707NEGOPT', -5);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: modifier-option adjustment -5 was accepted on insert';
  INSERT INTO public.product_modifier_options(name, price_adjustment) VALUES ('Z707OKOPT', 0) RETURNING id INTO v_oid;
  v_ok := false;
  BEGIN
    UPDATE public.product_modifier_options SET price_adjustment = -5 WHERE id = v_oid;
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: modifier-option adjustment -5 was accepted on update';
  UPDATE public.product_modifier_options SET price_adjustment = 5 WHERE id = v_oid;

  -- Legacy flat modifier: same three asserts.
  v_ok := false;
  BEGIN
    INSERT INTO public.product_modifiers(name, price_adjustment) VALUES ('Z707NEGMOD', -5);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: legacy modifier adjustment -5 was accepted on insert';
  INSERT INTO public.product_modifiers(name, price_adjustment) VALUES ('Z707OKMOD', 0) RETURNING id INTO v_mid;
  v_ok := false;
  BEGIN
    UPDATE public.product_modifiers SET price_adjustment = -5 WHERE id = v_mid;
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '707: legacy modifier adjustment -5 was accepted on update';
  UPDATE public.product_modifiers SET price_adjustment = 5 WHERE id = v_mid;
END $$;
ROLLBACK;
