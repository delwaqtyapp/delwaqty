-- Run after migration 603. Fixtures rolled back.
-- Verifies:
--   A. H1/H2: uni_admin_perm is asserted as the unique index on
--      (admin_id, permission, COALESCE(region_id, nil)) -- no named
--      UNIQUE constraint: Postgres 42809 forbids one on an expression
--      index -- plus duplicate-row behavior checks;
--   B. H3: the owner-only rule is an allowlist -- delegates may grant only
--      _delegable_permission codes, unknown/future codes fail closed;
--   C. H6: legacy promote writes grants in the configured region and its
--      replace-DELETE no longer wipes other regions;
--   D. H4: authenticated holds no INSERT/UPDATE/DELETE on the admin tables,
--      and region assignments go through RPCs (incl. the new remove RPC);
--   E. H5: FORCE RLS is on for all six admin tables;
--   F. M1: deactivation runs the 572 extra-role cleanup;
--   G. M2: deactivation stores the prior role and reactivation restores it;
--   H. M5/M6: get_all_admins returns all regions + per-permission regions,
--      and revoke deletes exactly one (permission, region) pair;
--   I. Execute posture of the new/changed functions.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 42501,
-- insufficient_privilege); success or a different error aborts the test.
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
  o  uuid := gen_random_uuid();   -- owner
  a1 uuid := gen_random_uuid();   -- regional admin, supervisor of a2 and a5
  a2 uuid := gen_random_uuid();   -- subordinate in r1
  a5 uuid := gen_random_uuid();   -- subordinate in r1 and r2 (promote target)
  c1 uuid := gen_random_uuid();   -- customer
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();  -- child of r1
  r2 uuid := gen_random_uuid();
  n int;
  j jsonb;
  v_role text;
  v_admin jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),
    (a2,a2::text||'@example.invalid'),(a5,a5::text||'@example.invalid'),
    (c1,c1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,a2,a5,c1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a1,a2,a5);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a1,o,true,o),(a2,a1,true,o),(a5,a1,true,o);
  -- 1007: one root region only. r1 and r2 are regions an admin is scoped to,
  -- not the platform root, so they hang under it; r1c stays a child of r1.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T603-1','city','اختبار ١',(SELECT id FROM public.regions WHERE parent_region_id IS NULL)),
    (r1c,'T603-1C','district','اختبار ١ج',r1),
    (r2,'T603-2','city','اختبار ٢',(SELECT id FROM public.regions WHERE parent_region_id IS NULL));
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (a1,r1,o,'descendants'),(a2,r1,o,'descendants'),(a2,r2,o,'descendants'),(a5,r1,o,'descendants'),(a5,r2,o,'descendants');

  -- ===================== A. H1/H2: asserted unique index =====================
  -- Postgres forbids a UNIQUE constraint on an expression index (42809),
  -- so 603 keeps the rule in uni_admin_perm and asserts it instead of
  -- converting it. Pin the index (valid, unique, exact COALESCE
  -- expression) and the behavior: a duplicate scoped row, a duplicate
  -- unscoped (NULL region) row, and a nil-uuid row beside a NULL row must
  -- all fail with unique_violation (23505) -- the last two are what a
  -- plain unique index on region_id would NOT catch.
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uni_admin_perm'::regclass
       AND i.indrelid = 'public.admin_permission_grants'::regclass
       AND i.indisunique AND i.indisvalid
       AND pg_get_indexdef(i.indexrelid) LIKE '%COALESCE(region_id, ''00000000-0000-0000-0000-000000000000''::uuid)%'
  ) THEN
    RAISE EXCEPTION '603 H1/H2: uni_admin_perm must be a valid unique index on (admin_id, permission, COALESCE(region_id, nil))';
  END IF;
  -- behavior, on a throwaway admin (c1) and a permission nothing else uses
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id)
    VALUES (c1, 'MEMBER_VIEW', r1);
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_permission_grants(admin_id,permission,region_id) VALUES (%L,%L,%L)', c1, 'MEMBER_VIEW', r1),
    'duplicate scoped grant', '23505');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id)
    VALUES (c1, 'MEMBER_VIEW', NULL);
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_permission_grants(admin_id,permission,region_id) VALUES (%L,%L,NULL)', c1, 'MEMBER_VIEW'),
    'duplicate unscoped grant', '23505');
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_permission_grants(admin_id,permission,region_id) VALUES (%L,%L,%L)', c1, 'MEMBER_VIEW', '00000000-0000-0000-0000-000000000000'),
    'nil-uuid grant beside unscoped grant', '23505');

  -- ===================== B. H3: allowlist, fail closed =====================
  IF NOT public._delegable_permission('ORDER_VIEW') THEN
    RAISE EXCEPTION '603 H3: ORDER_VIEW must be delegable';
  END IF;
  IF NOT public._delegable_permission('MEMBER_VIEW') THEN
    RAISE EXCEPTION '603 H3: MEMBER_VIEW must be delegable';
  END IF;
  IF public._delegable_permission('FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '603 H3: FINANCIAL_VIEW must not be delegable';
  END IF;
  IF public._delegable_permission('VERIFICATION_GRANT') THEN
    RAISE EXCEPTION '603 H3: VERIFICATION_GRANT must not be delegable';
  END IF;
  IF public._delegable_permission('SOME_FUTURE_CODE') THEN
    RAISE EXCEPTION '603 H3: an unknown code must not be delegable (fail closed)';
  END IF;
  IF public._owner_only_permission('ORDER_VIEW') THEN
    RAISE EXCEPTION '603 H3: ORDER_VIEW must not be owner-only';
  END IF;
  IF NOT public._owner_only_permission('FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '603 H3: FINANCIAL_VIEW must be owner-only';
  END IF;
  IF NOT public._owner_only_permission('VERIFICATION_GRANT') THEN
    RAISE EXCEPTION '603 H3: VERIFICATION_GRANT must be owner-only';
  END IF;
  IF NOT public._owner_only_permission('SOME_FUTURE_CODE') THEN
    RAISE EXCEPTION '603 H3: an unknown code must be owner-only (fail closed)';
  END IF;
  -- a delegate still cannot grant an owner-only code, even one it holds
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(a1, 'FINANCIAL_VIEW', r1);
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'FINANCIAL_VIEW', r1), 'financial delegated after 603');

  -- ===================== C. H6: promote is region-scoped =====================
  PERFORM pg_temp.as_user(o);
  PERFORM public.admin_promote_and_configure_member(a5, 'admin', r1, ARRAY['ORDER_VIEW']);
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a5 AND permission = 'ORDER_VIEW' AND region_id = r1;
  IF n <> 1 THEN RAISE EXCEPTION '603 H6: promote must write the grant in r1, got %', n; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a5 AND permission = 'ORDER_VIEW' AND region_id IS NULL;
  IF n <> 0 THEN RAISE EXCEPTION '603 H6: promote must not write an unscoped row when a region is given'; END IF;
  -- seed a second-region grant, then promote in r1 with a different list:
  -- the r2 row must survive the replace, the r1 row outside the list goes.
  PERFORM public.grant_admin_permission(a5, 'ORDER_VIEW', r2);
  PERFORM public.admin_promote_and_configure_member(a5, 'admin', r1, ARRAY['MEMBER_VIEW']);
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a5 AND permission = 'ORDER_VIEW' AND region_id = r2;
  IF n <> 1 THEN RAISE EXCEPTION '603 H6: promote in r1 must not wipe the r2 grant'; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a5 AND permission = 'ORDER_VIEW' AND region_id = r1;
  IF n <> 0 THEN RAISE EXCEPTION '603 H6: promote replace must remove the r1 row outside the list'; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a5 AND permission = 'MEMBER_VIEW' AND region_id = r1;
  IF n <> 1 THEN RAISE EXCEPTION '603 H6: promote must write MEMBER_VIEW in r1'; END IF;

  -- ===================== H. M5/M6: per-region list + revoke =====================
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(a2, 'ORDER_VIEW', r1);
  PERFORM public.grant_admin_permission(a2, 'ORDER_VIEW', r2);
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  j := public.get_all_admins();
  SELECT elem INTO v_admin FROM jsonb_array_elements(j) AS elem
    WHERE elem->>'email' = (SELECT email FROM public.users WHERE id = a2);
  IF v_admin IS NULL THEN RAISE EXCEPTION '603 M6: a2 missing from get_all_admins'; END IF;
  IF jsonb_array_length(v_admin->'regions') <> 2 THEN
    RAISE EXCEPTION '603 M6: a2 must list 2 regions, got %', v_admin->'regions';
  END IF;
  IF jsonb_array_length(v_admin->'permissions') < 2 THEN
    RAISE EXCEPTION '603 M6: a2 must list its per-region grants, got %', v_admin->'permissions';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_admin->'permissions') p
                  WHERE p->>'permission' = 'ORDER_VIEW' AND (p->>'region_id')::uuid = r1)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_admin->'permissions') p
                  WHERE p->>'permission' = 'ORDER_VIEW' AND (p->>'region_id')::uuid = r2) THEN
    RAISE EXCEPTION '603 M6: ORDER_VIEW must appear once per region, got %', v_admin->'permissions';
  END IF;
  -- live field set is preserved (AdminAccount.fromRpc relies on these)
  IF NOT (v_admin ?& ARRAY['id','email','full_name','role','is_active','region_id',
                           'region_name','scope','supervisor_id','supervisor_email',
                           'created_at','regions','permissions']) THEN
    RAISE EXCEPTION '603 M6: get_all_admins dropped a live field, got keys %',
      (SELECT string_agg(k, ',') FROM jsonb_object_keys(v_admin) k);
  END IF;
  IF (v_admin->>'id')::uuid <> a2 THEN
    RAISE EXCEPTION '603 M6: get_all_admins id must be the admin user id';
  END IF;
  RESET ROLE;
  -- gate stays _is_country_admin_uid (not is_admin()): a caller who is not a
  -- country admin gets an empty list; an unknown uid gets an empty list.
  PERFORM pg_temp.as_user(a1);
  SET LOCAL ROLE authenticated;
  IF NOT public._is_country_admin_uid(a1) AND public.get_all_admins() <> '[]'::jsonb THEN
    RAISE EXCEPTION '603 M6: non-country admin must get an empty list';
  END IF;
  RESET ROLE;
  PERFORM pg_temp.as_user(gen_random_uuid());
  SET LOCAL ROLE authenticated;
  IF public.get_all_admins() <> '[]'::jsonb THEN
    RAISE EXCEPTION '603 M6: unknown caller must get an empty list';
  END IF;
  RESET ROLE;
  -- delegate revokes exactly one (permission, region) pair
  PERFORM pg_temp.as_user(a1);
  PERFORM public.revoke_admin_permission(a2, 'ORDER_VIEW', r1);
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND permission = 'ORDER_VIEW' AND region_id = r1;
  IF n <> 0 THEN RAISE EXCEPTION '603 M5: the r1 row must be revoked'; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND permission = 'ORDER_VIEW' AND region_id = r2;
  IF n <> 1 THEN RAISE EXCEPTION '603 M5: the r2 row must survive a scoped revoke'; END IF;

  -- ===================== D. H4: no direct writes; RPCs instead =====================
  IF has_table_privilege('authenticated', 'public.admin_management', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '603 H4: authenticated must not hold writes on admin_management';
  END IF;
  IF has_table_privilege('authenticated', 'public.admin_permission_grants', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '603 H4: authenticated must not hold writes on admin_permission_grants';
  END IF;
  IF has_table_privilege('authenticated', 'public.admin_region_assignments', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '603 H4: authenticated must not hold writes on admin_region_assignments';
  END IF;
  IF has_table_privilege('authenticated', 'public.admin_roles', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '603 H4: authenticated must not hold writes on admin_roles (534)';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.admin_management', 'SELECT') THEN
    RAISE EXCEPTION '603 H4: SELECT on admin_management must stay (status provider reads it)';
  END IF;
  -- direct writes as authenticated fail even for the owner (grant is gone)
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.must_fail(format('INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (%L,%L,''descendants'')', a2, r1), 'direct region upsert as owner');
  PERFORM pg_temp.must_fail(format('INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (%L,%L)', a2, 'ORDER_VIEW'), 'direct grant insert as owner');
  RESET ROLE;
  -- the remove RPC: owner removes a2's r2 assignment, audited; repeat fails
  PERFORM pg_temp.as_user(o);
  PERFORM public.admin_remove_region_assignment(a2, r2);
  SELECT count(*) INTO n FROM public.admin_region_assignments WHERE admin_id = a2 AND region_id = r2;
  IF n <> 0 THEN RAISE EXCEPTION '603 H4: remove RPC must delete the row'; END IF;
  SELECT count(*) INTO n FROM public.activity_logs
    WHERE action = 'ADMIN_REGION_REMOVED' AND resource_id = a2::text;
  IF n <> 1 THEN RAISE EXCEPTION '603 H4: remove must audit once, got %', n; END IF;
  PERFORM pg_temp.must_fail(format('SELECT public.admin_remove_region_assignment(%L,%L)', a2, r2), 'remove twice', 'P0001');
  -- a supervisor in scope can remove; a non-supervisor cannot; self-removal cannot
  PERFORM pg_temp.as_user(a1);
  PERFORM public.admin_remove_region_assignment(a2, r1);
  SELECT count(*) INTO n FROM public.admin_region_assignments WHERE admin_id = a2 AND region_id = r1;
  IF n <> 0 THEN RAISE EXCEPTION '603 H4: supervisor remove must delete the row'; END IF;
  PERFORM pg_temp.as_user(a2);
  PERFORM pg_temp.must_fail(format('SELECT public.admin_remove_region_assignment(%L,%L)', a5, r1), 'non-supervisor remove');
  PERFORM pg_temp.must_fail(format('SELECT public.admin_remove_region_assignment(%L,%L)', a2, r2), 'self remove');

  -- ===================== E. H5: FORCE RLS =====================
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
    WHERE nsp.nspname = 'public'
      AND c.relname IN ('admin_management','admin_permission_grants','admin_region_assignments','admin_roles','user_roles','user_active_role')
      AND c.relrowsecurity AND c.relforcerowsecurity;
  IF n <> 6 THEN RAISE EXCEPTION '603 H5: FORCE RLS must be on for all six admin tables, got %', n; END IF;

  -- ===================== F. M1: cleanup on deactivate =====================
  -- 554's user_roles CHECK allows only ('merchant','driver','delivery',
  -- 'provider'): 'customer' is a primary role, never an extra, so the
  -- "duplicate customer extra" the old fixture seeded can never exist --
  -- the M1 DELETE ... role = 'customer' branch is a no-op by construction
  -- and its audit row can never fire. Mirror 572's f-case instead
  -- (driver -> customer keeps a merchant extra, no audit row): seed two
  -- valid extras and assert both survive, the active role of a held extra
  -- survives, and no cleanup audit row is written.
  PERFORM pg_temp.as_user(o);
  INSERT INTO public.user_roles(user_id, role) VALUES (a2, 'merchant'), (a2, 'driver');
  INSERT INTO public.user_active_role(user_id, role) VALUES (a2, 'merchant')
    ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role;
  PERFORM public._admin_exec_deactivate(o, a2, '603 test');
  SELECT role INTO v_role FROM public.users WHERE id = a2;
  IF v_role <> 'customer' THEN RAISE EXCEPTION '603 M1/M2: deactivate must set role customer, got %', v_role; END IF;
  SELECT count(*) INTO n FROM public.user_roles WHERE user_id = a2 AND role = 'merchant';
  IF n <> 1 THEN RAISE EXCEPTION '603 M1: the valid merchant extra must survive deactivation'; END IF;
  SELECT count(*) INTO n FROM public.user_roles WHERE user_id = a2 AND role = 'driver';
  IF n <> 1 THEN RAISE EXCEPTION '603 M1: the valid driver extra must survive deactivation'; END IF;
  SELECT role INTO v_role FROM public.user_active_role WHERE user_id = a2;
  IF v_role <> 'merchant' THEN RAISE EXCEPTION '603 M1: the active role of a valid extra must survive, got %', v_role; END IF;
  SELECT count(*) INTO n FROM public.activity_logs
    WHERE action = 'USER_ROLES_CLEARED_ON_DEACTIVATE' AND resource_id = a2::text;
  IF n <> 0 THEN RAISE EXCEPTION '603 M1: deactivate must not audit when no extra was cleared, got %', n; END IF;
  -- M1's live branch: a stale active-role pointer -- a role the user does
  -- not hold as an extra and that is not 'customer' -- is cleared on
  -- deactivate (a5 holds no extras, points at 'provider'). No audit row:
  -- the audit only fires when an extra row is removed.
  INSERT INTO public.user_active_role(user_id, role) VALUES (a5, 'provider');
  PERFORM public._admin_exec_deactivate(o, a5, '603 test stale active');
  SELECT role INTO v_role FROM public.users WHERE id = a5;
  IF v_role <> 'customer' THEN RAISE EXCEPTION '603 M1: stale-case deactivate must set role customer, got %', v_role; END IF;
  IF EXISTS (SELECT 1 FROM public.user_active_role WHERE user_id = a5) THEN
    RAISE EXCEPTION '603 M1: a stale active role must be cleared on deactivate';
  END IF;
  SELECT count(*) INTO n FROM public.activity_logs
    WHERE action = 'USER_ROLES_CLEARED_ON_DEACTIVATE' AND resource_id = a5::text;
  IF n <> 0 THEN RAISE EXCEPTION '603 M1: stale-pointer clearing must not audit, got %', n; END IF;

  -- ===================== G. M2: role stored and restored =====================
  SELECT role_before_deactivation INTO v_role FROM public.admin_management WHERE admin_id = a2;
  IF v_role <> 'admin' THEN RAISE EXCEPTION '603 M2: role_before_deactivation must be admin, got %', v_role; END IF;
  PERFORM public._admin_exec_reactivate(o, a2, '603 test');
  SELECT role INTO v_role FROM public.users WHERE id = a2;
  IF v_role <> 'admin' THEN RAISE EXCEPTION '603 M2: reactivate must restore admin, got %', v_role; END IF;
  SELECT role_before_deactivation INTO v_role FROM public.admin_management WHERE admin_id = a2;
  IF v_role IS NOT NULL THEN RAISE EXCEPTION '603 M2: the stored role must be cleared after restore'; END IF;
  SELECT count(*) INTO n FROM public.activity_logs
    WHERE action = 'ADMIN_REACTIVATED' AND resource_id = a2::text
      AND details->>'restored_role' = 'admin';
  IF n <> 1 THEN RAISE EXCEPTION '603 M2: reactivation must audit the restored role, got %', n; END IF;
  -- legacy fallback: a pre-603 deactivation (NULL stored role) restores admin
  UPDATE public.admin_management SET is_active = false, role_before_deactivation = NULL WHERE admin_id = a2;
  UPDATE public.users SET role = 'customer' WHERE id = a2;
  PERFORM public._admin_exec_reactivate(o, a2, '603 legacy test');
  SELECT role INTO v_role FROM public.users WHERE id = a2;
  IF v_role <> 'admin' THEN RAISE EXCEPTION '603 M2: legacy NULL must fall back to admin, got %', v_role; END IF;

  -- ===================== I. execute posture =====================
  IF has_function_privilege('authenticated','public._delegable_permission(text)','EXECUTE') THEN
    RAISE EXCEPTION '603 I: _delegable_permission must stay closed to authenticated';
  END IF;
  IF has_function_privilege('authenticated','public._owner_only_permission(text)','EXECUTE') THEN
    RAISE EXCEPTION '603 I: _owner_only_permission must stay closed to authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated','public.admin_remove_region_assignment(uuid,uuid)','EXECUTE') THEN
    RAISE EXCEPTION '603 I: admin_remove_region_assignment must be callable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated','public.get_all_admins(text,integer)','EXECUTE') THEN
    RAISE EXCEPTION '603 I: get_all_admins must stay callable by authenticated';
  END IF;
END
$$;

ROLLBACK;
