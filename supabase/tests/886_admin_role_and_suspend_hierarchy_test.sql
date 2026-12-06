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
-- The two rules, and why they differ. grant/revoke move authority sideways and
-- down, so they are NOT ABOVE: a supervisor may delegate to a same-level
-- subordinate and only a superior target is refused. Role, supervisor, suspend and
-- reactivate change who is above whom, so they are STRICTLY BELOW.
--
-- A. deactivate_admin, the whole matrix: a village admin below the actor is
--    suspended on his own authority, a second one in the same 24 hours is
--    SUSPEND_SECOND_ADMIN_NEEDS_OWNER, a target above the village rung is
--    SUSPEND_ADMIN_NEEDS_OWNER, a peer and a superior are APPOINT_NOT_BELOW,
--    outside the region is APPOINT_OUTSIDE_REGION, a target holding one region
--    inside the scope and one outside it is refused on region, an admin without the
--    code is APPOINT_NO_PERMISSION, the owner passes through all of it. Every actor
--    here is active and holds what the case needs, so each refusal is the rule the
--    case names and not an earlier check in disguise.
-- B. the other wrappers each take the gate: one success and one refusal, so a
--    guard replaced with nothing at all cannot pass this file.
-- C. grant/revoke: not above. A same-level subordinate in the tree is reachable -
--    that is the delegation 610 built - a target strictly above the actor is
--    refused on level even though 610 lets the call through, 610's
--    hold-the-permission rule still stands, and a target in another region is
--    refused on region, not on level.
-- E. demotion is not a delegated action: a non-owner with ADMIN_ROLE_ASSIGN cannot
--    take an existing admin out of the admin role through either form of
--    assign_admin_role, an admin-scope name on the same target still passes (it moves
--    nothing), and the owner demotes the same target without a refusal. The suspension
--    cap counts ADMIN_DEACTIVATED and cannot see this path, and reactivate_admin cannot
--    put back the row a demotion deletes, so this is the one removal that must stay
--    owner-only.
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
  ct2   uuid := gen_random_uuid();
  va    uuid := gen_random_uuid();
  va2   uuid := gen_random_uuid();
  far   uuid := gen_random_uuid();
  rc    uuid := gen_random_uuid();
  rg    uuid := gen_random_uuid();
  rg2   uuid := gen_random_uuid();
  rct   uuid := gen_random_uuid();
  rfar  uuid := gen_random_uuid();
  rvfar uuid := gen_random_uuid();
  rct2  uuid := gen_random_uuid();
  rv1   uuid := gen_random_uuid();
  rv2   uuid := gen_random_uuid();
  v     uuid[] := ARRAY[]::uuid[];
  rv    uuid;
  i     int;
  u     uuid;
  n     int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid'
      FROM unnest(ARRAY[o,sp,ca,ga,ga2,cta,ct2,va,va2,far]) x;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id = ANY (ARRAY[o,sp,ca,ga,ga2,cta,ct2,va,va2,far])
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = ANY (ARRAY[sp,ca,ga,ga2,cta,ct2,va,va2,far]);

  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (rc,'T886-C','country','دولة',NULL),
    (rg,'T886-G','governorate','محافظة',rc),
    (rg2,'T886-G2','governorate','محافظة ٢',rg),
    (rct,'T886-CT','city','مدينة',rg),
    (rct2,'T886-CT2','city','مدينة ٢',rg2),
    (rv1,'T886-RV1','village','قرية ١',rg),
    (rv2,'T886-RV2','village','قرية ٢',rg),
    (rfar,'T886-FAR','governorate','محافظة بعيدة',rc),
    (rvfar,'T886-FARV','village','قرية بعيدة',rfar);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (sp,o,true,o),
    (ca,o,true,o),
    (ga,ca,true,o),
    (ga2,ga,true,o),   -- a peer in level, subordinate in the tree
    (cta,ga,true,o),
    (ct2,ga2,true,o),
    (va,ga,true,o),
    (va2,ga,true,o),
    (far,ga,true,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (sp,rc,o,'descendants'),
    (ca,rc,o,'descendants'),
    (ga,rg,o,'descendants'),
    (ga2,rg2,o,'descendants'),
    (cta,rct,o,'descendants'),
    (ct2,rct2,o,'descendants'),
    (va,rv1,o,'descendants'),
    (va2,rv2,o,'descendants'),
    (far,rvfar,o,'descendants');

  -- the action codes, granted explicitly: no level hands them out by default
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by,region_id) VALUES
    (ca,'ADMIN_ROLE_ASSIGN',o,NULL),(ca,'ADMIN_SUSPEND',o,NULL),(ca,'ADMIN_SUPERVISOR_ASSIGN',o,NULL),
    (ga,'ADMIN_ROLE_ASSIGN',o,NULL),(ga,'ADMIN_SUSPEND',o,NULL),(ga,'ADMIN_SUPERVISOR_ASSIGN',o,NULL),
    (ga,'ORDER_VIEW',o,NULL),(ga,'MEMBER_VIEW',o,NULL),
    (cta,'ADMIN_ROLE_ASSIGN',o,NULL),(cta,'ADMIN_SUSPEND',o,NULL),
    (cta,'ADMIN_SUPERVISOR_ASSIGN',o,NULL),(cta,'ORDER_VIEW',o,rct),
    (ct2,'ADMIN_SUSPEND',o,NULL),
    -- 744: an appointment right stands in for holding the permission itself, so
    -- without these the delegation cases below would stop at the permission-set
    -- check instead of reaching the rule they are about. ga holds the right to
    -- appoint ORDER_MANAGE without holding ORDER_MANAGE, which is exactly the
    -- state the refusal case needs.
    (cta,'ORDER_VIEW',o,NULL)
    ON CONFLICT DO NOTHING;

  -- 744 R1 is per-permission: the right to appoint ORDER_VIEW is a grant of
  -- ORDER_VIEW, not of the family. ga appoints ORDER_VIEW in section C and cta in
  -- section E, so both need that right as well as the ORDER_MANAGE one the
  -- hold-the-permission case needs.
  INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by) VALUES
    (ga,'ORDER_MANAGE',NULL,o),
    (ga,'ORDER_VIEW',NULL,o),
    (cta,'ORDER_MANAGE',NULL,o),
    (cta,'ORDER_VIEW',NULL,o)
    ON CONFLICT DO NOTHING;

  -- A. the matrix, on deactivate_admin
  PERFORM pg_temp.as_user(o);
  PERFORM public.deactivate_admin(sp, '886 A owner');
  IF (SELECT is_active FROM public.admin_management WHERE admin_id = sp) THEN
    RAISE EXCEPTION '886 A: the owner could not deactivate an admin';
  END IF;

  -- every region the target holds, not the first one: ct2 sits in a center inside
  -- ga's scope and in a village outside it, so a first-region proxy would let this
  -- through whenever the center happened to sort first. Run before ga spends his one
  -- suspension, so a missing check shows up as a success and not as the cap
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope)
    VALUES (ct2, rvfar, o, 'descendants');
  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.deactivate_admin(ct2, '886 A two regions');
    RAISE EXCEPTION '886 A: a target with a region outside the scope must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_OUTSIDE_REGION' THEN
      RAISE EXCEPTION '886 A: two-region target refused with %, expected APPOINT_OUTSIDE_REGION', SQLERRM;
    END IF;
  END;
  DELETE FROM public.admin_region_assignments WHERE admin_id = ct2 AND region_id = rvfar;

  -- the ordinary case, single-actor: a governorate admin suspends the village admin
  -- under him, with the code, in scope, and nothing above him in the tree
  PERFORM public.deactivate_admin(va, '886 A village');
  IF (SELECT is_active FROM public.admin_management WHERE admin_id = va) THEN
    RAISE EXCEPTION '886 A: a governorate admin did not deactivate the village admin under him';
  END IF;

  -- and the cap: the second admin in the same 24 hours needs the owner
  BEGIN
    PERFORM public.deactivate_admin(va2, '886 A second village');
    RAISE EXCEPTION '886 A: a second suspension in the same day must need the owner';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'SUSPEND_SECOND_ADMIN_NEEDS_OWNER' THEN
      RAISE EXCEPTION '886 A: second suspension refused with %, expected SUSPEND_SECOND_ADMIN_NEEDS_OWNER', SQLERRM;
    END IF;
  END;

  -- above the village rung the owner is needed even for the first one
  BEGIN
    PERFORM public.deactivate_admin(cta, '886 A above the rung');
    RAISE EXCEPTION '886 A: suspending above the village rung must need the owner';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'SUSPEND_ADMIN_NEEDS_OWNER' THEN
      RAISE EXCEPTION '886 A: above-rung refused with %, expected SUSPEND_ADMIN_NEEDS_OWNER', SQLERRM;
    END IF;
  END;

  -- the owner is not fenced by the cap: the same second suspension ga was just
  -- refused. Suspending above the village rung as the owner is covered in B, where
  -- the owner suspends ct2 so that ga can reactivate it.
  PERFORM pg_temp.as_user(o);
  PERFORM public.deactivate_admin(va2, '886 A owner second');
  PERFORM public.reactivate_admin(va2, '886 A owner restore');
  PERFORM public.reactivate_admin(va, '886 A owner restore');

  -- a peer: same level, subordinate in the tree. The owner block above left the
  -- session as the owner, so the actor is set again here - a case that runs as the
  -- owner tests the owner, not the rule it names
  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.deactivate_admin(ga2, '886 A peer');
    RAISE EXCEPTION '886 A: a peer must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 A: peer refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;

  -- an actor that holds none of the action codes, and is otherwise entitled: the
  -- refusal has to be the missing code, so nothing else in the gate may fire first
  PERFORM pg_temp.as_user(ga2);
  BEGIN
    PERFORM public.deactivate_admin(ct2, '886 A no code');
    RAISE EXCEPTION '886 A: an actor without the code must be refused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NO_PERMISSION' THEN
      RAISE EXCEPTION '886 A: no-code refused with %, expected APPOINT_NO_PERMISSION', SQLERRM;
    END IF;
  END;

  -- a superior, and the actor is active and holds ADMIN_SUSPEND: the level is the
  -- only thing left that can refuse this. ct2 and not cta, because 553 clears an
  -- admin's grants when he is deactivated and an earlier case deactivates cta - an
  -- actor whose code was cleared would be refused for the wrong reason
  PERFORM pg_temp.as_user(ct2);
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

  -- B. the other wrappers take the gate too
  -- the owner suspends ct2 (a center admin needs him), ga reactivates: reactivate
  -- carries no cap, so the gate is the only thing that can refuse it
  PERFORM pg_temp.as_user(o);
  PERFORM public.deactivate_admin(ct2, '886 B prepare');
  PERFORM pg_temp.as_user(ga);
  PERFORM public.reactivate_admin(ct2, '886 B reactivate');
  IF NOT (SELECT is_active FROM public.admin_management WHERE admin_id = ct2) THEN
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

  -- C. grant and revoke: not above, beside 610's rules and not instead of them
  -- a same-level subordinate in the tree is reachable in both directions; this is
  -- the delegation 610 built, and 886 must not turn it into owner-only work
  PERFORM pg_temp.as_user(ga);
  PERFORM public.grant_admin_permission(ga2, 'ORDER_VIEW', rg2);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = ga2 AND permission = 'ORDER_VIEW') THEN
    RAISE EXCEPTION '886 C: a supervisor could not grant to a same-level subordinate';
  END IF;
  PERFORM public.revoke_admin_permission(ga2, 'ORDER_VIEW', rg2);
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants
              WHERE admin_id = ga2 AND permission = 'ORDER_VIEW') THEN
    RAISE EXCEPTION '886 C: a supervisor could not revoke from a same-level subordinate';
  END IF;

  -- 610's own rule still stands, and it is still 610 that refuses: a supervisor
  -- holding ORDER_VIEW cannot hand out ORDER_MANAGE (a real, delegable code it does
  -- not hold - a made-up one would be refused as unknown before this rule ran)
  BEGIN
    PERFORM public.grant_admin_permission(ga2, 'ORDER_MANAGE', rg2);
    RAISE EXCEPTION '886 C: a supervisor granted a permission it does not hold';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%You do not hold this permission%' THEN
      RAISE EXCEPTION '886 C: hold-the-permission refused with %, expected 610''s rule', SQLERRM;
    END IF;
  END;

  -- another region is refused on region, not on level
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

  -- a target strictly above the actor, in scope, holding the same permission, and
  -- the actor is its supervisor. 610 lets this call through. 744's R5 does not: it
  -- refuses a grant that would leave the target with a set equal to or larger than
  -- the actor's, and it runs before the ladder. cta's set here is a subset of ga's
  -- (the same three ADMIN_ codes plus ORDER_VIEW), so R5 fired first and the level
  -- rule was never asked. One code cta holds and ga does not makes R5 pass, and the
  -- ladder is then the only rule left that can refuse. The tree row is inconsistent
  -- on purpose - a center admin supervising a governorate admin is the state the
  -- level rule exists to catch.
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(cta, 'ORDER_MANAGE', NULL);
  UPDATE public.admin_management SET supervisor_id = cta WHERE admin_id = ga;
  PERFORM pg_temp.as_user(cta);
  BEGIN
    PERFORM public.grant_admin_permission(ga, 'ORDER_VIEW', rct);
    RAISE EXCEPTION '886 C: a grant to a superior must be refused on level';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 C: superior grant refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;
  BEGIN
    PERFORM public.revoke_admin_permission(ga, 'ORDER_VIEW', rct);
    RAISE EXCEPTION '886 C: a revoke from a superior must be refused on level';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINT_NOT_BELOW' THEN
      RAISE EXCEPTION '886 C: superior revoke refused with %, expected APPOINT_NOT_BELOW', SQLERRM;
    END IF;
  END;
  -- put the tree back the way the rest of the file expects it
  PERFORM pg_temp.as_user(o);
  DELETE FROM public.admin_permission_grants WHERE admin_id = cta AND permission = 'ORDER_MANAGE';
  UPDATE public.admin_management SET supervisor_id = ca WHERE admin_id = ga;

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

  -- the owner, because a non-owner meets the suspension cap at the second one and
  -- this section is about the batch boundary in the legacy loop, not the cap
  PERFORM pg_temp.as_user(o);
  FOREACH u IN ARRAY v LOOP
    PERFORM public.deactivate_admin(u, '886 D batch');
  END LOOP;
  SELECT count(*) INTO n FROM public.admin_management WHERE admin_id = ANY (v) AND is_active;
  IF n <> 0 THEN
    RAISE EXCEPTION '886 D: % of the 11 targets are still active after the loop', n;
  END IF;

  -- E. demotion: owner-only, both forms
  -- E1: a governorate admin with ADMIN_ROLE_ASSIGN demotes the center admin under
  -- him. Level, region and supervision all pass, so without the demotion rule this
  -- call deletes cta's management row and clears its grants.
  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.assign_admin_role(cta, 'customer', '886 E delegated demotion');
    RAISE EXCEPTION '886 E: a delegated admin demoted a subordinate through the uuid form';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'DEMOTE_ADMIN_NEEDS_OWNER' THEN
      RAISE EXCEPTION '886 E: uuid-form demotion refused with %, expected DEMOTE_ADMIN_NEEDS_OWNER', SQLERRM;
    END IF;
  END;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = cta AND is_active) THEN
    RAISE EXCEPTION '886 E: the refused demotion still removed the target''s management row';
  END IF;

  -- E2: the same call with 'admin' is not a demotion and must not be refused
  PERFORM public.assign_admin_role(cta, 'admin', '886 E no-op role refresh');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = cta AND is_active) THEN
    RAISE EXCEPTION '886 E: an admin-scope role refresh was treated as a demotion';
  END IF;

  -- E3: the email form, by a country admin (the form still enters 385's body, whose
  -- _is_country_admin_uid gate a governorate actor cannot pass - that is a separate
  -- finding, so this case uses the actor who does reach the write)
  PERFORM pg_temp.as_user(ca);
  BEGIN
    PERFORM public.assign_admin_role((SELECT email FROM public.users WHERE id = ga),
                                     'customer', '886 E delegated demotion by email');
    RAISE EXCEPTION '886 E: a delegated admin demoted a subordinate through the email form';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'DEMOTE_ADMIN_NEEDS_OWNER' THEN
      RAISE EXCEPTION '886 E: email-form demotion refused with %, expected DEMOTE_ADMIN_NEEDS_OWNER', SQLERRM;
    END IF;
  END;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = ga AND is_active) THEN
    RAISE EXCEPTION '886 E: the refused email-form demotion still removed the row';
  END IF;

  -- E4: and an admin-scope name on the same form is not a demotion either
  PERFORM public.assign_admin_role((SELECT email FROM public.users WHERE id = ga),
                                   'governorate_admin', '886 E no-op by email');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = ga AND is_active) THEN
    RAISE EXCEPTION '886 E: an admin-scope name by email was treated as a demotion';
  END IF;

  -- E5: the owner demotes the same target, and the row goes
  PERFORM pg_temp.as_user(o);
  PERFORM public.assign_admin_role(cta, 'customer', '886 E owner demotion');
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = cta) THEN
    RAISE EXCEPTION '886 E: the owner''s demotion did not remove the management row';
  END IF;
END $$;

ROLLBACK;
