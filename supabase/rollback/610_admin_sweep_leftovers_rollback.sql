-- 610 rollback: undo 610_admin_sweep_leftovers (apply only after 610).
-- Restores the pre-610 bodies of the fully redefined functions verbatim
-- (554 grant/revoke, 601 payout functions, baseline resolve_topup_receivers,
-- 603 get_all_admins 0-arg) and reverses the 610 anchor patches with
-- replace(). The 610 M4 flag seed is NOT undone: it only fills a missing
-- default.
-- The 603 (M1/M2) patches on _admin_exec_deactivate are NOT undone either;
-- this rollback restores 610's view of the post-603 bodies.
-- Safe to re-run (guards are idempotent checks, not exceptions).

-- ------------------------------------------------- reverse anchors ---
-- owner_grant_user_role: M4 flag read + L6 idempotency key.
DO $r610_grant_role$
DECLARE
  v_oid oid := to_regprocedure('public.owner_grant_user_role(uuid,text,text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '610 rollback: owner_grant_user_role already gone';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def,
    'FROM public.platform_settings WHERE id = ''default''',
    'FROM public.platform_settings LIMIT 1');
  v_def := replace(v_def,
    E'DECLARE
  v_primary text;
  v_granted_at timestamptz; -- 610 L6
  v_inserted boolean; -- 610 L6',
    E'DECLARE
  v_primary text;');
  v_def := replace(v_def,
    E'  ON CONFLICT (user_id, role) DO NOTHING;

  -- 610 L6: the notification key is derived from this grant row.
  -- Capture the insert outcome first: the SELECT below overwrites
  -- FOUND, so the audit + notify below gate on v_inserted, not FOUND.
  v_inserted := FOUND; -- 610 L6
  SELECT granted_at INTO v_granted_at FROM public.user_roles
   WHERE user_id = p_user AND role = p_role;

  IF v_inserted THEN',
    E'  ON CONFLICT (user_id, role) DO NOTHING;

  IF FOUND THEN');
  v_def := replace(v_def,
    E'      ''user-role-granted-'' || p_user::text || ''-'' || p_role || ''-'' || to_char(v_granted_at, ''YYYYMMDDHH24MISSUS'') -- 610 M4/L6',
    E'      ''user-role-granted-'' || p_user::text || ''-'' || p_role || ''-'' || gen_random_uuid()::text');
  EXECUTE v_def;
END
$r610_grant_role$;

-- set_active_app_role: M8 audit.
DO $r610_set_active$
DECLARE
  v_oid oid := to_regprocedure('public.set_active_app_role(text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '610 rollback: set_active_app_role already gone';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def,
    E'DECLARE
  v_primary text;
  v_previous text; -- 610 M8',
    E'DECLARE
  v_primary text;');
  v_def := replace(v_def,
    E'  SELECT role INTO v_previous FROM public.user_active_role
   WHERE user_id = auth.uid();
  INSERT INTO public.user_active_role (user_id, role, updated_at)
  VALUES (auth.uid(), p_role, now())
  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();
  -- 610 M8: the app switch used to leave no audit trail at all.
  PERFORM public.write_audit(
    ''USER_ACTIVE_ROLE_SET'', ''user_active_role'', auth.uid()::text,
    jsonb_build_object(''actor'', auth.uid()::text, ''role'', p_role,
                       ''previous_role'', v_previous));',
    E'  INSERT INTO public.user_active_role (user_id, role, updated_at)
  VALUES (auth.uid(), p_role, now())
  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();');
  EXECUTE v_def;
END
$r610_set_active$;

-- _admin_exec_role: M3 fail-fast + M9 regions/grants.
DO $r610_exec_role$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '610 rollback: _admin_exec_role already gone';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def,
    E'  IF v_target_role = ''owner'' THEN
    RAISE EXCEPTION ''Cannot change the owner role'';
  END IF;

  -- 610 M3: the 477 trigger would refuse the cleanup below with a bare
  -- 42501; say up front that only the owner may move this admin.
  IF NOT public._is_owner_uid(p_actor) AND EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id AND permission = ''VERIFICATION_GRANT''
  ) THEN
    RAISE EXCEPTION ''forbidden: owner only - demoting an admin who holds VERIFICATION_GRANT requires the owner''
      USING ERRCODE = ''42501'';
  END IF;',
    E'  IF v_target_role = ''owner'' THEN
    RAISE EXCEPTION ''Cannot change the owner role'';
  END IF;');
  v_def := replace(v_def,
    E'  -- 553: codes removed by the role-change cleanup, for the audit payload.
  v_removed_permissions text[];
  v_removed_regions uuid[]; -- 610 M9
  v_removed_grants jsonb; -- 610 M9',
    E'  -- 553: codes removed by the role-change cleanup, for the audit payload.
  v_removed_permissions text[];');
  v_def := replace(v_def,
    E'    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_admin_id
       RETURNING permission, region_id
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission),
           array_agg(DISTINCT region_id ORDER BY region_id),
           (SELECT jsonb_agg(jsonb_build_object(''permission'', d.permission, ''region_id'', d.region_id)
                             ORDER BY d.permission, d.region_id NULLS LAST)
              FROM (SELECT DISTINCT permission, region_id FROM removed) d)
      INTO v_removed_permissions, v_removed_regions, v_removed_grants
      FROM removed;',
    E'    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_admin_id
       RETURNING permission
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission)
      INTO v_removed_permissions
      FROM removed;');
  v_def := replace(v_def,
    E'          ''permissions'', to_jsonb(v_removed_permissions),
          ''regions'', to_jsonb(v_removed_regions), -- 610 M9
          ''grants'', v_removed_grants, -- 610 M9
          ''reason'', p_reason));',
    E'          ''permissions'', to_jsonb(v_removed_permissions),
          ''reason'', p_reason));');
  EXECUTE v_def;
