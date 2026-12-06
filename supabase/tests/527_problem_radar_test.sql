-- Run after migration 527. Fixtures and rows roll back.
-- Radar is owner-only (every RPC refuses others, tables have no client access), levels follow
-- the thresholds, a stuck order shows up with masked data only, thresholds validate.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  oid uuid := gen_random_uuid();
  v jsonb;
  v_err text;
  s text;
  v_val numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(c,c::text||'@example.invalid'),(mo,mo::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,full_name,phone) VALUES
    (ow,ow::text||'@example.invalid','customer','Radar Owner','+201000000001'),
    (c,c::text||'@example.invalid','customer','Sara Customer','+201234567891'),
    (mo,mo::text||'@example.invalid','merchant','Radar Merchant','+201000000003')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET full_name = 'Sara Customer', phone = '+201234567891' WHERE id = c;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (mer, mo, 'Radar Fixture Store', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method,
                            subtotal, total_amount, delivery_address, created_at, updated_at)
    VALUES (oid, c, mer, 'Radar Fixture Store', 'pending', 'pending', 'cash', 50, 65,
            'SECRET STREET 1', now() - interval '30 minutes', now() - interval '30 minutes');

  -- non-owner and anon: every RPC refuses
  FOREACH s IN ARRAY ARRAY['radar_overview(60)', 'radar_drilldown(''order_pending_unconfirmed'')',
                           'radar_set_threshold(''push_failed'',1,2,true)', 'radar_list_rules()',
                           'radar_set_rule(''push_failed'',''code'',''x'',''y'')'] LOOP
    FOREACH v_err IN ARRAY ARRAY[c::text, mo::text] LOOP
      PERFORM set_config('request.jwt.claim.sub', v_err, true);
      PERFORM set_config('role','authenticated',true);
      BEGIN EXECUTE 'SELECT public.' || s; v_err := NULL;
      EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
      IF v_err IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'non-owner not refused on %: %', s, v_err; END IF;
      PERFORM set_config('role','none',true);
    END LOOP;
  END LOOP;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role','anon',true);
  BEGIN PERFORM public.radar_overview(60); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'anon reached radar_overview'; END IF;
  PERFORM set_config('role','none',true);

  -- tables are closed to clients
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM count(*) FROM public.radar_thresholds; v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'client read radar_thresholds'; END IF;
  BEGIN PERFORM count(*) FROM public.radar_rules; v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'client read radar_rules'; END IF;

  -- owner: overview has all 13 seeded signals, each with class/where/action
  v := public.radar_overview(60);
  IF jsonb_array_length(v->'signals') <> 13 THEN RAISE EXCEPTION 'expected 13 signals: %', jsonb_array_length(v->'signals'); END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v->'signals') e
              WHERE e->>'class' IS NULL OR e->>'where' IS NULL OR e->>'suggested_action_en' IS NULL
                 OR e->>'level' NOT IN ('green','amber','red')) THEN
    RAISE EXCEPTION 'signal missing fields';
  END IF;
  BEGIN PERFORM public.radar_overview(7); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_WINDOW' THEN RAISE EXCEPTION 'window not validated: %', v_err; END IF;

  -- the stuck pending order lifts the signal to at least amber with the default thresholds
  SELECT (e->>'value')::numeric INTO v_val FROM jsonb_array_elements(v->'signals') e WHERE e->>'key' = 'order_pending_unconfirmed';
  IF v_val < 1 THEN RAISE EXCEPTION 'stuck order not counted'; END IF;
  PERFORM public.radar_set_threshold('order_pending_unconfirmed', v_val, v_val + 1000, true);
  SELECT e->>'level' INTO s FROM jsonb_array_elements(public.radar_overview(60)->'signals') e WHERE e->>'key' = 'order_pending_unconfirmed';
  IF s <> 'amber' THEN RAISE EXCEPTION 'expected amber, got %', s; END IF;
  PERFORM public.radar_set_threshold('order_pending_unconfirmed', 0, v_val, true);
  SELECT e->>'level' INTO s FROM jsonb_array_elements(public.radar_overview(60)->'signals') e WHERE e->>'key' = 'order_pending_unconfirmed';
  IF s <> 'red' THEN RAISE EXCEPTION 'expected red, got %', s; END IF;
  IF public.radar_overview(60)->>'overall_level' <> 'red' THEN RAISE EXCEPTION 'overall not red'; END IF;
  PERFORM public.radar_set_threshold('order_pending_unconfirmed', 1, 3, false);
  IF (SELECT count(*) FROM jsonb_array_elements(public.radar_overview(60)->'signals') e WHERE e->>'key' = 'order_pending_unconfirmed') <> 0 THEN
    RAISE EXCEPTION 'disabled signal still listed';
  END IF;
  PERFORM public.radar_set_threshold('order_pending_unconfirmed', 1, 3, true);

  -- validation
  BEGIN PERFORM public.radar_set_threshold('order_pending_unconfirmed', 5, 2, true); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_THRESHOLD' THEN RAISE EXCEPTION 'threshold order not validated: %', v_err; END IF;
  BEGIN PERFORM public.radar_set_threshold('nope', 1, 2, true); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'UNKNOWN_SIGNAL' THEN RAISE EXCEPTION 'unknown signal: %', v_err; END IF;
  BEGIN PERFORM public.radar_set_rule('push_failed', 'bogus', 'x', 'y'); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_CLASS' THEN RAISE EXCEPTION 'class not validated: %', v_err; END IF;
  PERFORM public.radar_set_rule('push_failed', 'ux', 'Check wording', U&'\0631\0627\062C\0639', false, true);
  IF (SELECT e->>'class' FROM jsonb_array_elements(public.radar_overview(60)->'signals') e WHERE e->>'key' = 'push_failed') <> 'ux' THEN
    RAISE EXCEPTION 'rule edit not applied';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.audit_log WHERE actor = ow AND action = 'radar_set_threshold') THEN RAISE EXCEPTION 'no audit'; END IF;

  -- drilldown: the order shows with masked data only; every signal drills without error
  v := public.radar_drilldown('order_pending_unconfirmed', 50);
  IF jsonb_array_length(v->'rows') < 1 THEN RAISE EXCEPTION 'drilldown empty'; END IF;
  IF v::text LIKE '%SECRET STREET%' OR v::text LIKE '%1234567891%' OR v::text LIKE '%+2012%' THEN
    RAISE EXCEPTION 'drilldown leaks address or phone: %', v;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'rows') r
                  WHERE r->>'ref' = left(oid::text, 8) AND r->>'phone_tail' = '891' AND r->>'customer_first_name' = 'Sara') THEN
    RAISE EXCEPTION 'drilldown row wrong: %', v;
  END IF;
  FOR s IN SELECT e->>'key' FROM jsonb_array_elements(public.radar_overview(60)->'signals') e LOOP
    PERFORM public.radar_drilldown(s, 5, 15);
  END LOOP;
  BEGIN PERFORM public.radar_drilldown('nope'); v_err := NULL; EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'UNKNOWN_SIGNAL' THEN RAISE EXCEPTION 'drilldown unknown signal: %', v_err; END IF;
END $$;
SELECT 'PASS: 527_problem_radar_test.sql' AS result;
ROLLBACK;
