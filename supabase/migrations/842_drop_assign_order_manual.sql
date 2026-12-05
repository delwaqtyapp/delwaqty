-- 842_drop_assign_order_manual.sql
--
-- assign_order_manual(uuid, uuid, uuid, text) assigned a driver to an order in
-- PENDING_DISPATCH. Its gate was `owner OR admin_has_permission('DISPATCH_MANUAL')`,
-- and DISPATCH_MANUAL is not in _valid_permission(), so only the owner could
-- ever call it. Nothing in lib/, pos/ or the migrations calls it, and
-- admin_reassign_order_delivery (813) is the supported dispatch path. A second
-- assignment path that only the owner can reach is worse than none.
--
-- EXECUTE is revoked from authenticated, service_role and PUBLIC first, then the
-- function is dropped. No CASCADE: if anything still depends on it the DROP
-- fails and the migration stops, rather than taking the dependent with it.
--
-- Who can reach it, before and after: owner yes -> no (gone), everyone else no
-- -> no. Nobody gains access.

SET lock_timeout = '5s';

REVOKE ALL ON FUNCTION public.assign_order_manual(uuid, uuid, uuid, text)
  FROM PUBLIC, anon, authenticated, service_role;

DROP FUNCTION public.assign_order_manual(uuid, uuid, uuid, text);
