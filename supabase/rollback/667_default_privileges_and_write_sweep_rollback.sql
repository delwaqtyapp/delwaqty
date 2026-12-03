-- 667 rollback: true inverse of 667_default_privileges_and_write_sweep.sql.
--
-- Restores, in this order:
--   1. the anon/authenticated default ACL rows to their pre-667 privileges
--      (from _667_default_acl, captured before the migration changed them);
--   2. every (table, grantee, privilege, grantor) row 667 revoked, from
--      _667_revoked_grants, with the original grantor replayed so the ACL is
--      identical to the pre-image, not merely equivalent;
--   3. drops both snapshot tables.
--
-- On prod the forward migration is a no-op, so this rollback restores prod's
-- own pre-image rows (no anon, authenticated rxtm) rather than the chain's
-- looser defaults: the snapshot is what makes that true in both environments.
--
-- Idempotent: with the snapshot tables gone there is nothing to restore and it
-- only warns. A grant that cannot be restored increments a counter and the
-- block aborts before the snapshots are dropped, so a failed restore can never
-- print '667 rolled back'.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint); the applier wraps the file.

DO $rollback$
DECLARE
  r record;
  v_type text;
  v_failed int := 0;
  v_failed_list text := '';
BEGIN
  IF to_regclass('public._667_revoked_grants') IS NULL
     OR to_regclass('public._667_default_acl') IS NULL THEN
    RAISE WARNING '667 rollback: snapshot tables absent; nothing to restore';
    RETURN;
  END IF;

  -- ─── 1. default ACL ───────────────────────────────────────────────────
  FOREACH v_type IN ARRAY ARRAY['TABLES','FUNCTIONS','SEQUENCES'] LOOP
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
                   'REVOKE ALL ON %s FROM anon, authenticated', v_type);
  END LOOP;
  FOR r IN SELECT * FROM public._667_default_acl ORDER BY objtype, grantee, privilege LOOP
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
                   'GRANT %s ON %s TO %I',
                   r.privilege,
                   CASE r.objtype WHEN 'r' THEN 'TABLES'
                                  WHEN 'f' THEN 'FUNCTIONS'
                                  ELSE 'SEQUENCES' END,
                   r.grantee);
  END LOOP;

  -- ─── 2. table and sequence grants, with the original grantor ──────────
  FOR r IN SELECT * FROM public._667_revoked_grants
            ORDER BY grantor, tbl, grantee, privilege LOOP
    BEGIN
      IF r.grantor <> current_user THEN
        EXECUTE format('SET LOCAL ROLE %I', r.grantor);
      END IF;
      IF r.is_grantable THEN
        EXECUTE format('GRANT %s ON public.%I TO %I WITH GRANT OPTION',
                       r.privilege, r.tbl, r.grantee);
      ELSE
        EXECUTE format('GRANT %s ON public.%I TO %I', r.privilege, r.tbl, r.grantee);
      END IF;
      RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
      RESET ROLE;
      v_failed := v_failed + 1;
      v_failed_list := v_failed_list || format('%s %s->%s (%s); ',
                         r.privilege, r.tbl, r.grantee, SQLSTATE);
      RAISE WARNING '667 rollback: could not restore % on % to % (% / %)',
                    r.privilege, r.tbl, r.grantee, SQLSTATE, SQLERRM;
    END;
  END LOOP;

  -- A restore that failed must not read as a clean rollback: the snapshots are
  -- still intact at this point, so abort before they are dropped and the next
  -- attempt has its input.
  IF v_failed > 0 THEN
    RAISE EXCEPTION '667 rollback: % grant(s) could not be restored: %',
                    v_failed, v_failed_list;
  END IF;

  -- ─── 2b. re-pin the 471 tables to the restored surface ────────────────
  -- The restored grants put the anon/authenticated surface back the way it
  -- was, so the pins 667 wrote no longer describe it. Re-pin after a clean
  -- restore (556's rollback does the same) and fail loudly if anything still
  -- drifts, so a rollback that only half restored cannot read as clean.
  INSERT INTO public.cashier_policy_pins(table_name, pin)
  SELECT t, public._cashier_policy_set_md5(t)
  FROM unnest(ARRAY['pos_sales','pos_sale_payments','pos_shifts','pos_customers','pos_debt_ledger',
                    'pos_stock_moves','pos_price_history','products','product_inventory',
                    'reservations','merchant_staff','cashier_devices','cashier_licenses']) AS t
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '667 rollback: 471 policy pin drift after the restore: %',
      (SELECT string_agg(t, ', ' ORDER BY t) FROM public.cashier_policy_pin_drift() t);
  END IF;

  -- ─── 3. drop the snapshots ────────────────────────────────────────────
  DROP TABLE IF EXISTS public._667_default_acl;
  DROP TABLE IF EXISTS public._667_revoked_grants;

  RAISE NOTICE '667 rolled back';
END
$rollback$;
