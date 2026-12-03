-- Rollback for 666: restore the three region-scoped write policies 362 created
-- and the authenticated write grants.
--
-- Anon's write grants are not restored, and that costs nothing: 448 already
-- revoked anon's INSERT / UPDATE / DELETE / TRUNCATE on this table, so 666's anon
-- revokes were a no-op safety net and there is no prior state to return to.
--
-- TRUNCATE: the chain and prod disagree here. A database built by replaying
-- this repo's migrations never granted TRUNCATE on sanctions to authenticated,
-- so there 666's REVOKE is pure defence in depth. Prod is not that database -
-- authenticated holds TRUNCATE there today, which is exactly why 666 revokes it
-- and why this rollback restores it alongside the other three.
-- Operator note: rolling back on a freshly replayed chain, drop TRUNCATE from
-- the grant below so the rollback does not hand out more than the pre-666 state
-- had. Rolling back on prod, keep it.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

GRANT INSERT, UPDATE, DELETE, TRUNCATE ON public.sanctions TO authenticated;

DROP POLICY IF EXISTS "admins insert sanctions" ON public.sanctions;
CREATE POLICY "admins insert sanctions" ON public.sanctions FOR INSERT TO authenticated
  WITH CHECK (public._admin_member_scope(target_user_id));

DROP POLICY IF EXISTS "admins update sanctions" ON public.sanctions;
CREATE POLICY "admins update sanctions" ON public.sanctions FOR UPDATE TO authenticated
  USING (public._admin_member_scope(target_user_id))
  WITH CHECK (public._admin_member_scope(target_user_id));

DROP POLICY IF EXISTS "admins delete sanctions" ON public.sanctions;
CREATE POLICY "admins delete sanctions" ON public.sanctions FOR DELETE TO authenticated
  USING (public._admin_member_scope(target_user_id));
