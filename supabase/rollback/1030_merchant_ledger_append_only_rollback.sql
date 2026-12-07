-- Rollback of 1030_merchant_ledger_append_only.
--
-- Drops the triggers, drops the function, restores the grants this migration found - captured when it
-- ran, not reconstructed from a default - and puts 726's purge body back exactly as 726 wrote it,
-- because that body carries neither the guard nor the setting this rollback is removing. Leaving
-- either in a purge whose trigger no longer exists would be harmless at run time and misleading at
-- read time: the next person would look for a trigger that is gone.
--
-- It refuses if the purge body is not the one 1030 installed, because restoring a body nobody has read
-- over one that exists would discard whatever that body does.
--
-- Nothing is destroyed: no row deleted, no column dropped. A ledger row already removed by a purge
-- under 1030 stays removed, which is correct - a rollback of a guard does not bring money back.

DO $rollback$
DECLARE
  v_purge_md5 text;
  v_snap integer;
  v_g record;
  v_rows_now integer;
  v_recorded integer;
  v_digest text;
  v_digest_now text;
  v_acl_null boolean := false;
BEGIN
  IF to_regclass('public.merchant_ledger') IS NULL THEN
    RAISE NOTICE '1030 rolled back: merchant_ledger is absent, nothing to do';
    RETURN;
  END IF;

  IF to_regprocedure('public.admin_purge_demo_merchant(uuid, text)') IS NOT NULL THEN
    SELECT md5(prosrc) INTO v_purge_md5 FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
    IF v_purge_md5 <> '3ca8e20b9e29817d279e4e6ddd2607a3' THEN
      RAISE EXCEPTION '1030 rollback refused: admin_purge_demo_merchant body is %, not the body 1030 installed (%). Restoring 726''s body over a body nobody has read would discard whatever that body does.', v_purge_md5, '3ca8e20b9e29817d279e4e6ddd2607a3';
    END IF;
  END IF;

  DROP TRIGGER IF EXISTS merchant_ledger_no_delete ON public.merchant_ledger;
  DROP TRIGGER IF EXISTS merchant_ledger_no_truncate ON public.merchant_ledger;
  DROP FUNCTION IF EXISTS public.merchant_ledger_refuse_delete();

  -- The grants go back to what this migration found, from the snapshot it captured. Granting DELETE
  -- here would hand authenticated a privilege it may not have had on this database, and a rollback is
  -- the one moment nobody is looking. Three refusals rather than one, because the operator needs to
  -- know which situation they are in: the snapshot table is absent (1028 is not applied here), it
  -- exists but this role cannot see it (RLS with no policy: only a bypassing role can read it), or it
  -- is readable and holds nothing for this migration.
  IF to_regclass('public.migration_grant_snapshots') IS NULL THEN
    RAISE EXCEPTION '1030 rollback refused: public.migration_grant_snapshots does not exist here, so the grants this migration changed cannot be restored to what they were. 1028 creates that table; restoring a default instead could hand authenticated a privilege it never had.';
  END IF;
  BEGIN
    SELECT count(*) INTO v_snap FROM public.migration_grant_snapshots
     WHERE migration = '1030' AND object_name = 'public.merchant_ledger';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '1030 rollback refused: public.migration_grant_snapshots exists but this role cannot read it, because it has RLS enabled and no policy. Run the rollback as a role that bypasses RLS: postgres, supabase_admin or service_role.';
  END;
  -- The snapshot is checked against the digest 1030 wrote before anything is restored. The snapshot is
  -- the source a restore replays from, so a row edited after capture would choose what a later restore
  -- grants, and "restore whatever is in the table" is not the same claim as "restore what was captured".
  IF to_regclass('public.migration_grant_snapshot_digests') IS NULL THEN
    RAISE EXCEPTION '1030 rollback refused: public.migration_grant_snapshot_digests does not exist here, so the snapshot cannot be checked against what 1030 captured. A snapshot nobody can check is not evidence of what the table held.';
  END IF;
  SELECT count(*),
         md5(COALESCE(string_agg(grantee || ':' || privilege || ':' || is_grantable::text, ','
                                 ORDER BY grantee, privilege, is_grantable), ''))
    INTO v_rows_now, v_digest_now
    FROM public.migration_grant_snapshots
   WHERE migration = '1030' AND object_name = 'public.merchant_ledger';
  BEGIN
    SELECT row_count, digest, acl_was_null INTO v_recorded, v_digest, v_acl_null
      FROM public.migration_grant_snapshot_digests
     WHERE migration = '1030' AND object_name = 'public.merchant_ledger';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '1030 rollback refused: this role cannot read public.migration_grant_snapshot_digests, so the snapshot cannot be checked. Run the rollback as a role that bypasses RLS: postgres, supabase_admin or service_role.';
  END;
  IF v_digest IS NULL THEN
    RAISE EXCEPTION '1030 rollback refused: no digest was recorded for 1030 on public.merchant_ledger, so the snapshot cannot be shown to be the one the migration wrote.';
  END IF;
  IF v_rows_now <> v_recorded OR v_digest_now IS DISTINCT FROM v_digest THEN
    RAISE EXCEPTION '1030 rollback refused: the snapshot has changed since it was captured (% row(s) now, % recorded; digest % now, % recorded). Restoring from it would grant whatever the edited rows say rather than what the table held before this file ran.', v_rows_now, v_recorded, v_digest_now, v_digest;
  END IF;
  IF v_acl_null AND v_rows_now <> 0 THEN
    RAISE EXCEPTION '1030 rollback refused: the capture recorded that public.merchant_ledger had no explicit ACL, and the snapshot holds % row(s) for it. Those cannot both be true, so this is not the snapshot the migration wrote.', v_rows_now;
  END IF;
  IF NOT v_acl_null AND v_rows_now = 0 THEN
    RAISE EXCEPTION '1030 rollback refused: the capture recorded an explicit ACL on public.merchant_ledger and the snapshot holds no rows for it, so there is nothing to restore. A table with no grants at all is recorded with the flag set, so this snapshot is missing rows rather than describing a table with none.';
  END IF;

  IF v_acl_null THEN
    -- merchant_ledger had no explicit ACL before this file ran, which is its state on a fresh chain, and
    -- this file only revoked privileges nobody held explicitly. Nothing is granted back and no default
    -- ACL is invented; the header of 1028 says why relacl is not put back to NULL.
    RAISE NOTICE '1030 rollback: public.merchant_ledger had no explicit ACL before this file ran, so there is nothing to restore and nothing is granted back';
  ELSE
    FOR v_g IN SELECT grantee, privilege, is_grantable FROM public.migration_grant_snapshots
                WHERE migration = '1030' AND object_name = 'public.merchant_ledger' LOOP
      IF v_g.grantee = 'PUBLIC' THEN
        EXECUTE format('GRANT %s ON TABLE public.merchant_ledger TO PUBLIC%s',
                       v_g.privilege, CASE WHEN v_g.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
      ELSE
        EXECUTE format('GRANT %s ON TABLE public.merchant_ledger TO %I%s',
                       v_g.privilege, v_g.grantee,
                       CASE WHEN v_g.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
      END IF;
    END LOOP;
  END IF;
  -- A restore that only grants is additive: a privilege the migration itself added would survive its
  -- own rollback. For each of the two privileges this file revokes, take it back from every role that
  -- holds it and is not recorded in the snapshot. Revoking from a superuser is a no-op, which is the
  -- right outcome: the owner was never constrained by this grant.
  -- The owner, superusers and the predefined roles are skipped on purpose. They hold these privileges by
  -- owning the table, by being superusers, or by being the role PostgreSQL defines to hold every table's
  -- data, not by a grant this migration removed. Revoking from them does not take the privilege away - it
  -- writes an explicit denial into the ACL, which is a catalog change the rollback has no business
  -- making, and on a table with no ACL at all it is the difference between leaving relacl NULL and
  -- leaving {postgres=arwdDxt/postgres} behind. Measured both: without the owner skip the owner's entry
  -- came back as arwxt, with DELETE taken out of it; without the predefined-role skip the ACL was
  -- materialised by a REVOKE aimed at pg_write_all_data, which holds the privilege by definition.
  FOR v_g IN SELECT r.rolname
               FROM pg_roles r
              WHERE has_table_privilege(r.rolname, 'public.merchant_ledger', 'DELETE')
                AND NOT r.rolsuper
                AND r.oid >= 16384
                AND r.oid <> (SELECT relowner FROM pg_class WHERE oid = 'public.merchant_ledger'::regclass)
                AND NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshots s
                                 WHERE s.migration = '1030' AND s.object_name = 'public.merchant_ledger'
                                   AND s.grantee = r.rolname AND s.privilege = 'DELETE')
  LOOP
    EXECUTE format('REVOKE DELETE ON TABLE public.merchant_ledger FROM %I', v_g.rolname);
  END LOOP;
  FOR v_g IN SELECT r.rolname
               FROM pg_roles r
              WHERE has_table_privilege(r.rolname, 'public.merchant_ledger', 'TRUNCATE')
                AND NOT r.rolsuper
                AND r.oid >= 16384
                AND r.oid <> (SELECT relowner FROM pg_class WHERE oid = 'public.merchant_ledger'::regclass)
                AND NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshots s
                                 WHERE s.migration = '1030' AND s.object_name = 'public.merchant_ledger'
                                   AND s.grantee = r.rolname AND s.privilege = 'TRUNCATE')
  LOOP
    EXECUTE format('REVOKE TRUNCATE ON TABLE public.merchant_ledger FROM %I', v_g.rolname);
  END LOOP;

  IF to_regprocedure('public.admin_purge_demo_merchant(uuid, text)') IS NOT NULL THEN
    CREATE OR REPLACE FUNCTION public.admin_purge_demo_merchant(
      p_merchant_id uuid, p_confirm_name text)
    RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_n integer;
  v_counts jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_merchant.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT coalesce(v_merchant.is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF p_confirm_name IS NULL OR btrim(p_confirm_name) IS DISTINCT FROM v_merchant.name THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_MISMATCH');
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE merchant_id = p_merchant_id
                AND status IN ('pending','confirmed','preparing','ready','delivering')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LIVE_ORDERS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests
              WHERE merchant_id = p_merchant_id AND status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPROVED_PAYOUT');
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_id IN
                    (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
                 OR wt.reference_id IN
                    (SELECT id FROM public.refund_requests
                      WHERE order_id IN
                        (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_MOVEMENT');
  END IF;

  -- Order-linked rows first (children before parents; no FKs exist, so this
  -- is logical order, not constraint order).
  DELETE FROM public.chat_messages
   WHERE room_id IN (SELECT id FROM public.chat_rooms
                      WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_messages', v_n);
  DELETE FROM public.chat_rooms
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_rooms', v_n);
  DELETE FROM public.delivery_handoff_challenges
   WHERE ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('handoff_challenges', v_n);
  DELETE FROM public.delivery_incidents
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('incidents', v_n);
  DELETE FROM public.driver_delay_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('delay_events', v_n);
  DELETE FROM public.driver_earnings
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('driver_earnings', v_n);
  DELETE FROM public.order_edit_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('edit_events', v_n);
  DELETE FROM public.refusal_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refusal_events', v_n);
  DELETE FROM public.complaints
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('complaints', v_n);
  UPDATE public.drivers SET current_delivery_id = NULL
   WHERE current_delivery_id IN (SELECT id FROM public.rides
                                  WHERE merchant_id = p_merchant_id
                                     OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('drivers_cleared', v_n);
  DELETE FROM public.order_dispatch
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('dispatch', v_n);
  DELETE FROM public.order_tracking
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('tracking', v_n);
  DELETE FROM public.order_items
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('order_items', v_n);
  DELETE FROM public.refund_requests
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refund_requests', v_n);
  DELETE FROM public.payment_transactions
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payment_transactions', v_n);
  DELETE FROM public.platform_commissions
   WHERE (reference_type = 'order'
          AND reference_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))
      OR (reference_type = 'ride'
          AND reference_id IN (SELECT id FROM public.rides
                                WHERE merchant_id = p_merchant_id
                                   OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('commissions', v_n);
  DELETE FROM public.driver_obligations
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('obligations', v_n);
  DELETE FROM public.rides
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('rides', v_n);
  DELETE FROM public.merchant_ledger WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('ledger', v_n);
  DELETE FROM public.merchant_payout_requests WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payout_requests', v_n);
  DELETE FROM public.pos_sales WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('pos_sales', v_n);
  DELETE FROM public.favorites
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('favorites', v_n);
  DELETE FROM public.reviews
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reviews', v_n);
  DELETE FROM public.product_modifier_options
   WHERE group_id IN (SELECT id FROM public.product_modifier_groups
                       WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_options', v_n);
  DELETE FROM public.product_modifier_groups
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_groups', v_n);
  DELETE FROM public.product_modifiers
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifiers', v_n);
  DELETE FROM public.product_inventory
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('inventory', v_n);
  DELETE FROM public.pos_stock_moves WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('stock_moves', v_n);
  DELETE FROM public.pos_price_history WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('price_history', v_n);
  DELETE FROM public.products WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('products', v_n);
  DELETE FROM public.coupons WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('coupons', v_n);
  DELETE FROM public.offers WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('offers', v_n);
  DELETE FROM public.branches WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('branches', v_n);
  DELETE FROM public.catalog_categories WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('categories', v_n);
  DELETE FROM public.delivery_zones WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('zones', v_n);
  DELETE FROM public.working_hours WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);
  DELETE FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('restaurant_settings', v_n);
  DELETE FROM public.merchant_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('profiles', v_n);
  DELETE FROM public.provider_business_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('business_profiles', v_n);
  DELETE FROM public.reservations WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reservations', v_n);
  DELETE FROM public.orders WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('orders', v_n);
  DELETE FROM public.merchants WHERE id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('merchants', v_n);

  PERFORM public.write_audit('ADMIN_DEMO_MERCHANT_PURGED', 'merchants', p_merchant_id::text,
    jsonb_build_object('name', v_merchant.name, 'deleted', v_counts));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'deleted', v_counts);
END $function$
    ;
    SELECT md5(prosrc) INTO v_purge_md5 FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
    IF v_purge_md5 <> '37d0d6124089e4eb7805340521d4a167' THEN
      RAISE EXCEPTION '1030 rollback: the restored purge body is %, expected 726''s %', v_purge_md5, '37d0d6124089e4eb7805340521d4a167';
    END IF;
  END IF;

  -- Consumed, not left behind: a later apply captures the state that exists then instead of replaying a
  -- picture this rollback has already used. That is the other half of capture-if-absent, and together
  -- they mean an apply never overwrites a true before-picture and a rollback never hands back a privilege
  -- that was revoked after the capture.
  DELETE FROM public.migration_grant_snapshots
   WHERE migration = '1030' AND object_name = 'public.merchant_ledger';
  DELETE FROM public.migration_grant_snapshot_digests
   WHERE migration = '1030' AND object_name = 'public.merchant_ledger';

  RAISE NOTICE '1030 rolled back: merchant_ledger can be deleted and truncated again, the purge is back to 726''s body, and the grant snapshot is consumed so a later apply captures the state that exists then';
END
$rollback$;