END
$r610_exec_role$;

-- _admin_exec_deactivate: M3 fail-fast + M9 regions/grants + L6 key.
DO $r610_exec_deact$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '610 rollback: _admin_exec_deactivate already gone';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def,
    E'  IF v_target_role = ''owner'' THEN
    RAISE EXCEPTION ''Cannot deactivate the owner'';
  END IF;

  -- 610 M3: see _admin_exec_role -- the 477 trigger would refuse the
  -- cleanup below with a bare 42501.
  IF NOT public._is_owner_uid(p_actor) AND EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id AND permission = ''VERIFICATION_GRANT''
  ) THEN
    RAISE EXCEPTION ''forbidden: owner only - deactivating an admin who holds VERIFICATION_GRANT requires the owner''
      USING ERRCODE = ''42501'';
  END IF;',
    E'  IF v_target_role = ''owner'' THEN
    RAISE EXCEPTION ''Cannot deactivate the owner'';
  END IF;');
  v_def := replace(v_def,
    E'  -- 553: codes removed by the deactivation cleanup, for the audit payload.
  v_removed_permissions text[];
  v_removed_regions uuid[]; -- 610 M9
  v_removed_grants jsonb; -- 610 M9
  v_deactivated_at timestamptz; -- 610 L6',
    E'  -- 553: codes removed by the deactivation cleanup, for the audit payload.
  v_removed_permissions text[];');
  v_def := replace(v_def,
    E'  UPDATE public.admin_management
    SET is_active = false, updated_at = now(),
        role_before_deactivation = v_target_role -- 603 M2
    WHERE admin_id = p_admin_id
    RETURNING updated_at INTO v_deactivated_at; -- 610 L6',
    E'  UPDATE public.admin_management
    SET is_active = false, updated_at = now(),
        role_before_deactivation = v_target_role -- 603 M2
    WHERE admin_id = p_admin_id;');
  v_def := replace(v_def,
    E'  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission, region_id
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission),
         array_agg(DISTINCT region_id ORDER BY region_id),
         (SELECT jsonb_agg(jsonb_build_object(''permission'', d.permission, ''region_id'', d.region_id)
                           ORDER BY d.permission, d.region_id NULLS LAST)
            FROM (SELECT DISTINCT permission, region_id FROM removed) d)
    INTO v_removed_permissions, v_removed_regions, v_removed_grants
    FROM removed;',
    E'  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission)
    INTO v_removed_permissions
    FROM removed;');
  v_def := replace(v_def,
    E'      jsonb_build_object(
        ''actor'', p_actor::text,
        ''permissions'', to_jsonb(v_removed_permissions),
        ''regions'', to_jsonb(v_removed_regions), -- 610 M9
        ''grants'', v_removed_grants, -- 610 M9
        ''reason'', p_reason));',
    E'      jsonb_build_object(
        ''actor'', p_actor::text,
        ''permissions'', to_jsonb(v_removed_permissions),
        ''reason'', p_reason));');
  v_def := replace(v_def,
    E'    ''admin-deactivate-'' || p_admin_id::text || ''-'' || to_char(v_deactivated_at, ''YYYYMMDDHH24MISSUS'') -- 610 L6',
    E'    ''admin-deactivate-'' || p_admin_id::text || ''-'' || gen_random_uuid()::text');
  EXECUTE v_def;
