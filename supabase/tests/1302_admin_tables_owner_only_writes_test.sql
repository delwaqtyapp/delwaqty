-- 1302: a country admin cannot write the three admin tables, and reads only
-- the rows under their own roots.
--
-- 367:29-32 predicated all three tables on `_is_country_admin_uid(auth.uid())`
-- in USING and WITH CHECK. That reads the caller and never the row, so it
-- granted every row of every table it guarded, including
-- admin_region_assignments - the table that produces the predicate. A country
-- admin of root A could therefore insert a `descendants` assignment on root B
-- and widen their own scope by writing to the table that defines it.
--
-- What this asserts, in the two halves 1239 established for this series:
--
--   1. THE OBJECT, from the catalog: on each of the three tables, every policy
--      that can write (ALL, INSERT, UPDATE, DELETE) reads `_is_owner_uid` in
--      its qual and in its check, the three permissive "admin all" policies are
--      gone, and the three owner policies exist. This is the half that fails on
--      the next commit that adds a write policy reading only the caller.
--
--   2. THE OUTCOME, as a real country admin of a real root. The insert of a
--      descendants assignment on a second root is refused with 42501 and a
--      row-level-security message; the UPDATE and the DELETE of another
--      admin's management row affect zero rows (RLS filters the row out, so
--      these two do not raise - asserting an exception here would assert the
--      wrong thing); the self-grant into admin_permission_grants is refused;
--      and the reads are scoped to the rows under the caller's root while the
--      root-B rows stay invisible.
--
-- The three premises are asserted before any refusal, so a later swap of the
-- helpers cannot make this file pass by making the caller not a country admin:
-- `_is_country_admin_uid` must be true for the fixture, `_region_in_scope` must
-- be true for the child region and false for the other root, and
-- `authenticated` must still hold INSERT/UPDATE/DELETE on the three tables -
-- without that last one a refusal could be a privilege denial wearing the
-- policy's clothes, and the row-level-security message check below is what
-- separates them. The nine grants are read for `authenticated` only: baseline
-- 20135-20226 grants it all nine explicitly, while what `anon` holds comes from
-- default privileges and is not this file's subject.
--
-- The owner half is the other side: the owner inserts, updates, sees all four
-- assignment rows and all three grants, and the update reports one row rather
-- than zero, so a policy that refused everyone would be caught here.
--
-- Failures are collected rather than thrown one at a time, so one run reports
-- every broken check. Rolled back. Fixtures are named zz1302w so nothing
-- collides.

BEGIN;

DO $$
DECLARE
  v_orig    text := current_user;
  v_owner   uuid := gen_random_uuid();
  v_admin1  uuid := gen_random_uuid();
  v_admin2  uuid := gen_random_uuid();
  v_region_a  uuid := gen_random_uuid();
  v_region_a1 uuid := gen_random_uuid();
  v_region_b  uuid := gen_random_uuid();
  v_state   text;
  v_err     text;
  v_rows    bigint;
  v_seen    bigint;
  v_bool    boolean;
  v_bad     text;
  v_fail    text[] := '{}';
