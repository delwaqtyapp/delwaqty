-- 610: admin sweep leftovers (parts 1-3) not covered by PRs #387-#391/#393.
--
-- Merge order: apply AFTER 601 (money) and 603 (permissions). The DO guards
-- below refuse to run against any other pre-image, so a wrong order fails
-- loudly instead of silently clobbering those PRs' changes.
--
-- Part 1 (permissions)
--   M3: demote/deactivate of a VERIFICATION_GRANT holder failed closed with
--       a generic 42501 from the 477 delete trigger (553 #971 documents it
--       as intended). The fail-closed outcome is kept; the error is now
--       raised up front with a specific message ('forbidden: owner only -
--       ...VERIFICATION_GRANT...') so the UI maps it to the owner-only
--       message instead of a bare failure, and the profile page warns
--       before the action is attempted.
--   M4: the 554 flag seed UPDATE had no COALESCE (a NULL feature_flags
--       silently skipped the row) and no singleton guard (it updated every
--       platform_settings row). 610 backfills only the 'default' row with
--       COALESCE, and owner_grant_user_role now reads the flag from the
--       'default' row instead of an unordered LIMIT 1.
--   M7: UI only (admin list role filter) -- see the Dart change.
--   M8: set_active_app_role wrote no audit row. It now writes
--       USER_ACTIVE_ROLE_SET with the previous role.
--   M9: the 553 grant-cleanup audits listed permission codes but not the
--       region dimension. Both audit payloads now also carry 'regions'
--       (distinct region_ids, NULL = unscoped row) and 'grants'
--       (permission + region_id pairs). 'permissions' is kept as-is.
--   L6: notification idempotency keys were gen_random_uuid(), so
--       ON CONFLICT DO NOTHING could never deduplicate. Keys are now
--       deterministic per event: the user_roles.granted_at for a role
--       grant, the admin_management.updated_at for a deactivation.
--       The grant insert outcome is captured into v_inserted BEFORE the
--       SELECT that reads granted_at: a SELECT INTO overwrites FOUND,
--       and the row always exists at that point, so gating the audit +
--       notify on FOUND after the SELECT would fire on every repeat
--       grant.
--   L2: a delegate assigned a region with scope 'self' could not grant a
--       permission in any narrower sub-region: grant_admin_permission
--       gated the actor on _region_in_scope (exact-match for 'self')
--       while the grant-hold check treats a region as covering its
--       descendants (_region_within). The actor-side check now also
--       accepts the region the actor's explicit grant covers. Deliberate
--       semantic (ADR-144): the grant row, not the posting, defines where
--       a delegate may delegate; the supervisor check and the
--       target-side scope check are unchanged. revoke_admin_permission
--       gets the symmetric treatment so a delegate can revoke what they
--       can grant.
--   L9: revoke_admin_permission with p_region_id NULL wipes every
--       in-scope row in one call (ADR-138 keeps that meaning) but the
--       audit recorded only the requested region (NULL) and a row count.
--       The audit now also records 'regions': every region_id actually
--       deleted, and 'grants': the (permission, region_id) pairs
--       actually deleted (same shape as M9's audit), captured from the
--       DELETE ... RETURNING CTE.
--   L10: user_active_role had no owner SELECT policy (only select_own),
--       so the owner could not read another admin's active role. Added.
--   L5: get_all_admins gains p_search (email / full_name, ILIKE, escaped)
--       and p_limit so the admin list search runs on the server instead
--       of downloading the full roster to filter in Dart. NOTE: this is
--       a new 1-arg signature; the 0-arg function is dropped first, or
--       PostgREST would see an ambiguous overload.
--
-- Part 2 (money)
--   M2: payout approval was platform-global: any country admin holding
--       FINANCIAL_SETTLEMENT_APPROVE could approve any merchant's payout.
--       admin_review_payout, admin_list_payout_requests,
--       admin_mark_payout_paid and admin_reverse_payout now scope to the
--       merchant's region (the merchant owner's user_region_preferences,
--       via _member_region_id -- the same mapping admin_set_grace and
--       decide_user_verification use). The owner bypasses, as everywhere.
--       A merchant whose region cannot be resolved fails closed with
--       REGION_UNKNOWN for non-owners: an unresolvable region must not
--       silently mean "every region". The list and the actions agree, so
--       a reviewer only sees requests they can act on.
--   M4/M7: _wallet_credit rows now carry user_id, so the 558 partial
--       unique index (user_id, type, reference_id) covers them. Live
--       callers use distinct reference_id domains (cancel refund:
--       ('refund', order_id); refund review: ('refund_request',
--       request_id)), so no live collision; the delay-apology caller was
--       removed by 395. Future _wallet_credit callers must keep using a
--       distinct reference_id per credit type -- reference_type is NOT in
--       the 558 index. Historical rows are backfilled where the resolved
--       (user, type, reference) is unambiguous; ambiguous duplicates stay
--       NULL and are counted in a NOTICE.
--   resolve_topup_receivers: returned full account/wallet numbers to any
--       authenticated user. Customers need the full number to send the
--       top-up (the wallet top-up page displays and copies it), so the
--       numbers stay full for the wallet-holding app roles
--       (customer/merchant/driver/provider/delivery) and are masked to
--       the last 4 for every other authenticated caller. The full numbers
--       remain reachable only through get_active_receiving_accounts,
--       which 601 (H2) gates: full account_identifier only to
--       manage_receiving_accounts holders, merchants, and the owner
--       (has_financial_permission lets the owner through for any
--       permission); everyone else gets method/display_name only, and
--       601 drops 562's broad receiving_accounts_select_active policy,
--       so no direct table path to the identifiers is left. 610 applies
--       after 601 (order guard above), so the masking stands once 601
--       has landed. Residual, by design: any registered customer can
--       see the numbers -- they are the platform's published payment
--       destinations, not user PII. Whether the same numbers are also
--       entered in financial_receiving_accounts could not be established
--       from code (separate owner-only write RPCs, no seed/sync in-repo);
--       after 601 that question is moot for non-holders, since neither
--       path exposes the identifiers to them -- a prod-data check is
--       still needed to confirm the two tables hold the same numbers.
--
-- Part 3 (orders/UI) -- mostly Dart; the SQL additions are:
--   F28: admin_lookup_wallet_holder(p_account_id) -- owner-only holder
--       lookup (identity + current balance) so the wallet-adjust and
--       direct top-up dialogs can show WHO the money goes to before the
--       operator confirms.
--   F39: admin_list_users(p_search, p_role, p_limit, p_offset) -- admin
--       only, server-side search/filter/pagination over users, so the web
--       users page stops downloading up to 1000 users' email+phone.
--       p_role 'admin_tier' matches the admin tier (admin/owner/
--       super_admin/country_admin/governorate_admin/center_admin/
--       village_admin in role or user_type), which is what the page's
--       Admin filter means.
--   F34: verified closed at HEAD (every approve/reject path either calls
--       a raising RPC or checks the jsonb result); no SQL change. The two
--       silent-failure RPCs (decide_appeal, approve_wallet_funding_request)
--       have no UI caller; decide_appeal's contract is pinned by
--       525_area_admin_test.sql, so it is left as-is.
--
-- Rollback: rollback/610_admin_sweep_leftovers_rollback.sql
-- Tests: supabase/tests/610_admin_sweep_leftovers_test.sql

-- ---------------------------------------------------------- guards --
-- 601 and 603 must already be applied: their markers are the order gate.
DO $g610_order$
BEGIN
  IF position('SELF_REVIEW_NOT_ALLOWED' in
      pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: admin_review_payout is not the 601 version (SELF_REVIEW_NOT_ALLOWED missing) - apply 601 first';
  END IF;
  IF position('delwaqty.wallet_credit_internal' in
      pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: _wallet_credit is not the 601 version (internal flag gate missing) - apply 601 first';
  END IF;
  IF position('''regions''' in
      pg_get_functiondef('public.get_all_admins()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: get_all_admins is not the 603 version (regions lateral missing) - apply 603 first';
  END IF;
  IF position('-- 603 M2' in
      pg_get_functiondef('public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: _admin_exec_deactivate is not the 603 version (-- 603 M2 missing) - apply 603 first';
  END IF;
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public.revoke_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public.owner_grant_user_role(uuid,text,text)') IS NULL
     OR to_regprocedure('public.set_active_app_role(text)') IS NULL
     OR to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '610 aborted: a 554/553 function is missing';
  END IF;
END
$g610_order$;

-- --------------------------------------------------- M4: flag seed --
-- Singleton-guarded (id = 'default': platform_settings_pkey) and NULL-safe.
UPDATE public.platform_settings
   SET feature_flags = COALESCE(feature_flags, '{}'::jsonb)
                       || jsonb_build_object('multi_role_enabled', false)
 WHERE id = 'default'
   AND NOT (COALESCE(feature_flags, '{}'::jsonb) ? 'multi_role_enabled');

-- --------------------------- M4 + L6: owner_grant_user_role ---------
-- Anchor patch of the 554 body: (a) read the multi-role flag from the
-- 'default' settings row instead of an unordered LIMIT 1; (b) the role
-- grant notification key is the grant's own granted_at, so a re-grant
-- after a revoke gets a fresh key while a retry of the same grant
-- deduplicates.
DO $m610_grant_role$
DECLARE
  v_oid oid := to_regprocedure('public.owner_grant_user_role(uuid,text,text)');
  v_def text;
  v_anchor text;
  v_add text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M4: owner_grant_user_role(uuid,text,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M4' in v_def) > 0 THEN
    RAISE NOTICE '610 M4: already applied';
    RETURN;
  END IF;

  -- (a) deterministic flag read.
  v_anchor := 'FROM public.platform_settings LIMIT 1';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M4: flag-read anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, 'FROM public.platform_settings WHERE id = ''default''');

  -- (b1) declare the grant timestamp.
  v_anchor := E'DECLARE\n  v_primary text;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 L6: DECLARE anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n  v_granted_at timestamptz; -- 610 L6\n  v_inserted boolean; -- 610 L6');

  -- (b2) capture the insert outcome AND the grant timestamp right after
  -- the grant insert. v_inserted must be read BEFORE the SELECT: a
  -- SELECT INTO overwrites FOUND, and the row always exists here (just
  -- inserted, or pre-existing on conflict), so IF FOUND after the SELECT
  -- would be always true and every repeat grant would write a spurious
  -- USER_ROLE_GRANTED audit row + notification attempt.
  v_anchor := E'  ON CONFLICT (user_id, role) DO NOTHING;\n\n  IF FOUND THEN';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 L6: grant-insert anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  ON CONFLICT (user_id, role) DO NOTHING;\n\n  -- 610 L6: the notification key is derived from this grant row.\n  -- Capture the insert outcome first: the SELECT below overwrites\n  -- FOUND, so the audit + notify below gate on v_inserted, not FOUND.\n  v_inserted := FOUND; -- 610 L6\n  SELECT granted_at INTO v_granted_at FROM public.user_roles\n   WHERE user_id = p_user AND role = p_role;\n\n  IF v_inserted THEN');

  -- (b3) deterministic key.
  v_anchor := E'      ''user-role-granted-'' || p_user::text || ''-'' || p_role || ''-'' || gen_random_uuid()::text';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 L6: notification-key anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor,
    E'      ''user-role-granted-'' || p_user::text || ''-'' || p_role || ''-'' || to_char(v_granted_at, ''YYYYMMDDHH24MISSUS'') -- 610 M4/L6');

  EXECUTE v_def;
  IF position('-- 610 M4' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M4/L6: patch did not land';
  END IF;
END
$m610_grant_role$;

-- --------------------------------- M8: set_active_app_role audit ----
-- Anchor patch of the 554 body: remember the previous active role and
-- audit the switch. Client state only; users.role is still untouched.
DO $m610_active_role$
DECLARE
  v_oid oid := to_regprocedure('public.set_active_app_role(text)');
  v_def text;
  v_anchor text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M8: set_active_app_role(text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M8' in v_def) > 0 THEN
    RAISE NOTICE '610 M8: already applied';
    RETURN;
  END IF;

  v_anchor := E'DECLARE\n  v_primary text;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M8: DECLARE anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n  v_previous text; -- 610 M8');

  v_anchor := E'  INSERT INTO public.user_active_role (user_id, role, updated_at)\n  VALUES (auth.uid(), p_role, now())\n  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M8: upsert anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  SELECT role INTO v_previous FROM public.user_active_role\n   WHERE user_id = auth.uid();\n  INSERT INTO public.user_active_role (user_id, role, updated_at)\n  VALUES (auth.uid(), p_role, now())\n  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();\n  -- 610 M8: the app switch used to leave no audit trail at all.\n  PERFORM public.write_audit(\n    ''USER_ACTIVE_ROLE_SET'', ''user_active_role'', auth.uid()::text,\n    jsonb_build_object(''actor'', auth.uid()::text, ''role'', p_role,\n                       ''previous_role'', v_previous));');

  EXECUTE v_def;
  IF position('-- 610 M8' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M8: patch did not land';
  END IF;
END
$m610_active_role$;

-- ----------------------- M3 + M9: _admin_exec_role ------------------
-- Anchor patches of the 553 body.
DO $m610_exec_role$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)');
  v_def text;
  v_anchor text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M3: _admin_exec_role(uuid,uuid,text,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M3' in v_def) > 0 THEN
    RAISE NOTICE '610 M3: already applied';
    RETURN;
  END IF;

  -- M3: fail fast, with a named error, when a non-owner demotes (or
  -- promotes to owner) a VERIFICATION_GRANT holder. Without this the
  -- 477 delete trigger refuses the grant cleanup with a generic 42501
  -- and the whole role change rolls back unexplained.
  v_anchor := E'  IF v_target_role = ''owner'' THEN\n    RAISE EXCEPTION ''Cannot change the owner role'';\n  END IF;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M3: owner-role anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n\n  -- 610 M3: the 477 trigger would refuse the cleanup below with a bare\n  -- 42501; say up front that only the owner may move this admin.\n  IF NOT public._is_owner_uid(p_actor) AND EXISTS (\n    SELECT 1 FROM public.admin_permission_grants\n     WHERE admin_id = p_admin_id AND permission = ''VERIFICATION_GRANT''\n  ) THEN\n    RAISE EXCEPTION ''forbidden: owner only - demoting an admin who holds VERIFICATION_GRANT requires the owner''\n      USING ERRCODE = ''42501'';\n  END IF;');

  -- M9 (declares): keep the removed regions and the (permission, region)
  -- pairs alongside the codes.
  v_anchor := E'  -- 553: codes removed by the role-change cleanup, for the audit payload.\n  v_removed_permissions text[];';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: DECLARE anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n  v_removed_regions uuid[]; -- 610 M9\n  v_removed_grants jsonb; -- 610 M9');

  -- M9 (cleanup): RETURNING the region too, and aggregate all three.
  v_anchor := E'    WITH removed AS (\n      DELETE FROM public.admin_permission_grants\n       WHERE admin_id = p_admin_id\n       RETURNING permission\n    )\n    SELECT array_agg(DISTINCT permission ORDER BY permission)\n      INTO v_removed_permissions\n      FROM removed;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: cleanup anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'    WITH removed AS (\n      DELETE FROM public.admin_permission_grants\n       WHERE admin_id = p_admin_id\n       RETURNING permission, region_id\n    )\n    SELECT array_agg(DISTINCT permission ORDER BY permission),\n           array_agg(DISTINCT region_id ORDER BY region_id),\n           (SELECT jsonb_agg(jsonb_build_object(''permission'', d.permission, ''region_id'', d.region_id)\n                             ORDER BY d.permission, d.region_id NULLS LAST)\n              FROM (SELECT DISTINCT permission, region_id FROM removed) d)\n      INTO v_removed_permissions, v_removed_regions, v_removed_grants\n      FROM removed;');

  -- M9 (audit): record the regions actually cleared.
  v_anchor := E'          ''permissions'', to_jsonb(v_removed_permissions),\n          ''reason'', p_reason));';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: audit anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'          ''permissions'', to_jsonb(v_removed_permissions),\n          ''regions'', to_jsonb(v_removed_regions), -- 610 M9\n          ''grants'', v_removed_grants, -- 610 M9\n          ''reason'', p_reason));');

  EXECUTE v_def;
  IF position('-- 610 M3' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M3/M9: patch did not land';
  END IF;
END
$m610_exec_role$;

-- ----------------- M3 + M9 + L6: _admin_exec_deactivate --------------
-- Anchor patches of the 553 body as amended by 603 (M1/M2).
DO $m610_exec_deactivate$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
  v_anchor text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M3: _admin_exec_deactivate(uuid,uuid,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M3' in v_def) > 0 THEN
    RAISE NOTICE '610 M3: already applied';
    RETURN;
  END IF;

  -- M3: same fail-fast owner-only check as the role change.
  v_anchor := E'  IF v_target_role = ''owner'' THEN\n    RAISE EXCEPTION ''Cannot deactivate the owner'';\n  END IF;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M3: owner anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n\n  -- 610 M3: see _admin_exec_role -- the 477 trigger would refuse the\n  -- cleanup below with a bare 42501.\n  IF NOT public._is_owner_uid(p_actor) AND EXISTS (\n    SELECT 1 FROM public.admin_permission_grants\n     WHERE admin_id = p_admin_id AND permission = ''VERIFICATION_GRANT''\n  ) THEN\n    RAISE EXCEPTION ''forbidden: owner only - deactivating an admin who holds VERIFICATION_GRANT requires the owner''\n      USING ERRCODE = ''42501'';\n  END IF;');

  -- M9 + L6 (declares).
  v_anchor := E'  -- 553: codes removed by the deactivation cleanup, for the audit payload.\n  v_removed_permissions text[];';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: DECLARE anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, v_anchor || E'\n  v_removed_regions uuid[]; -- 610 M9\n  v_removed_grants jsonb; -- 610 M9\n  v_deactivated_at timestamptz; -- 610 L6');

  -- L6: capture the deactivation timestamp for the deterministic key.
  -- (Anchor is the 603-M2 amended UPDATE.)
  v_anchor := E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now(),\n        role_before_deactivation = v_target_role -- 603 M2\n    WHERE admin_id = p_admin_id;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 L6: deactivate UPDATE anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  UPDATE public.admin_management\n    SET is_active = false, updated_at = now(),\n        role_before_deactivation = v_target_role -- 603 M2\n    WHERE admin_id = p_admin_id\n    RETURNING updated_at INTO v_deactivated_at; -- 610 L6');

  -- M9 (cleanup): same shape as the role change (2-space indent here).
  v_anchor := E'  WITH removed AS (\n    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_admin_id\n     RETURNING permission\n  )\n  SELECT array_agg(DISTINCT permission ORDER BY permission)\n    INTO v_removed_permissions\n    FROM removed;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: cleanup anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  WITH removed AS (\n    DELETE FROM public.admin_permission_grants\n     WHERE admin_id = p_admin_id\n     RETURNING permission, region_id\n  )\n  SELECT array_agg(DISTINCT permission ORDER BY permission),\n         array_agg(DISTINCT region_id ORDER BY region_id),\n         (SELECT jsonb_agg(jsonb_build_object(''permission'', d.permission, ''region_id'', d.region_id)\n                           ORDER BY d.permission, d.region_id NULLS LAST)\n            FROM (SELECT DISTINCT permission, region_id FROM removed) d)\n    INTO v_removed_permissions, v_removed_regions, v_removed_grants\n    FROM removed;');

  -- M9 (audit).
  v_anchor := E'      jsonb_build_object(\n        ''actor'', p_actor::text,\n        ''permissions'', to_jsonb(v_removed_permissions),\n        ''reason'', p_reason));';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M9: audit anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'      jsonb_build_object(\n        ''actor'', p_actor::text,\n        ''permissions'', to_jsonb(v_removed_permissions),\n        ''regions'', to_jsonb(v_removed_regions), -- 610 M9\n        ''grants'', v_removed_grants, -- 610 M9\n        ''reason'', p_reason));');

  -- L6: deterministic notification key from the deactivation event.
  v_anchor := E'    ''admin-deactivate-'' || p_admin_id::text || ''-'' || gen_random_uuid()::text';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 L6: notification-key anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor,
    E'    ''admin-deactivate-'' || p_admin_id::text || ''-'' || to_char(v_deactivated_at, ''YYYYMMDDHH24MISSUS'') -- 610 L6');

  EXECUTE v_def;
  IF position('-- 610 M3' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M3/M9/L6: patch did not land';
  END IF;
END
$m610_exec_deactivate$;

-- ----------------- L2 + L9: grant/revoke_admin_permission -----------
-- Full redefinitions of the 554 bodies (fingerprint-guarded above by
-- the presence of the 3-arg overloads; the bodies below are the 554 text
-- plus the 610 changes only).
DO $g610_grant_fp$
BEGIN
  IF position('A grant of this permission already exists for this admin in a different scope; revoke it first' in
      pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: grant_admin_permission body is not the 554 version - re-pin';
  END IF;
  IF position('Nothing to revoke in your scope' in
      pg_get_functiondef('public.revoke_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: revoke_admin_permission body is not the 554 version - re-pin';
  END IF;
END
$g610_grant_fp$;

CREATE OR REPLACE FUNCTION public.grant_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_owner boolean;
  v_rows integer;
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot grant a permission to yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);

  IF NOT v_owner THEN
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF p_region_id IS NULL THEN
      RAISE EXCEPTION 'A region is required' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
    -- 610 L2: the actor-side scope check used to demand the actor's
    -- region ASSIGNMENT cover p_region_id. An admin assigned a region
    -- with scope 'self' therefore could not grant in any narrower
    -- sub-region, even though the explicit grant they hold covers it
    -- (_region_within treats a region as covering its descendants).
    -- The grant itself is the authority to delegate, so the assignment
    -- check now also accepts a held grant covering p_region_id. The
    -- supervisor check above and the target-side scope check below are
    -- unchanged, and the hold check after them still has to pass.
    IF NOT (public._region_in_scope(v_actor, p_region_id)
            OR EXISTS (
              SELECT 1 FROM public.admin_permission_grants g
               WHERE g.admin_id = v_actor AND g.permission = p_permission
                 AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region_id))
            ))
       OR NOT public._region_in_scope(p_admin_id, p_region_id) THEN
      RAISE EXCEPTION 'Region is outside scope' USING ERRCODE = '42501';
    END IF;
    -- the actor must hold this very permission by an explicit grant that
    -- covers the region (the default in-scope matrix does not count)
    IF NOT EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = v_actor AND g.permission = p_permission
         AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region_id))
    ) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;

  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)
  VALUES (p_admin_id, p_permission, v_actor, p_region_id)
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    -- Nothing was written. The baseline PK (admin_id, permission) ignores
    -- region, so a row for another region (or an unscoped one) blocks this
    -- insert. Never report success for a grant that did not land.
    IF EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = p_admin_id AND g.permission = p_permission
         AND g.region_id IS NOT DISTINCT FROM p_region_id
    ) THEN
      RETURN;  -- the exact grant already exists: idempotent, no audit
    END IF;
    RAISE EXCEPTION 'A grant of this permission already exists for this admin in a different scope; revoke it first'
      USING ERRCODE = '23505';
  END IF;

  PERFORM public.write_audit(
    'ADMIN_PERMISSION_GRANTED', 'admin_permission_grants', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                       'region_id', p_region_id, 'delegated', NOT v_owner));
