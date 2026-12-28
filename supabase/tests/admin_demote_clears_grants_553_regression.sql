-- Run after migration 553. Every fixture and resulting row is rolled back.
-- Verifies (#974):
--   1. demoting an admin with two grants clears them and writes exactly one
--      ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE audit row with both codes;
--   2. demoting an admin with no grants writes no cleanup audit row;
--   3. re-promotion starts with an empty grant set (no resurrection);
--   4. deactivate clears grants (ADMIN_PERMISSIONS_CLEARED_ON_DEACTIVATE) and
--      reactivate still starts clean (#972);
--   5. a non-owner demoting a VERIFICATION_GRANT holder fails with 42501 and
--      nothing changes (#971), while the owner can do it.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  s uuid := gen_random_uuid();
  t uuid := gen_random_uuid();
  t2 uuid := gen_random_uuid();
  t3 uuid := gen_random_uuid();
  t4 uuid := gen_random_uuid();
  n int;
  codes text[];
BEGIN
  -- fixtures as migration role (auth.uid() NULL): the 477 VERIFICATION_GRANT
  -- trigger and the wrapper gates stay out of the way
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(s,s::text||'@example.invalid'),
    (t,t::text||'@example.invalid'),(t2,t2::text||'@example.invalid'),
    (t3,t3::text||'@example.invalid'),(t4,t4::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES
    (o,o::text||'@example.invalid','customer'),
    (s,s::text||'@example.invalid','admin'),
    (t,t::text||'@example.invalid','admin'),
    (t2,t2::text||'@example.invalid','admin'),
    (t3,t3::text||'@example.invalid','admin'),
    (t4,t4::text||'@example.invalid','admin')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  -- handle_new_user already inserted the public.users rows as 'customer'
  -- when the auth.users rows landed, so the INSERT above hit ON CONFLICT
  -- DO NOTHING for all six; force the admin fixtures' roles explicitly.
  UPDATE public.users SET role = 'admin' WHERE id IN (s, t, t2, t3, t4);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (s,o,true,o),(t,s,true,o),(t2,s,true,o),(t3,s,true,o),(t4,s,true,o);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (t,'MEMBER_VIEW',o),(t,'ORDERS_VIEW',o),(t3,'VERIFICATION_GRANT',o),(t4,'USERS_VIEW',o);
  -- 1414: a promotion to admin now needs the branch the admin will run, so the
  -- re-promotion in case 3 supplies one and the fixture has to provide it.
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES ('00000000-0000-4000-8000-0000000f5531', 'zz553-r', 'governorate', 'zz553', 'zz553');

  -- act as the owner
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  SET LOCAL ROLE authenticated;

  -- 1. demote t (two grants): cleared, one audit row, both codes, sorted
  PERFORM public.assign_admin_role(t, 'customer', '553 test');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = t;
  IF n <> 0 THEN RAISE EXCEPTION 'demote left % grants behind', n; END IF;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE' AND resource_id = t::text;
  IF n <> 1 THEN RAISE EXCEPTION 'expected exactly one cleanup audit row, got %', n; END IF;
  SELECT array(SELECT jsonb_array_elements_text(details->'permissions')) INTO codes
    FROM public.activity_logs
   WHERE action = 'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE' AND resource_id = t::text;
  IF codes IS NULL OR array_length(codes,1) <> 2
     OR codes[1] <> 'MEMBER_VIEW' OR codes[2] <> 'ORDERS_VIEW' THEN
    RAISE EXCEPTION 'audit payload codes wrong: %', codes;
  END IF;
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t) THEN
    RAISE EXCEPTION 'tree row survived demotion';
  END IF;
  IF (SELECT role FROM public.users WHERE id = t) <> 'customer' THEN
    RAISE EXCEPTION 'role not demoted';
  END IF;

  -- 2. demote t2 (no grants): no cleanup audit row
  PERFORM public.assign_admin_role(t2, 'customer', '553 test');
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE' AND resource_id = t2::text;
  IF n <> 0 THEN RAISE EXCEPTION 'cleanup audit row written with no grants'; END IF;

  -- 3. re-promote t: grant set must start empty
  PERFORM public.assign_admin_role(t::text, 'admin', '00000000-0000-4000-8000-0000000f5531'::uuid, '553 test');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = t;
  IF n <> 0 THEN RAISE EXCEPTION 'grants resurrected on re-promotion: %', n; END IF;

  -- 4. deactivate t4 (one grant): cleared + audit; reactivate starts clean
  PERFORM public.deactivate_admin(t4, '553 test');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = t4;
  IF n <> 0 THEN RAISE EXCEPTION 'deactivate left % grants behind', n; END IF;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'ADMIN_PERMISSIONS_CLEARED_ON_DEACTIVATE' AND resource_id = t4::text;
  IF n <> 1 THEN RAISE EXCEPTION 'expected one deactivate cleanup audit row, got %', n; END IF;
  PERFORM public.reactivate_admin(t4, '553 test');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = t4;
  IF n <> 0 THEN RAISE EXCEPTION 'grants resurrected on reactivation: %', n; END IF;

  -- 5a. The owner-only wrapper (534) blocks a non-owner demotion of a
  -- VERIFICATION_GRANT holder: assign_admin_role raises 42501 before
  -- _admin_exec_role runs, so the 477 trigger is never reached; the role,
  -- tree row and grants stay untouched. (#971/#977: the reachable non-owner
  -- route via decide_approval_request -> _approval_apply is covered by a
  -- follow-up test queued behind PR1/PR2.)
  PERFORM set_config('request.jwt.claims', json_build_object('sub',s,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  BEGIN
    PERFORM public.assign_admin_role(t3, 'customer', '553 test');
    RAISE EXCEPTION 'non-owner demote of VERIFICATION_GRANT holder was allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- assert as the migration role: RLS hides admin_management and
  -- admin_permission_grants from the authenticated supervisor
  RESET ROLE;
  IF (SELECT role FROM public.users WHERE id = t3) <> 'admin'
     OR NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t3 AND is_active)
     OR NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = t3 AND permission = 'VERIFICATION_GRANT') THEN
    RAISE EXCEPTION 'failed demote changed state anyway';
  END IF;

  -- 5b. the owner CAN demote the VERIFICATION_GRANT holder; grant cleared too
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM public.assign_admin_role(t3, 'customer', '553 test');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = t3;
  IF n <> 0 THEN RAISE EXCEPTION 'owner demote left VERIFICATION_GRANT behind'; END IF;

  RAISE NOTICE '553 regression: all cases passed';
END;
$$;
ROLLBACK;
