-- ROLLBACK for pending_pharmacy_merchant_type. PENDING NUMBER: the migration's
-- number is assigned at apply time, and this file must be renamed to follow it,
-- <stem>_rollback.sql, because tool/check_rollback_coverage.py pairs the two by
-- stem.
--
-- It restores 483's two objects exactly: merchants_type_check without 'pharmacy'
-- and is_cashier_type without 'pharmacy' in its array. Both texts were diffed byte
-- for byte against what 483 installs, and the result was exercised against a
-- scratch server: apply the forward migration, read both objects back, apply this,
-- read them again, and both are 483's text byte for byte.
--
-- Guard shape mirrored from the forward migration: abort unless the live object is
-- this migration's post-image or 483's pre-image, and converge when 483's is
-- already installed.
--
-- The registry row is not touched by this file. After a clean run the operator
-- removes it, as its own statement, before the next deployment:
--     DELETE FROM supabase_migrations.schema_migrations WHERE version = '<assigned>';
-- ACTION REQUIRED: a rollback that leaves the ledger saying "applied" looks like
-- success and behaves like a silent reversal.

DO $chk$
DECLARE
  v_now text;
  v_pre constant text := 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))';
  v_post constant text := 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''pharmacy''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))';
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_now
    FROM pg_constraint
   WHERE conname = 'merchants_type_check'
     AND conrelid = 'public.merchants'::regclass;

  IF v_now IS NULL THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is missing on public.merchants - schema drift, aborting before any mutation';
  END IF;

  IF v_now = v_pre THEN
    RAISE NOTICE 'rollback pharmacy_merchant_type: 483 constraint already installed, re-installing the same list';
  ELSIF v_now <> v_post THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is neither this migration''s post-image nor the 483 pre-image, aborting before any mutation. live: %', v_now;
  END IF;
END
$chk$;

ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check
  CHECK ((type = ANY (ARRAY['food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text, 'electronics'::text, 'fashion'::text, 'flowers'::text, 'bakery'::text, 'general'::text, 'fruits'::text, 'meat'::text, 'seafood'::text, 'sweets'::text, 'clothing'::text, 'shoes'::text, 'mobile'::text, 'furniture'::text, 'home'::text, 'cafe'::text, 'petShop'::text, 'fitness'::text, 'gas'::text, 'carwash'::text, 'perfumes'::text, 'spices'::text, 'dairy'::text, 'accessories'::text, 'butcher'::text, 'vegetables'::text, 'service'::text, 'home_services'::text, 'plumbing'::text, 'electrical'::text, 'cleaning'::text, 'handyman'::text, 'carpentry'::text, 'ac_maintenance'::text, 'painting'::text, 'pest_control'::text, 'appliance_repair'::text, 'doctor'::text, 'clinic'::text, 'other'::text, 'juice_shop'::text, 'advertising'::text])));

DO $fn$
DECLARE
  v_now text;
  v_pre constant text := '
  SELECT coalesce(p_type = ANY (ARRAY[
    ''food'',''restaurant'',''cafe'',''juice_shop'',''bakery'',''sweets'',''grocery'',
    ''supermarket'',''fruits'',''vegetables'',''butcher'',''meat'',''seafood'',''dairy'',
    ''spices'',''general'',''electronics'',''mobile'',''fashion'',''clothing'',''shoes'',
    ''accessories'',''perfumes'',''flowers'',''petShop'',''furniture'',''home'',
    ''advertising''
  ]), false);
';
  v_post constant text := '
  SELECT coalesce(p_type = ANY (ARRAY[
    ''food'',''restaurant'',''cafe'',''juice_shop'',''bakery'',''sweets'',''grocery'',
    ''supermarket'',''pharmacy'',''fruits'',''vegetables'',''butcher'',''meat'',''seafood'',''dairy'',
    ''spices'',''general'',''electronics'',''mobile'',''fashion'',''clothing'',''shoes'',
    ''accessories'',''perfumes'',''flowers'',''petShop'',''furniture'',''home'',
    ''advertising''
  ]), false);
';
BEGIN
  SELECT prosrc INTO v_now
    FROM pg_proc
   WHERE proname = 'is_cashier_type'
     AND pronamespace = 'public'::regnamespace
     AND pronargs = 1;

  IF v_now IS NULL THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: public.is_cashier_type(text) is missing - schema drift, aborting';
  END IF;

  IF v_now = v_pre THEN
    RAISE NOTICE 'rollback pharmacy_merchant_type: 483 is_cashier_type already installed';
  ELSIF v_now <> v_post THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: is_cashier_type is neither this migration''s post-image nor the 483 pre-image, aborting. live: %', v_now;
  END IF;
END
$fn$;

CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(p_type = ANY (ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','fruits','vegetables','butcher','meat','seafood','dairy',
    'spices','general','electronics','mobile','fashion','clothing','shoes',
    'accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'
  ]), false);
$function$;
