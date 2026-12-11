-- 1344: no function installed in this schema compares a nullable column with a bare <>.
--
-- `NULL <> 'x'` is NULL, not true, and an IF whose condition is NULL does not fire. A guard written
-- as `IF o.driver_id <> v_d THEN return NOT_FOUND` therefore passes for every row whose driver_id is
-- NULL - which is exactly the row it was written to stop. 1344 fixes the five live instances; this
-- file is the part that stops the next one, because a list of five catches tonight and a schema-wide
-- assertion catches the migration that reinstalls a body tomorrow. 896 and 1286 are the proof that
-- this happens: 749:3482 has `IF o.delivery_code IS NULL OR o.delivery_code <> ...`, and both later
-- bodies have the bare `<>`, so a reinstall lost a guard and nothing noticed.
--
-- The check is deliberately broad and therefore deliberately noisy to read: it matches a bare or
-- aliased reference to any nullable column of any table in public followed by `<>`, anywhere in a
-- function body. A variable that happens to share a column's name will be reported; that is the
-- price of not maintaining a list, and the fix in that case is to qualify the reference.
BEGIN;

DO $t$
DECLARE
  v_cols text;
  v_rec record;
  v_offenders text[] := ARRAY[]::text[];
  v_n integer;
BEGIN
  -- every nullable column of every ordinary table in public, as one alternation
  SELECT string_agg(a.attname, '|' ORDER BY a.attname) INTO v_cols
    FROM pg_attribute a
    JOIN pg_class c ON c.oid = a.attrelid
   WHERE c.relnamespace = 'public'::regnamespace
     AND c.relkind = 'r'
     AND a.attnum > 0
     AND NOT a.attisdropped
     AND NOT a.attnotnull;
  ASSERT v_cols IS NOT NULL, '1344: no nullable columns found - the scan would pass vacuously';

  FOR v_rec IN
    SELECT p.oid::regprocedure::text AS sig, p.prosrc
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.prosrc ~ ('\m(' || v_cols || ')\M[[:space:]]*<>')
  LOOP
    v_offenders := v_offenders || v_rec.sig;
  END LOOP;

  ASSERT coalesce(array_length(v_offenders, 1), 0) = 0,
    format('1344: %s function(s) compare a nullable column with a bare <>, which is NULL and never '
           'true, so the guard does not fire on the NULL row: %s',
           coalesce(array_length(v_offenders, 1), 0), array_to_string(v_offenders, ', '));

  -- The five 1344 fixed, named individually so a reinstall of one of them is reported by name rather
  -- than only through the count above.
  ASSERT position('driver_id IS DISTINCT FROM v_d' in
           pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure)) > 0,
    '1344: driver_reserve_for_order lost its IS DISTINCT FROM on driver_id';
  ASSERT position('driver_id IS DISTINCT FROM v_d' in
           pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) > 0,
    '1344: driver_accept_batch lost its IS DISTINCT FROM on driver_id';
  ASSERT position('driver_id IS DISTINCT FROM v_d' in
           pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure)) > 0,
    '1344: captain_confirm_trip_start lost its IS DISTINCT FROM on driver_id';
  ASSERT position('driver_id IS DISTINCT FROM v_d' in
           pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) > 0,
    '1344: captain_confirm_delivery_code lost its IS DISTINCT FROM on driver_id';
  ASSERT position('delivery_code IS DISTINCT FROM v_code' in
           pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) > 0,
    '1344: captain_confirm_delivery_code lost its IS DISTINCT FROM on delivery_code';

  -- The scan has to be able to fail. A regex that matches nothing passes every file it is pointed at,
  -- so the same predicate is run against a body that does carry the defect and must find it.
  SELECT count(*) INTO v_n
    FROM (SELECT 'IF NOT FOUND OR o.driver_id <> v_d THEN'::text AS prosrc) s
   WHERE s.prosrc ~ ('\m(' || v_cols || ')\M[[:space:]]*<>');
  ASSERT v_n = 1, '1344: the scan does not recognise a known offender, so a clean result means nothing';
END
$t$;

ROLLBACK;
