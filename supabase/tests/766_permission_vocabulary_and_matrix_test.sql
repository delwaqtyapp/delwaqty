-- Run after migration 766.
-- A. the vocabulary accepts the canonical codes, the new SETTLE, and the
--    legacy aliases, and still refuses SERVICE_MANAGE (803 deletes its gate).
-- B. an alias stored as a grant lands as its canonical code, and that code
--    works end to end through has_permission (the bug was a path that could
--    never be granted at all).
-- C. assign_order_manual no longer passes the dead code.
-- D. the matrix puts the five finance codes under appointment_only, keeps them
--    out of owner_only, and lists the two new codes in 'all'.
-- E. every role template in admin_roles.default_permissions is canonical after
--    766. The migration rewrites them; on f55c91b it wrote a column that does
--    not exist (admin_roles.permissions), which only a fresh database showed.
-- F. the owner's effective set is the whole vocabulary, so a code added to the
--    list can never again be missing from the owner while the matrix shows it.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  root uuid;
  v_perms jsonb;
  v_matrix jsonb;
  v_text text;
  v_n int;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT root IS NOT NULL, '766: no root region on this database';

  -- ------------------------------------------------------- A. vocabulary --
  ASSERT NOT public._valid_permission('SERVICE_MANAGE'),
    '766: SERVICE_MANAGE is valid again; 803 deletes the only gate that used it';
  ASSERT public._valid_permission('SETTLE'), '766: SETTLE is not a valid code';
  ASSERT public._valid_permission('DISPATCH_MANUAL'), '766: the DISPATCH_MANUAL alias is refused';
  ASSERT public._valid_permission('DELIVERY_VIEW'), '766: the DELIVERY_VIEW alias is refused';
  ASSERT public._valid_permission('TOPUP_APPROVE'), '766: the TOPUP_APPROVE alias is refused';
  ASSERT NOT public._valid_permission('NOT_A_REAL_CODE'), '766: an unknown code validated';

  ASSERT public._canonical_permission('ORDER_ASSIGN') = 'ORDER_DISPATCH', '766: ORDER_ASSIGN mapping';
  ASSERT public._canonical_permission('DISPATCH_MANAGE') = 'ORDER_DISPATCH', '766: DISPATCH_MANAGE mapping';
  ASSERT public._canonical_permission('DISPATCH_MANUAL') = 'ORDER_DISPATCH', '766: DISPATCH_MANUAL mapping';
  ASSERT public._canonical_permission('DELIVERY_ASSIGN') = 'ORDER_DISPATCH', '766: DELIVERY_ASSIGN mapping';
  ASSERT public._canonical_permission('DELIVERY_VIEW') = 'ORDER_VIEW', '766: DELIVERY_VIEW mapping';
  ASSERT public._canonical_permission('TOPUP_APPROVE') = 'FINANCIAL_TOPUP_APPROVE', '766: TOPUP_APPROVE mapping';
  ASSERT public._canonical_permission('ORDER_MANAGE') = 'ORDER_MANAGE', '766: a canonical code was rewritten';

  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@zz766.invalid' FROM unnest(ARRAY[ow, ad]) z;
  INSERT INTO public.users(id, email, role)
    SELECT z, z::text || '@zz766.invalid', 'customer' FROM unnest(ARRAY[ow, ad]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET role = 'admin' WHERE id = ad;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, root, 'descendants');

  -- ---------------------------------- E. the role templates are canonical --
  SELECT count(*) INTO v_n
    FROM public.admin_roles r
    CROSS JOIN LATERAL jsonb_array_elements_text(r.default_permissions) e
   WHERE public._canonical_permission(e) <> e;
  ASSERT v_n = 0,
    format('766: %s role template entries are still non-canonical', v_n);

  -- ------------------------------------------- B. a legacy grant is stored canonically --
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'DISPATCH_MANUAL', ow, root);
  SELECT permission INTO v_text FROM public.admin_permission_grants WHERE admin_id = ad;
  ASSERT v_text = 'ORDER_DISPATCH', format('766: a legacy grant stored as %s, expected ORDER_DISPATCH', v_text);

  -- and that code works end to end: the admin can hold and use it
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.has_permission('ORDER_DISPATCH', root),
    '766: the canonical code of a legacy grant does not work';

  -- ------------------------------------------------- D. the matrix labels --
  v_perms := public.get_permission_matrix();
  v_matrix := v_perms;
  ASSERT v_perms -> 'appointment_only' @> '["FINANCIAL_VIEW"]'::jsonb
     AND v_perms -> 'appointment_only' @> '["FINANCIAL_COLLECT"]'::jsonb
     AND v_perms -> 'appointment_only' @> '["FINANCIAL_TOPUP_APPROVE"]'::jsonb,
    '766: the finance codes are not under appointment_only';
  ASSERT jsonb_array_length(v_perms -> 'appointment_only') = 5,
    format('766: appointment_only holds %s codes, expected 5', jsonb_array_length(v_perms -> 'appointment_only'));
  ASSERT NOT (v_perms -> 'owner_only' @> '["FINANCIAL_VIEW"]'::jsonb),
    '766: FINANCIAL_VIEW is still labelled owner only';
  ASSERT v_perms -> 'owner_only' @> '["PLATFORM_REVENUE"]'::jsonb,
    '766: PLATFORM_REVENUE must stay owner only';
  ASSERT v_perms -> 'all' @> '["SETTLE"]'::jsonb,
    '766: SETTLE is missing from the matrix';
  ASSERT NOT (v_perms -> 'all' @> '["SERVICE_MANAGE"]'::jsonb),
    '766: SERVICE_MANAGE is in the matrix; 803 deletes its only gate';

  -- ------------------- F. the owner holds the whole vocabulary --
  -- The owner's set used to come from a second copy of the list in 651, which
  -- this migration did not grow. The owner then held 49 of the 50 codes the
  -- matrix advertised: SETTLE was missing from the person who is supposed to
  -- hold everything.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_perms := public.get_admin_permissions(ow);
  ASSERT jsonb_array_length(v_perms -> 'effective') = 50,
    format('766 F: the owner holds %s codes, expected 50', jsonb_array_length(v_perms -> 'effective'));
  ASSERT v_perms -> 'effective' @> '["SETTLE"]'::jsonb,
    '766 F: the owner does not hold the code this migration added';
  ASSERT (SELECT array_agg(x ORDER BY x) FROM jsonb_array_elements_text(v_matrix -> 'all') x)
       = (SELECT array_agg(y ORDER BY y) FROM jsonb_array_elements_text(v_perms -> 'effective') y),
    '766 F: the owner does not hold every code the matrix advertises';

  -- ---------------------------------------- C. the dead caller is fixed --
  PERFORM set_config('role', 'none', true);
  v_text := pg_get_functiondef('public.assign_order_manual(uuid,uuid,uuid,text)'::regprocedure);
  ASSERT position('DISPATCH_MANUAL' in v_text) = 0,
    '766: assign_order_manual still passes DISPATCH_MANUAL';
  ASSERT position('ORDER_DISPATCH' in v_text) > 0,
    '766: assign_order_manual does not pass ORDER_DISPATCH';
END $$;

SELECT 'PASS766: one vocabulary, aliases resolve, finance codes labelled appointment' AS result;
ROLLBACK;
