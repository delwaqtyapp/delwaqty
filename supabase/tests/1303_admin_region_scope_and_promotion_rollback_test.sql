-- 1303 rollback, executed once: the read-backs are taken from the run, not from the file.
--
-- The rollback for 1303 restores the four bodies 1303 rewrote and drops the
-- four-argument promotion RPC. One of those bodies, `_admin_exec_region`,
-- carries a control 1303 did not write: the 658 ADMIN_REGION_ASSIGN guard,
-- injected into the body by 658's anchor surgery. A rollback that rewrote the
-- body from the bare baseline would wipe that control, and nothing re-runs
-- 658 - so the restored body re-states the line, and this file proves it is
-- still there after the rollback runs, and still refuses.
--
-- The behavioural pair is the point of the file: a supervisor who holds the
-- code for D cannot assign in E before the rollback, and cannot assign in E
-- after it either. A line that is present in the catalog and does not refuse
-- is decoration, and only the behaviour tells them apart. The "after" half
-- goes through assign_admin_region, not admin_assign_region_by_id: the
-- rollback restores the pre-1303 RPC, which writes the table directly and
-- never reaches the executor, so the proof of the restored body has to use
-- the RPC that still calls it.
--
-- The pre-state coming back is proved too: an admin with no assignment is in
-- scope again after the rollback, and the three-argument promotion RPC is
-- restored while the four-argument one is gone. If the rollback had not run,
-- those read the other way.
--
-- Everything below rolls back, so this file leaves the database as it found it.

BEGIN;

SELECT plan(8);

CREATE TEMP TABLE zz1303rb ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner, gen_random_uuid() AS admin_c,
       gen_random_uuid() AS admin_3, gen_random_uuid() AS admin_0,
       gen_random_uuid() AS region_c, gen_random_uuid() AS region_d,
       gen_random_uuid() AS region_e,
       false AS refused_before, false AS refused_after;

-- The fixture: a country admin who holds the assign code for D only, a target
-- admin under them, and an unassigned admin. handle_new_user fires on the
-- auth.users insert and writes the public.users rows, so the roles are set
-- with UPDATE. No set_config('role', ...) here: the users guard trigger
-- refuses role writes from an authenticated session, and the fixture is
-- written before the calls that need one.
INSERT INTO auth.users(id, email)
SELECT owner, owner::text || '@zz1303rb.invalid' FROM zz1303rb
UNION ALL SELECT admin_c, admin_c::text || '@zz1303rb.invalid' FROM zz1303rb
UNION ALL SELECT admin_3, admin_3::text || '@zz1303rb.invalid' FROM zz1303rb
UNION ALL SELECT admin_0, admin_0::text || '@zz1303rb.invalid' FROM zz1303rb;

INSERT INTO public.users(id, email, role)
  SELECT id, email, 'customer' FROM auth.users
   WHERE id IN (SELECT owner FROM zz1303rb UNION ALL SELECT admin_c FROM zz1303rb
                UNION ALL SELECT admin_3 FROM zz1303rb UNION ALL SELECT admin_0 FROM zz1303rb)
  ON CONFLICT (id) DO NOTHING;
UPDATE public.users SET role = 'owner' WHERE id = (SELECT owner FROM zz1303rb);
UPDATE public.users SET role = 'admin'
 WHERE id IN (SELECT admin_c FROM zz1303rb UNION ALL SELECT admin_3 FROM zz1303rb
              UNION ALL SELECT admin_0 FROM zz1303rb);

INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
SELECT region_c, 'zz1303rb-c', 'country', 'zz1303rb C', 'zz1303rb C', NULL FROM zz1303rb
UNION ALL
SELECT region_d, 'zz1303rb-d', 'governorate', 'zz1303rb D', 'zz1303rb D', region_c FROM zz1303rb
UNION ALL
SELECT region_e, 'zz1303rb-e', 'governorate', 'zz1303rb E', 'zz1303rb E', region_c FROM zz1303rb;

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
SELECT admin_c, owner, true, owner FROM zz1303rb
UNION ALL
SELECT admin_3, admin_c, true, owner FROM zz1303rb
UNION ALL
SELECT admin_0, owner, true, owner FROM zz1303rb;

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
SELECT admin_c, region_c, 'descendants', owner FROM zz1303rb;

INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
SELECT admin_c, 'ADMIN_REGION_ASSIGN', owner, region_d FROM zz1303rb;

-- ── the state the rollback is run against, read before it runs ──
SELECT ok((SELECT position('/* 658 */' in prosrc) > 0 FROM pg_proc
            WHERE oid = 'public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure),
  'before: _admin_exec_region carries the 658 ADMIN_REGION_ASSIGN guard after 1303');

SELECT ok(NOT (SELECT public._region_in_scope(admin_0, region_d) FROM zz1303rb),
  'before: an admin with no assignment is scoped to nothing, so 1303 is the state being rolled back');

DO $$
DECLARE
  v_state text; v_err text;
  v_admin_c uuid; v_admin_3 uuid; v_region_e uuid;
BEGIN
  -- read the ids out first: the SELECTs run as the session user, and once
  -- the role is 'authenticated' the temp table is unreadable to it.
  SELECT admin_c, admin_3, region_e INTO v_admin_c, v_admin_3, v_region_e FROM zz1303rb;
  PERFORM set_config('request.jwt.claim.sub', v_admin_c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(
      v_admin_3::text || '@zz1303rb.invalid', v_region_e);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  -- back to postgres before touching the temp table: the authenticated role
  -- has no permission on a table the postgres session created.
  PERFORM set_config('role', 'postgres', true);
  UPDATE zz1303rb
     SET refused_before = (v_state = '42501' AND v_err LIKE '%ADMIN_REGION_ASSIGN%has not been granted%');
END $$;

SELECT ok((SELECT refused_before FROM zz1303rb),
  'before: a supervisor holding the code for D cannot assign in E');

-- ── the rollback, run for the first time ──
\i supabase/rollback/1303_admin_region_scope_and_promotion_rollback.sql

-- ── what the database looks like afterwards, read from the catalog and the behaviour ──
SELECT ok((SELECT position('/* 658 */' in prosrc) > 0 FROM pg_proc
            WHERE oid = 'public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure),
  'after: _admin_exec_region still carries the 658 ADMIN_REGION_ASSIGN guard after the rollback');

SELECT ok((SELECT public._region_in_scope(admin_0, region_d) FROM zz1303rb),
  'after: an admin with no assignment is in scope again, so the pre-state came back');

SELECT ok(to_regprocedure('public.assign_admin_role(text,text,text)') IS NOT NULL,
  'after: the three-argument assign_admin_role was restored');

SELECT ok(to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NULL,
  'after: the four-argument assign_admin_role is gone');

-- After the rollback, admin_assign_region_by_id writes the table directly
-- again (the pre-1303 hole, restored on purpose), so it no longer reaches
-- the executor. The behavioural proof goes through assign_admin_region
-- instead: the RPC that still calls _admin_exec_region, and the one the
-- guard actually sits in front of in the restored state.
DO $$
DECLARE
  v_state text; v_err text;
  v_admin_c uuid; v_admin_3 uuid; v_region_e uuid;
BEGIN
  SELECT admin_c, admin_3, region_e INTO v_admin_c, v_admin_3, v_region_e FROM zz1303rb;
  PERFORM set_config('request.jwt.claim.sub', v_admin_c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_region(v_admin_3, v_region_e, 'descendants');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  PERFORM set_config('role', 'postgres', true);
  UPDATE zz1303rb
     SET refused_after = (v_state = '42501' AND v_err LIKE '%ADMIN_REGION_ASSIGN%has not been granted%');
END $$;

SELECT ok((SELECT refused_after FROM zz1303rb),
  'after: a supervisor holding the code for D still cannot assign in E through assign_admin_region - the guard survived the rollback');

SELECT * FROM finish();

ROLLBACK;