END;
$function$;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.revoke_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_owner boolean;
  v_deleted int;
  v_regions uuid[]; -- 610 L9
  v_grants jsonb; -- 610 L9: (permission, region_id) pairs actually deleted
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot revoke a permission from yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);

  IF NOT v_owner THEN
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- 610 L2 (symmetric with the grant fix): a delegate assigned a region
  -- with scope 'self' could not revoke a grant sitting in a narrower
  -- sub-region either. A row is revocable when it is in the actor's
  -- assignment scope OR inside a region the actor holds this permission
  -- for. 610 L9: capture the (permission, region) pairs actually deleted
  -- so the audit does not just say "region NULL, N rows" when NULL meant
  -- "all in scope" (ADR-138 keeps that meaning). The 'grants' array has
  -- the same shape as M9's audit, so the pgTAP test pins the row by it.
  WITH deleted AS (
    DELETE FROM public.admin_permission_grants g
     WHERE g.admin_id = p_admin_id
       AND g.permission = p_permission
       AND (p_region_id IS NULL OR g.region_id = p_region_id)
       AND (v_owner
            OR (g.region_id IS NOT NULL
                AND (public._region_in_scope(v_actor, g.region_id)
                     OR EXISTS (
                       SELECT 1 FROM public.admin_permission_grants h
                        WHERE h.admin_id = v_actor AND h.permission = p_permission
                          AND (h.region_id IS NULL OR public._region_within(h.region_id, g.region_id))
                     ))))
     RETURNING g.permission, g.region_id
  )
  SELECT count(*), array_agg(DISTINCT region_id ORDER BY region_id),
         (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                             ORDER BY d.permission, d.region_id NULLS LAST)
            FROM (SELECT DISTINCT permission, region_id FROM deleted) d)
    INTO v_deleted, v_regions, v_grants
    FROM deleted;

  IF v_deleted > 0 THEN
    PERFORM public.write_audit(
      'ADMIN_PERMISSION_REVOKED', 'admin_permission_grants', p_admin_id::text,
      jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                         'region_id', p_region_id, 'rows', v_deleted,
                         'regions', to_jsonb(v_regions),
                         'grants', v_grants,
                         'delegated', NOT v_owner));
  ELSIF NOT v_owner THEN
    RAISE EXCEPTION 'Nothing to revoke in your scope' USING ERRCODE = '42501';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) TO authenticated, service_role;

