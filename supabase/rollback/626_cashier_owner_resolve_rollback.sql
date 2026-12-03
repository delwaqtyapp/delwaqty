-- Rollback of 626 (additive, read-only). Drops the owner's resolve RPC; the
-- owner panel then falls back to activating without a confirmation step.
DROP FUNCTION IF EXISTS public.cashier_owner_resolve(text);
