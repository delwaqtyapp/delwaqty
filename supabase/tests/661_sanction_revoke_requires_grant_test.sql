-- Run after migrations 658 and 661. Fixtures rolled back.
--   A. the asymmetry #1492 reported: a zero-grant admin passes the old
--      MEMBER_MODERATE default gate and is refused by the exec guard;
--   B. an explicit grant covering the member's region lifts the sanction;
--   C. lifting a permanent ban needs MEMBER_BAN - MEMBER_SUSPEND is not enough,
--      and the owner can always lift;
--   D. the appeal path follows the same rule: the region's duty admin without
--      the code is refused, with the code the appeal is approved;
--   E. a non-admin actor is untouched.
BEGIN;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  m3 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid();
  s2 uuid := gen_random_uuid();
  s3 uuid := gen_random_uuid();
  s4 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  ap uuid := gen_random_uuid();
  v_res jsonb;
  v_status text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),
    (m1,m1::text||'@example.invalid'),(m2,m2::text||'@example.invalid'),
    (m3,m3::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,m1,m2,m3)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T661-1','city','اختبار ٦٦١',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a1,r1,o,'descendants');
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES
    (m1,r1,'verified'),(m2,r1,'verified'),(m3,r1,'verified') -- 1424: authority region
    ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id;

  INSERT INTO public.sanctions(id,target_user_id,target_role,sanction_type,reason,
                               amount,duration_days,approving_admin_id,issued_by,
                               is_active,action_status)
  VALUES
    (s1,m1,'customer','suspension','t661 A/B',0,5,o,o,true,'active'),
    (s2,m2,'customer','permanent_ban','t661 C',0,0,o,o,true,'active'),
    (s3,m3,'customer','suspension','t661 D',0,5,o,o,true,'active');

  -- A. zero grants: the old MEMBER_MODERATE default gate still passes, the
  --    exec guard must refuse
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  IF NOT public.has_permission('MEMBER_MODERATE', r1) THEN
    RAISE EXCEPTION '661 A: precondition - the default matrix should still grant MEMBER_MODERATE';
  END IF;
  PERFORM pg_temp.must_fail(
    format('SELECT public.revoke_sanction(%L,%L)', s1, 't661 A'),
    'A: zero-grant admin lifts a suspension');
  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s1;
  IF v_status <> 'active' THEN
    RAISE EXCEPTION '661 A: sanction must stay active, got %', v_status;
  END IF;

  -- B. explicit grant covering the member's region
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MEMBER_SUSPEND',r1,o);
  PERFORM public.revoke_sanction(s1, 't661 B');
  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s1;
  IF v_status <> 'revoked' THEN
    RAISE EXCEPTION '661 B: granted admin must be able to lift, got %', v_status;
  END IF;

  -- C. a ban needs MEMBER_BAN, which MEMBER_SUSPEND does not cover
  PERFORM pg_temp.must_fail(
    format('SELECT public.revoke_sanction(%L,%L)', s2, 't661 C'),
    'C: lifting a ban with MEMBER_SUSPEND only');
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM public.revoke_sanction(s2, 't661 C owner');
  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s2;
  IF v_status <> 'revoked' THEN
    RAISE EXCEPTION '661 C: the owner must be able to lift a ban, got %', v_status;
  END IF;

  -- D. the appeal path: duty admin without the code, then with it.
  --    Case B's grant is still in force here, so it is dropped first:
  --    without this the duty admin holds MEMBER_SUSPEND legitimately and
  --    decide_appeal is right to approve.
  INSERT INTO public.appeals(id,user_id,sanction_id,status,region_id)
    VALUES (ap,m3,s3,'pending',r1);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  DELETE FROM public.admin_permission_grants WHERE admin_id = a1 AND permission = 'MEMBER_SUSPEND';
  PERFORM pg_temp.must_fail(
    format('SELECT public.decide_appeal(%L,true,%L)', ap, 't661 D'),
    'D: duty admin approves an appeal without the code');
  IF (SELECT status FROM public.appeals WHERE id = ap) <> 'pending' THEN
    RAISE EXCEPTION '661 D: appeal must stay pending';
  END IF;
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MEMBER_SUSPEND',r1,o);
  v_res := public.decide_appeal(ap, true, 't661 D granted');
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '661 D: granted duty admin must approve the appeal, got %', v_res;
  END IF;
  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s3;
  IF v_status <> 'revoked' THEN
    RAISE EXCEPTION '661 D: appeal approval must lift the sanction, got %', v_status;
  END IF;

  -- E. a non-admin actor is untouched
  PERFORM public._exec_requires_grant(m1, 'MEMBER_BAN', NULL);

  -- F. a grant in the wrong region does not lift a sanction (#1504). a1 keeps
  --    write scope over r1, so this isolates the grant's region from scope.
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r2,'T661-2','city','اختبار ٦٦١ ب',NULL);
  DELETE FROM public.admin_permission_grants
   WHERE admin_id = a1 AND permission = 'MEMBER_SUSPEND';
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MEMBER_SUSPEND',r2,o);
  INSERT INTO public.sanctions(id,target_user_id,target_role,sanction_type,reason,
                               amount,duration_days,approving_admin_id,issued_by,
                               is_active,action_status)
  VALUES (s4,m1,'customer','suspension','t661 F',0,5,o,o,true,'active');
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM pg_temp.must_fail(
    format('SELECT public.revoke_sanction(%L,%L)', s4, 't661 F'),
    'F: a grant in another region lifts a sanction');
  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s4;
  IF v_status <> 'active' THEN
    RAISE EXCEPTION '661 F: the sanction must stay active, got %', v_status;
  END IF;
END $$;

ROLLBACK;
