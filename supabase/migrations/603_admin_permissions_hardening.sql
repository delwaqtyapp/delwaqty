-- 603: admin permissions hardening (follow-ups on the 534/553/554 review).
--
-- H1/H2 -- uni_admin_perm was only ever asserted to EXIST by 554 before
--   admin_permission_grants_pkey was dropped. The uniqueness rule for
--   (admin_id, permission, region) lives in a bare unique index, which can
--   be dropped as "just an index" with no constraint-level trace. 603
--   asserts the index is a VALID unique index with the exact expression
--   (A0 guard + the H1/H2 block below) and the pgTAP test pins it -- it
--   does NOT convert the index into a named UNIQUE constraint, because
--   Postgres forbids that: ADD CONSTRAINT ... UNIQUE USING INDEX on an
--   expression index fails with 42809 ("index contains expressions").
--   CI 2026-12-02 failed exactly there. The rule stays enforced by the
--   unique index itself, which has held it since the baseline; there is no
--   rebuild and no window without uniqueness.
-- H3 -- _owner_only_permission was a denylist (FINANCIAL_%, ADMIN_%, plus a
--   list). Any code added to _valid_permission later was delegable by
--   default until someone remembered to extend the denylist. Inverted to an
--   allowlist: _delegable_permission names the 24 codes a delegate may
--   grant, and _owner_only_permission is now NOT delegable, so unknown and
--   future codes fail closed (owner-only). The classification of the 49
--   shipped codes is unchanged; the client mirror test is updated to read
--   the allowlist (test/core/auth/admin_permission_catalog_test.dart).
-- H6 -- _legacy_admin_promote_and_configure_member ignored p_region_id when
--   writing grants (unscoped rows) and its replace-DELETE wiped grants in
--   EVERY region. Grants are now inserted with p_region_id and the DELETE is
--   scoped to that region (IS NOT DISTINCT FROM, so NULL still means the
--   unscoped owner row).
-- H4 -- 534 revoked INSERT/UPDATE/DELETE from authenticated only for
--   TRUNCATE/REFERENCES/TRIGGER on admin_management,
--   admin_permission_grants and admin_region_assignments; the write grants
--   stayed, with RLS policies + the aa_owner_write_guard trigger as the
--   only defense. 603 revokes the write grants from authenticated. The one
--   live client path that wrote a table directly (region assignments, from
--   the regions page) is moved to RPCs first: assign_admin_region already
--   exists for the upsert, and admin_remove_region_assignment is added
--   below for the delete; the Flutter data source is updated in the same
--   change. admin_roles was already fully revoked in 534 (asserted in the
--   603 test, not re-done here).
-- H5 -- FORCE ROW LEVEL SECURITY on the six admin tables. RLS was enabled
--   but the table-owner exemption still applied: if table ownership ever
--   moves off the postgres superuser, policies would silently stop applying
--   to the owner. FORCE closes that. No behavior change today: the tables
--   are owned by postgres (superuser bypasses RLS even under FORCE) and
--   every SECURITY DEFINER helper runs as postgres; direct authenticated
--   access was already policy-bound.
-- M1 -- 572's extra-role cleanup ran on _admin_exec_role only. Deactivation
--   also changes the primary role (to 'customer') without it, so a duplicate
--   'customer' extra and a stale user_active_role pointer survived. The
--   same block now runs in _admin_exec_deactivate (audit
--   USER_ROLES_CLEARED_ON_DEACTIVATE). Valid extras are kept, as in 572.
-- M2 -- deactivation hardcoded users.role = 'customer' and reactivation
--   hardcoded 'admin', losing the prior primary role. The role at
--   deactivation time is now stored on the tree row
--   (admin_management.role_before_deactivation) and reactivation restores
--   it (legacy rows with NULL fall back to 'admin'). Grants are NOT
--   restored: 553's explicit-empty-set rule still stands.
-- M5/M6 -- get_all_admins returned one region_name per admin (the latest
--   assignment, LIMIT 1), so the UI could not show -- or revoke -- grants
--   per region. It now also returns `regions` (all assignments) and
--   `permissions` (each grant with its region). revoke_admin_permission
--   keeps its tested contract (NULL region = every in-scope row for a
--   delegate, every row for the owner; the 554 regression test pins this),
--   so a caller can now revoke exactly one (permission, region) pair by
--   passing the region it sees in the new output.
--
-- Pre-apply checks (must hold on prod, else do not apply):
--   * uni_admin_perm is a valid unique index on
--     (admin_id, permission, COALESCE(region_id, nil-uuid)) -- asserted
--     in the A0 guard below, which aborts the migration otherwise.
--   * No direct client writes to admin_management / admin_permission_grants
--     remain (verified by grep at the pinned commit: only a SELECT on
--     admin_management from the status provider).
-- Rollback: supabase/rollback/603_admin_permissions_hardening_rollback.sql
--   (anchor patches are stripped; the uniqueness rule stays the bare
--   uni_admin_perm index -- 603 creates no constraint, so there is nothing
--   to convert back; the new column/RPC stay until a later cleanup --
--   see the rollback file for the exact scope).
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

