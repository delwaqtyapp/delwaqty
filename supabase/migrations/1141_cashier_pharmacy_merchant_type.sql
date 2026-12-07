-- 1141: the pharmacy merchant type, server side. Number assigned by the merger, which
-- swept all refs: 1140 went to the rules series' 0007 (cashier_refusal_clearing) as the
-- lowest number above every claim, and this is the next one.
--
-- Why: the owner asked for pharmacies inside the cashier on 6 December, with medicine
-- sales on the platform stopped until the company is registered. The till cannot offer
-- the type until the server accepts it: cashier_create_shop rewrites a value outside
-- its own gate to 'general', so a pharmacy label in front of a server that discards it
-- is a merchant silently getting a general shop.
--
-- Sequencing, and it is not optional: 1082 (PR 1140) rewrites cashier_create_shop to
-- read merchants_type_check and refuse an unknown type. This file changes the same
-- function if it lands first, so it lands AFTER 1140. Two migrations rewriting one
-- function in flight is how the 1080 collision happened.
--
-- The three places a type has to exist, and which of them this file has to touch:
--   1. merchants_type_check on public.merchants - last redefined by 483. THIS FILE.
--   2. public.is_cashier_type(text) - 444, the eligibility gate. THIS FILE.
--   3. cashier_create_shop's c_types - 796, a static array. AFTER 1140 this is read
--      from the constraint instead, so this file does not restate the function. If the
--      order is ever reversed and this lands first, c_types must be restated here too,
--      with 1140's body diffed against it first - not a fresh body written from memory.

-- 1. The constraint, rebuilt from 483's definition with pharmacy added. 483's list is
--    quoted in full so this file is readable without opening 483, and so a mismatch is
--    a diff rather than a surprise.
ALTER TABLE public.merchants DROP CONSTRAINT IF EXISTS merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check CHECK ((type = ANY (ARRAY[
  'food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text, 'pharmacy'::text,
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

-- 2. The eligibility gate. 483's body - the LAST definition of this function - with
--    pharmacy added. 444 created it and 483 redefined it to admit advertising, so a body
--    copied from 444 drops advertising and 483's own test says so ("advertising is a goods
--    (cashier) type"). That is the same mistake as reading a constraint out of a baseline:
--    the first draft of this file did exactly that and the test caught it.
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
    'advertising','pharmacy'
  ]), false);
$function$;

-- No top-level BEGIN/COMMIT: the applier owns the transaction, and a migration that
-- opens its own is refused by the pin harness for the reason it refuses the other
-- fifty-eight that do.
