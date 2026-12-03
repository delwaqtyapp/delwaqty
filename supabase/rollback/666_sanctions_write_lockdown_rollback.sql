-- Rollback for 666: restore the three region-scoped write policies 362 created
-- and the authenticated write grants.
--
-- Anon's write grants are not restored, and that costs nothing: 448 already
-- revoked anon's INSERT / UPDATE / DELETE / TRUNCATE on this table, so 666's anon
-- revokes were a no-op safety net and there is no prior state to return to.
--
-- TRUNCATE: the chain and prod disagree here. Replaying this repo's migrations
-- DOES leave authenticated holding TRUNCATE on sanctions at 666's pre-image -
-- the baseline grants it and 448 revoked only anon's - so the rollback restores
-- it for chain fidelity. Prod does not hold it: prod was hardened outside the
-- migration files. That divergence is why 666 revokes TRUNCATE explicitly
-- rather than relying on the grant never being there.
-- Operator note: rolling back a freshly replayed chain, keep TRUNCATE in the
-- grant below so the database returns to its own pre-666 state. Rolling back on
-- prod, drop TRUNCATE from it to land on prod's exact prior state.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

GRANT INSERT, UPDATE, DELETE, TRUNCATE ON public.sanctions TO authenticated;

-- The one step this file cannot decide for the operator: whether TRUNCATE
-- belongs in that grant. Say it in the output, so a skipped step is visible.
DO $n666$
BEGIN
  RAISE NOTICE '666 rollback: TRUNCATE on public.sanctions was restored for authenticated. Rolling back on prod: revoke it again (prod did not hold it pre-666). Rolling back a replayed chain: keep it.';
END $n666$;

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
