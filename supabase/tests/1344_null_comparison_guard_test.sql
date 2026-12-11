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
-- NULLABILITY COMES FROM THE CATALOGUE, NOT FROM THE COLUMN'S NAME. The first cut of this file built
-- one alternation of every nullable column NAME in public and matched it anywhere in a body. That
-- reds on correct code: `ob.driver_id <> v_d` against driver_obligations, whose driver_id is NOT
-- NULL and cannot evaluate to NULL, was reported because orders.driver_id is nullable and shares the
-- name. A check that reds on correct code gets switched off, and then it protects nothing. So each
-- reference is resolved to its table first - `alias.column` against the body's own FROM/JOIN clauses
-- - and only then asked whether that table's column is nullable. Same name, different table, two
-- different answers, which is the whole point.
--
-- A reference whose alias cannot be resolved to a table in public is NOT reported as a defect: its
-- nullability cannot be established from the catalogue, and guessing is how the name-only version
-- went wrong. Those are counted and raised as a NOTICE so they are visible without being fatal; the
-- fix for one is to qualify the reference or add the table to the body's FROM clause.
BEGIN;

-- One body in, the nullable-column comparisons in it out. pg_temp so it cannot outlive the file.
CREATE FUNCTION pg_temp.null_cmp_offenders(p_prosrc text) RETURNS text[]
LANGUAGE plpgsql SET search_path TO 'public' AS $f$
DECLARE
  v_ref     record;
  v_tbl     oid;
  v_notnull boolean;
  v_out     text[] := ARRAY[]::text[];
BEGIN
  FOR v_ref IN
    SELECT m[1] AS alias, m[2] AS col
      FROM regexp_matches(p_prosrc,
             '(?i)([a-z_][a-z0-9_]*)\.([a-z_][a-z0-9_]*)[[:space:]]*<>', 'g') AS m
  LOOP
    -- Which table does this alias stand for, in this body?
    v_tbl := NULL;
    SELECT c.oid INTO v_tbl
      FROM regexp_matches(p_prosrc,
             '(?i)(?:from|join)[[:space:]]+(?:public\.)?([a-z_][a-z0-9_]*)[[:space:]]+(?:as[[:space:]]+)?([a-z_][a-z0-9_]*)',
             'g') AS m
      JOIN pg_class c ON c.relname = m[1] AND c.relnamespace = 'public'::regnamespace
     WHERE lower(m[2]) = lower(v_ref.alias)
     LIMIT 1;

    IF v_tbl IS NULL THEN
      -- Not establishable from the catalogue. Counted elsewhere, never called a defect here.
      CONTINUE;
    END IF;

    SELECT a.attnotnull INTO v_notnull
      FROM pg_attribute a
     WHERE a.attrelid = v_tbl
       AND a.attname = v_ref.col
       AND a.attnum > 0
       AND NOT a.attisdropped;

    IF FOUND AND NOT v_notnull THEN
      v_out := v_out || format('%s.%s <>', v_ref.alias, v_ref.col);
    END IF;
  END LOOP;

  RETURN v_out;
END
$f$;

DO $t$
DECLARE
  v_rec        record;
  v_off        text[];
  v_offenders  text[] := ARRAY[]::text[];
  v_unresolved text[] := ARRAY[]::text[];
  v_alias      record;
  v_scan       integer;
  v_off_sigs   text[] := ARRAY[]::text[];
  v_known      text[] := ARRAY[
    'cashier_sync_push(uuid,jsonb,uuid,text)',
    'get_merchant_deliveries(uuid,text)'
  ];
  v_new_off    text[];
  v_stale      text[];
