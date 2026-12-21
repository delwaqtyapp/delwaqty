-- 1397: a guard against a NULL column must refuse the NULL row, by name.
--
-- `NULL <> 'x'` is NULL, not true, and an IF whose condition is NULL does not fire. A guard
-- written as `IF o.driver_id <> v_d THEN return NOT_FOUND` therefore passes for every row
-- whose driver_id is NULL - which is exactly the row it was written to stop. 1397 fixes the
-- five live instances (driver_reserve_for_order, driver_accept_batch,
-- captain_confirm_trip_start, and both comparisons in captain_confirm_delivery_code); this
-- file is the part that stops the next one, in three layers:
--
--   1. BEHAVIOUR. Seeded orders and batches with a NULL driver_id are put to the four
--      functions and must be refused by name (NOT_FOUND / TOKEN_INVALID), with nothing
--      moved. Run against a pre-1397 database these worlds fail: the bare guard does not
--      fire, so each call proceeds past it and answers something else - a gate code, or
--      ok=true. That is what makes them red worlds rather than assertions about text: a
--      reinstall of any of the four bodies with `<>`, in any shape that lets NULL through,
--      fails here by the function's own answer. The green worlds beside them assert the
--      ordinary paths are unchanged: the assigned captain passes each guard, the right
--      delivery code still confirms, a wrong code still counts an attempt, and an order
--      with no code set still answers NO_CODE.
--
--   2. THE SEMANTICS, in one place. The bare guard expression with a NULL operand does not
--      fire and the IS DISTINCT FROM form does. If a future reader doubts the worlds above
--      are testing the defect and not a fixture accident, this is the defect with the
--      fixtures removed.
--
--   3. THE RATCHET. Every public body is scanned for a bare `<>` against a column the
--      catalogue says is nullable, resolving each `alias.column` to its table through the
--      body's own FROM/JOIN clauses and its SELECT ... INTO rowtype targets. The INTO
--      branch is 1397's addition to 1344's scan: the four functions fixed here read their
--      rows with `SELECT * INTO o FROM public.orders`, so a FROM/JOIN-only resolution
--      counted their comparisons as unresolvable and the baseline could not witness their
--      fix. With both branches the offender set is compared against
--      tool/null_comparison_baseline.txt (the array below is the enforcer; the file is the
--      generated review copy) and fails in the three directions that matter: a new
--      offender, a stale entry, or one of the four 1397 fixed reappearing.
--
-- NULLABILITY COMES FROM THE CATALOGUE, NOT FROM THE COLUMN'S NAME. `ob.driver_id <> v_d`
-- against driver_obligations, whose driver_id is NOT NULL, cannot evaluate to NULL and is
-- not reported, while the same column name on orders is. A check that reds on correct code
-- gets switched off, and then it protects nothing. A reference whose alias resolves to no
-- table in public is counted and raised as a NOTICE, never called a defect: its
-- nullability cannot be established from the catalogue.
--
-- Everything rolls back.
BEGIN;

-- ─── scan machinery (pg_temp: cannot outlive the file) ────────────────────
CREATE FUNCTION pg_temp.null_cmp_resolve(p_prosrc text, p_alias text) RETURNS oid
LANGUAGE plpgsql SET search_path TO 'public' AS $f$
DECLARE
  v_tbl oid;
BEGIN
  SELECT c.oid INTO v_tbl
    FROM regexp_matches(p_prosrc,
           '(?i)(?:from|join)[[:space:]]+(?:public\.)?([a-z_][a-z0-9_]*)[[:space:]]+(?:as[[:space:]]+)?([a-z_][a-z0-9_]*)',
           'g') AS m
    JOIN pg_class c ON c.relname = m[1] AND c.relnamespace = 'public'::regnamespace
   WHERE lower(m[2]) = lower(p_alias)
   LIMIT 1;
  IF v_tbl IS NOT NULL THEN
    RETURN v_tbl;
  END IF;
  -- SELECT * INTO <alias> FROM <table>: the rowtype-target shape the four 1397
  -- functions use, invisible to the FROM/JOIN branch above.
  SELECT c.oid INTO v_tbl
    FROM regexp_matches(p_prosrc,
           '(?i)into[[:space:]]+([a-z_][a-z0-9_]*)[[:space:]]+from[[:space:]]+(?:public\.)?([a-z_][a-z0-9_]*)',
           'g') AS m
    JOIN pg_class c ON c.relname = m[2] AND c.relnamespace = 'public'::regnamespace
   WHERE lower(m[1]) = lower(p_alias)
   LIMIT 1;
  RETURN v_tbl;
