-- Run after 598. Rolled back. A bad coupon must be refused by the table; a normal one must pass.
BEGIN;
DO $$
DECLARE
  v_ok boolean;
  c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES
    ('Z598A','fixed',-5::numeric),
    ('Z598B','percentage',0::numeric),
    ('Z598C','percentage',150::numeric)
  ) AS t(code,typ,val)
  LOOP
    v_ok := false;
    BEGIN
      INSERT INTO public.coupons(code, discount_type, discount_value) VALUES (c.code, c.typ, c.val);
    EXCEPTION WHEN check_violation THEN v_ok := true;
    END;
    ASSERT v_ok, '598: coupon ' || c.code || ' was accepted';
  END LOOP;
  v_ok := false;
  BEGIN
    INSERT INTO public.coupons(code, discount_type, discount_value, usage_limit) VALUES ('Z598D','fixed',10,0);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '598: usage_limit 0 was accepted';
  v_ok := false;
  BEGIN
    INSERT INTO public.coupons(code, discount_type, discount_value, minimum_order) VALUES ('Z598E','fixed',10,-1);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '598: negative minimum_order was accepted';
  v_ok := false;
  BEGIN
    INSERT INTO public.coupons(code, discount_type, discount_value, maximum_discount) VALUES ('Z598F','percentage',10,-1);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '598: negative maximum_discount was accepted';
  v_ok := false;
  BEGIN
    INSERT INTO public.coupons(code, discount_type, discount_value, used_count) VALUES ('Z598G','fixed',10,-1);
  EXCEPTION WHEN check_violation THEN v_ok := true;
  END;
  ASSERT v_ok, '598: negative used_count was accepted';
  -- These two rows test the value checks only and have no shop, so they name the
  -- platform as the funder: 800 requires a merchant-funded coupon to name its
  -- merchant, and a coupon with no merchant and no funder is no longer a valid row.
  INSERT INTO public.coupons(code, discount_type, discount_value, minimum_order, maximum_discount, usage_limit, funded_by)
  VALUES ('Z598OK1','percentage',100,0,50,10,'platform'), ('Z598OK2','fixed',0.5,NULL,NULL,NULL,'platform');
END $$;
ROLLBACK;
