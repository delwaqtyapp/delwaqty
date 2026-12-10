-- 1305: a demotion leaves no appointment row, and the role row names both roles.
--
-- Where the row actually lands: `write_audit` inserts into
-- `public.activity_logs(user_id, action, resource, resource_id, details,
-- timestamp)` (baseline, `write_audit`), so the ADMIN_APPOINTED rows this file
-- is about live there and not in `public.audit_log`. Both tables exist; this
-- file queries the one the code writes to.
--
-- Three assertions that fail before the migration and pass after, and one that
-- has to fail before for a reason a row count cannot see:
--
--   1. A demotion through `admin_set_user_role` writes no ADMIN_APPOINTED row
--      for the target. Before, the gate writes one for the owner before the
--      change, so the log says "appointed" about a demotion.
--   2. The ADMIN_ROLE_CHANGED row it does write carries `old_role` = 'admin',
--      `new_role` = 'customer' and the `reason` it was given. Before, the row
--      exists with `new_role` only, and `reason` is null - which is why a test
--      that counted rows would pass on the broken version and this one does
--      not.
--   3. A role change the owner attempts and which then fails - promoting a
--      plain customer straight to admin, which the legacy body refuses - leaves
--      no ADMIN_APPOINTED row at all. Before, the gate has already written one
--      for a change that never happened.
--   4. The region path writes no ADMIN_APPOINTED row either, and does write its
--      own ADMIN_REGION_CHANGED row.
--   5. A role change with no reason is refused (SQLSTATE 22023) and changes
--      nothing. Before, the two-argument form took the call and wrote a null
--      reason, which is how the two production demotions of 2026-12-10 ended up
--      with `reason = null`.
--
-- The positive control is that the demotion actually happened:
-- `users.role = 'customer'` afterwards, so a version of this that refused the
-- demotion outright would fail here rather than pass by writing nothing.
--
-- Rolled back. Fixtures are named zz1305w so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner  uuid := gen_random_uuid();
  v_admin  uuid := gen_random_uuid();
  v_admin2 uuid := gen_random_uuid();
  v_cust   uuid := gen_random_uuid();
  v_region uuid := gen_random_uuid();
  v_state  text;
  v_err    text;
  v_seen   bigint;
  v_old    text;
  v_new    text;
  v_role   text;
  v_reason text;
  v_fail   text[] := '{}';
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,  v_owner::text  || '@zz1305w.invalid'),
    (v_admin,  v_admin::text  || '@zz1305w.invalid'),
    (v_admin2, v_admin2::text || '@zz1305w.invalid'),
    (v_cust,   v_cust::text   || '@zz1305w.invalid')
    ON CONFLICT DO NOTHING;

  -- `on_auth_user_created` has already inserted all four rows as customers, with
  -- ON CONFLICT (id) DO UPDATE, so a second INSERT here would collide on the
  -- primary key before any assertion ran. The roles move by UPDATE instead.
  UPDATE public.users SET role = 'owner'  WHERE id = v_owner;
  UPDATE public.users SET role = 'admin'  WHERE id IN (v_admin, v_admin2);

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region, 'zz1305w-a', 'governorate', 'zz1305w A', 'zz1305w A', NULL);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin,  v_owner, true, v_owner),
    (v_admin2, v_owner, true, v_owner);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin, v_region, 'descendants', v_owner);

  -- premise: nothing has been appointed yet in this transaction
  SELECT count(*) INTO v_seen FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTED' AND resource_id = v_admin::text;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1305: premise failed - %s ADMIN_APPOINTED rows for the fixture before anything happened', v_seen);
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- ── 1 + 2: the demotion ────────────────────────────────────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_set_user_role(v_admin, 'customer', 'zz1305w: demotion under test');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1305: the owner could not demote an admin (state %s, error %s) - the demotion has to succeed for the assertions below to mean anything', v_state, v_err);
  END IF;

  SELECT count(*) INTO v_seen FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTED' AND resource_id = v_admin::text;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1305: a demotion wrote %s ADMIN_APPOINTED row(s) - anyone reading the log alone concludes the account was appointed, which is the opposite of what happened', v_seen);
  END IF;

  SELECT count(*), max(details ->> 'old_role'), max(details ->> 'new_role'), max(details ->> 'reason')
    INTO v_seen, v_old, v_new, v_reason
    FROM public.activity_logs
   WHERE action = 'ADMIN_ROLE_CHANGED' AND resource_id = v_admin::text;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1305: the demotion left %s ADMIN_ROLE_CHANGED rows, expected exactly 1', v_seen);
  END IF;
  IF v_old IS DISTINCT FROM 'admin' OR v_new IS DISTINCT FROM 'customer' THEN
    v_fail := v_fail || format('1305: the role-change row says %s -> %s, expected admin -> customer - a row that names only the new role cannot tell a promotion from a demotion',
                               coalesce(v_old, '<no old_role>'), coalesce(v_new, '<no new_role>'));
  END IF;

  IF v_reason IS DISTINCT FROM 'zz1305w: demotion under test' THEN
    v_fail := v_fail || format('1305: the role-change row carries reason %s - a change auditable by actor, target and time but not by why is half a record, which is what the wrapper dropping its argument produced', coalesce(quote_literal(v_reason), '<null>'));
  END IF;

  SELECT role INTO v_role FROM public.users WHERE id = v_admin;
  IF v_role IS DISTINCT FROM 'customer' THEN
    v_fail := v_fail || format('1305: the demotion did not take (users.role is %s) - a gate that refused everything would pass the two assertions above', coalesce(v_role, '<null>'));
  END IF;

  -- ── 3: a change that fails leaves no appointment row ───────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_set_user_role(v_cust, 'admin', 'zz1305w: refused promotion');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NULL THEN
    v_fail := v_fail || '1305: promoting a plain customer straight to admin succeeded - the fixture expected the legacy body to refuse it, so this assertion is measuring nothing';
  END IF;
  SELECT count(*) INTO v_seen FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTED' AND resource_id = v_cust::text;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1305: a refused role change wrote %s ADMIN_APPOINTED row(s) - the gate records the intent, and the intent did not happen', v_seen);
  END IF;

  -- ── 4: the region path ─────────────────────────────────────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin2::text || '@zz1305w.invalid', v_region);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1305: the owner could not assign a region (state %s, error %s)', v_state, v_err);
  END IF;

  SELECT count(*) INTO v_seen FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTED' AND resource_id = v_admin2::text;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1305: a region assignment wrote %s ADMIN_APPOINTED row(s) - a region assignment is not an appointment', v_seen);
  END IF;

  SELECT count(*) INTO v_seen FROM public.activity_logs
   WHERE action = 'ADMIN_REGION_CHANGED' AND resource_id = v_admin2::text;
  IF v_seen < 1 THEN
    v_fail := v_fail || '1305: the region assignment wrote no ADMIN_REGION_CHANGED row - removing the gate''s row must not leave the change unrecorded';
  END IF;

  -- ── 5: no reason, no change ────────────────────────────────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_set_user_role(v_admin2, 'customer', NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '22023' THEN
    v_fail := v_fail || format('1305: a role change with no reason returned %s (%s), expected 22023 - the wrapper has to refuse the call rather than write a null reason',
                               coalesce(v_state, 'success'), coalesce(v_err, 'no error'));
  END IF;
  SELECT role INTO v_role FROM public.users WHERE id = v_admin2;
  IF v_role IS DISTINCT FROM 'admin' THEN
    v_fail := v_fail || format('1305: the refused call still changed the role to %s', coalesce(v_role, '<null>'));
  END IF;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1305: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
