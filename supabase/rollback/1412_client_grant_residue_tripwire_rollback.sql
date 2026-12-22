-- Rollback for 1412_client_grant_residue_tripwire.sql.
--
-- That file creates three read-only functions, revokes the default PUBLIC EXECUTE on those three,
-- and changes nothing else - no grant or revoke on any existing object, no table, no policy. So this
-- rollback drops the three, and their ACLs go with them; there is nothing further to undo and
-- nothing to re-grant. There is no BEGIN;/COMMIT; here: the applier wraps the batch.
--
-- What this rollback deliberately does not do: touch any grant or default ACL on an existing object.
-- The tripwire only measures them, so removing the measurement must not change the thing measured - a
-- rollback that revoked anything here would be reverting a change 1412 never made. The one revoke
-- 1412 does make is on the three functions it creates, and dropping a function drops its ACL.

DROP FUNCTION IF EXISTS public._1412_unexpected_residue();
DROP FUNCTION IF EXISTS public._1412_allowed_residue();
DROP FUNCTION IF EXISTS public._1412_client_grant_residue();