END
$f$;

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
    v_tbl := pg_temp.null_cmp_resolve(p_prosrc, v_ref.alias);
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
  mo uuid := gen_random_uuid();          -- merchant owner
  du uuid := gen_random_uuid();          -- captain A's user
  dx uuid := gen_random_uuid();          -- captain B's user
  cu uuid := gen_random_uuid();          -- customer
  dr uuid := gen_random_uuid();          -- captain A
  dr2 uuid := gen_random_uuid();         -- captain B
  m1 uuid := gen_random_uuid();
  o_null uuid := gen_random_uuid();      -- no captain assigned, code set
  o_own uuid := gen_random_uuid();       -- captain A's, code set
  o_other uuid := gen_random_uuid();     -- captain B's, code set
  o_wrong uuid := gen_random_uuid();     -- captain A's, for the wrong-code world
  o_nocode uuid := gen_random_uuid();    -- captain A's, no code set
  b_null uuid := gen_random_uuid();      -- batch with no captain assigned
  b_own uuid := gen_random_uuid();       -- captain A's batch
  b_other uuid := gen_random_uuid();     -- captain B's batch
  v jsonb;
  st text;
  n integer;
  used timestamptz;
  v_rec        record;
  v_off        text[];
  v_offenders  text[] := ARRAY[]::text[];
  v_unresolved text[] := ARRAY[]::text[];
  v_alias      record;
  v_scan       integer;
  v_off_sigs   text[] := ARRAY[]::text[];
  v_known      text[] := ARRAY[
    '_cashier_actor(uuid,text,uuid,text,boolean)',
    'accept_order(uuid,uuid)',
    'assign_order_manual(uuid,uuid,uuid,text)',
    'cashier_license_validate(text,text)',
    'cashier_sync_push(uuid,jsonb,uuid,text)',
    'decide_approval_request(uuid,text,text)',
    'dispatch_order(uuid,uuid)',
    'get_merchant_deliveries(uuid,text)',
    'get_support_room_contact(uuid)',
    'merchant_stop_remittance(uuid,numeric,text,text,uuid)',
    'nearby_merchants(numeric,numeric,integer)',
    'pos_void_sale(uuid,text)',
    'staff_admin_mark_password_rotated(uuid,uuid)'
  ];
  v_new_off    text[];
  v_stale      text[];
