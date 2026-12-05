-- 847: admin_roles is display-only and admin_effective_permissions reports what
-- has_permission really grants. Fixture: owner, an active admin with a region and
-- one explicit grant who carries a seeded legacy role_key, an admin with no region
-- (inactive), and a stranger. Called as `authenticated`.
BEGIN;

CREATE TEMP TABLE t847 (own uuid, adm uuid, off uuid, str uuid, r uuid) ON COMMIT DROP;
INSERT INTO t847 SELECT gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid();

INSERT INTO auth.users(id, email)
  SELECT own, 'z847.own@example.invalid' FROM t847
  UNION ALL SELECT adm, 'z847.adm@example.invalid' FROM t847
  UNION ALL SELECT off, 'z847.off@example.invalid' FROM t847
  UNION ALL SELECT str, 'z847.str@example.invalid' FROM t847;
UPDATE public.users SET role = 'owner' WHERE id = (SELECT own FROM t847);
UPDATE public.users SET role = 'admin', role_key = 'operations_admin' WHERE id = (SELECT adm FROM t847);
UPDATE public.users SET role = 'admin' WHERE id = (SELECT off FROM t847);

INSERT INTO public.regions(id, code, type, name_ar, name_en)
  SELECT r, 'T847R', 'governorate', 'اختبار ٨٤٧', 'T847' FROM t847;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT adm, own, true, own FROM t847
  UNION ALL SELECT off, own, false, own FROM t847;
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT adm, r, 'self', own FROM t847;
-- one explicit grant that is NOT in the default list
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  SELECT adm, 'FINANCIAL_VIEW', NULL::uuid, own FROM t847;

SELECT set_config('z847.own', own::text, true), set_config('z847.adm', adm::text, true),
       set_config('z847.off', off::text, true), set_config('z847.str', str::text, true)
  FROM t847;

DO $$
BEGIN
  ASSERT public._is_active_admin_uid(current_setting('z847.adm')::uuid),
         '847 fixture: the admin must be active';
  ASSERT NOT (public._default_admin_permissions() @> ARRAY['FINANCIAL_VIEW']),
         '847 fixture: FINANCIAL_VIEW must not be a default, or the explicit grant proves nothing';
  -- every seeded role is display-only
  ASSERT (SELECT count(*) FROM public.admin_roles) > 0, '847: seeded roles must exist';
  ASSERT NOT EXISTS (SELECT 1 FROM public.admin_roles WHERE NOT display_only),
         '847: every admin_roles row must be display-only';
END $$;

CREATE TEMP TABLE r847 (who text, res jsonb, err text) ON COMMIT DROP;
GRANT ALL ON r847 TO authenticated;

DO $$
DECLARE w text; v_res jsonb; v_err text;
BEGIN
  FOREACH w IN ARRAY ARRAY['own', 'adm', 'off'] LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', current_setting('z847.own'), 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', current_setting('z847.own'), true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    INSERT INTO r847 VALUES (w, public.admin_effective_permissions(current_setting('z847.' || w)::uuid), NULL);
    EXECUTE 'RESET ROLE';
  END LOOP;
  -- the owner reads the list the client shows (get_admin_permissions) for the same admin
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('z847.own'), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', current_setting('z847.own'), true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO r847 VALUES ('gap', public.get_admin_permissions(current_setting('z847.adm')::uuid), NULL);
  EXECUTE 'RESET ROLE';
  -- self read by the admin
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('z847.adm'), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', current_setting('z847.adm'), true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO r847 VALUES ('adm_self', public.admin_effective_permissions(current_setting('z847.adm')::uuid), NULL);
  EXECUTE 'RESET ROLE';
  -- a stranger asking about someone else is refused
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('z847.str'), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', current_setting('z847.str'), true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.admin_effective_permissions(current_setting('z847.adm')::uuid);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  EXECUTE 'RESET ROLE';
  INSERT INTO r847 VALUES ('str', NULL, v_err);
END $$;

DO $$
DECLARE a jsonb := (SELECT res FROM r847 WHERE who = 'adm');
BEGIN
  -- the legacy seeded list for operations_admin no longer leaks as authority
  ASSERT a ->> 'role' = 'operations_admin', '847: role label still reported';
  ASSERT (a ->> 'role_is_label_only')::boolean, '847: the role must be reported as label only';
  ASSERT NOT (a -> 'role_permissions' ? 'DISPATCH_MANUAL'),
         '847: role_permissions must not carry the legacy seeded codes';
  ASSERT a -> 'role_permissions' = to_jsonb(public._default_admin_permissions()),
         '847: role_permissions is the real default list for an active admin';
  -- effective = default list + the explicit grant, and nothing else
  ASSERT a -> 'effective' ? 'FINANCIAL_VIEW', '847: the explicit grant is effective';
  ASSERT a -> 'effective' ? 'ORDER_VIEW', '847: a default code is effective';
  ASSERT jsonb_array_length(a -> 'effective')
         = cardinality(ARRAY(SELECT DISTINCT x FROM unnest(public._default_admin_permissions() || ARRAY['FINANCIAL_VIEW']) x)),
         '847: effective must be exactly default + explicit grants';
  ASSERT NOT (a -> 'effective' ? 'SETTINGS_EDIT'), '847: a code nobody gave must not be effective';
  -- agrees with get_admin_permissions, the list the client shows
  ASSERT (SELECT array_agg(x ORDER BY x) FROM jsonb_array_elements_text(a -> 'effective') x)
       = (SELECT array_agg(x ORDER BY x) FROM jsonb_array_elements_text(
            (SELECT res FROM r847 WHERE who = 'gap') -> 'effective') x),
         '847: effective must equal what get_admin_permissions shows the client';
  -- owner: no list is claimed
  ASSERT (SELECT (res ->> 'is_owner')::boolean FROM r847 WHERE who = 'own'), '847: owner flagged';
  ASSERT (SELECT res -> 'effective' FROM r847 WHERE who = 'own') = 'null'::jsonb,
         '847: the owner is not given a made-up list';
  -- inactive admin: explicit grants only (none here), and no role claim
  ASSERT jsonb_array_length((SELECT res -> 'effective' FROM r847 WHERE who = 'off')) = 0,
         '847: an inactive admin has no effective permissions';
  ASSERT jsonb_array_length((SELECT res -> 'role_permissions' FROM r847 WHERE who = 'off')) = 0,
         '847: an inactive admin gets no role permissions';
  -- self read matches the owner read
  ASSERT (SELECT res FROM r847 WHERE who = 'adm_self') = a, '847: self read equals the owner read';
  -- stranger refused
  ASSERT (SELECT err FROM r847 WHERE who = 'str') LIKE '%restricted to the subject or an active admin%',
         '847: a stranger must be refused';
  RAISE NOTICE '847 roles display-only test: all assertions passed';
END $$;

ROLLBACK;
