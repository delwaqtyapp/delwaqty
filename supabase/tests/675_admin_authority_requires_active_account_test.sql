-- Run after 675. Fixtures rolled back.
-- Verifies:
--   A. the owner stays absolute - an owner row whose account_status is not
--      'active' still answers is_admin() and has_permission() true, because the
--      owner branch is deliberately unconditional (a bad status value must never
--      lock the only account that can fix it);
--   B. an active admin with an active admin_management row is still an active
--      admin (nothing regressed for the normal case);
--   C. a restricted, suspended, banned or deactivated admin is not an active
--      admin and holds no permission, even though their admin_management row is
--      active. 'restricted' is in scope on purpose: the warning and fine
--      sanctions map to it, so an admin who was just formally warned or fined
--      would otherwise keep every admin power;
--   D. an admin whose admin_management row is inactive is not an active admin
--      (pre-675 behaviour, unchanged);
--   E. promoting a suspended member still succeeds and still writes the grant,
--      but confers no authority until the account is active again.
--
-- Every admin fixture carries an admin_region_assignments row. has_permission
-- denies an unassigned admin with no region argument before it reaches the
-- grant check (361, unchanged by 648/651), so without those rows the positive
-- asserts would fail on the correct body and the negative ones would pass for
-- the wrong reason. EG-ALX is seeded by 301.

BEGIN;

