-- 886: the hierarchy gate on the seven admin-management actions.
-- Fixtures are built inside this transaction and rolled back at the end.
--
-- The ladder, as 875 reads it: country 4 > governorate 3 > center 2 > village 1.
-- No level's default set carries an appointing code, so every actor here is given
-- the action's own code by an explicit grant - which is the point of asking the
-- action's own code rather than a coarse "may appoint".
--
-- Region shape, because the cases depend on it:
--   rc country
--     rg governorate            ga's region
--       rg2 governorate         ga2's region: same level as ga, inside ga's scope
--       rct city                cta's region
--     rfar governorate          outside ga's scope
--       rfar_v village          a target that is below in level and outside in region
--
-- A. deactivate_admin, the whole matrix: strictly above succeeds, a peer and a
--    superior are APPOINT_NOT_BELOW, outside the region is APPOINT_OUTSIDE_REGION,
--    an admin without the code is APPOINT_NO_PERMISSION, the owner passes.
-- B. the other wrappers each take the gate: one success and one refusal, so a
--    guard replaced with nothing at all cannot pass this file.
-- C. grant/revoke: the level rule is added beside 610's rules and does not
--    replace them - a peer who is subordinate in the tree is refused on level,
--    and a target in another region is refused on region, not on level.
-- D. eleven targets, one above the measured batch boundary. The batch lock rule
--    in CONTRIBUTING measures a loop FETCH at 10 rows (PostgreSQL 16.2: rows 1-10
--    locked, row 11 free, same at 5,000 rows), so eleven is the first fixture
--    that reaches past one batch. Eleven and not fifty because fifty would pass
--    whether or not the boundary is handled.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o     uuid := gen_random_uuid();
  sp    uuid := gen_random_uuid();
  ca    uuid := gen_random_uuid();
  ga    uuid := gen_random_uuid();
  ga2   uuid := gen_random_uuid();
  cta   uuid := gen_random_uuid();
  far   uuid := gen_random_uuid();
  rc    uuid := gen_random_uuid();
  rg    uuid := gen_random_uuid();
  rg2   uuid := gen_random_uuid();
  rct   uuid := gen_random_uuid();
  rfar  uuid := gen_random_uuid();
  rvfar uuid := gen_random_uuid();
  v     uuid[] := ARRAY[]::uuid[];
  rv    uuid;
  i     int;
  u     uuid;
  n     int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid'
      FROM unnest(ARRAY[o,sp,ca,ga,ga2,cta,far]) x;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id = ANY (ARRAY[o,sp,ca,ga,ga2,cta,far])
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = ANY (ARRAY[sp,ca,ga,ga2,cta,far]);

  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (rc,'T886-C','country','دولة',NULL),
    (rg,'T886-G','governorate','محافظة',rc),
    (rg2,'T886-G2','governorate','محافظة ٢',rg),
    (rct,'T886-CT','city','مدينة',rg),
    (rfar,'T886-FAR','governorate','محافظة بعيدة',rc),
    (rvfar,'T886-FARV','village','قرية بعيدة',rfar);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (sp,o,true,o),
    (ca,o,true,o),
    (ga,ca,true,o),
    (ga2,ga,true,o),   -- a peer in level, subordinate in the tree
    (cta,ga,true,o),
    (far,ga,true,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (sp,rc,o,'descendants'),
    (ca,rc,o,'descendants'),
    (ga,rg,o,'descendants'),
    (ga2,rg2,o,'descendants'),
    (cta,rct,o,'descendants'),
    (far,rvfar,o,'descendants');

  -- the action codes, granted explicitly: no level hands them out by default
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by,region_id) VALUES
    (ca,'ADMIN_ROLE_ASSIGN',o,NULL),(ca,'ADMIN_SUSPEND',o,NULL),(ca,'ADMIN_SUPERVISOR_ASSIGN',o,NULL),
    (ga,'ADMIN_ROLE_ASSIGN',o,NULL),(ga,'ADMIN_SUSPEND',o,NULL),(ga,'ADMIN_SUPERVISOR_ASSIGN',o,NULL),
    (ga,'ORDER_VIEW',o,NULL),(ga,'MEMBER_VIEW',o,NULL)
    ON CONFLICT DO NOTHING;

  -- A. the matrix, on deactivate_admin
  PERFORM pg_temp.as_user(o);
  PERFORM public.deactivate_admin(sp, '886 A owner');
  IF (SELECT is_active FROM public.admin_management WHERE admin_id = sp) THEN
    RAISE EXCEPTION '886 A: the owner could not deactivate an admin';
  END IF;

  PERFORM pg_temp.as_user(ga);
  PERFORM public.deactivate_admin(cta, '886 A below');
  IF (SELECT is_active FROM public.admin_management WHERE admin_id = cta) THEN
    RAISE EXCEPTION '886 A: a governorate admin did not deactivate a center admin below him';
  END IF;

  BEGIN
    PERFORM public.deactivate_admin(ga2, '886 A peer');
    RAISE EXCEPTION '886 A: a peer must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 A: peer refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.deactivate_admin(ga, '886 A superior');
    RAISE EXCEPTION '886 A: a superior must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 A: superior refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  -- far: below in level, outside in region
  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.deactivate_admin(far, '886 A outside');
    RAISE EXCEPTION '886 A: a target outside the region must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_OUTSIDE_REGION' THEN
      RAISE EXCEPTION '886 A: outside-region refused with %, expected APPOINT_OUTSIDE_REGION', SQLERRM;
    END IF;
  END;

  -- a center admin holds none of the three codes
  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.deactivate_admin(far, '886 A no code');
    RAISE EXCEPTION '886 A: an actor without the code must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NO_PERMISSION' THEN
      RAISE EXCEPTION '886 A: no-code refused with %, expected APPOINT_NO_PERMISSION', SQLERRM;
    END IF;
  END;

  -- B. the other wrappers take the gate too
  PERFORM pg_temp.as_user(ga);
  PERFORM public.reactivate_admin(cta, '886 B reactivate');
  IF NOT (SELECT is_active FROM public.admin_management WHERE admin_id = cta) THEN
    RAISE EXCEPTION '886 B: reactivate_admin did not reactivate the target';
  END IF;

  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.reactivate_admin(ga, '886 B reactivate up');
    RAISE EXCEPTION '886 B: reactivate on a superior must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 B: reactivate refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  PERFORM pg_temp.as_user(ga);
  PERFORM public.change_admin_supervisor(cta, ga, '886 B supervisor');
  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.change_admin_supervisor(ga, cta, '886 B supervisor up');
    RAISE EXCEPTION '886 B: change_admin_supervisor on a superior must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 B: supervisor refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.assign_admin_role(ga2, 'village_admin', '886 B role peer');
    RAISE EXCEPTION '886 B: assign_admin_role(uuid) on a peer must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 B: role peer refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  -- the email form resolves the target before it judges it
  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.assign_admin_role((SELECT email FROM public.users WHERE id = ga),
                                     'village_admin', '886 B role by email');
    RAISE EXCEPTION '886 B: assign_admin_role(text) on a superior must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 B: role by email refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  -- C. grant/revoke: the level rule beside 610's rules, not instead of them
  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.grant_admin_permission(ga2, 'ORDER_VIEW', rg2);
    RAISE EXCEPTION '886 C: a peer subordinate in the tree must be refused on level';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 C: peer grant refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  BEGIN
    PERFORM public.grant_admin_permission(far, 'ORDER_VIEW', rvfar);
    RAISE EXCEPTION '886 C: another region must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 C: an out-of-region grant was refused on level, not on region';
    END IF;
    IF SQLERRM NOT IN ('Region is outside scope', 'APPOINT_OUTSIDE_REGION') THEN
      RAISE EXCEPTION '886 C: out-of-region grant refused with %, expected a region refusal', SQLERRM;
    END IF;
  END;

  PERFORM pg_temp.as_user(ga);
  PERFORM public.grant_admin_permission(cta, 'ORDER_VIEW', rct);
  PERFORM public.revoke_admin_permission(cta, 'ORDER_VIEW', rct);

  -- D. eleven targets: the first fixture that reaches past one fetch batch
  FOR i IN 1..11 LOOP
    rv := gen_random_uuid();
    INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
      VALUES (rv,'T886-V'||i,'village','قرية',rg);
    u := gen_random_uuid();
    v := v || u;
    INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid');
    INSERT INTO public.users(id,email,role) VALUES (u,u::text||'@example.invalid','admin') ON CONFLICT DO NOTHING;
    INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (u,ga,true,o);
    INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (u,rv,o,'descendants');
  END LOOP;

  PERFORM pg_temp.as_user(ga);
  FOREACH u IN ARRAY v LOOP
    PERFORM public.deactivate_admin(u, '886 D batch');
  END LOOP;
  SELECT count(*) INTO n FROM public.admin_management WHERE admin_id = ANY (v) AND is_active;
  IF n <> 0 THEN
    RAISE EXCEPTION '886 D: % of the 11 targets are still active after the loop', n;
  END IF;
END $$;

ROLLBACK;