-- ------------------------------------------------------------ A0: guards --

DO $a0$
BEGIN
  -- H1/H2: the index 554 relied on must be a VALID unique index with the
  -- exact expression; existence alone (what 554 checked) is not enough.
  IF to_regclass('public.uni_admin_perm') IS NULL THEN
    RAISE EXCEPTION '603 aborted: uni_admin_perm index is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uni_admin_perm'::regclass
       AND i.indisunique AND i.indisvalid
       AND pg_get_indexdef(i.indexrelid) LIKE '%COALESCE(region_id, ''00000000-0000-0000-0000-000000000000''::uuid)%'
  ) THEN
    RAISE EXCEPTION '603 aborted: uni_admin_perm is not a valid unique index on (admin_id, permission, COALESCE(region_id, nil))';
  END IF;
  IF to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL
     OR to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_exec_reactivate(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public.revoke_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public.get_all_admins()') IS NULL THEN
    RAISE EXCEPTION '603 aborted: a function 603 patches is missing (554/553 not applied?)';
  END IF;
  IF to_regclass('public.user_roles') IS NULL
     OR to_regclass('public.user_active_role') IS NULL THEN
    RAISE EXCEPTION '603 aborted: user_roles / user_active_role missing (554 not applied?)';
  END IF;
END
$a0$;

-- ------------------------------------------------------- H1/H2: UNIQUE --

-- No ADD CONSTRAINT ... UNIQUE USING INDEX here: uni_admin_perm is an
-- expression index (COALESCE(region_id, nil-uuid)), and Postgres rejects
-- converting one into a constraint -- ERROR 42809 "index contains
-- expressions" (CI 2026-12-02 failed exactly on that statement). A plain
-- unique index on (admin_id, permission, region_id) is NOT an equivalent
-- replacement either: NULL region_ids are distinct there, so two unscoped
-- rows for the same (admin, permission) would both be allowed. The rule
-- therefore stays enforced by uni_admin_perm itself, and 603 asserts it
-- loudly instead of converting it: valid, unique, on this table, with the
-- exact COALESCE expression. Re-runnable: a second apply passes the same
-- assertions. The pgTAP test pins the same properties plus the behavior
-- (duplicate scoped / unscoped / nil-vs-NULL rows fail 23505).
DO $m603_h1h2$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uni_admin_perm'::regclass
       AND i.indrelid = 'public.admin_permission_grants'::regclass
       AND i.indisunique AND i.indisvalid
       AND pg_get_indexdef(i.indexrelid) LIKE '%COALESCE(region_id, ''00000000-0000-0000-0000-000000000000''::uuid)%'
  ) THEN
    RAISE EXCEPTION '603 H1/H2: uni_admin_perm is not a valid unique index on (admin_id, permission, COALESCE(region_id, nil))';
  END IF;
END
$m603_h1h2$;

-- ------------------------------------------------------- H3: allowlist --

