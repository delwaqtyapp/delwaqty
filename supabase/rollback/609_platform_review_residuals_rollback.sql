-- Rollback 609: restores the pre-609 posture.
--   §1: lookup_email_by_* executable by authenticated again (the 551 posture).
--   §2: nothing to roll back — 609 creates no index (the idempotency
--       backstop is the baseline orders_user_idempotency_uniq).
--   §3: removes the ON CONFLICT race backstops AND the race-loser early
--       return (GET DIAGNOSTICS block) and the v_rows declaration from the
--       two 595 settlement functions (in-place reverse patch; the
--       check-then-insert + unique indexes still prevent double-accrual).
--   §4: drops the earnings-balance maintenance trigger and helper, and
--       restores the balances 609 resynced from
--       public.drivers_earnings_balance_609_backup (review note 1183).
--       The backup table is kept as an audit trail; the rollback aborts
--       if it is missing (609 always creates it, so a missing table means
--       609 never ran here).
--   §5: PUBLIC write-class grants are NOT restored: none are intended on
--       public tables (448 §6 asserts anon holds none either). If a table
--       legitimately needs a PUBLIC write grant, re-grant it explicitly.
DO $do$
DECLARE
  v_oid oid := 'public._record_delivery_earnings(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a1 text := E'          \'Delivery fare \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
  v_n1 text := E'          \'Delivery fare \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\');';
BEGIN
  IF position('ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING' in v_def) > 0 THEN
    v_def := replace(v_def, v_a1, v_n1);
    -- Fallback for a body patched by the pre-early-return 609 (backstop
    -- only, no early-return block to remove).
    v_def := replace(v_def,
      E'          \'Delivery fare \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;',
      v_n1);
    v_def := replace(v_def, E'  v_rows integer;\n', '');
    EXECUTE v_def;
  END IF;
END $do$;

DO $do$
DECLARE
  v_oid oid := 'public._record_order_settlement(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a1 text := E'          \'Order delivery fee \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
  v_n1 text := E'          \'Order delivery fee \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\');';
BEGIN
  IF position('ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING' in v_def) > 0 THEN
    v_def := replace(v_def, v_a1, v_n1);
    -- Fallback for a body patched by the pre-early-return 609 (backstop
    -- only, no early-return block to remove).
    v_def := replace(v_def,
      E'          \'Order delivery fee \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;',
      v_n1);
    v_def := replace(v_def, E'  v_rows integer;\n', '');
    EXECUTE v_def;
  END IF;
END $do$;

DROP TRIGGER IF EXISTS trg_sync_driver_earnings_balance ON public.driver_earnings;
DROP FUNCTION IF EXISTS public._sync_driver_earnings_balance();

-- §4 rollback: recompute the balances 609 resynced from the ledger instead
-- of restoring the backup blindly (review note 1209): if any earnings row
-- changed between apply and rollback, the backed-up value is stale, while
-- SUM(driver_earnings.amount) is by definition the correct balance once
-- the maintenance trigger is gone (pre-609 drift excluded: the backup
-- table stays as the audit record of what 609 changed at apply time).
-- Runs after the trigger drop (and under the applier role, like 609's own
-- UPDATE — the drivers_guard_sensitive_fields trigger only blocks
-- authenticated/anon non-admin writers). The backup table is kept.
DO $rb609s4$
BEGIN
  IF to_regclass('public.drivers_earnings_balance_609_backup') IS NULL THEN
    RAISE EXCEPTION '609 rollback: public.drivers_earnings_balance_609_backup is missing; cannot verify which balances 609 resynced';
  END IF;
END $rb609s4$;

UPDATE public.drivers d
   SET earnings_balance = (SELECT COALESCE(SUM(e.amount), 0)
                             FROM public.driver_earnings e
                            WHERE e.driver_id = d.id)
  FROM public.drivers_earnings_balance_609_backup b
 WHERE b.driver_id = d.id;

GRANT EXECUTE ON FUNCTION public.lookup_email_by_phone(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.lookup_email_by_username(text) TO authenticated;
