-- 1141 rollback: the pharmacy merchant type.
--
-- It pins the body it installs AND the body it restores: is_cashier_type goes back to
-- 483's exact body - the array 444 introduced, last redefined by 483, which is the
-- version that kept advertising - and the constraint goes back to 483's exact list.
-- Neither is "drop and leave it": a rollback that removes pharmacy by not mentioning it
-- would also remove advertising and juice_shop, which 445 and 483 added.
--
-- The body below is 483's, not 444's, and this header says so on purpose: naming 444 here
-- is the sentence that produced the 444 copy mistake once already.
--
-- The preflight refuses when the state is not what this rollback expects, the same way
-- the other rollbacks in this tree do.

DO $$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
   WHERE n.nspname = 'public' AND t.relname = 'merchants' AND c.conname = 'merchants_type_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: merchants_type_check is missing';
  END IF;
  IF position('pharmacy' in v_def) = 0 THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: merchants_type_check does not carry pharmacy, so there is nothing to roll back here';
  END IF;
END $$;

ALTER TABLE public.merchants DROP CONSTRAINT IF EXISTS merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check CHECK ((type = ANY (ARRAY[
  'food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text,
  'electronics'::text, 'fashion'::text, 'flowers'::text, 'bakery'::text, 'general'::text,
  'fruits'::text, 'meat'::text, 'seafood'::text, 'sweets'::text, 'clothing'::text,
  'shoes'::text, 'mobile'::text, 'furniture'::text, 'home'::text, 'cafe'::text,
  'petShop'::text, 'fitness'::text, 'gas'::text, 'carwash'::text, 'perfumes'::text,
  'spices'::text, 'dairy'::text, 'accessories'::text, 'butcher'::text, 'vegetables'::text,
  'service'::text, 'home_services'::text, 'plumbing'::text, 'electrical'::text,
  'cleaning'::text, 'handyman'::text, 'carpentry'::text, 'ac_maintenance'::text,
  'painting'::text, 'pest_control'::text, 'appliance_repair'::text, 'doctor'::text,
  'clinic'::text, 'advertising'::text, 'juice_shop'::text, 'other'::text
])));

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