-- The 24 codes a delegate may grant. Everything else in the 49-code
-- vocabulary -- FINANCIAL_*, ADMIN_*, PLATFORM_REVENUE, VERIFICATION_GRANT,
-- MEMBER_BAN, MEMBER_DELETE, MEMBER_MODERATE, MEMBER_VIEW_DOCUMENTS,
-- MEMBER_VIEW_LOCATION, MEMBER_VIEW_CHAT_HISTORY, SETTINGS_EDIT,
-- OFFER_APPROVE, OFFER_PUBLISH, ORDER_CANCEL, EMERGENCY_AUDIO,
-- AUDIT_LOG_VIEW -- is owner-only, and any code added to _valid_permission
-- later is owner-only until it is explicitly added here.
CREATE OR REPLACE FUNCTION public._delegable_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW',
    'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'ANALYTICS_VIEW'
  );
$function$;
REVOKE ALL ON FUNCTION public._delegable_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._delegable_permission(text) TO service_role;

-- Inverted: owner-only is now "not on the delegable allowlist", so unknown
-- and future codes fail closed instead of defaulting to delegable.
CREATE OR REPLACE FUNCTION public._owner_only_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT NOT public._delegable_permission(p_permission); -- 603
$function$;
REVOKE ALL ON FUNCTION public._owner_only_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._owner_only_permission(text) TO service_role;

-- ------------------------------------------- H6: promote is region-scoped --

-- In-place anchor patch of the 554 body (572/573/575 method): anchors must
-- occur exactly once or the 603 marker must already be present.
DO $m603_h6$
DECLARE
  v_oid oid := to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])');
  v_def text;
  v_anchor_delete text := E'    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_member_id\n       AND NOT (permission = ANY(p_permissions));';
  v_new_delete text := E'    -- 603 H6: scope the replace to the region being configured. The old\n    -- unscoped DELETE wiped grants in every other region too.\n    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_member_id\n       AND region_id IS NOT DISTINCT FROM p_region_id\n       AND NOT (permission = ANY(p_permissions));';
  v_anchor_insert text := E'        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)\n        SELECT p_member_id, v_perm, auth.uid()\n         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g\n                            WHERE g.admin_id = p_member_id AND g.permission = v_perm)\n        ON CONFLICT DO NOTHING;';
  v_new_insert text := E'        -- 603 H6: insert the grant in the region being configured, not\n        -- unscoped. (ON CONFLICT DO NOTHING now arbitrates on the 603\n        -- asserted unique index, uni_admin_perm.)\n        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)\n        SELECT p_member_id, v_perm, auth.uid(), p_region_id\n         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g\n                            WHERE g.admin_id = p_member_id AND g.permission = v_perm\n                              AND g.region_id IS NOT DISTINCT FROM p_region_id)\n        ON CONFLICT DO NOTHING;';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '603 H6: _legacy_admin_promote_and_configure_member missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 H6' in v_def) > 0 THEN
    RAISE NOTICE '603 H6: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor_delete, ''))) / length(v_anchor_delete) <> 1 THEN
    RAISE EXCEPTION '603 H6: DELETE anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor_insert, ''))) / length(v_anchor_insert) <> 1 THEN
    RAISE EXCEPTION '603 H6: INSERT anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  EXECUTE replace(replace(v_def, v_anchor_delete, v_new_delete), v_anchor_insert, v_new_insert);
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 H6' in v_def) = 0 THEN
    RAISE EXCEPTION '603 H6: patch did not land';
  END IF;
  IF position('granted_by, region_id' in v_def) = 0
     OR position('region_id IS NOT DISTINCT FROM p_region_id' in v_def) = 0 THEN
    RAISE EXCEPTION '603 H6: patched body is missing the region scoping';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '603 H6: execute posture moved (legacy promote must stay closed to anon/authenticated)';
  END IF;
END $m603_h6$;

-- ------------------------------------------------- H4: revoke the writes --