BEGIN
  -- ── fixtures, as the connecting role ───────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,  v_owner::text  || '@zz1302w.invalid'),
    (v_admin1, v_admin1::text || '@zz1302w.invalid'),
    (v_admin2, v_admin2::text || '@zz1302w.invalid')
    ON CONFLICT DO NOTHING;

  INSERT INTO public.users(id, email, role) VALUES
    (v_owner,  v_owner::text  || '@zz1302w.invalid', 'owner'),
    (v_admin1, v_admin1::text || '@zz1302w.invalid', 'admin'),
    (v_admin2, v_admin2::text || '@zz1302w.invalid', 'admin');

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_a,  'zz1302w-a',  'governorate', 'zz1302w A',  'zz1302w A',  NULL),
    (v_region_a1, 'zz1302w-a1', 'center',      'zz1302w A1', 'zz1302w A1', v_region_a),
    (v_region_b,  'zz1302w-b',  'governorate', 'zz1302w B',  'zz1302w B',  NULL);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin1, v_owner, true, v_owner),
    (v_admin2, v_owner, true, v_owner);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin1, v_region_a,  'descendants', v_owner),
    (v_admin2, v_region_a1, 'descendants', v_owner),
    (v_admin2, v_region_b,  'descendants', v_owner);

  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin2, 'MEMBER_VIEW', v_owner, v_region_a1),
    (v_admin2, 'ORDER_VIEW',  v_owner, v_region_b),
    (v_admin2, 'DRIVER_VIEW', v_owner, NULL);

  -- ── half 1: the object, from the catalog ───────────────────────────────────
  SELECT string_agg(format('%s.%s (%s) reads %s / %s', p.tablename, p.policyname, p.cmd,
                           coalesce(p.qual, '<none>'), coalesce(p.with_check, '<none>')), ' | ')
    INTO v_bad
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND p.cmd IN ('ALL','INSERT','UPDATE','DELETE')
     AND (
       (p.qual IS NOT NULL AND p.qual NOT LIKE '%_is_owner_uid%')
       OR (p.with_check IS NOT NULL AND p.with_check NOT LIKE '%_is_owner_uid%')
     );
  IF v_bad IS NOT NULL THEN
    v_fail := v_fail || format('1302: a write policy on an admin table does not read the owner: %s', v_bad);
  END IF;

  SELECT string_agg(p.tablename || '.' || p.policyname, ', ') INTO v_bad
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.policyname IN ('admin_management admin all',
                          'admin_permission_grants admin all',
                          'admin_region_assignments admin all');
  IF v_bad IS NOT NULL THEN
    v_fail := v_fail || format('1302: the permissive caller-only policies are still there: %s', v_bad);
  END IF;

  SELECT count(*) INTO v_seen
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND p.policyname = p.tablename || ' owner all';
  IF v_seen <> 3 THEN
    v_fail := v_fail || format('1302: %s owner policies on the three tables, expected 3', v_seen);
  END IF;

  SELECT count(*) INTO v_seen
    FROM unnest(ARRAY['authenticated']) r
    CROSS JOIN unnest(ARRAY['INSERT','UPDATE','DELETE']) v
    CROSS JOIN unnest(ARRAY['public.admin_management',
                            'public.admin_permission_grants',
                            'public.admin_region_assignments']) t
   WHERE has_table_privilege(r, t, v);
  IF v_seen <> 9 THEN
    v_fail := v_fail || format('1302: authenticated holds %s of 9 write privileges on the three tables (baseline 20135-20226 grants all nine). A refusal below would then be a privilege denial, not the policy, and this file would be measuring the wrong thing', v_seen);
  END IF;

  -- ── half 2: as the country admin of root A ─────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_admin1::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- premises first: a refusal below only means something if these hold
  SELECT public._is_country_admin_uid(auth.uid()) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1302: premise failed - the fixture is not a country admin, so every refusal below proves nothing';
  END IF;
  SELECT public._region_in_scope(auth.uid(), v_region_a1) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1302: premise failed - the child region is not in the fixture admin''s scope, so the read half would pass by hiding everything';
  END IF;
  SELECT public._region_in_scope(auth.uid(), v_region_b) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || '1302: premise failed - the other root is already in scope, so the scoping is not what this file is testing';
  END IF;

  -- the widening move: a descendants assignment on a second root, for themselves
  v_state := NULL; v_err := NULL;
  BEGIN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin1, v_region_b, 'descendants', v_admin1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1302: a country admin of root A could INSERT a descendants assignment on root B (state %s, error %s) - that is the widening path this file exists to close',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%row-level security%' THEN
    v_fail := v_fail || format('1302: the insert was refused, but not by the policy (%s) - a privilege refusal here would hide a missing policy', v_err);
  END IF;

  -- the self-grant: giving themselves a permission row
  v_state := NULL; v_err := NULL;
  BEGIN
    INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (v_admin1, 'ADMIN_ROLE_ASSIGN', v_admin1, NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1302: a country admin could INSERT a permission grant for themselves (state %s, error %s)',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%row-level security%' THEN
    v_fail := v_fail || format('1302: the self-grant was refused, but not by the policy (%s)', v_err);
  END IF;

  -- the management row: RLS filters it out, so the statement must affect zero
  -- rows rather than raise, and the row must still be there afterwards
  v_state := NULL; v_rows := -1;
  BEGIN
    UPDATE public.admin_management SET is_active = false WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the UPDATE on admin_management raised %s (%s) instead of updating zero rows - if RLS raises here, the table is being refused by a different mechanism than the one this file installs', v_state, v_err);
  ELSIF v_rows <> 0 THEN
    v_fail := v_fail || format('1302: a country admin could UPDATE another admin''s management row (%s rows)', v_rows);
  END IF;

  v_state := NULL; v_rows := -1;
  BEGIN
    DELETE FROM public.admin_management WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the DELETE on admin_management raised %s (%s)', v_state, v_err);
  ELSIF v_rows <> 0 THEN
    v_fail := v_fail || format('1302: a country admin could DELETE another admin''s management row (%s rows)', v_rows);
  END IF;

  -- reads: the rows under root A, and nothing else
  SELECT count(*) INTO v_seen FROM public.admin_region_assignments;
  IF v_seen <> 2 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s assignment rows, expected 2 (their own root-A row and the root-A child row) - root B must not be visible', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_region_assignments WHERE region_id = v_region_b;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1302: a country admin of root A can read %s assignment rows on root B', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_permission_grants;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s grant rows, expected 1 (the root-A child row); root B and the unscoped row must not be visible', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_management;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s management rows, expected 1 (their own self-read)', v_seen);
  END IF;

  -- ── half 3: the owner does all of it ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_state := NULL;
  BEGIN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_owner, v_region_b, 'descendants', v_owner);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the owner could not INSERT an assignment (state %s, error %s) - a policy that refuses everyone would pass every assertion above', v_state, v_err);
  END IF;

  v_state := NULL; v_rows := -1;
  BEGIN
    UPDATE public.admin_management SET is_active = true WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the owner could not UPDATE admin_management (state %s, error %s)', v_state, v_err);
  ELSIF v_rows <> 1 THEN
    v_fail := v_fail || format('1302: the owner''s UPDATE affected %s rows, expected 1', v_rows);
  END IF;

  SELECT count(*) INTO v_seen FROM public.admin_region_assignments;
  IF v_seen <> 4 THEN
    v_fail := v_fail || format('1302: the owner sees %s assignment rows, expected 4', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_permission_grants;
  IF v_seen <> 3 THEN
    v_fail := v_fail || format('1302: the owner sees %s grant rows, expected 3', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_management;
  IF v_seen <> 2 THEN
    v_fail := v_fail || format('1302: the owner sees %s management rows, expected 2', v_seen);
  END IF;

  -- ── back to the connecting role: what the country admin's statements left ──
  PERFORM set_config('role', v_orig, true);

  SELECT count(*) INTO v_seen FROM public.admin_management WHERE admin_id = v_admin2 AND is_active;
  IF v_seen <> 1 THEN
    v_fail := v_fail || '1302: the country admin''s UPDATE or DELETE changed admin_management after all - zero rows reported, but the row is not what it was';
  END IF;
  SELECT count(*) INTO v_seen
    FROM public.admin_region_assignments WHERE admin_id = v_admin1 AND region_id = v_region_b;
  IF v_seen <> 0 THEN
    v_fail := v_fail || '1302: the country admin''s refused insert left a row behind';
  END IF;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1302: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
