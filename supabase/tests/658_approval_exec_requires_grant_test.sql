-- Run after migration 658. Fixtures rolled back.
--   A. the proven hole end to end: a zero-grant subordinate files admin_create
--      and a zero-grant supervisor approves - refused, target not an admin,
--      request still pending (649's exec guard is the one that fires here; the
--      case stays as the end-to-end regression for the reported hole);
--   A2. a code only 658 gates: the same supervisor cannot apply an
--      admin_deactivate through the approval path;
--   B. the default in-scope matrix does not count (ADMIN_SUSPEND is a default,
--      and a zero-grant admin still cannot deactivate);
--   C. a delegable code held by an explicit grant covering the member's region
--      goes through the approval path;
--   D. a grant scoped to another region does not cover;
--   E. a non-admin operational actor is untouched (cancel_order /
--      report_delivery_refusal / delete_user_data rely on this);
--   F. the owner path is unchanged;
--   G. 649's explicit ADMIN_CREATE grant still works - 658 did not make admin
--      management owner-only, because that would regress 649 case B;
--   H. an inactive admin account is refused outright.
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
  a2 uuid := gen_random_uuid();
  a3 uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid();
  t4 uuid := gen_random_uuid();
  t5 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  m3 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v_req uuid;
  v_state text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),
    (a2,a2::text||'@example.invalid'),(a3,a3::text||'@example.invalid'),
    (t1,t1::text||'@example.invalid'),(t4,t4::text||'@example.invalid'),
    (t5,t5::text||'@example.invalid'),(m1,m1::text||'@example.invalid'),
    (m2,m2::text||'@example.invalid'),(m3,m3::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (o,a1,a2,a3,t1,t4,t5,m1,m2,m3)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a1,a2,a3);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a1,o,true,o),(a2,a1,true,o),(a3,a1,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T658-1','city','اختبار ٦٥٨',NULL),
    (r1c,'T658-1C','district','اختبار ٦٥٨ج',r1),
    (r2,'T658-2','city','اختبار ٦٥٨ب',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by) VALUES
    (a1,r1,o),(a2,r1,o);
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES
    (m1,r1,'manual'),(m2,r1,'manual'),(m3,r1,'manual')
    ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id;

  -- A. the proven hole: zero-grant subordinate files, zero-grant supervisor approves
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v_req := public.submit_approval_request(
    'admin_create', 'user', t1,
    jsonb_build_object('user_id', t1::text), 't658 A');
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  RAISE NOTICE 'probe A: uid=% req_approver=% is_sup=% owners=% am_rows=% role_o=%',
    auth.uid(),
    (SELECT required_approver FROM public.approval_requests WHERE id = v_req),
    public.is_supervisor_of(a1, a2),
    (SELECT count(*) FROM public.users WHERE role = 'owner'),
    (SELECT count(*) FROM public.admin_management WHERE admin_id IN (a1,a2)),
    (SELECT role FROM public.users WHERE id = o);
  PERFORM pg_temp.must_fail(
    format('SELECT public.decide_approval_request(%L,%L,%L)', v_req, 'approve', 't658 A'),
    'A: zero-grant supervisor applies admin_create');
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t1) THEN
    RAISE EXCEPTION '658 A: target became an admin';
  END IF;
  SELECT state INTO v_state FROM public.approval_requests WHERE id = v_req;
  IF v_state <> 'pending' THEN
    RAISE EXCEPTION '658 A: request state must stay pending, got %', v_state;
  END IF;

  -- A2. a code only 658 gates: approval-driven deactivation
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v_req := public.submit_approval_request(
    'admin_deactivate', 'admin', a3,
    jsonb_build_object('admin_id', a3::text), 't658 A2');
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM pg_temp.must_fail(
    format('SELECT public.decide_approval_request(%L,%L,%L)', v_req, 'approve', 't658 A2'),
    'A2: zero-grant supervisor applies admin_deactivate');
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management WHERE admin_id = a3 AND is_active
  ) THEN
    RAISE EXCEPTION '658 A2: target admin must stay active';
  END IF;

  -- B. the default matrix does not count
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_deactivate(%L,%L,%L)', a1, a3, 't658 B'),
    'B: zero-grant admin deactivates by default matrix');

  -- C. explicit grant covering the member's region, delegable code
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MEMBER_SUSPEND',r1,o);
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v_req := public.submit_approval_request(
    'member_ban', 'member', m1,
    jsonb_build_object('member_id', m1::text, 'sanction_type', 'suspension',
                       'reason', 't658 C'), 't658 C');
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM public.decide_approval_request(v_req, 'approve', 't658 C');
  IF NOT EXISTS (
    SELECT 1 FROM public.sanctions
     WHERE target_user_id = m1 AND sanction_type = 'suspension'
       AND approving_admin_id = a1
  ) THEN
    RAISE EXCEPTION '658 C: granted supervisor must be able to apply the suspension';
  END IF;

  -- D. a grant scoped elsewhere does not cover
  DELETE FROM public.admin_permission_grants WHERE admin_id = a1 AND permission = 'MEMBER_SUSPEND';
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MEMBER_SUSPEND',r2,o);
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v_req := public.submit_approval_request(
    'member_ban', 'member', m2,
    jsonb_build_object('member_id', m2::text, 'sanction_type', 'suspension',
                       'reason', 't658 D'), 't658 D');
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM pg_temp.must_fail(
    format('SELECT public.decide_approval_request(%L,%L,%L)', v_req, 'approve', 't658 D'),
    'D: grant scoped to another region');

  -- E. a non-admin operational actor is untouched
  PERFORM public._exec_requires_grant(m1, 'MEMBER_BAN', NULL);
  PERFORM public._member_exec_sanction(m1, m3, 'warning', 't658 E');

  -- F. owner path unchanged
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_req := public.submit_approval_request(
    'admin_create', 'user', t4,
    jsonb_build_object('user_id', t4::text), 't658 F');
  PERFORM public.decide_approval_request(v_req, 'approve', 't658 F');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t4) THEN
    RAISE EXCEPTION '658 F: owner must still be able to create admins';
  END IF;

  -- G. 649's explicit ADMIN_CREATE grant still works
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'ADMIN_CREATE',NULL,o);
  PERFORM public._admin_exec_create(a1, t5, a1, NULL, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t5) THEN
    RAISE EXCEPTION '658 G: an explicit ADMIN_CREATE grant must still allow creating';
  END IF;

  -- H. an inactive admin account is refused outright
  UPDATE public.admin_management SET is_active = false WHERE admin_id = a2;
  PERFORM pg_temp.must_fail(
    format('SELECT public._exec_requires_grant(%L,%L,NULL)', a2, 'MEMBER_SUSPEND'),
    'H: inactive admin account');
END $$;

ROLLBACK;