BEGIN
  FOR v_rec IN
    SELECT p.oid::regprocedure::text AS sig, p.prosrc
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
  LOOP
    v_off := pg_temp.null_cmp_offenders(v_rec.prosrc);
    IF coalesce(array_length(v_off, 1), 0) > 0 THEN
      v_offenders := v_offenders || format('%s: %s', v_rec.sig, array_to_string(v_off, ', '));
      v_off_sigs  := v_off_sigs || v_rec.sig;
    END IF;

    -- Visible, not fatal: references this scan could not resolve to a table.
    FOR v_alias IN
      SELECT m[1] AS alias, m[2] AS col
        FROM regexp_matches(v_rec.prosrc,
               '(?i)([a-z_][a-z0-9_]*)\.([a-z_][a-z0-9_]*)[[:space:]]*<>', 'g') AS m
    LOOP
      IF NOT EXISTS (
        SELECT 1
          FROM regexp_matches(v_rec.prosrc,
                 '(?i)(?:from|join)[[:space:]]+(?:public\.)?([a-z_][a-z0-9_]*)[[:space:]]+(?:as[[:space:]]+)?([a-z_][a-z0-9_]*)',
                 'g') AS m
          JOIN pg_class c ON c.relname = m[1] AND c.relnamespace = 'public'::regnamespace
         WHERE lower(m[2]) = lower(v_alias.alias))
      THEN
        v_unresolved := v_unresolved || format('%s: %s.%s', v_rec.sig, v_alias.alias, v_alias.col);
      END IF;
    END LOOP;
  END LOOP;

  IF coalesce(array_length(v_unresolved, 1), 0) > 0 THEN
    RAISE NOTICE '1344: % comparison(s) compare through an alias this scan could not resolve to a table in public, so their nullability is unknown and they are not reported as defects: %',
      array_length(v_unresolved, 1), array_to_string(v_unresolved, ', ');
  END IF;

  -- ── the ratchet ───────────────────────────────────────────────────────────
  -- The scan above is the detection and it stays exactly as it is. Two functions in this schema
  -- compare a nullable column with a bare `<>` today. An earlier, looser version of this scan called
  -- 94 of them offenders because it matched a column name without resolving which table the alias
  -- stood for; resolving each alias against the body's own FROM/JOIN is what moved the population,
  -- and the 119 comparisons it cannot resolve are reported as unknown rather than as defects. So the set is compared against the list it had when 1344 was written, and it
  -- fails in the three directions that matter:
  --
  --   1. a function not on the list compares a nullable column with `<>` - a NEW offender, which is
  --      the defect this exists to catch. 896 was one of these.
  --   2. a function on the list no longer does - a STALE entry. A list that cannot shrink becomes
  --      permanent, and this one is a work list, not a settlement.
  --   3. any of the five 1344 fixed appears here at all - a regression, named individually below.
  --
  -- The list is tool/null_comparison_baseline.txt, one signature per line. The array below is the
  -- enforcer: a pgTAP file cannot read a file from disk and a Python checker has no database, so one
  -- of the two copies has to be in SQL. Both are sorted, and the NOTICE prints the whole offender set
  -- with its comparison text whenever they drift, so keeping them in step is a diff, not an
  -- investigation.
  SELECT array_agg(x) INTO v_new_off FROM unnest(v_off_sigs) x WHERE x <> ALL(v_known);
  SELECT array_agg(x) INTO v_stale   FROM unnest(v_known) x WHERE x <> ALL(v_off_sigs);

  IF coalesce(array_length(v_new_off, 1), 0) > 0 THEN
    RAISE EXCEPTION '1344: % function(s) compare a nullable column with a bare <>, which is NULL and never true, so the guard does not fire on the NULL row, and they are not on the known list: %',
      array_length(v_new_off, 1), array_to_string(v_new_off, ', ');
  END IF;

  IF coalesce(array_length(v_stale, 1), 0) > 0 THEN
    RAISE EXCEPTION '1344: % signature(s) are on tool/null_comparison_baseline.txt and no longer compare a nullable column with <>, so the entry is stale and the work list is wrong: %. Remove the line in the change that fixed it.',
      array_length(v_stale, 1), array_to_string(v_stale, ', ');
  END IF;

  RAISE NOTICE '1344: % function(s) compare a nullable column with a bare <>, all of them on the known list, which is a work list and not a settlement: %',
    coalesce(array_length(v_off_sigs, 1), 0), array_to_string(v_offenders, ', ');

  -- None of the five may appear in the offender set at all.
  IF EXISTS (SELECT 1 FROM unnest(v_off_sigs) x
              WHERE x IN ('driver_reserve_for_order(uuid)', 'driver_accept_batch(uuid)',
                          'captain_confirm_trip_start(text,uuid[])',
                          'captain_confirm_delivery_code(uuid,text)')) THEN
    RAISE EXCEPTION '1344: a function this migration fixed is comparing a nullable column with a bare <> again: %',
      array_to_string(v_off_sigs, ', ');
  END IF;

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
  -- so the same function is run against a body that carries the defect and must find it. orders.driver_id
  -- is nullable, so this is a real offender and the scan must say so.
  v_scan := coalesce(array_length(pg_temp.null_cmp_offenders(
    'DECLARE v_d uuid; BEGIN IF NOT FOUND OR o.driver_id <> v_d THEN RETURN NULL; END IF; '
    || 'PERFORM 1 FROM public.orders o; END'), 1), 0);
  ASSERT v_scan = 1,
    format('1344: the scan does not recognise a known offender on a nullable column, so a clean result means nothing (found %s)', v_scan);

  -- And it has to be reading the catalogue rather than the name. The same column name on a table
  -- whose column is NOT NULL cannot produce this defect and must not be reported - that is the
  -- false positive that gets a check like this switched off.
  v_scan := coalesce(array_length(pg_temp.null_cmp_offenders(
    'DECLARE v_d uuid; BEGIN IF NOT FOUND OR ob.driver_id <> v_d THEN RETURN NULL; END IF; '
    || 'PERFORM 1 FROM public.driver_obligations ob; END'), 1), 0);
  ASSERT v_scan = 0,
    format('1344: the scan reports driver_obligations.driver_id, which is NOT NULL - it is classifying by column name, not by the catalogue (found %s)', v_scan);
END
$t$;

ROLLBACK;
