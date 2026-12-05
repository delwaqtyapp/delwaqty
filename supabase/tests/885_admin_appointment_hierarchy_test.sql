-- Run after migration 885. Fixtures rolled back.
-- Proves the appointing hierarchy: nobody without ADMIN_ASSIGN, never a target at
-- the actor's own level or above (lateral and upward are the same refusal), never
-- outside the actor's own region, and the allowed case writes its audit row.
-- The owner keeps everything.
BEGIN;

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.as_super() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'RESET ROLE';
END $f$;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text, msg_part text)
RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    IF position(msg_part in SQLERRM) = 0 THEN
      RAISE EXCEPTION 'wrong message for %: got %, expected to contain %', label, SQLERRM, msg_part;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();  -- owner
  gz  uuid := gen_random_uuid();  -- governorate admin, ADMIN_ASSIGN
  cx  uuid := gen_random_uuid();  -- center admin, ADMIN_ASSIGN
  vl  uuid := gen_random_uuid();  -- village admin, ADMIN_ASSIGN
  ng  uuid := gen_random_uuid();  -- admin with no ADMIN_ASSIGN
  t1  uuid := gen_random_uuid();  -- target inside the governorate
  t2  uuid := gen_random_uuid();  -- target inside the other governorate
  t3  uuid := gen_random_uuid();  -- target for the owner case
  ctry uuid := gen_random_uuid();
  gz1  uuid := gen_random_uuid();
  gz2  uuid := gen_random_uuid();
  c1   uuid := gen_random_uuid();
  c2   uuid := gen_random_uuid();
  v1   uuid := gen_random_uuid();
  v_audit int;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id) VALUES
    (ctry, 'T885-CO', 'country',     'اختبار 885', NULL),
    (gz1,  'T885-G1', 'governorate', 'محافظة ١',   ctry),
    (gz2,  'T885-G2', 'governorate', 'محافظة ٢',   ctry),
    (c1,   'T885-C1', 'city',        'مدينة ١',    gz1),
    (c2,   'T885-C2', 'city',        'مدينة ٢',    gz2),
    (v1,   'T885-V1', 'village',     'قرية ١',     c1);

  INSERT INTO auth.users(id, email)
    SELECT x, x::text || '@example.invalid'
      FROM unnest(ARRAY[o, gz, cx, vl, ng, t1, t2, t3]) x;
  -- handle_new_user has already made every row a customer: the role is set after
  -- the insert, never inside it.
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin', account_status = 'active'
   WHERE id IN (gz, cx, vl, ng);
  UPDATE public.users SET role = 'admin', account_status = 'active'
   WHERE id IN (t1, t2, t3);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (gz, o, true, o), (cx, gz, true, o), (vl, cx, true, o), (ng, gz, true, o),
           (t1, gz, true, o);

  -- the actors sit in their own region; the targets sit where the case needs them
  INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope) VALUES
    (gz, gz1, o, 'descendants'), (cx, c1, o, 'descendants'),
    (vl, v1, o, 'descendants'),  (ng, gz1, o, 'descendants'),
    (t1, c1, o, 'self'), (t2, c2, o, 'self'), (t3, c2, o, 'self');

  -- one code per action: the code each wrapper's own exec demands
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by) VALUES
    (gz, 'ADMIN_REGION_ASSIGN', o), (cx, 'ADMIN_REGION_ASSIGN', o),
    (vl, 'ADMIN_REGION_ASSIGN', o), (vl, 'ADMIN_CREATE', o);

  -- 1. no permission: an admin without ADMIN_ASSIGN cannot appoint anyone
  PERFORM pg_temp.as_uid(ng);
  PERFORM pg_temp.must_fail(
    'SELECT public.assign_admin_region('||quote_literal(t1::text)||'::uuid, '
      ||quote_literal(v1::text)||'::uuid, ''self'')',
    '885 no permission', '42501', 'APPOINT_NO_PERMISSION');

  -- 2. upward: a village admin cannot appoint into a center
  PERFORM pg_temp.as_uid(vl);
  PERFORM pg_temp.must_fail(
    'SELECT public.assign_admin_region('||quote_literal(t1::text)||'::uuid, '
      ||quote_literal(c1::text)||'::uuid, ''self'')',
    '885 upward', 'P0001', 'APPOINT_NOT_BELOW');

  -- 3. lateral: a center admin cannot appoint into his own level
  PERFORM pg_temp.as_uid(cx);
  PERFORM pg_temp.must_fail(
    'SELECT public.assign_admin_region('||quote_literal(t2::text)||'::uuid, '
      ||quote_literal(c2::text)||'::uuid, ''self'')',
    '885 lateral', 'P0001', 'APPOINT_NOT_BELOW');

  -- 4. cross-region: a Giza governorate admin cannot appoint inside the other one
  PERFORM pg_temp.as_uid(gz);
  PERFORM pg_temp.must_fail(
    'SELECT public.assign_admin_region('||quote_literal(t2::text)||'::uuid, '
      ||quote_literal(c2::text)||'::uuid, ''self'')',
    '885 cross-region', 'P0001', 'APPOINT_OUTSIDE_REGION');

  -- 5. a second wrapper obeys the same gate: create_admin_account is not a way round it
  PERFORM pg_temp.as_uid(vl);
  PERFORM pg_temp.must_fail(
    'SELECT public.create_admin_account('||quote_literal(t1::text)||'::uuid, NULL, '
      ||quote_literal(v1::text)||'::uuid, ''self'')',
    '885 create_admin_account', 'P0001', 'APPOINT_NOT_BELOW');

  -- 6. allowed: the governorate admin appoints a center inside his governorate
  PERFORM pg_temp.as_uid(gz);
  PERFORM public.assign_admin_region(t1, c1, 'self');
  PERFORM pg_temp.as_super();
  IF NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a
                  WHERE a.admin_id = t1 AND a.region_id = c1) THEN
    RAISE EXCEPTION '885 allowed: the assignment was not written';
  END IF;
  SELECT count(*) INTO v_audit FROM public.audit_log
   WHERE action = 'ADMIN_APPOINTED' AND resource_id = t1::text
     AND after ->> 'level' = 'center' AND after ->> 'region' = c1::text
     AND after ->> 'actor' = gz::text;
  IF v_audit <> 1 THEN
    RAISE EXCEPTION '885 allowed: expected one appointment row naming actor, target, level and region, got %', v_audit;
  END IF;

  -- 7. the owner keeps everything, including outside his own assignments
  PERFORM pg_temp.as_uid(o);
  PERFORM public.assign_admin_region(t3, gz2, 'self');
  PERFORM pg_temp.as_super();
  IF NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a
                  WHERE a.admin_id = t3 AND a.region_id = gz2) THEN
    RAISE EXCEPTION '885 owner: the owner must still be able to appoint anywhere';
  END IF;

  -- 8. the gate does not replace the legacy tree rule: an admin with ADMIN_ASSIGN,
  --    appointing a strictly lower target inside his own region, who is not his
  --    subordinate, still gets the legacy refusal - and leaves no assignment behind.
  PERFORM pg_temp.as_uid(cx);
  PERFORM pg_temp.must_fail(
    'SELECT public.assign_admin_region('||quote_literal(t1::text)||'::uuid, '
      ||quote_literal(v1::text)||'::uuid, ''self'')',
    '885 not my subordinate', 'P0001', 'Not authorized for this admin');
  PERFORM pg_temp.as_super();
  IF EXISTS (SELECT 1 FROM public.admin_region_assignments a
              WHERE a.admin_id = t1 AND a.region_id = v1) THEN
    RAISE EXCEPTION '885 not my subordinate: a refused appointment must not write the assignment';
  END IF;

  -- 9. the gate asks the action's own code, not a generic one: cx holds
  --    ADMIN_REGION_ASSIGN and still cannot create an admin.
  PERFORM pg_temp.as_uid(cx);
  PERFORM pg_temp.must_fail(
    'SELECT public.create_admin_account('||quote_literal(t1::text)||'::uuid, NULL, '
      ||quote_literal(v1::text)||'::uuid, ''self'')',
    '885 wrong code', '42501', 'APPOINT_NO_PERMISSION');

  RAISE NOTICE '885 appointment hierarchy: all assertions passed';
END $$;

ROLLBACK;