BEGIN
  -- ── 2. the semantics, with the fixtures removed ─────────────────────────
  ASSERT (NULL::uuid <> gen_random_uuid()) IS NULL,
    '1397: a bare <> against NULL must evaluate to NULL - if this fails the defect class is gone and the worlds below mean something else';
  ASSERT (NULL::text <> '139701') IS NULL,
    '1397: a bare <> against a NULL text must evaluate to NULL';
  ASSERT (NULL::uuid IS DISTINCT FROM gen_random_uuid()) IS TRUE,
    '1397: IS DISTINCT FROM must fire on a NULL uuid';
  ASSERT (NULL::text IS DISTINCT FROM '139701') IS TRUE,
    '1397: IS DISTINCT FROM must fire on a NULL text';
  ASSERT (gen_random_uuid() IS DISTINCT FROM gen_random_uuid()) IS TRUE,
    '1397: IS DISTINCT FROM must still fire on two different non-null values';
  ASSERT ('139701'::text IS DISTINCT FROM '139701') IS FALSE,
    '1397: IS DISTINCT FROM must not fire on equal non-null values';

  -- ── fixtures ─────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,dx,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1397 fixture',
           '+2010997'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,dx,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1397 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr,  du, '1397 captain A', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now()),
           (dr2, dx, '1397 captain B', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.02000000, 31.02000000, now());

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount,
                            delivery_code)
    VALUES (o_null,   cu, m1, '1397 shop', NULL, 'ready',      'pending', 'cash', 100, 20, 120, '139701'),
           (o_own,    cu, m1, '1397 shop', dr,   'delivering', 'paid',    'cash', 100, 20, 120, '139702'),
           (o_other,  cu, m1, '1397 shop', dr2,  'delivering', 'paid',    'cash', 100, 20, 120, '139703'),
           (o_wrong,  cu, m1, '1397 shop', dr,   'delivering', 'paid',    'cash', 100, 20, 120, '139704'),
           (o_nocode, cu, m1, '1397 shop', dr,   'delivering', 'paid',    'cash', 100, 20, 120, NULL);

  INSERT INTO public.delivery_batches(id, merchant_id, driver_id, status)
    VALUES (b_null,  m1, NULL, 'assigned'),
           (b_own,   m1, dr,   'assigned'),
           (b_other, m1, dr2,  'assigned');
  INSERT INTO public.merchant_trip_tokens(id, merchant_id, batch_id, token, expires_at, created_by)
    VALUES (gen_random_uuid(), m1, b_null,  '1397-token-null',  now() + interval '1 hour', mo),
           (gen_random_uuid(), m1, b_own,   '1397-token-own',   now() + interval '1 hour', mo),
           (gen_random_uuid(), m1, b_other, '1397-token-other', now() + interval '1 hour', mo);

  -- ── 1a. red worlds: the NULL row is refused, by name, and nothing moves ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v := public.driver_reserve_for_order(o_null);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: driver_reserve_for_order must refuse an order with no captain assigned, got '||v::text;

  v := public.driver_accept_batch(b_null);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: driver_accept_batch must refuse a batch with no captain assigned, got '||v::text;

  v := public.captain_confirm_trip_start('1397-token-null', ARRAY[]::uuid[]);
  ASSERT (v->>'code') = 'TOKEN_INVALID',
    '1397: captain_confirm_trip_start must refuse a batch with no captain assigned, got '||v::text;

  v := public.captain_confirm_delivery_code(o_null, '139701');
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: captain_confirm_delivery_code must refuse an order with no captain assigned even with the right code, got '||v::text;

  PERFORM set_config('role', 'none', true);

  SELECT used_at INTO used FROM public.merchant_trip_tokens WHERE token = '1397-token-null';
  ASSERT used IS NULL, '1397: the refused trip start consumed the token';
  SELECT status INTO st FROM public.delivery_batches WHERE id = b_null;
  ASSERT st = 'assigned', '1397: the refused trip start moved the batch, status '||coalesce(st,'null');
  SELECT delivery_code_used_at INTO used FROM public.orders WHERE id = o_null;
  ASSERT used IS NULL, '1397: the refused delivery code was consumed';

  -- ── 1b. another captain's rows are refused exactly as before ────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v := public.driver_reserve_for_order(o_other);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: driver_reserve_for_order must refuse another captain''s order, got '||v::text;
  v := public.driver_accept_batch(b_other);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: driver_accept_batch must refuse another captain''s batch, got '||v::text;
  v := public.captain_confirm_trip_start('1397-token-other', ARRAY[]::uuid[]);
  ASSERT (v->>'code') = 'TOKEN_INVALID',
    '1397: captain_confirm_trip_start must refuse another captain''s batch, got '||v::text;
  v := public.captain_confirm_delivery_code(o_other, '139703');
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1397: captain_confirm_delivery_code must refuse another captain''s order, got '||v::text;

  -- ── 1c. green worlds: the assigned captain's paths are unchanged ────────
  v := public.driver_reserve_for_order(o_own);
  ASSERT v IS NOT NULL AND (v->>'code') IS DISTINCT FROM 'NOT_FOUND',
    '1397: driver_reserve_for_order must let the assigned captain past the ownership guard, got '||v::text;

  v := public.driver_accept_batch(b_own);
  ASSERT v IS NOT NULL AND (v->>'code') IS DISTINCT FROM 'NOT_FOUND',
    '1397: driver_accept_batch must let the assigned captain past the ownership guard, got '||v::text;

  v := public.captain_confirm_trip_start('1397-token-own', ARRAY[]::uuid[]);
  ASSERT COALESCE((v->>'ok')::boolean, false),
    '1397: captain_confirm_trip_start must still start the assigned captain''s trip, got '||v::text;

  v := public.captain_confirm_delivery_code(o_own, '139702');
  ASSERT COALESCE((v->>'ok')::boolean, false),
    '1397: the right delivery code must still confirm, got '||v::text;

  v := public.captain_confirm_delivery_code(o_wrong, '000000');
  ASSERT (v->>'code') = 'INVALID_CODE',
    '1397: a wrong delivery code must still count an attempt, got '||v::text;

  v := public.captain_confirm_delivery_code(o_nocode, '139705');
  ASSERT (v->>'code') = 'NO_CODE',
    '1397: an order with no code set must still answer NO_CODE, got '||v::text;

  PERFORM set_config('role', 'none', true);

  SELECT status INTO st FROM public.delivery_batches WHERE id = b_own;
  ASSERT st = 'delivering', '1397: the started trip did not move its batch, status '||coalesce(st,'null');
  SELECT delivery_code_used_at INTO used FROM public.orders WHERE id = o_own;
  ASSERT used IS NOT NULL, '1397: the confirmed delivery code was not consumed';
  SELECT delivery_code_attempts INTO n FROM public.orders WHERE id = o_wrong;
  ASSERT n = 1, '1397: the wrong code counted '||coalesce(n::text,'null')||' attempt(s), not 1';

  -- ── 3. the ratchet ───────────────────────────────────────────────────────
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
    FOR v_alias IN
      SELECT m[1] AS alias, m[2] AS col
        FROM regexp_matches(v_rec.prosrc,
               '(?i)([a-z_][a-z0-9_]*)\.([a-z_][a-z0-9_]*)[[:space:]]*<>', 'g') AS m
    LOOP
      IF pg_temp.null_cmp_resolve(v_rec.prosrc, v_alias.alias) IS NULL THEN
        v_unresolved := v_unresolved || format('%s: %s.%s', v_rec.sig, v_alias.alias, v_alias.col);
      END IF;
    END LOOP;
  END LOOP;

  IF coalesce(array_length(v_unresolved, 1), 0) > 0 THEN
    RAISE NOTICE '1397: % comparison(s) compare through an alias this scan could not resolve to a table in public, so their nullability is unknown and they are not reported as defects: %',
      array_length(v_unresolved, 1), array_to_string(v_unresolved, ', ');
  END IF;

  SELECT array_agg(x) INTO v_new_off FROM unnest(v_off_sigs) x WHERE x <> ALL(v_known);
  SELECT array_agg(x) INTO v_stale   FROM unnest(v_known) x WHERE x <> ALL(v_off_sigs);

  IF coalesce(array_length(v_new_off, 1), 0) > 0 THEN
    RAISE EXCEPTION '1397: % function(s) compare a nullable column with a bare <>, which is NULL and never true, so the guard does not fire on the NULL row, and they are not on the known list: % (full offender set: %)',
      array_length(v_new_off, 1), array_to_string(v_new_off, ', '), array_to_string(v_offenders, ', ');
  END IF;

  IF coalesce(array_length(v_stale, 1), 0) > 0 THEN
    RAISE EXCEPTION '1397: % signature(s) are on tool/null_comparison_baseline.txt and no longer compare a nullable column with <>, so the entry is stale and the work list is wrong: %. Remove the line in the change that fixed it. (full offender set: %)',
      array_length(v_stale, 1), array_to_string(v_stale, ', '), array_to_string(v_offenders, ', ');
  END IF;

  RAISE NOTICE '1397: % function(s) compare a nullable column with a bare <>, all of them on the known list, which is a work list and not a settlement: %',
    coalesce(array_length(v_off_sigs, 1), 0), array_to_string(v_offenders, ', ');

  -- None of the four 1397 fixed may appear in the offender set at all.
  IF EXISTS (SELECT 1 FROM unnest(v_off_sigs) x
              WHERE x IN ('driver_reserve_for_order(uuid)', 'driver_accept_batch(uuid)',
                          'captain_confirm_trip_start(text,uuid[])',
                          'captain_confirm_delivery_code(uuid,text)')) THEN
    RAISE EXCEPTION '1397: a function this migration fixed is comparing a nullable column with a bare <> again: %',
      array_to_string(v_off_sigs, ', ');
  END IF;

  -- The scan has to be able to fail, in each of its branches. A regex that matches nothing
  -- passes every file it is pointed at.
  v_scan := coalesce(array_length(pg_temp.null_cmp_offenders(
    'DECLARE v_d uuid; BEGIN IF NOT FOUND OR o.driver_id <> v_d THEN RETURN NULL; END IF; '
    || 'PERFORM 1 FROM public.orders o; END'), 1), 0);
  ASSERT v_scan = 1,
    format('1397: the scan does not recognise a known offender through a FROM alias, so a clean result means nothing (found %s)', v_scan);

  v_scan := coalesce(array_length(pg_temp.null_cmp_offenders(
    'DECLARE o public.orders%ROWTYPE; v_d uuid; BEGIN SELECT * INTO o FROM public.orders WHERE id = v_d; '
    || 'IF NOT FOUND OR o.driver_id <> v_d THEN RETURN NULL; END IF; END'), 1), 0);
  ASSERT v_scan = 1,
    format('1397: the scan does not recognise a known offender through an INTO rowtype target - the shape the four fixed functions use (found %s)', v_scan);

  v_scan := coalesce(array_length(pg_temp.null_cmp_offenders(
    'DECLARE v_d uuid; BEGIN IF NOT FOUND OR ob.driver_id <> v_d THEN RETURN NULL; END IF; '
    || 'PERFORM 1 FROM public.driver_obligations ob; END'), 1), 0);
  ASSERT v_scan = 0,
    format('1397: the scan reports driver_obligations.driver_id, which is NOT NULL - it is classifying by column name, not by the catalogue (found %s)', v_scan);

  RAISE NOTICE '1397 test: all assertions passed';
END
$t$;

ROLLBACK;