END
$r610_exec_deact$;

-- _wallet_credit: M4 user_id column in the ledger insert.
DO $r610_wallet_credit$
DECLARE
  v_oid oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '610 rollback: _wallet_credit already gone';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def,
    E'  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4
  values (v_wallet_id, p_user_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)',
    E'  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values (v_wallet_id, ''credit'', p_amount, p_reference_type, p_reference_id, p_description, v_after)');
  EXECUTE v_def;
END
$r610_wallet_credit$;

-- ------------------------------------------------ restore redefined --
-- grant/revoke: the 554 bodies verbatim (pre-L9).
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
    IF NOT public._region_in_scope(v_actor, p_region_id)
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
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot revoke a permission from yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Invalid permission' USING ERRCODE = '22023'; -- 575
  END IF;

  IF NOT v_owner THEN
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
  END IF;

  DELETE FROM public.admin_permission_grants g
   WHERE g.admin_id = p_admin_id
     AND g.permission = p_permission
     AND (p_region_id IS NULL OR g.region_id = p_region_id)
     AND (v_owner
          OR (g.region_id IS NOT NULL AND public._region_in_scope(v_actor, g.region_id)));
  GET DIAGNOSTICS v_deleted = ROW_COUNT;

  IF v_deleted > 0 THEN
    PERFORM public.write_audit(
      'ADMIN_PERMISSION_REVOKED', 'admin_permission_grants', p_admin_id::text,
      jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                         'region_id', p_region_id, 'rows', v_deleted,
                         'delegated', NOT v_owner));
  ELSIF NOT v_owner THEN
    RAISE EXCEPTION 'Nothing to revoke in your scope' USING ERRCODE = '42501';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) TO authenticated, service_role;

-- Payout functions: the 601 bodies verbatim (pre-M2).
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
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason, 'GLOBAL');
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

  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, 'GLOBAL');
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_mark_payout_paid(uuid, text) FROM PUBLIC;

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
    p_reason, 'GLOBAL');
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_reverse_payout(uuid, text) FROM PUBLIC;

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
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

-- resolve_topup_receivers: the baseline body verbatim (pre role gate).
CREATE OR REPLACE FUNCTION public.resolve_topup_receivers()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_receivers jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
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

  RETURN jsonb_build_object('receivers', COALESCE(v_receivers, '[]'::jsonb));
END;
$function$
;

-- get_all_admins: drop the 610 (text, integer) overload, restore 603 0-arg.
DROP FUNCTION IF EXISTS public.get_all_admins(text, integer);

CREATE OR REPLACE FUNCTION public.get_all_admins()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows jsonb;
BEGIN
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

-- Drop the 610-only objects.
DROP FUNCTION IF EXISTS public.admin_lookup_wallet_holder(uuid);
DROP FUNCTION IF EXISTS public.admin_list_users(text, text, integer, integer);
DROP POLICY IF EXISTS user_active_role_select_owner ON public.user_active_role;

NOTIFY pgrst, 'reload schema';