DO $$
DECLARE
  own  uuid := gen_random_uuid();
  act  uuid := gen_random_uuid();
  res  uuid := gen_random_uuid();
  sus  uuid := gen_random_uuid();
  ban  uuid := gen_random_uuid();
  dea  uuid := gen_random_uuid();
  off  uuid := gen_random_uuid();
  sus2 uuid := gen_random_uuid();
  v_res jsonb;
  v_grants int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[own,act,res,sus,ban,dea,off,sus2]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own,  own::text||'@x.invalid',  'owner',  'active'),
    (act,  act::text||'@x.invalid',  'admin',  'active'),
    (res,  res::text||'@x.invalid',  'admin',  'restricted'),
    (sus,  sus::text||'@x.invalid',  'admin',  'suspended'),
    (ban,  ban::text||'@x.invalid',  'admin',  'banned'),
    (dea,  dea::text||'@x.invalid',  'admin',  'deactivated'),
    (off,  off::text||'@x.invalid',  'admin',  'active'),
    (sus2, sus2::text||'@x.invalid', 'customer','suspended')
  -- auth.users insert above fires on_auth_user_created -> handle_new_user(),
  -- which already wrote these public.users rows (default role/status), so the
  -- fixture has to update rather than insert. Same shape as 626.
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    SELECT z, own, true FROM unnest(ARRAY[act,res,sus,ban,dea]) z;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (off, own, false);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    SELECT z, '00000000-0000-0000-0000-000000000101'::uuid, 'descendants', own
      FROM unnest(ARRAY[act,res,sus,ban,dea,off]) z;

  -- ─── B. the normal case still works ─────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', act::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',act,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT public.is_admin(),
    '675: an active admin stopped being an active admin';
  ASSERT public.has_permission('MEMBER_VIEW'),
    '675: an active admin lost a default in-scope permission';
  -- control: SETTINGS_EDIT is not a default permission and act holds no grant,
  -- so a false here proves the grant check is live and the SETTINGS_EDIT
  -- negatives below are not trivially true.
  ASSERT NOT public.has_permission('SETTINGS_EDIT'),
    '675: control failed - SETTINGS_EDIT reads as held without a grant';
  PERFORM set_config('role','none',true);

  -- ─── C. a restricted / sanctioned / banned / deactivated admin has none ─
  PERFORM set_config('request.jwt.claim.sub', res::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',res,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: a restricted admin is still an active admin (a warning or fine sanction would be cosmetic)';
  ASSERT NOT public.has_permission('MEMBER_VIEW'),
    '675: a restricted admin still holds a permission';
  ASSERT NOT public.has_permission('SETTINGS_EDIT'),
    '675: a restricted admin still holds SETTINGS_EDIT';
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', sus::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',sus,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: a suspended admin is still an active admin';
  ASSERT NOT public.has_permission('MEMBER_VIEW'),
    '675: a suspended admin still holds a permission';
  ASSERT NOT public.has_permission('SETTINGS_EDIT'),
    '675: a suspended admin still holds SETTINGS_EDIT';
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', ban::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ban,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: a banned admin is still an active admin';
  ASSERT NOT public.has_permission('MEMBER_VIEW'),
    '675: a banned admin still holds a permission';
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', dea::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dea,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: a deactivated admin is still an active admin';
  PERFORM set_config('role','none',true);

  -- ─── D. an inactive admin_management row still means no authority ───────
  PERFORM set_config('request.jwt.claim.sub', off::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',off,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: an admin with an inactive admin_management row is still an active admin';
  PERFORM set_config('role','none',true);

  -- ─── A. the owner stays absolute ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT public.is_admin(), '675: the owner is not an active admin';
  ASSERT public.has_permission('SETTINGS_EDIT'),
    '675: the owner lost SETTINGS_EDIT';
  PERFORM set_config('role','none',true);

  -- The owner branch is unconditional on purpose: even a suspended owner row
  -- keeps full authority, so no status value can lock the platform out.
  UPDATE public.users SET account_status = 'suspended' WHERE id = own;
  PERFORM set_config('role','authenticated',true);
  ASSERT public.is_admin(),
    '675: a suspended owner lost admin authority (the owner must stay absolute)';
  ASSERT public.has_permission('MEMBER_VIEW'),
    '675: a suspended owner lost a permission (the owner must stay absolute)';
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'active' WHERE id = own;

  -- ─── E. promoting a suspended member confers no authority ──────────────
  PERFORM set_config('role','authenticated',true);
  -- 1414 refuses a promotion to admin without a branch (REGION_REQUIRED), so the
  -- setup now names the same region the manual row below uses.
  v_res := public.admin_promote_and_configure_member(
             sus2, 'admin', '00000000-0000-0000-0000-000000000101'::uuid,
             ARRAY['SETTINGS_EDIT']::text[]);
  ASSERT (v_res->>'ok')::boolean IS TRUE,
    format('675: promoting a suspended member failed outright (%s)', v_res::text);
  PERFORM set_config('role','none',true);

  -- the region row the promote path writes for sus2; ON CONFLICT DO NOTHING
  -- because 1414's promote writes it itself, so the only thing standing between
  -- sus2 and a permission is 675 either way
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (sus2, '00000000-0000-0000-0000-000000000101'::uuid, 'descendants', own)
  ON CONFLICT DO NOTHING;

  -- the grant was written - the fix is at the authorization gate, not in the
  -- promote path, so this row existing is expected and is not authority
  SELECT count(*) INTO v_grants
    FROM public.admin_permission_grants
   WHERE admin_id = sus2 AND permission = 'SETTINGS_EDIT';
  ASSERT v_grants = 1,
    '675: the promote path did not write the grant it was asked for';

  PERFORM set_config('request.jwt.claim.sub', sus2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',sus2,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.is_admin(),
    '675: a promoted suspended member became an active admin';
  ASSERT NOT public.has_permission('SETTINGS_EDIT'),
    '675: a promoted suspended member holds SETTINGS_EDIT';
  PERFORM set_config('role','none',true);

  -- and once the account is active again the same promotion does confer it
  UPDATE public.users SET account_status = 'active' WHERE id = sus2;
  PERFORM set_config('role','authenticated',true);
  ASSERT public.is_admin(),
    '675: an admin did not become active again after their account was reactivated';
  ASSERT public.has_permission('SETTINGS_EDIT'),
    '675: a reactivated admin does not hold their grant';
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
