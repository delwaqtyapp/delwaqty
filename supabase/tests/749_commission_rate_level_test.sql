-- 749_commission_rate_level_test.sql — which level answered a commission rate,
-- not only what the rate was.
--
-- Why this file exists. supabase/tests/894_handoff_settlement_test.sql carried the
-- only assertion on the level a rate came from, and that assertion could never
-- run: it guarded a call to public._commission_rate_resolution(...), a function
-- from 888_one_commission_resolver.sql that never merged, and it read a 'level'
-- field that 895 removed on purpose. The block was deleted on 2026-12-06 with a
-- comment recording what left with it. This file puts that coverage where the
-- code lives.
--
-- Overlap with 749_settlement_fix_test.sql section 4f, stated so nobody reads the
-- two files as duplicates and deletes one: 4f owns RATE-LEVEL coverage - which
-- scope's row supplied a rate, across the whole fallback chain. This file owns
-- ATTRIBUTION - that the rate returned belongs to a level whose rate is distinct
-- from the other levels', so an attribution cannot pass by coincidence.
--
-- The resolver, public._resolve_commission_rate(text, uuid, uuid) (749:545),
-- returns a bare numeric, so there is no field to read the level from. The level
-- is named by which public.commission_rates row carries the rate that came back,
-- and this fixture gives each level its own rate for one entity_type ('merchant'):
--
--   platform 3.00   governorate 11.00   individual 17.00
--
-- The platform row is not written by this file. It is the one 749 seeds at
-- migration time, so §1 asserts it is there and §2 to §6 assert that it is what
-- answers when nothing more specific exists. The two override rows are this
-- file's own and roll back with it.
--
-- If the fallback order changes, a different scope's row supplies the returned
-- rate and the named level changes with it. That is the assertion, and §7 runs
-- the same fixture against an inverted resolver to prove the assertion can fail.
--
-- What is real here: the real resolver, the real _region_governorate_id ancestor
-- walk, the real commission_rates table and its unique index. Nothing is stubbed
-- and nothing is skipped. Every fixture rolls back.
--
-- The mutation arm in §7 replaces a SECURITY DEFINER function, so it is worth
-- saying why that cannot escape this file. The swap happens inside the
-- transaction opened below; the original body is put back from the prosrc
-- captured before the swap and compared to that md5 byte for byte; and the file
-- ends with ROLLBACK. If the block fails anywhere in between, psql stops on the
-- error with the transaction still open, the session ends, and Postgres rolls it
-- back - so a swapped body is never committed, and no later test can see one.
BEGIN;

DO $$
DECLARE
  v_country  uuid := gen_random_uuid();
  v_gov1     uuid := gen_random_uuid();
  v_gov2     uuid := gen_random_uuid();
  v_district uuid := gen_random_uuid();
  v_svc_ind  uuid := gen_random_uuid();  -- carries an individual override
  v_svc_gov  uuid := gen_random_uuid();  -- no individual override, sits in gov1
  v_svc_plat uuid := gen_random_uuid();  -- no override anywhere, sits in gov2
  v_rate     numeric;
  v_level    text;
  v_orig     text;
  v_pin_before text;
  v_pin_after  text;
  v_refused  boolean := false;
  v_rows     integer;
  v_distinct integer;
  v_msg      text;
  c_zero constant uuid := '00000000-0000-0000-0000-000000000000'::uuid;
