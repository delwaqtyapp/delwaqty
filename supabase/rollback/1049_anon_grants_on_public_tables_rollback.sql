-- 1049 rollback: restore the anon privileges 1049 recorded as present.
--
-- It does not restore "what production had on 2026-12-07", because that is a
-- remembered state and this file may run on a database where an earlier sweep
-- already removed the grant. Granting it back would leave more access than the
-- database had - a rollback that widens is worse than no rollback. It restores
-- exactly what 1049 recorded, through the function 1049 created for it.
--
-- The work is in public._acl_guard_restore(), and deliberately so: the function
-- compiles in the (object, privilege) pairs this migration recorded and consults
-- the registry only for the present/absent fact of those exact pairs. A rollback
-- that reads its targets from a table would let whoever can write that table
-- choose what the operator grants - and the table is reachable by anything holding
-- the service key. A forged row naming another object raises rather than being
-- obeyed, which is a guarantee rather than a policy.
--
-- The snapshot is not deleted here: the function marks its rows restored_at, so
-- the record of the pre-migration state survives the rollback and a later re-apply
-- reuses it instead of inventing a new one.
--
-- THIS ROLLBACK DOES NOT DROP public.ops_acl_guard_prestate, ON PURPOSE. The table
-- is shared by every guarded migration - it holds each one's recorded pre-state -
-- so dropping it here would delete records this migration does not own and cannot
-- recreate. It outlives an uninstall of 1049; the rows this migration wrote are
-- marked restored, not removed.

SELECT public._acl_guard_restore('1049');

DROP FUNCTION IF EXISTS public._acl_guard_restore(text);
DROP FUNCTION IF EXISTS public._acl_guard_record(text, text, text, boolean, name);
