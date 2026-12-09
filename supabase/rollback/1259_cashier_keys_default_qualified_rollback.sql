-- Rollback for 1259. Restores the default exactly as 340_cashier_core.sql:156 wrote it, unqualified.
-- This re-introduces the platform dependency on purpose: a rollback returns the schema to its prior
-- state, and on a target whose search_path lacks `extensions` the unqualified form will fail there.
ALTER TABLE public._cashier_keys
  ALTER COLUMN license_hmac_key
  SET DEFAULT encode(gen_random_bytes(32), 'hex');