-- The delete side of the region-assignment screen had no RPC: the client
-- deleted admin_region_assignments rows directly, which is why the write
-- grant could never be revoked. Owner-or-supervisor checked, mirroring
-- _admin_exec_region (the upsert side); a delete that matches nothing
-- fails loudly instead of reporting success.
CREATE OR REPLACE FUNCTION public.admin_remove_region_assignment(p_admin_id uuid, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_deleted int;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope' USING ERRCODE = '42501';
  END IF;
  IF NOT (public._is_owner_uid(v_actor) OR public.is_supervisor_of(v_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
  END IF;
  IF NOT public._is_owner_uid(v_actor)
     AND NOT public._region_in_scope(v_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.admin_region_assignments
   WHERE admin_id = p_admin_id AND region_id = p_region_id;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  IF v_deleted = 0 THEN
    RAISE EXCEPTION 'No such assignment' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit(
    'ADMIN_REGION_REMOVED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'region_id', p_region_id));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_remove_region_assignment(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_remove_region_assignment(uuid, uuid) TO authenticated, service_role;

-- 534 left INSERT/UPDATE/DELETE granted to authenticated on these three
-- tables (it revoked only TRUNCATE/REFERENCES/TRIGGER from authenticated).
-- RLS owner policies + the aa_owner_write_guard trigger were the only
-- defense. The client paths that needed the grants are gone: no direct
-- writes to admin_management / admin_permission_grants exist in the app,
-- and region assignments now go through assign_admin_region /
-- admin_remove_region_assignment. admin_roles was already fully revoked
-- in 534; user_roles / user_active_role already allow SELECT only (554).
REVOKE INSERT, UPDATE, DELETE ON public.admin_management FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.admin_permission_grants FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.admin_region_assignments FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.admin_management FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.admin_permission_grants FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.admin_region_assignments FROM PUBLIC, anon;

-- -------------------------------------------------------- H5: FORCE RLS --

-- RLS was enabled on all six tables but the table-owner exemption still
-- applied. FORCE makes the policies apply even to the owner, so a future
-- ownership change cannot silently open the tables. No behavior change
-- today: the tables are owned by postgres (a superuser bypasses RLS even
-- under FORCE) and every SECURITY DEFINER helper runs as postgres; direct
-- authenticated access was already policy-bound.
DO $m603_h5$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments','admin_roles','user_roles','user_active_role'] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = t AND c.relrowsecurity
    ) THEN
      RAISE EXCEPTION '603 H5: RLS is not enabled on %', t;
    END IF;
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
  END LOOP;
END
$m603_h5$;

-- --------------------------------- M1: 572 cleanup on deactivate as well --

-- In-place anchor patch of the 553 _admin_exec_deactivate body: the same
-- 572 block, with the new primary role 'customer'.
DO $m603_m1$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
  v_anchor text := E'  UPDATE public.users SET role = ''customer'' WHERE id = p_admin_id;\n';
  v_add text := $g$
  -- 603 M1: 572's extra-role cleanup, applied to deactivation too. The role
  -- is now 'customer'; drop the duplicate customer extra and clear a stale
  -- active-role pointer, exactly as 572 does on role change. Valid extras
  -- (e.g. a merchant extra) are kept.
  DECLARE
    v_removed_extra text[];
  BEGIN
    WITH removed AS (
      DELETE FROM public.user_roles
       WHERE user_id = p_admin_id
         AND role = 'customer'
       RETURNING role
    )
    SELECT array_agg(DISTINCT role ORDER BY role) INTO v_removed_extra FROM removed;
    DELETE FROM public.user_active_role a
     WHERE a.user_id = p_admin_id
       AND a.role IS DISTINCT FROM 'customer'
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r
                        WHERE r.user_id = p_admin_id AND r.role = a.role);
    IF v_removed_extra IS NOT NULL THEN
      PERFORM public.write_audit(
        'USER_ROLES_CLEARED_ON_DEACTIVATE', 'user_roles', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text, 'roles', to_jsonb(v_removed_extra), 'reason', p_reason));
    END IF;
  END; -- 603 M1
$g$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '603 M1: _admin_exec_deactivate(uuid,uuid,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 M1' in v_def) > 0 THEN
    RAISE NOTICE '603 M1: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '603 M1: anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF to_regclass('public.user_roles') IS NULL OR to_regclass('public.user_active_role') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '603 M1: user_roles / user_active_role / write_audit missing (554 not applied?)';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_add);
  IF position('-- 603 M1' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '603 M1: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '603 M1: execute posture moved (internal helper must stay closed to anon/authenticated)';
  END IF;
END $m603_m1$;

-- --------------------------- M2: keep the prior role across deactivation --

-- The tree row keeps the primary role the admin had when deactivated, so
-- reactivation restores it instead of assuming 'admin'. Vocabulary matches
-- the users_role_check list (see 574).
ALTER TABLE public.admin_management
  ADD COLUMN IF NOT EXISTS role_before_deactivation text;
ALTER TABLE public.admin_management
  DROP CONSTRAINT IF EXISTS admin_management_role_before_deactivation_check;
ALTER TABLE public.admin_management
  ADD CONSTRAINT admin_management_role_before_deactivation_check
  CHECK (role_before_deactivation IS NULL OR role_before_deactivation IN (
    'customer','merchant','driver','provider','delivery','admin','owner',
    'super_admin','country_admin','governorate_admin','center_admin','village_admin'));

-- Store the role at deactivation time (anchor patch of the 553 body).
DO $m603_m2d$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
  v_anchor text := E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now()\n    WHERE admin_id = p_admin_id;';
  v_new text := E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now(),\n        role_before_deactivation = v_target_role -- 603 M2\n    WHERE admin_id = p_admin_id;';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '603 M2: _admin_exec_deactivate(uuid,uuid,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 M2' in v_def) > 0 THEN
    RAISE NOTICE '603 M2: already applied to deactivate';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '603 M2: deactivate anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  EXECUTE replace(v_def, v_anchor, v_new);
  IF position('-- 603 M2' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '603 M2: deactivate patch did not land';
  END IF;
END $m603_m2d$;

-- Restore the stored role at reactivation time (anchor patch of the
-- baseline body). v_row is the tree row as selected at the start of the
-- function, so it still holds the stored role even though the UPDATE above
-- it clears the column. Legacy rows (deactivated before 603) have NULL and
-- fall back to 'admin', the previous behavior.
DO $m603_m2r$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_reactivate(uuid,uuid,text)');
  v_def text;
  v_anchor_tree text := E'  UPDATE public.admin_management\n    SET is_active = true, updated_at = now()\n    WHERE admin_id = p_admin_id;';
  v_new_tree text := E'  UPDATE public.admin_management\n    SET is_active = true, updated_at = now(),\n        role_before_deactivation = NULL -- 603 M2: consumed on restore\n    WHERE admin_id = p_admin_id;';
  v_anchor_role text := E'  UPDATE public.users SET role = ''admin'' WHERE id = p_admin_id AND role <> ''admin'';';
  v_new_role text := E'  -- 603 M2: restore the role stored at deactivation instead of assuming\n  -- ''admin'' (legacy rows have NULL and fall back to ''admin'').\n  UPDATE public.users\n     SET role = COALESCE(v_row.role_before_deactivation, ''admin'')\n   WHERE id = p_admin_id\n     AND role <> COALESCE(v_row.role_before_deactivation, ''admin'');';
  v_anchor_audit text := E'    ''ADMIN_REACTIVATED'', ''admin_management'', p_admin_id::text,\n    jsonb_build_object(''actor'', p_actor::text, ''reason'', p_reason));';
  v_new_audit text := E'    ''ADMIN_REACTIVATED'', ''admin_management'', p_admin_id::text,\n    jsonb_build_object(''actor'', p_actor::text, ''reason'', p_reason,\n                       ''restored_role'', COALESCE(v_row.role_before_deactivation, ''admin'')));';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '603 M2: _admin_exec_reactivate(uuid,uuid,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 M2' in v_def) > 0 THEN
    RAISE NOTICE '603 M2: already applied to reactivate';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor_tree, ''))) / length(v_anchor_tree) <> 1 THEN
    RAISE EXCEPTION '603 M2: reactivate tree anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor_role, ''))) / length(v_anchor_role) <> 1 THEN
    RAISE EXCEPTION '603 M2: reactivate role anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor_audit, ''))) / length(v_anchor_audit) <> 1 THEN
    RAISE EXCEPTION '603 M2: reactivate audit anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  EXECUTE replace(replace(replace(v_def, v_anchor_tree, v_new_tree), v_anchor_role, v_new_role), v_anchor_audit, v_new_audit);
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 603 M2' in v_def) = 0 THEN
    RAISE EXCEPTION '603 M2: reactivate patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '603 M2: execute posture moved (internal helper must stay closed to anon/authenticated)';
  END IF;
