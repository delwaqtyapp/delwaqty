-- Rollback for 541_cashier_device_registration.sql
-- Run in the applier's transaction. Drops the two RPCs 541 created.
--
-- OPERATOR STEP, not done by this file: delete the 541 line from
-- .github/workflows/ci.yml (-f supabase/tests/541_cashier_device_registration_test.sql).
--
-- Devices already registered stay registered (rows in public.cashier_devices keep
-- their salted hashes); only the RPCs that create and disable them go away, so
-- the owner path reverts to the 471 admin surface.
BEGIN;

DROP FUNCTION IF EXISTS public.cashier_register_device(uuid, text, uuid, jsonb);
DROP FUNCTION IF EXISTS public.cashier_disable_device(uuid, uuid);

COMMIT;
