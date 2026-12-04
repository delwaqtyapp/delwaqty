-- Run after 684. Fixtures rolled back.
-- Verifies (ADM-001):
--   A. a country admin holding MEMBER_WARN scoped to the root region can
--      warn a member with NO region preference (before 684: "MEMBER_WARN
--      has not been granted to you");
--   B. a small-region admin holding MEMBER_SUSPEND for a child region
--      still CANNOT warn that same region-less member (655 ruling: an
--      unresolved member sits at the root; only a country-level grant
--      covers it);
--   C. the same country admin can decide verification for the region-less
--      member (before 684: "Not authorized");
--   D. a scoped sanction on a member WITH a region still works (control);
--   E. the delete gate maps the same way: a country admin's
--      MEMBER_DELETE grant covers a region-less member, a child-region
--      grant does not.
--
-- The fixtures mirror the 658 test (root region + child region, country
-- admin with descendants on the root, region admin with self on the
-- child). account_status is 'active' everywhere (675 rule).

BEGIN;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  a2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  v_root uuid;
  v_err text;
  v_status text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@x.invalid'),(a1,a1::text||'@x.invalid'),
    (a2,a2::text||'@x.invalid'),(m1,m1::text||'@x.invalid'),
    (m2,m2::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,account_status,verification_status,
                           id_card_url,profile_photo_url) VALUES
    (o,  o::text||'@x.invalid',  'owner',    'active', 'approved', NULL, NULL),
    (a1, a1::text||'@x.invalid', 'admin',    'active', 'approved', NULL, NULL),
    (a2, a2::text||'@x.invalid', 'admin',    'active', 'approved', NULL, NULL),
    (m1, m1::text||'@x.invalid', 'customer', 'active', 'pending',  'doc', 'photo'),
    (m2, m2::text||'@x.invalid', 'customer', 'active', 'approved', NULL, NULL)
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status,
                                 verification_status = excluded.verification_status;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (a1, o, true),
    (a2, a1, true);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T684-1','city','اختبار ٦٨٤',NULL),
    (r1c,'T684-1C','district','اختبار ٦٨٤ج',r1);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (a1, r1, 'descendants', o),
    (a2, r1c, 'self', o);
  -- m2 lives in the child region; m1 has NO region preference at all.
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
    VALUES (m2, r1c, 'manual');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
    (a1, 'MEMBER_WARN', r1, o),
    (a1, 'MEMBER_RESTRICT', r1, o),
    (a1, 'MEMBER_SUSPEND', r1, o),
    (a1, 'MEMBER_MODERATE', r1, o),
    (a1, 'MEMBER_DELETE', r1, o),
    (a2, 'MEMBER_SUSPEND', r1c, o),
    (a2, 'MEMBER_WARN', r1c, o),
    (a2, 'MEMBER_DELETE', r1c, o);
  -- The NULL-region mapping (_ops_scope_region, 361) lands on the
  -- earliest-created root region, NOT on the fixture root r1. The
  -- country admin therefore needs the same codes on the real root too,
  -- exactly as on prod (where the admin's grant IS on the Egypt root).
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NOT NULL THEN
    -- 684 fix: has_permission's scope gate reads ASSIGNMENTS, not grants,
    -- so the country admin must also be assigned to the mapped root
    -- (without this, _region_in_scope(a1, v_root) is false and section A
    -- refuses with 'Not authorized for this member'). ON CONFLICT DO
    -- NOTHING covers v_root = r1 (assignment already present above).
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
      VALUES (a1, v_root, 'descendants', o)
      ON CONFLICT DO NOTHING;
    INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
      (a1, 'MEMBER_WARN', v_root, o),
      (a1, 'MEMBER_RESTRICT', v_root, o),
      (a1, 'MEMBER_SUSPEND', v_root, o),
      (a1, 'MEMBER_MODERATE', v_root, o),
      (a1, 'MEMBER_DELETE', v_root, o);
  END IF;

  -- ─── A. country admin warns the region-less member ─────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM public.issue_sanction(m1, 'warning', 't684 A');
  IF NOT EXISTS (SELECT 1 FROM public.sanctions
                  WHERE target_user_id = m1 AND sanction_type = 'warning'
                    AND is_active) THEN
    RAISE EXCEPTION '684 A: country admin could not warn a region-less member';
  END IF;

  -- ─── B. child-region admin still cannot ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  BEGIN
    PERFORM public.issue_sanction(m1, 'warning', 't684 B');
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  -- 684 fix: post-684 the refusal surfaces at issue_sanction's
  -- has_permission scope gate ('Not authorized for this member'), not at
  -- _exec_requires_grant ('... MEMBER_WARN has not been granted to you'),
  -- because the mapped root v_root is outside a2's assignment scope.
  ASSERT v_err LIKE '%Not authorized for this member%',
    format('684 B: child-region admin warned a region-less member (%s)', v_err);
  ASSERT NOT EXISTS (SELECT 1 FROM public.sanctions
                      WHERE target_user_id = m1 AND sanction_type = 'warning'
                        AND reason = 't684 B'),
    '684 B: the refused warning still landed';

  -- ─── C. country admin decides verification for the region-less member ──
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  PERFORM public.decide_user_verification(m1, 'approve');
  SELECT verification_status INTO v_status FROM public.users WHERE id = m1;
  ASSERT v_status = 'approved',
    format('684 C: verification decision did not land, status is %s', v_status);

  -- ─── D. scoped sanction on a member WITH a region (control) ───────────
  -- 'fine' executes directly (no approval filing); a1's MEMBER_RESTRICT
  -- grant on the root covers m2's child region.
  PERFORM public.issue_sanction(m2, 'fine', 't684 D', 0, 5);
  IF NOT EXISTS (SELECT 1 FROM public.sanctions
                  WHERE target_user_id = m2 AND sanction_type = 'fine'
                    AND is_active) THEN
    RAISE EXCEPTION '684 D: scoped sanction on a regioned member broke';
  END IF;

  -- ─── E. delete gate maps the same way ──────────────────────────────────
  PERFORM public._exec_requires_grant(a1, 'MEMBER_DELETE',
    public._ops_scope_region(public._member_region_id(m1)));
  BEGIN
    PERFORM public._exec_requires_grant(a2, 'MEMBER_DELETE',
      public._ops_scope_region(public._member_region_id(m1)));
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MEMBER_DELETE%',
    format('684 E: child-region grant covered a region-less member (%s)', v_err);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

ROLLBACK;
