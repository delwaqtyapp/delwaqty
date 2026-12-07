-- 1004_admin_upsert_product_nullable_stock.sql
-- A NULL stock argument means "leave the stock alone", not "set it to zero".
--
-- Today the admin dialog sends no stock value when the admin did not touch the
-- field (PR #998), and the function's parameter defaults to 0, so the rename
-- writes 0 over the product's stock. NULL makes the omission explicit.
--
-- DERIVED FROM 356'S BODY, NOT FROM 982'S. The first cut of this file was
-- 982_pos_stock_drop_second_writer.sql's post-body plus the NULL changes, which was
-- right only on the pos-stock branch. Master carries no 982 at all - its only 98x
-- migrations are 984 and 985 - so on master that file would have landed 982's removal
-- of the product_inventory write under a title that describes only the NULL fix. This
-- file is 356's body, which is what master runs (356:94-170, the last writer on this
-- branch), plus three changes and nothing else:
--   1. p_stock_quantity integer DEFAULT 0  ->  integer DEFAULT NULL
--   2. UPDATE ... stock_quantity = COALESCE(p_stock_quantity, stock_quantity)
--   3. the product_inventory upsert runs only when a stock value was supplied, or
--      when the product was just created. 356 wrote COALESCE(p_stock_quantity, 0)
--      into that table too, so a rename that left the stock alone zeroed the row.
-- The INSERT keeps COALESCE(p_stock_quantity, 0): a brand new product with no stock
-- argument does start at zero, and the test pins it so nobody "fixes" it later.
--
-- THE OBLIGATION THIS CREATES FOR THE STACK, written down because a security fix that
-- disappears silently is worse than a conflict. When the pos-stock branch merges,
-- 982 rewrites admin_upsert_product, and its body carries neither this NULL fix nor
-- 1002's region scope. 982 has to be amended to keep both before it lands. That is
-- the stack owner's file to re-cut; this file does not wait for it, because the
-- scoping fix is a fix and the stack is a feature branch that rebases onto master
-- rather than the other way round.
--
-- 356's region check is left exactly as 356 wrote it, plain form and all:
--   IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id))
-- That is the same plain-form/wrapper disagreement 1002 names as an open item. It is
-- not settled here: changing it in this file would put a second, unrelated behaviour
-- change under a title that describes one.
--
-- The parameter type does NOT change here, and the numeric(12,3) widening is not
-- a prerequisite of this file. The widening was planned as 1002; 1002 is below
-- production's high-water and would have been skipped, so it is 1018 - which
-- sorts AFTER 1004. A lower-numbered migration cannot depend on a higher-numbered
-- one: tool/apply_migration.py's resolve_all refuses it ("A dependency has to be
-- a lower number, or the chain cannot be applied in order at all"), and both the
-- applier's integer order and the CLI's name order put 1004 first. So this file
-- delivers the NULL semantics on the integer parameter by itself, and 1018, when
-- it lands, has to carry this body forward instead of this file waiting for it.
--
-- Lands BEFORE #998. With the client half alone, an omitted argument falls back to
-- DEFAULT 0 and every untouched-stock rename zeroes the product.

-- Preflight: CREATE OR REPLACE cannot change a parameter's type, it silently adds
-- an overload and leaves the old one in place. This file replaces the integer
-- parameter, so the single function it finds has to still BE that integer version.
-- If a widening has already applied (1018 sorts after this file, so that means the
-- chain ran out of order), this refuses instead of shipping a second
-- admin_upsert_product that nothing calls.
--
-- The argument type is read from the catalog, not from the arguments string.
-- PostgreSQL stores no typmod on a function argument: pg_proc.proargtypes holds
-- type OIDs and nothing else, so pg_get_function_arguments can never render
-- "numeric(12,3)". An earlier version of this preflight asserted that string, which
-- means it raised on every database, including one where the widening had applied
-- perfectly: it did not check the precondition, it guaranteed failure.
-- The argument is located by NAME, p_stock_quantity, and its type is read with
-- format_type on the stored OID, so the check follows the argument rather than a
-- position in the list: an ordinal would silently point at a different argument the
-- day someone reorders the parameters.
--
-- The check is a function rather than a DO block so the test can drive both states:
-- it has to pass against the integer function and raise against a namesake whose
-- tenth argument is not integer. A guard nothing can exercise is a guard that ships
-- broken, which is exactly what the string version did.
CREATE OR REPLACE FUNCTION public._admin_upsert_product_preflight_1004()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $pf$
DECLARE
  v_count int;
  v_stock text;