BEGIN
  -- §1 the fixture: one country, two governorates, a district under the first,
  -- and the three levels of one entity_type, each with a different rate.
  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar, name_en) VALUES
    (v_country,  '749LV-C',  NULL,     'country',     '749lv country', '749lv Country'),
    (v_gov1,     '749LV-G1', v_country,'governorate', '749lv g1',      '749lv G1'),
    (v_gov2,     '749LV-G2', v_country,'governorate', '749lv g2',      '749lv G2'),
    (v_district, '749LV-D1', v_gov1,   'district',    '749lv d1',      '749lv D1');

  INSERT INTO public.commission_rates(scope, entity_type, entity_id, rate_pct, set_by, reason) VALUES
    ('governorate', 'merchant', v_gov1,   11, c_zero, '749 level test: the governorate level'),
    ('individual',  'merchant', v_svc_ind, 17, c_zero, '749 level test: the individual level');

  -- The platform level is 749's own seed. If it is absent or has drifted, say so
  -- here rather than let every assertion below fail as a level mismatch.
  SELECT cr.rate_pct INTO v_rate FROM public.commission_rates cr
   WHERE cr.scope = 'platform' AND cr.entity_type = 'merchant' AND cr.entity_id IS NULL;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION '749 level: the platform merchant row 749 seeds is missing, so there is no third level to test';
  END IF;
  IF v_rate <> 3 THEN
    RAISE EXCEPTION '749 level: the seeded platform merchant rate is %, not the 3 the rest of this file distinguishes levels by', v_rate;
  END IF;

  -- The attribution below reads the level off the rate, so the three rates must be
  -- three different numbers. If two levels ever coincide, this file would stop
  -- telling them apart without failing - it would name whichever row the lookup
  -- reached first. Make that a failure here instead of a silent weakening.
  SELECT count(*), count(DISTINCT cr.rate_pct) INTO v_rows, v_distinct
    FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant'
     AND ( (cr.scope = 'platform'    AND cr.entity_id IS NULL)
        OR (cr.scope = 'governorate' AND cr.entity_id = v_gov1)
        OR (cr.scope = 'individual'  AND cr.entity_id = v_svc_ind) );
  IF v_rows <> 3 THEN
    RAISE EXCEPTION '749 level: expected exactly three rows, one per level, and found %', v_rows;
  END IF;
  IF v_distinct <> 3 THEN
    RAISE EXCEPTION '749 level: the three levels must carry three different rates or the attribution means nothing; found % distinct rates across three rows', v_distinct;
  END IF;

  -- §2 individual wins over both others, and the level says so.
  v_rate := public._resolve_commission_rate('merchant', v_svc_ind, v_gov1);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 17 OR v_level IS DISTINCT FROM 'individual' THEN
    RAISE EXCEPTION '749 level: an individual override must answer for its own entity, and the level must be named individual; got rate % from level %',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  -- §3 with no individual override, the governorate answers.
  v_rate := public._resolve_commission_rate('merchant', v_svc_gov, v_gov1);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 11 OR v_level IS DISTINCT FROM 'governorate' THEN
    RAISE EXCEPTION '749 level: with no individual override the governorate must answer, and the level must be named governorate; got rate % from level %',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  -- §4 with neither override, the platform row answers.
  v_rate := public._resolve_commission_rate('merchant', v_svc_plat, v_gov2);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 3 OR v_level IS DISTINCT FROM 'platform' THEN
    RAISE EXCEPTION '749 level: with no override the platform row must answer, and the level must be named platform; got rate % from level %',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  -- §5 the governorate lookup normalises a deeper region to its governorate
  -- ancestor, because users.region_id may be any level of the hierarchy. The
  -- district sits under gov1, which carries the override, so the governorate
  -- level must answer for it.
  v_rate := public._resolve_commission_rate('merchant', v_svc_plat, v_district);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 11 OR v_level IS DISTINCT FROM 'governorate' THEN
    RAISE EXCEPTION '749 level: a district must resolve to its governorate ancestor and take the governorate override; got rate % from level %',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  -- §6 a caller with no region at all still gets the platform answer.
  v_rate := public._resolve_commission_rate('merchant', v_svc_plat, NULL);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 3 OR v_level IS DISTINCT FROM 'platform' THEN
    RAISE EXCEPTION '749 level: with no region the platform row must answer; got rate % from level %',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  -- §7 the assertion can fail, and this is where that is proven rather than
  -- claimed. The resolver is replaced with one whose fallback order is inverted,
  -- platform first. The same fixture that answered 17 must now answer 3 and be
  -- named platform: if it still answers 17, the assertion above is insensitive to
  -- the order and worth nothing. The original body is then put back and compared
  -- byte for byte.
  SELECT prosrc INTO v_orig FROM pg_proc
   WHERE oid = 'public._resolve_commission_rate(text,uuid,uuid)'::regprocedure;
  IF v_orig IS NULL THEN
    RAISE EXCEPTION '749 level: public._resolve_commission_rate(text,uuid,uuid) is missing, so this file tests nothing';
  END IF;
  v_pin_before := md5(v_orig);

  -- Every attribute is restated, because CREATE OR REPLACE resets what the
  -- statement does not say: a body-only replacement would silently drop
  -- SECURITY DEFINER and the pg_temp search_path.
  CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
   RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
   SET search_path TO 'public', 'pg_temp'
  AS $inverted$
  DECLARE v_rate numeric;
  BEGIN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
    IF p_governorate_id IS NOT NULL THEN
      SELECT rate_pct INTO v_rate FROM public.commission_rates
       WHERE scope = 'governorate' AND entity_type = p_entity_type
         AND entity_id = public._region_governorate_id(p_governorate_id);
      IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
    END IF;
    IF p_entity_id IS NOT NULL THEN
      SELECT rate_pct INTO v_rate FROM public.commission_rates
       WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id;
    END IF;
    RETURN v_rate;
  END;
  $inverted$;

  v_rate := public._resolve_commission_rate('merchant', v_svc_ind, v_gov1);
  SELECT cr.scope INTO v_level FROM public.commission_rates cr
   WHERE cr.entity_type = 'merchant' AND cr.rate_pct = v_rate;
  IF v_rate <> 3 OR v_level IS DISTINCT FROM 'platform' THEN
    RAISE EXCEPTION '749 level: with the fallback order inverted the individual override must lose and the platform row must answer, so the assertion in §2 is sensitive to the order; it answered rate % from level % instead',
      v_rate, COALESCE(v_level, 'no level carries that rate');
  END IF;

  EXECUTE format(
    'CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)'
    ' RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER'
    ' SET search_path TO ''public'', ''pg_temp'' AS %L', v_orig);

  SELECT md5(prosrc) INTO v_pin_after FROM pg_proc
   WHERE oid = 'public._resolve_commission_rate(text,uuid,uuid)'::regprocedure;
  IF v_pin_after IS DISTINCT FROM v_pin_before THEN
    RAISE EXCEPTION '749 level: the mutation arm did not restore the resolver byte for byte: % became %',
      v_pin_before, v_pin_after;
  END IF;

  -- §8 the platform row is not a default the code invents: with none present the
  -- resolver refuses and says which entity_type it could not price.
  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant';
  BEGIN
    v_rate := public._resolve_commission_rate('merchant', v_svc_plat, NULL);
  EXCEPTION WHEN others THEN
    v_refused := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '749 level: with no platform row the resolver returned % instead of refusing', v_rate;
  END IF;
  IF v_msg NOT LIKE '749: no platform commission rate for merchant%' THEN
    RAISE EXCEPTION '749 level: the resolver refused for a different reason: %', v_msg;
  END IF;

  RAISE NOTICE '749_commission_rate_level_test: three levels, three answers, each named, and the assertion proven able to fail';
END $$;

SELECT 'PASS: 749_commission_rate_level_test.sql' AS result;
ROLLBACK;
