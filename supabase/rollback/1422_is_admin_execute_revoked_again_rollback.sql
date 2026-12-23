-- Rollback for 1422. No BEGIN;/COMMIT; - the applier runs this inside its own transaction.
--
-- WHAT IT RESTORES, AND WHY THAT IS UNCOMFORTABLE. The pre-image of 1422 on production is the
-- drifted state: authenticated CAN execute public.is_admin(uuid). Undoing 1422 therefore re-opens
-- exactly the grant 880 revoked and this file put back, and the NOTICE below says so at the moment
-- someone runs it, because a rollback that quietly re-opens a privilege is worse than one that
-- argues with the person running it.
--
-- It does not touch the other three functions 880 pinned: 1422 did not change them.

GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;

DO $warn$
BEGIN
  RAISE NOTICE '1422 rollback: EXECUTE on public.is_admin(uuid) is granted to authenticated again. This is the state 880 called wrong and 1422 restored; if you are rolling back to undo the revoke rather than to restore a pre-image, the revoke is the fix and this is not.';
END
$warn$;
