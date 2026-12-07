-- 1049: revoke anon read on order_items.
--
-- WHY THIS EXISTS
-- Production grants anon more on six public tables than staging does. The grant
-- is not the exposure, so each one was checked for reachability before anything
-- is revoked here. Both projects expose the same schemas - PostgREST db_schema
-- is "public,graphql_public" on bttnlkmwhorjamzemwda and on
-- adcgqoccrgauqdoplsgg - so every one of the six sits in an exposed schema and
-- every grant was reachable over /rest/v1/.
--
-- WHAT THIS FILE DOES, AND WHAT IT DELIBERATELY DOES NOT
-- This file revokes one grant: anon SELECT on public.order_items. That grant is
-- redundant, not exploitable - order_items has RLS on, and the only PUBLIC
-- policy is "Order items viewable by order owner" with qual
-- order_id IN (SELECT id FROM orders WHERE user_id = auth.uid()). An anon request
-- has auth.uid() = NULL, so the subquery matches nothing and the response is an
-- empty array. Revoked as tidying.
--
-- Three other revokes were part of this work and are NOT here: anon's
-- INSERT/UPDATE/DELETE on public.spatial_ref_sys, public.geometry_columns and
-- public.geography_columns. They are in supabase/blocked/, out of the chain,
-- because those objects are extension members owned by supabase_admin and the
-- chain's role cannot revoke them. See that file's header for the proof and for
-- what it waits on. spatial_ref_sys is the real hole - RLS off, no policies, anon
-- able to insert, update and delete SRID rows - and it is still open.
--
-- service_reviews and restaurant_settings are left alone on purpose. They are
-- readable by anon by POLICY with qual true, not by a stray grant: public reviews
-- and public shop settings. Revoking the grant would either break the public
-- surface or leave a policy that says the data is public while the grant says it
-- is not. That belongs to whoever owns those surfaces, with the question asked in
-- plain terms: should an unauthenticated caller read these tables?
--
-- WHY THE REVOKE IS GUARDED
-- A REVOKE issued by a role that is neither the object's owner nor the grantor of
-- the privilege does not fail. PostgreSQL raises a WARNING ("no privileges could
-- be revoked for ...") and the statement succeeds, so a chain run with
-- ON_ERROR_STOP=1 records the migration as applied while the grant is untouched.
-- That is not hypothetical here: 448:758 already revokes anon on spatial_ref_sys
-- and has been a no-op wherever the applier was not the owner.
--
-- So the revoke goes through a guard that: (1) refuses to run unless the executor
-- can revoke - it is the owner, the grantor, or a member of the grantor role;
-- (2) records the pre-state in public.ops_acl_guard_prestate, so the rollback
-- restores what was there rather than what someone remembers was there;
-- (3) reports a privilege that was absent before as "nothing to revoke" instead
-- of counting it as success; (4) verifies the privilege is gone after the revoke
-- and raises if it is not; and (5) proves it can put the privilege back - grant,
-- verify, revoke again - inside this file's transaction. That last step is the
-- negative control: a revoke that cannot be undone was never a revoke.
--
-- Rollback: 1049_anon_grants_on_public_tables_rollback.sql reads the registry for
-- this migration, restores exactly the privileges recorded as present, then
-- removes its rows. It does not grant anything that was not there.

DO $acl1049$
DECLARE
  v_obj      regclass := 'public.order_items'::regclass;
  v_priv     text := 'SELECT';
  v_owner    name;
  v_grantor  name;
  v_present  boolean;
  v_rls      boolean;
  v_anon     boolean;
  v_auth     boolean;
  v_left     int;
BEGIN
  -- the registry: one shared, append-only table for every guarded migration
  CREATE TABLE IF NOT EXISTS public.ops_acl_guard_prestate (
    migration    text        NOT NULL,
    object_name  text        NOT NULL,
    grantee      name        NOT NULL,
    privilege    text        NOT NULL,
    present      boolean     NOT NULL,
    grantor      name,
    recorded_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (migration, object_name, grantee, privilege)
  );

  -- it holds ACL history, so it must not be readable through the API either.
  -- Verified, not assumed: a registry that leaks would be a joke at our expense.
  SELECT c.relrowsecurity INTO v_rls FROM pg_class c WHERE c.oid = 'public.ops_acl_guard_prestate'::regclass;
  v_anon := has_table_privilege('anon', 'public.ops_acl_guard_prestate', 'SELECT,INSERT,UPDATE,DELETE');
  v_auth := has_table_privilege('authenticated', 'public.ops_acl_guard_prestate', 'SELECT,INSERT,UPDATE,DELETE');
  IF v_anon OR v_auth THEN
    EXECUTE 'REVOKE ALL ON public.ops_acl_guard_prestate FROM PUBLIC, anon, authenticated';
  END IF;
  EXECUTE 'ALTER TABLE public.ops_acl_guard_prestate ENABLE ROW LEVEL SECURITY';
  EXECUTE 'ALTER TABLE public.ops_acl_guard_prestate FORCE ROW LEVEL SECURITY';
  IF has_table_privilege('anon', 'public.ops_acl_guard_prestate', 'SELECT')
     OR has_table_privilege('authenticated', 'public.ops_acl_guard_prestate', 'SELECT') THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate is still readable by anon or authenticated after the revoke';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.ops_acl_guard_prestate'::regclass) THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate has RLS off';
  END IF;

  v_owner := (SELECT pg_get_userbyid(relowner)::name FROM pg_class WHERE oid = v_obj);

  SELECT a.grantor::regrole::name INTO v_grantor
    FROM pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
   WHERE c.oid = v_obj
     AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'anon')
     AND a.privilege_type = v_priv
   LIMIT 1;

  -- (1) the executor must be able to revoke, or this file must stop
  IF NOT (pg_has_role(current_user, v_owner, 'USAGE')
          OR (v_grantor IS NOT NULL AND pg_has_role(current_user, v_grantor, 'USAGE'))) THEN
    RAISE EXCEPTION
      'ACL_GUARD: cannot revoke % on % from anon as % - owner is %, the anon grant was made by %, and this role is neither and is not a member of either. Refusing rather than reporting success for a REVOKE PostgreSQL would downgrade to a warning.',
      v_priv, v_obj, current_user, v_owner, coalesce(v_grantor::text, 'nobody');
  END IF;

  v_present := has_table_privilege('anon', v_obj, v_priv);

  -- (2) record the pre-state the rollback will restore
  INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
  VALUES ('1049', v_obj::text, 'anon', v_priv, v_present, v_grantor)
  ON CONFLICT (migration, object_name, grantee, privilege)
  DO UPDATE SET present = EXCLUDED.present, grantor = EXCLUDED.grantor, recorded_at = now();

  -- (3) nothing to revoke is a fact to report, not a success to count
  IF NOT v_present THEN
    RAISE NOTICE '1049: nothing to revoke - anon has no % on %', v_priv, v_obj;
  ELSE
    EXECUTE format('REVOKE %s ON %s FROM anon', v_priv, v_obj);

    -- (4) verify it is gone
    IF has_table_privilege('anon', v_obj, v_priv) THEN
      RAISE EXCEPTION 'ACL_GUARD: revoked % on % from anon and anon still has it', v_priv, v_obj;
    END IF;

    -- (5) negative control: prove the revoke can be undone and redone
    EXECUTE format('GRANT %s ON %s TO anon', v_priv, v_obj);
    IF NOT has_table_privilege('anon', v_obj, v_priv) THEN
      RAISE EXCEPTION 'ACL_GUARD: granted % on % back to anon and anon does not have it - the revoke above proved nothing', v_priv, v_obj;
    END IF;
    EXECUTE format('REVOKE %s ON %s FROM anon', v_priv, v_obj);
    IF has_table_privilege('anon', v_obj, v_priv) THEN
      RAISE EXCEPTION 'ACL_GUARD: after the control, anon still has % on %', v_priv, v_obj;
    END IF;

    RAISE NOTICE '1049: revoked % on % from anon (was present, verified gone, control round-tripped)', v_priv, v_obj;
  END IF;

  SELECT count(*) INTO v_left
    FROM public.ops_acl_guard_prestate p
   WHERE p.migration = '1049' AND p.present
     AND has_table_privilege('anon', p.object_name::regclass, p.privilege);
  IF v_left > 0 THEN
    RAISE EXCEPTION 'ACL_GUARD: % anon privilege(s) recorded as present still resolve after 1049', v_left;
  END IF;
END
$acl1049$;
