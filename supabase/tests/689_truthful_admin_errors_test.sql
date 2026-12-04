-- Run after 689. Fixtures rolled back.
-- Verifies the SQL side (ADM-008 + ADM-011 + ADM-013 + ADM-015).
-- ADM-012 is Dart-only and is covered by the page patch + code review
-- (see README).
--   A. list_members by a customer (no MEMBER_VIEW) raises 42501 with
--      MEMBER_VIEW in the message (was: an empty set);
--   B. list_members by an admin holding MEMBER_VIEW runs;
--   C. member_ops_list by a customer raises 42501 (was: an empty set);
--   D. member_ops_list by the MEMBER_VIEW admin runs;
--   E. admin_dashboard_metrics by a customer raises 42501 with
--      ANALYTICS_VIEW in the message (was: all zeros);
--   F. admin_dashboard_metrics by the ANALYTICS_VIEW admin returns data;
--   G. get_or_create_grace by a MEMBER_MODERATE admin for a bogus id
--      raises 'Member not found' (was: a 409 FK error);
--   H. get_or_create_grace for a real member returns the grace row;
--   I. get_or_create_grace by the member themself returns the row;
--   J. get_admin_permissions: a merchant viewing itself gets
--      authorized=true (may view) but is_admin=false (ADM-015);
--   K. the owner viewing that merchant: authorized=true, is_admin=false;
--   L. an admin viewing a non-subordinate merchant: authorized=false,
--      is_admin=false;
--   M. an admin viewing their subordinate admin: authorized=true,
--      is_admin=true;
--   N. an admin viewing themself: authorized=true, is_admin=true;
--   O. the owner viewing an admin: authorized=true, is_admin=true;
--   P. platform_collection_audit by a customer raises 42501 (was: a
--      silent NULL); unauthenticated still gets NULL; the owner gets
--      the audit;
--   Q. platform_settlement_audit: same three checks as P.