-- --------------------------------------- L10: owner SELECT policy ---
-- user_active_role had only select_own; the owner could not read another
-- admin's active role (user_roles already has the own-or-owner policy).
DO $g610_l10$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'user_active_role'
       AND policyname = 'user_active_role_select_owner'
  ) THEN
    CREATE POLICY user_active_role_select_owner ON public.user_active_role
      FOR SELECT TO authenticated
      USING (public._is_owner_uid(auth.uid()));
  END IF;
END
$g610_l10$;

-- --------------------------------- L5: get_all_admins server search --
-- New signature (p_search, p_limit); the 0-arg overload is dropped
-- first so PostgREST never sees an ambiguous call. Body is the 603
-- text plus the search filter and the row cap. Callers pass no params
-- for the full list, or p_search for a server-side search.
DROP FUNCTION IF EXISTS public.get_all_admins();

CREATE OR REPLACE FUNCTION public.get_all_admins(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows jsonb;
  v_pat text;
BEGIN
  -- Gate is the live one (365/603): country admin / owner only.
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN '[]'::jsonb;
  END IF;

  IF p_search IS NOT NULL AND btrim(p_search) <> '' THEN
    -- 610 L5: escape LIKE wildcards so a search term is literal text.
    v_pat := '%' || replace(replace(replace(btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  -- The row cap applies AFTER the ORDER BY (the ordering lives in the
  -- subquery below), so which rows survive the LIMIT is deterministic;
  -- the old shape capped an unordered row set and only ordered the
  -- aggregated array. The u.id tiebreaker makes the order total:
  -- same-transaction inserts share created_at, so created_at alone
  -- still leaves the order of tied rows arbitrary.
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', x.id,
           'email', x.email,
           'full_name', x.full_name,
           'role', x.role,
           'is_active', x.is_active,
           'region_id', x.region_id,
           'region_name', x.region_name,
           'scope', x.scope,
           'supervisor_id', x.supervisor_id,
           'supervisor_email', x.supervisor_email,
           'created_at', x.created_at,
           'regions', x.regions,
           'permissions', x.permissions)
         ORDER BY x.created_at, x.id), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT u.id, u.email, u.full_name, u.role, u.created_at,
             r.region_id,
             r.region_name,
             r.scope,
             m.supervisor_id,
             regs.regions AS regions,
             perms.permissions AS permissions,
             COALESCE(m.is_active, true) AS is_active,
             su.email AS supervisor_email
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
       WHERE (u.role IN ('owner','admin')
          OR m.admin_id IS NOT NULL)
         AND (v_pat IS NULL
              OR u.email ILIKE v_pat ESCAPE '\'
              OR COALESCE(u.full_name, '') ILIKE v_pat ESCAPE '\')
       ORDER BY u.created_at, u.id
       LIMIT least(greatest(coalesce(p_limit, 200), 1), 200)
    ) x;

  RETURN v_rows;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_all_admins(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_all_admins(text, integer) TO authenticated, service_role;

-- ------------------------------ Part 2 M2: payout region scope -----
-- The four 601 payout functions, plus the region gate. The merchant's
-- region is the merchant owner's region preference (_member_region_id),
-- the same mapping admin_set_grace and decide_user_verification use.
-- The owner bypasses; any other reviewer must be in scope for that
-- region, and a merchant with no resolvable region fails closed
-- (REGION_UNKNOWN) instead of silently meaning "every region".

CREATE OR REPLACE FUNCTION public.admin_review_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: approving or rejecting a payout moves merchant money, so it needs
  -- the financial-settlement approve permission (has_permission lets the
  -- owner through; any other admin needs an explicit grant).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A NULL decision must not silently act as a rejection.
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- 601: a rejection without a reason leaves the audit row unexplained.
  -- (The admin UI already requires a reason on reject; this makes the
  -- server enforce it for direct RPC callers too, like admin_review_refund.)
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Resolve the merchant without a lock, then lock in the shared order:
  -- merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- Re-checked under both locks: a privileged delete between the unlocked
  -- lookup and the lock, or a review that landed in between, lands here.
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- A privileged retarget between lookup and lock must not debit the
  -- merchant we locked for a request that now belongs to another.
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: region scope. Owner bypasses; everyone else must be in scope
  -- for the merchant's region, and an unresolvable region fails closed.
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.
    -- Balance = credits - debits; pending requests hold no ledger rows, so
    -- this reflects only committed entries.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
    IF v_req.amount > v_balance THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_balance);
    END IF;
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
   WHERE id = p_request_id;
  IF p_approve THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by)
    VALUES
      (v_req.merchant_id, 'debit', v_req.amount, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid());
  END IF;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason,
    COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_mark_payout_paid(p_request_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (marking paid is the same money).
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_reverse_payout(p_request_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal without a reason is unauditable money movement.
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status NOT IN ('approved', 'paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (a reversal moves money back).
  v_region := public._member_region_id(v_merchant.owner_user_id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 601 (M3): the approve-time debit is undone here. The compensating row
  -- is entry_type 'credit', NOT 'reversal': every balance consumer in the
  -- repo computes credits - debits with CASE WHEN entry_type = 'credit'
  -- THEN amount ELSE -amount END, so a 'reversal' row would debit the
  -- merchant a second time. 'reversal' stays unused until its sign
  -- convention is defined in one place and every consumer updated.
  INSERT INTO public.merchant_ledger
    (merchant_id, entry_type, amount, currency, description, created_by)
  VALUES
    (v_req.merchant_id, 'credit', v_req.amount, v_req.currency,
     'Payout reversal ' || p_request_id::text || ': ' || btrim(p_reason), auth.uid());
  UPDATE public.merchant_payout_requests
     SET status = 'reversed', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = 'REVERSAL: ' || btrim(p_reason)
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_REVERSED', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
      'previous_status', v_req.status),
    p_reason, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: same permission as admin_review_payout, so the list and the action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid','reversed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review.
         -- The owner sees everything; anyone else sees only merchants in
         -- their region scope (an unresolvable merchant region is hidden
         -- from non-owners, matching the REGION_UNKNOWN review gate).
         AND (public._is_owner_uid(auth.uid())
              OR (public._member_region_id(m.owner_user_id) IS NOT NULL
                  AND public._region_in_scope(auth.uid(), public._member_region_id(m.owner_user_id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

-- ----------------- Part 2 M4/M7: _wallet_credit carries user_id ------
-- Anchor patch of the 601 body: the ledger INSERT now writes user_id, so
-- the 558 partial unique index (user_id, type, reference_id) covers
-- _wallet_credit rows. The live callers use distinct reference_id
-- domains (see header), so no live row collides under that index.
DO $m610_wallet_credit$
DECLARE
  v_oid oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  v_def text;
  v_anchor text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '610 M4: _wallet_credit(uuid,numeric,text,text,uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 610 M4' in v_def) > 0 THEN
    RAISE NOTICE '610 M4: already applied';
    RETURN;
  END IF;
  v_anchor := E'  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)\n  values (v_wallet_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '610 M4: ledger-insert anchor not exactly once';
  END IF;
  v_def := replace(v_def, v_anchor, E'  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4\n  values (v_wallet_id, p_user_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)');
  EXECUTE v_def;
  IF position('-- 610 M4' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '610 M4: patch did not land';
  END IF;
END
$m610_wallet_credit$;

-- Backfill user_id on historical ledger rows that were written without
-- it (all _wallet_credit / wallet_adjust / admin_direct_topup rows before
-- 610). Only unambiguous rows are backfilled: a row is skipped when
-- another row would share its (user_id, type, reference_id) afterwards,
-- so the backfill can never trip the 558 unique index. Skipped rows stay
-- NULL (still outside the partial index) and are counted in a NOTICE for
-- the follow-up cleanup; new rows are always written with user_id.
DO $m610_wallet_backfill$
DECLARE
  v_updated int := 0;
  v_n int;
  v_skipped int;
BEGIN
  -- Rows WITH a reference: backfill only when the resulting
  -- (user_id, type, reference_id) key is unique across both the rows
  -- that already carry a user_id and the rows being backfilled, so the
  -- update can never trip the 558 unique index.
  WITH resolved AS (
    SELECT t.id, w.user_id AS new_user_id, t.type, t.reference_id
      FROM public.wallet_transactions t
      JOIN public.wallets w ON w.id = t.wallet_id
     WHERE t.user_id IS NULL AND w.user_id IS NOT NULL
       AND t.reference_id IS NOT NULL
  ), keys AS (
    SELECT user_id, type, reference_id FROM public.wallet_transactions
     WHERE user_id IS NOT NULL AND reference_id IS NOT NULL
    UNION ALL
    SELECT new_user_id, type, reference_id FROM resolved
  ), dupes AS (
    SELECT user_id, type, reference_id FROM keys
     GROUP BY user_id, type, reference_id HAVING count(*) > 1
  )
  UPDATE public.wallet_transactions t
     SET user_id = r.new_user_id
    FROM resolved r
   WHERE t.id = r.id
     AND NOT EXISTS (
       SELECT 1 FROM dupes d
        WHERE d.user_id = r.new_user_id
          AND d.type = r.type
          AND d.reference_id IS NOT DISTINCT FROM r.reference_id
     );
  GET DIAGNOSTICS v_n = ROW_COUNT;
  v_updated := v_updated + v_n;
  -- Rows WITHOUT a reference cannot collide under the 558 partial index
  -- (it only covers reference_id IS NOT NULL): backfill unconditionally.
  UPDATE public.wallet_transactions t
     SET user_id = w.user_id
    FROM public.wallets w
   WHERE t.user_id IS NULL AND t.wallet_id = w.id AND w.user_id IS NOT NULL
     AND t.reference_id IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  v_updated := v_updated + v_n;
  SELECT count(*) INTO v_skipped
    FROM public.wallet_transactions t
   WHERE t.user_id IS NULL AND t.wallet_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.wallets w WHERE w.id = t.wallet_id AND w.user_id IS NOT NULL);
  RAISE NOTICE '610 M4: backfilled user_id on % ledger rows, skipped % ambiguous rows', v_updated, v_skipped;
END
$m610_wallet_backfill$;

-- ----------------- Part 2: resolve_topup_receivers role gate --------
-- Full redefinition of the baseline body (fingerprint-guarded).
DO $g610_receivers_fp$
BEGIN
  IF position('account_number' in
      pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 aborted: resolve_topup_receivers body is not the baseline version - re-pin';
  END IF;
END
$g610_receivers_fp$;

CREATE OR REPLACE FUNCTION public.resolve_topup_receivers()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_receivers jsonb;
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  -- 610: the customer top-up page displays and copies the full number, so
  -- wallet-holding app roles keep it. Every other authenticated caller
  -- (admins, owner) gets the numbers masked to the last 4 -- they read
  -- full numbers through get_active_receiving_accounts when authorised.
  SELECT (u.role IN ('customer','merchant','driver','provider','delivery'))
    INTO v_full
    FROM public.users u WHERE u.id = auth.uid();
  IF COALESCE(v_full, false) THEN
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'method_type', a.method_type,
      'display_name', a.display_name,
      'account_name', a.account_name,
      'account_number', a.account_number,
      'wallet_number', a.wallet_number,
      'instructions', a.instructions
    ) ORDER BY a.method_type, a.display_name)
    INTO v_receivers
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  ELSE
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'method_type', a.method_type,
      'display_name', a.display_name,
      'account_name', a.account_name,
      'account_number', CASE WHEN a.account_number IS NULL THEN NULL
                             ELSE '****' || right(a.account_number, 4) END,
      'wallet_number', CASE WHEN a.wallet_number IS NULL THEN NULL
                            ELSE '****' || right(a.wallet_number, 4) END,
      'instructions', a.instructions
    ) ORDER BY a.method_type, a.display_name)
    INTO v_receivers
    FROM public.platform_receiving_accounts a
    WHERE a.is_active;
  END IF;

  RETURN jsonb_build_object('receivers', COALESCE(v_receivers, '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.resolve_topup_receivers() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_topup_receivers() TO authenticated, postgres, service_role;

-- --------------------------- F28: wallet holder lookup -------------
-- Owner-only: who owns this wallet, and what is in it right now. The
-- wallet-adjust and direct top-up dialogs call this before the operator
-- confirms, so a mistyped account id shows the wrong holder instead of
-- silently moving someone else's money.
CREATE OR REPLACE FUNCTION public.admin_lookup_wallet_holder(p_account_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user public.users%ROWTYPE;
  v_balance numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF p_account_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ACCOUNT');
  END IF;
  SELECT * INTO v_user FROM public.users WHERE id = p_account_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NOT_FOUND');
  END IF;
  SELECT balance INTO v_balance FROM public.wallets WHERE user_id = p_account_id;
  -- 610 F28 audit: an owner lookup exposes an arbitrary holder's identity
  -- + balance, so a successful lookup must leave a trail. Failures return
  -- a code, not a row, and are not audited.
  PERFORM public.write_audit(
    'ADMIN_WALLET_HOLDER_LOOKUP', 'users', p_account_id::text,
    jsonb_build_object('actor', auth.uid()::text));
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK',
    'account_id', v_user.id,
    'full_name', v_user.full_name,
    'email', v_user.email,
    'phone', v_user.phone,
    'role', v_user.role,
    'balance', COALESCE(v_balance, 0));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_lookup_wallet_holder(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_lookup_wallet_holder(uuid) TO authenticated, service_role;

-- ------------------------------ F39: admin users list -------------
-- Admin-only, server-side search / role filter / pagination over users.
-- Replaces the web users page's client-side download of up to 1000 rows
-- (email + phone) with 50-row pages. The caller still legitimately sees
-- email/phone for the listed users; the bulk harvest is gone.
CREATE OR REPLACE FUNCTION public.admin_list_users(
  p_search text DEFAULT NULL::text,
  p_role text DEFAULT NULL::text,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pat text;
  v_total int;
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_role IS NOT NULL AND p_role NOT IN (
    'customer','merchant','driver','provider','delivery','admin','owner',
    'super_admin','country_admin','governorate_admin','center_admin','village_admin',
    'admin_tier') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ROLE');
  END IF;
  IF p_search IS NOT NULL AND btrim(p_search) <> '' THEN
    v_pat := '%' || replace(replace(replace(btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;
  SELECT count(*) INTO v_total
    FROM public.users u
   WHERE (p_role IS NULL
     OR (p_role = 'admin_tier'
         AND (u.role IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin')
              OR u.user_type IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin')))
     OR (p_role <> 'admin_tier' AND (u.role = p_role OR u.user_type = p_role)))
     AND (v_pat IS NULL
          OR COALESCE(u.full_name, '') ILIKE v_pat ESCAPE '\'
          OR COALESCE(u.email, '') ILIKE v_pat ESCAPE '\'
          OR COALESCE(u.phone, '') ILIKE v_pat ESCAPE '\');
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT u.id, u.email, u.full_name, u.phone, u.role, u.role_key,
             u.user_type, u.account_status, u.verification_status, u.created_at
        FROM public.users u
       WHERE (p_role IS NULL
     OR (p_role = 'admin_tier'
         AND (u.role IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin')
              OR u.user_type IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin')))
     OR (p_role <> 'admin_tier' AND (u.role = p_role OR u.user_type = p_role)))
         AND (v_pat IS NULL
              OR COALESCE(u.full_name, '') ILIKE v_pat ESCAPE '\'
              OR COALESCE(u.email, '') ILIKE v_pat ESCAPE '\'
              OR COALESCE(u.phone, '') ILIKE v_pat ESCAPE '\')
       ORDER BY u.created_at DESC
      LIMIT least(greatest(coalesce(p_limit, 50), 1), 100)
     OFFSET greatest(coalesce(p_offset, 0), 0)
    ) x;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'total', v_total, 'users', v_rows);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_list_users(text, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_users(text, text, integer, integer) TO authenticated, service_role;

-- --------------------------------------------------------- postchecks --
DO $zz610$
BEGIN
  -- M3: the fail-fast check is in both 553 bodies.
  IF position('VERIFICATION_GRANT requires the owner' in
      pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure)) = 0
     OR position('VERIFICATION_GRANT requires the owner' in
      pg_get_functiondef('public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: M3 check missing from a 553 body';
  END IF;
  -- M4: flag read is singleton-guarded; _wallet_credit writes user_id.
  IF position('WHERE id = ''default''' in
      pg_get_functiondef('public.owner_grant_user_role(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: M4 flag read is not singleton-guarded';
  END IF;
  IF position('(wallet_id, user_id, type, amount' in
      (SELECT prosrc FROM pg_proc WHERE oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: M4 user_id missing from _wallet_credit insert';
  END IF;
  -- M8: the app switch is audited.
  IF position('USER_ACTIVE_ROLE_SET' in
      pg_get_functiondef('public.set_active_app_role(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: M8 audit missing from set_active_app_role';
  END IF;
  -- L6: no random idempotency key remains in the two patched functions.
  IF position('gen_random_uuid()' in
      pg_get_functiondef('public.owner_grant_user_role(uuid,text,text)'::regprocedure)) > 0
     OR position('gen_random_uuid()' in
      pg_get_functiondef('public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '610: L6 random idempotency key remains';
  END IF;
  -- L9/L2: revoke records the regions and grants it deleted.
  IF position('''regions''' in
      pg_get_functiondef('public.revoke_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: L9 regions missing from revoke audit';
  END IF;
  IF position('''grants''' in
      pg_get_functiondef('public.revoke_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: L9 grants missing from revoke audit';
  END IF;
  -- L10: the owner policy exists, with the owner-only USING clause.
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'user_active_role'
                  AND policyname = 'user_active_role_select_owner'
                  AND qual LIKE '%_is_owner_uid%') THEN
    RAISE EXCEPTION '610: L10 owner policy (owner-only USING) missing on user_active_role';
  END IF;
  -- M2: the region gate is in all four payout functions.
  IF position('REGION_UNKNOWN' in
      pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0
     OR position('REGION_UNKNOWN' in
      pg_get_functiondef('public.admin_mark_payout_paid(uuid,text)'::regprocedure)) = 0
     OR position('REGION_UNKNOWN' in
      pg_get_functiondef('public.admin_reverse_payout(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610: M2 region gate missing from a payout function';
  END IF;
  -- New RPCs exist and are closed to anon.
  IF to_regprocedure('public.admin_lookup_wallet_holder(uuid)') IS NULL
     OR to_regprocedure('public.admin_list_users(text,text,integer,integer)') IS NULL THEN
    RAISE EXCEPTION '610: a new RPC is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_lookup_wallet_holder(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_users(text,text,integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '610: a new RPC is executable by anon';
  END IF;
  -- Payout functions (601 grants, preserved by 610's CREATE OR REPLACE):
  -- still closed to anon. Assert-only: 601 owns the grants, 610 only
  -- redefines the bodies.
  IF has_function_privilege('anon', 'public.admin_review_payout(uuid,boolean,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_mark_payout_paid(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_reverse_payout(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_payout_requests(text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '610: a payout function is executable by anon';
  END IF;
END
$zz610$;

NOTIFY pgrst, 'reload schema';