END $m603_m2r$;

-- --------------------------------- M5/M6: get_all_admins, per-region --

-- The baseline body returns one region_name per admin (the latest
-- assignment, LIMIT 1). The rewrite keeps every existing field -- so the
-- admin list page is unchanged -- and adds `regions` (all assignments with
-- scope) and `permissions` (each grant with its region). Callers can now
-- revoke exactly one (permission, region) pair by passing the region they
-- see here. Guard: refuse unless the live body is still the baseline one
-- (the LIMIT 1 lateral is its fingerprint).
DO $m603_m6g$
BEGIN
  IF to_regprocedure('public.get_all_admins()') IS NULL THEN
    RAISE EXCEPTION '603 M6: get_all_admins() missing';
  END IF;
  IF position('LIMIT 1' in pg_get_functiondef('public.get_all_admins()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '603 M6: get_all_admins body is not the baseline version (LIMIT 1 lateral missing)';
  END IF;
END
$m603_m6g$;

CREATE OR REPLACE FUNCTION public.get_all_admins()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows jsonb;
BEGIN
  -- Gate unchanged from the live body (365): country-admin / owner only.
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', u.id,
           'email', u.email,
           'full_name', u.full_name,
           'role', u.role,
           'is_active', COALESCE(m.is_active, true),
           'region_id', r.region_id,
           'region_name', r.region_name,
           'scope', r.scope,
           'supervisor_id', m.supervisor_id,
           'supervisor_email', su.email,
           'created_at', u.created_at,
           'regions', regs.regions,
           'permissions', perms.permissions)
         ORDER BY u.created_at), '[]'::jsonb)
    INTO v_rows
    FROM public.users u
    LEFT JOIN public.admin_management m ON m.admin_id = u.id
    LEFT JOIN public.users su ON su.id = m.supervisor_id
    LEFT JOIN LATERAL (
      SELECT aa.region_id,
             rr.name_en AS region_name,
             aa.scope
        FROM public.admin_region_assignments aa
        LEFT JOIN public.regions rr ON rr.id = aa.region_id
       WHERE aa.admin_id = u.id
       ORDER BY aa.created_at DESC
       LIMIT 1
    ) r ON true
    LEFT JOIN LATERAL (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'region_id', aa.region_id,
               'region_name', rr.name_en,
               'scope', aa.scope)
             ORDER BY aa.created_at), '[]'::jsonb) AS regions
        FROM public.admin_region_assignments aa
        LEFT JOIN public.regions rr ON rr.id = aa.region_id
       WHERE aa.admin_id = u.id
    ) regs ON true
    LEFT JOIN LATERAL (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'permission', g.permission,
               'region_id', g.region_id,
               'region_name', rr.name_en)
             ORDER BY g.permission, rr.name_en NULLS LAST), '[]'::jsonb) AS permissions
        FROM public.admin_permission_grants g
        LEFT JOIN public.regions rr ON rr.id = g.region_id
       WHERE g.admin_id = u.id
    ) perms ON true
   WHERE u.role IN ('owner','admin')
      OR m.admin_id IS NOT NULL;

  RETURN v_rows;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_all_admins() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_all_admins() TO authenticated, service_role;