BEGIN;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  a2 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  v_root uuid;
  v_err text;
  v_state text;
  v_grace public.grace_accounts;
  v_j jsonb;
  n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@x.invalid'),(a1,a1::text||'@x.invalid'),
    (a2,a2::text||'@x.invalid'),(c1,c1::text||'@x.invalid'),
    (mo,mo::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (o,  o::text||'@x.invalid',  'owner',    'active'),
    (a1, a1::text||'@x.invalid', 'admin',    'active'),
    (a2, a2::text||'@x.invalid', 'admin',    'active'),
    (c1, c1::text||'@x.invalid', 'customer', 'active'),
    (mo, mo::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (a1, o, true),
    (a2, a1, true);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T689-1','city','اختبار ٦٨٩',NULL),
    (r1c,'T689-1C','district','اختبار ٦٨٩ج',r1);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (a1, r1, 'descendants', o),
    (a2, r1c, 'self', o);
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NOT NULL THEN
    INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
      (a1, 'MEMBER_VIEW', v_root, o),
      (a1, 'MEMBER_MODERATE', v_root, o),
      (a1, 'ANALYTICS_VIEW', v_root, o);
  END IF;
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
    (a1, 'MEMBER_VIEW', r1, o),
    (a1, 'MEMBER_MODERATE', r1, o),
    (a1, 'ANALYTICS_VIEW', r1, o);

  -- ─── A/B. list_members ────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    SELECT count(*) INTO n FROM public.list_members();
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  ASSERT v_state = '42501' AND v_err LIKE '%MEMBER_VIEW%',
    format('689 A: expected 42501 MEMBER_VIEW, got %s %s', v_state, v_err);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  SELECT count(*) INTO n FROM public.list_members();
  -- runs (count may be 0 or more; the point is no refusal)

  -- ─── C/D. member_ops_list ─────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    SELECT count(*) INTO n FROM public.member_ops_list();
    v_err := 'NO ERROR'; v_state := NULL;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  ASSERT v_state = '42501' AND v_err LIKE '%MEMBER_VIEW%',
    format('689 C: expected 42501 MEMBER_VIEW, got %s %s', v_state, v_err);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  SELECT count(*) INTO n FROM public.member_ops_list();

  -- ─── E/F. admin_dashboard_metrics ─────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    v_j := public.admin_dashboard_metrics();
    v_err := 'NO ERROR'; v_state := NULL;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  ASSERT v_state = '42501' AND v_err LIKE '%ANALYTICS_VIEW%',
    format('689 E: expected 42501 ANALYTICS_VIEW, got %s %s', v_state, v_err);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v_j := public.admin_dashboard_metrics();
  ASSERT v_j ? 'totalUsers',
    format('689 F: unexpected metrics: %s', v_j);

  -- ─── G. grace for a bogus id ──────────────────────────────────────────
  BEGIN
    v_grace := public.get_or_create_grace(gen_random_uuid());
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'Member not found',
    format('689 G: expected Member not found, got %s', v_err);

  -- ─── H. grace for a real member (admin path) ──────────────────────────
  v_grace := public.get_or_create_grace(c1);
  ASSERT v_grace.user_id = c1,
    format('689 H: grace row not returned for the member: %s', v_grace);

  -- ─── I. grace by the member themself ──────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  v_grace := public.get_or_create_grace(c1);
  ASSERT v_grace.user_id = c1, '689 I: self grace lookup failed';

  -- ─── J-O. get_admin_permissions 'is_admin' ────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v_j := public.get_admin_permissions(mo);
  ASSERT (v_j->>'authorized')::boolean IS TRUE AND (v_j->>'is_admin')::boolean IS FALSE,
    format('689 J: merchant self-read should be authorized=true is_admin=false: %s', v_j);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_j := public.get_admin_permissions(mo);
  ASSERT (v_j->>'authorized')::boolean IS TRUE AND (v_j->>'is_admin')::boolean IS FALSE,
    format('689 K: owner viewing merchant: %s', v_j);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v_j := public.get_admin_permissions(mo);
  ASSERT (v_j->>'authorized')::boolean IS FALSE AND (v_j->>'is_admin')::boolean IS FALSE,
    format('689 L: admin viewing non-subordinate merchant: %s', v_j);
  v_j := public.get_admin_permissions(a2);
  ASSERT (v_j->>'authorized')::boolean IS TRUE AND (v_j->>'is_admin')::boolean IS TRUE,
    format('689 M: admin viewing subordinate: %s', v_j);
  v_j := public.get_admin_permissions(a1);
  ASSERT (v_j->>'authorized')::boolean IS TRUE AND (v_j->>'is_admin')::boolean IS TRUE,
    format('689 N: admin viewing self: %s', v_j);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_j := public.get_admin_permissions(a1);
  ASSERT (v_j->>'authorized')::boolean IS TRUE AND (v_j->>'is_admin')::boolean IS TRUE,
    format('689 O: owner viewing admin: %s', v_j);

  -- ─── P. platform_collection_audit ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    v_j := public.platform_collection_audit();
    v_err := 'NO ERROR'; v_state := NULL;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  ASSERT v_state = '42501' AND v_err LIKE '%platform owner only%',
    format('689 P: expected 42501 owner-only, got %s %s', v_state, v_err);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_j := public.platform_collection_audit();
  ASSERT v_j IS NULL, '689 P: unauthenticated caller should still get NULL';
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_j := public.platform_collection_audit();
  ASSERT v_j ? 'summary',
    format('689 P: owner should get the audit: %s', v_j);

  -- ─── Q. platform_settlement_audit ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    v_j := public.platform_settlement_audit();
    v_err := 'NO ERROR'; v_state := NULL;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  ASSERT v_state = '42501' AND v_err LIKE '%platform owner only%',
    format('689 Q: expected 42501 owner-only, got %s %s', v_state, v_err);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_j := public.platform_settlement_audit();
  ASSERT v_j IS NULL, '689 Q: unauthenticated caller should still get NULL';
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_j := public.platform_settlement_audit();
  ASSERT v_j ? 'summary',
    format('689 Q: owner should get the audit: %s', v_j);

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

ROLLBACK;
