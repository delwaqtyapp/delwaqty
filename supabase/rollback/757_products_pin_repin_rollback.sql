-- Rollback for 757: the products 471 pin.
--
-- 757 only updates ONE row in public.cashier_policy_pins (the products
-- pin) — no schema, policy, grant, or function changes. The pin is
-- derived data (a hash of the current access surface), so "rolling back"
-- means re-deriving it from the surface, which yields the same value
-- this migration wrote. The pre-757 pin value is deliberately NOT
-- restored: it was the STALE value (from 667, before the wrong 704
-- added the three products columns) that made cashier_policy_pin_drift()
-- report 'products' and blocked 692/693. Restoring it would re-break
-- 692/693. If the products surface itself must be reverted, that is a
-- schema change (migration 752), not a pin change.
--
-- This file therefore re-pins products to the current md5 and proves
-- no pin drifts — the same end state 757 leaves. Run as the migration
-- owner (postgres). No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '757 rollback: a pinned table drifts after the re-pin';
  END IF;
END
$post$;