BEGIN
  SELECT count(*) INTO v_count
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname = 'admin_upsert_product';

  IF v_count <> 1 THEN
    RAISE EXCEPTION '1004: expected exactly one public.admin_upsert_product, found %', v_count;
  END IF;

  -- By name, not by position. proargnames is a 1-based text[] and proargtypes is a
  -- 0-based oidvector, so the name at position i belongs to the type at i - 1.
  -- Finding the argument by name means a reordered parameter list moves the check
  -- with it instead of pointing it at the wrong argument.
  SELECT format_type(p.proargtypes[i - 1], NULL) INTO v_stock
    FROM pg_proc p
    CROSS JOIN LATERAL generate_subscripts(p.proargnames, 1) AS s(i)
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname = 'admin_upsert_product'
     AND p.proargnames[i] = 'p_stock_quantity';

  IF v_stock IS DISTINCT FROM 'integer' THEN
    RAISE EXCEPTION '1004: expected the integer p_stock_quantity this file replaces, found %', coalesce(v_stock, 'no argument named p_stock_quantity');
  END IF;
END;
$pf$;

-- nothing but this migration and its test may call it
REVOKE ALL ON FUNCTION public._admin_upsert_product_preflight_1004() FROM PUBLIC;

SELECT public._admin_upsert_product_preflight_1004();

CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true, p_stock_quantity integer DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product_id uuid;
  v_created    boolean := false;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege';
  END IF;

  IF p_merchant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = p_merchant_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'merchant_not_found');
  END IF;

  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'outside_region_scope');
  END IF;

  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'name_required');
  END IF;

  IF p_id IS NOT NULL THEN
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    v_product_id := p_id;
  ELSE
    INSERT INTO public.products (
      merchant_id, name, description, price, compare_at_price,
      category, image_url, is_available, stock_quantity
    ) VALUES (
      p_merchant_id, p_name, p_description, COALESCE(p_price, 0),
      p_compare_at_price, p_category, p_image_url,
      COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)
    )
    RETURNING id INTO v_product_id;
    v_created := true;
  END IF;

  -- The second writer, guarded. 356 wrote COALESCE(p_stock_quantity, 0) here as
  -- well as into products, so a rename that left the stock field alone zeroed the
  -- inventory row. It runs only when a stock value was supplied, or when the product
  -- was just created and its stock is 0 by definition.
  IF p_stock_quantity IS NOT NULL OR v_created THEN
    INSERT INTO public.product_inventory (
      product_id, merchant_id, stock_quantity, is_in_stock, updated_at
    ) VALUES (
      v_product_id, p_merchant_id, COALESCE(p_stock_quantity, 0),
      COALESCE(p_stock_quantity, 0) > 0, NOW()
    )
    ON CONFLICT (product_id) DO UPDATE
      SET stock_quantity = EXCLUDED.stock_quantity,
          is_in_stock = EXCLUDED.stock_quantity > 0,
          updated_at = NOW();
  END IF;

  PERFORM public.write_audit(
    'ADMIN_PRODUCT_UPSERT', 'products', v_product_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'merchant_id', p_merchant_id::text));

  RETURN jsonb_build_object(
    'success', true,
    'product_id', v_product_id::text,
    'merchant_id', p_merchant_id::text
  );
END;
$function$;
