-- 836: cashier_find_product_by_barcode - the publish sweep's barcode lookup.
--
-- Why it exists. The offline-item publish sweep asked PostgREST:
--   products?select=id&merchant_id=eq.<shop>&barcode=eq.<code>&limit=1
-- and that read is refused with 42501 before any row is returned. The
-- authenticated role holds column-level SELECT on products.id only (556, and
-- 757 pins it), and PostgreSQL requires column privilege on every column a
-- query references, including the ones in WHERE. The sweep has no catch, so a
-- barcoded item created offline could never publish: it stayed local and the
-- next tick repeated the same denied lookup.
--
-- Why a definer function and not a wider grant. Widening the column grant would
-- let any authenticated account read every shop's barcode, name and price over
-- PostgREST. This function returns one uuid and nothing else, and only for a
-- shop the caller owns or actively works in.
--
-- Caller resolution: auth.uid() must be present, and the shop is authorized with
-- _is_merchant_owner_only(p_merchant_id) or is_active_staff(p_merchant_id),
-- which is the same rule get_my_products applies. p_merchant_id is not a free
-- parameter: it selects among the caller's own shops and cannot reach another
-- shop's catalog.
--
-- A refusal raises the generic 42501 rather than returning nothing. An empty
-- answer is indistinguishable from "no such barcode", and the sweep would read
-- a refusal as "not on the server yet" and retry the same item forever. When
-- the caller is authorized and the barcode is genuinely absent the function
-- returns null, and the caller keeps the item local.
--
-- No unique constraint on (merchant_id, barcode) is added here. Production holds
-- no duplicate pair today (checked 2026-12-05: zero groups over non-blank
-- barcodes), so the constraint is a later migration and a cheap one; the
-- order-by-limit-1 below does not depend on it.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public.cashier_find_product_by_barcode(p_merchant_id uuid, p_barcode text)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_bc text;
  v_id uuid;
begin
  -- One denial for both failures: no oracle about which check refused.
  if v_uid is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;

  -- The shop comes from the caller's identity. p_merchant_id only chooses among
  -- shops the caller already owns or already works in; it never widens access.
  -- Same rule as get_my_products.
  if p_merchant_id is null
     or not (public._is_merchant_owner_only(p_merchant_id)
             or public.is_active_staff(p_merchant_id)) then
    raise exception 'not authorized' using errcode = '42501';
  end if;

  -- Same rule as the 400 trigger (products_barcode_canonicalize): trim the four
  -- whitespace characters, empty becomes null. Comparing the raw scan against a
  -- canonicalized column would miss every barcode the trigger rewrote.
  v_bc := nullif(btrim(p_barcode, E' \t\r\n'), '');
  if v_bc is null then
    return null;
  end if;

  select pr.id into v_id
    from public.products pr
   where pr.merchant_id = p_merchant_id
     and pr.barcode = v_bc
   order by pr.created_at asc
   limit 1;

  return v_id;
end;
$function$;

REVOKE ALL ON FUNCTION public.cashier_find_product_by_barcode(uuid, text) FROM PUBLIC;
DO $grants$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.cashier_find_product_by_barcode(uuid, text) FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.cashier_find_product_by_barcode(uuid, text) TO authenticated';
  END IF;
END $grants$;
