-- 1207: number assigned at merge, above the highest allocated on master (1190), on
-- #1251 (1205), and on every open head at the time it was cut.
--
-- The run rule is the recorded registry high-water of the TARGET database, not
-- master's newest file: tool/apply_migration.py refuses a version at or below the
-- high-water it reads from supabase_migrations.schema_migrations. A file above every
-- open head but at or below the target's own record merges, reports success and
-- never runs - which is how 906 and the other ten dead migrations came to exist.
-- 1207 clears every figure in circulation for production's registry (877 and 1023);
-- the scheduled registry read replaces this paragraph with the measured value.
--
-- pharmacy_merchant_type: 'pharmacy' returns to merchants_type_check, and to the
-- cashier-type list that has to partition every value in it.
--
-- Why: the pharmacy purge (435) took 'pharmacy' out of the merchants type list,
-- which is why the customer directory's pharmacy category can only ever show its
-- empty state. This puts the value back so a licensed pharmacy can be stored as a
-- merchant of type 'pharmacy'. Nothing else comes back with it: no catalog, no
-- pricing, no commission rule, no ride service type. 'pharmacy_delivery' stays
-- out of rides_service_type_check.
--
-- Two objects move, because a CHECK value nothing classifies is a merchant the
-- cashier and the simple-invoice path both refuse (445's partition: every
-- merchants_type_check value is in exactly one of is_cashier_type and
-- is_simple_service_type, and 445's harness pins it). Pharmacy is a till shop and
-- was a cashier type before 435, so it joins is_cashier_type, not
-- is_simple_service_type.
--
-- Both pre-images below were diffed byte for byte against what 483 installs, not
-- retyped from a migration's prose. The function is 483's own statement re-emitted
-- with one value added inside its array: the installed body is 483's text, which
-- is 445's body plus 'advertising', so copying 445's body instead would drop
-- 'advertising' and break the partition for it.
--
-- Pre-image of merchants_type_check: 483's 45-value list; post-image is that list
-- plus 'pharmacy', 46 values, in its pre-435 position after 'supermarket'. Adding
-- a value to a CHECK cannot invalidate existing rows (the old list is a subset of
-- the new one), so there is no row pre-scan.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: rollback/1207_pharmacy_merchant_type_rollback.sql, exercised
-- against a scratch server before this was sent.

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
    RAISE EXCEPTION 'pharmacy_merchant_type: merchants_type_check is missing on public.merchants - schema drift, aborting before any mutation';
  END IF;

  IF v_now = v_post THEN
    RAISE NOTICE 'pharmacy_merchant_type: constraint post-image already installed, re-installing the same list';
  ELSIF v_now <> v_pre THEN
    RAISE EXCEPTION 'pharmacy_merchant_type: merchants_type_check drifted from the 483 pre-image, aborting before any mutation. live: %', v_now;
  END IF;
END
$chk$;

ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check
  CHECK ((type = ANY (ARRAY['food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text, 'pharmacy'::text, 'electronics'::text, 'fashion'::text, 'flowers'::text, 'bakery'::text, 'general'::text, 'fruits'::text, 'meat'::text, 'seafood'::text, 'sweets'::text, 'clothing'::text, 'shoes'::text, 'mobile'::text, 'furniture'::text, 'home'::text, 'cafe'::text, 'petShop'::text, 'fitness'::text, 'gas'::text, 'carwash'::text, 'perfumes'::text, 'spices'::text, 'dairy'::text, 'accessories'::text, 'butcher'::text, 'vegetables'::text, 'service'::text, 'home_services'::text, 'plumbing'::text, 'electrical'::text, 'cleaning'::text, 'handyman'::text, 'carpentry'::text, 'ac_maintenance'::text, 'painting'::text, 'pest_control'::text, 'appliance_repair'::text, 'doctor'::text, 'clinic'::text, 'other'::text, 'juice_shop'::text, 'advertising'::text])));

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
    RAISE EXCEPTION 'pharmacy_merchant_type: public.is_cashier_type(text) is missing - schema drift, aborting';
  END IF;

  IF v_now = v_post THEN
    RAISE NOTICE 'pharmacy_merchant_type: is_cashier_type post-image already installed';
  ELSIF v_now <> v_pre THEN
    RAISE EXCEPTION 'pharmacy_merchant_type: is_cashier_type drifted from the 483 body, aborting. live: %', v_now;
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
    'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood','dairy',
    'spices','general','electronics','mobile','fashion','clothing','shoes',
    'accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'
  ]), false);
$function$;
