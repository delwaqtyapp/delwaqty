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
-- WHY THE REGISTRY IS NOT WRITABLE FROM THE API, AND WHY THE ROLLBACK DOES NOT
-- TRUST IT FOR THE ANSWER
-- The registry records what was present. It must not be able to say WHICH OBJECT
-- to restore, because the rollback runs with the migration role's authority, and
-- the registry is reachable by anything holding the service key. Two independent
-- things close that, and both are needed:
--
--   * the table is not writable by any API role - PUBLIC, anon, authenticated and
--     service_role all lose every privilege, and service_role matters because it
--     bypasses RLS, so RLS alone is not a control here;
--   * public._acl_guard_restore() restores only the (object, privilege) pairs
--     this migration itself recorded - a constant list compiled into the
--     function - and consults the registry for nothing but the present/absent
--     fact of those exact pairs. A row naming anything else is not ignored, it
--     raises.
--
-- The reason this is not "sanitise the input": the obvious attack is a forged
-- privilege string carrying SQL, and it does not work - has_table_privilege and
-- the regclass cast reject it before anything is formatted. The attack that does
-- work is a well-formed row naming a different object, which is why the fix is to
-- stop trusting the table for the answer rather than to filter its contents.
--
-- WHAT HAPPENS TO THE SNAPSHOT ACROSS A ROLLBACK, AND TO A RE-APPLY AFTER ONE
-- The snapshot survives its own consumption. The rollback restores the recorded
-- privileges and marks those rows restored_at instead of deleting them, because
-- deleting them would leave the ledger saying 1049 is applied with the only record
-- of the pre-migration state gone - and the applier refuses to run a version twice,
-- so the revoke could never be restored by retrying.
-- A re-apply after a rollback reconciles rather than refuses, and it records a NEW
-- snapshot for the new cycle. The conflict path tells the two cases apart by
-- restored_at: while the migration is applied (restored_at null) a duplicate run
-- preserves the recorded present and grantor, so it cannot replace a recorded
-- 'present' with the 'absent' it has just created; after a rollback (restored_at
-- set) the next apply overwrites present and grantor with what it finds, because
-- the privilege may have changed between the cycles and a rollback that restored
-- the state from before the previous rollback would be wrong in a way nobody
-- would see. The applier refuses duplicate versions, so the duplicate-run path is
-- reachable only by hand - which is exactly when a half-remembered state does the
-- most damage.
--
-- The registry does not grow per cycle. Its key is (migration, object, grantee,
-- privilege), so a cycle updates the same rows; it grows only when a new guarded
-- migration records new objects. Known limit: rows are never deleted, so the table
-- accumulates one row per guarded migration per object per privilege, forever.
--
-- Rollback: 1049_anon_grants_on_public_tables_rollback.sql calls
-- public._acl_guard_restore('1049'), which restores exactly the privileges
-- recorded as present, then removes this migration's rows and drops the function.

-- The recording rule lives in one callable place, not inside the apply block.
-- A test that wants to prove "a duplicate run cannot overwrite the record" has to
-- run this rule; a copy of the CASE expression pasted into a test proves only that
-- the copy works.
CREATE OR REPLACE FUNCTION public._acl_guard_record(
  p_migration text,
  p_object    text,
  p_privilege text,
  p_present   boolean,
  p_grantor   name
) RETURNS void
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $record$
BEGIN
  INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
  VALUES (p_migration, p_object, 'anon', p_privilege, p_present, p_grantor)
  ON CONFLICT (migration, object_name, grantee, privilege)
  DO UPDATE SET present = CASE WHEN public.ops_acl_guard_prestate.restored_at IS NOT NULL
                               THEN EXCLUDED.present
                               ELSE public.ops_acl_guard_prestate.present END,
                grantor = CASE WHEN public.ops_acl_guard_prestate.restored_at IS NOT NULL
                               THEN EXCLUDED.grantor
                               ELSE public.ops_acl_guard_prestate.grantor END,
                restored_at = NULL;
END
$record$;

REVOKE ALL ON FUNCTION public._acl_guard_record(text, text, text, boolean, name)
  FROM PUBLIC, anon, authenticated, service_role;

DO $acl1049$
DECLARE
  v_obj      regclass := 'public.order_items'::regclass;
  v_priv     text := 'SELECT';
  v_owner    name;
  v_grantor  name;
  v_objname  text;
  v_present  boolean;
  v_anon     boolean;
  v_auth     boolean;
  v_svc      boolean;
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
    restored_at  timestamptz,
    PRIMARY KEY (migration, object_name, grantee, privilege)
  );

  ALTER TABLE public.ops_acl_guard_prestate ADD COLUMN IF NOT EXISTS restored_at timestamptz;

  -- constraints, added separately so an existing registry gets them too
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_priv_chk') THEN
    ALTER TABLE public.ops_acl_guard_prestate
      ADD CONSTRAINT ops_acl_guard_prestate_priv_chk
      CHECK (privilege IN ('SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_obj_chk') THEN
    ALTER TABLE public.ops_acl_guard_prestate
      ADD CONSTRAINT ops_acl_guard_prestate_obj_chk
      CHECK (object_name ~ '^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*$');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_grantee_chk') THEN
    ALTER TABLE public.ops_acl_guard_prestate
      ADD CONSTRAINT ops_acl_guard_prestate_grantee_chk
      CHECK (grantee IN ('anon','authenticated','service_role'));
  END IF;

  -- it holds ACL history, so no API role may read or write it. service_role is in
  -- the list because it bypasses RLS: enabling RLS without this is decoration.
  EXECUTE 'REVOKE ALL ON public.ops_acl_guard_prestate FROM PUBLIC, anon, authenticated, service_role';
  EXECUTE 'ALTER TABLE public.ops_acl_guard_prestate ENABLE ROW LEVEL SECURITY';
  EXECUTE 'ALTER TABLE public.ops_acl_guard_prestate FORCE ROW LEVEL SECURITY';

  v_anon := has_table_privilege('anon', 'public.ops_acl_guard_prestate', 'SELECT');
  v_auth := has_table_privilege('authenticated', 'public.ops_acl_guard_prestate', 'SELECT');
  v_svc  := has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'SELECT')
            OR has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'INSERT')
            OR has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'UPDATE')
            OR has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'DELETE');
  IF v_anon OR v_auth OR v_svc THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate is still reachable by an API role (anon %, authenticated %, service_role %) after the revoke', v_anon, v_auth, v_svc;
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.ops_acl_guard_prestate'::regclass) THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate has RLS off';
  END IF;

  v_owner := (SELECT pg_get_userbyid(relowner)::name FROM pg_class WHERE oid = v_obj);
  SELECT format('%I.%I', n.nspname, c.relname) INTO v_objname
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = v_obj;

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
  -- Two different situations arrive at the same conflict, and they must not be
  -- treated the same:
  --   * restored_at IS NULL - this migration is already applied and this is a
  --     duplicate run. The recorded 'present' must survive, or the rollback is
  --     left with nothing to restore and the only recovery record is emptied.
  --   * restored_at IS NOT NULL - a previous cycle was rolled back and this is a
  --     new cycle. The privilege may have changed in between, so the new cycle
  --     records what it finds. Keeping the old value here would make the second
  --     rollback restore a state from before the first rollback.
  PERFORM public._acl_guard_record('1049', v_objname, v_priv, v_present, v_grantor);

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

-- The restore path. The (object, privilege) pairs are compiled in here, not read
-- from the registry: the registry may say whether a privilege was present, and
-- nothing else. A row naming an object this list does not contain raises.
CREATE OR REPLACE FUNCTION public._acl_guard_restore(p_migration text)
RETURNS int
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cases   text[][];
  v_case    text[];
  v_keys    text[] := ARRAY[]::text[];
  v_obj     regclass;
  v_priv    text;
  v_present boolean;
  v_grantor name;
  v_owner   name;
  v_rows    int;
  v_restored int := 0;
BEGIN
  IF p_migration = '1049' THEN
    v_cases := ARRAY[['public.order_items','SELECT']];
  ELSIF p_migration = '1049b' THEN
    v_cases := ARRAY[
      ['public.spatial_ref_sys','INSERT'],   ['public.spatial_ref_sys','UPDATE'],   ['public.spatial_ref_sys','DELETE'],
      ['public.geometry_columns','INSERT'],  ['public.geometry_columns','UPDATE'],  ['public.geometry_columns','DELETE'],
      ['public.geography_columns','INSERT'], ['public.geography_columns','UPDATE'], ['public.geography_columns','DELETE']
    ];
  ELSE
    RAISE EXCEPTION 'ACL_GUARD: no restore list is compiled in for migration %', p_migration;
  END IF;

  IF to_regclass('public.ops_acl_guard_prestate') IS NULL THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate does not exist - nothing recorded, so there is no pre-state to restore';
  END IF;

  SELECT count(*) INTO v_rows FROM public.ops_acl_guard_prestate WHERE migration = p_migration;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'ACL_GUARD: no rows recorded for % - restoring nothing is the only honest action and it is not a rollback', p_migration;
  END IF;

  FOREACH v_case SLICE 1 IN ARRAY v_cases LOOP
    v_keys := v_keys || (v_case[1] || '|' || v_case[2]);
  END LOOP;

  -- a registry that names anything this migration did not record is not trusted
  IF EXISTS (
    SELECT 1 FROM public.ops_acl_guard_prestate p
     WHERE p.migration = p_migration
       AND NOT ((p.object_name || '|' || p.privilege) = ANY (v_keys))
  ) THEN
    RAISE EXCEPTION
      'ACL_GUARD: the registry names an object or privilege that % never recorded - refusing to act on a registry written by something else', p_migration;
  END IF;

  FOREACH v_case SLICE 1 IN ARRAY v_cases LOOP
    v_obj  := v_case[1]::regclass;
    v_priv := v_case[2];

    SELECT p.present, p.grantor INTO v_present, v_grantor
      FROM public.ops_acl_guard_prestate p
      JOIN pg_class c ON c.oid = v_obj
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE p.migration = p_migration
       AND p.object_name = format('%I.%I', n.nspname, c.relname)
       AND p.privilege = v_priv;
    IF NOT FOUND THEN
      CONTINUE;
    END IF;
    IF NOT v_present THEN
      RAISE NOTICE '%: % on % was not present before the migration - nothing to restore', p_migration, v_priv, v_obj;
      CONTINUE;
    END IF;

    v_owner := (SELECT pg_get_userbyid(relowner)::name FROM pg_class WHERE oid = v_obj);
    IF NOT (pg_has_role(current_user, v_owner, 'USAGE')
            OR (v_grantor IS NOT NULL AND pg_has_role(current_user, v_grantor, 'USAGE'))) THEN
      RAISE EXCEPTION
        'ACL_GUARD: cannot restore % on % to anon as % - owner is %, recorded grantor is %, and this role is neither and is not a member of either',
        v_priv, v_obj, current_user, v_owner, coalesce(v_grantor::text, 'nobody');
    END IF;

    IF has_table_privilege('anon', v_obj, v_priv) THEN
      RAISE NOTICE '%: anon already has % on % - nothing to restore', p_migration, v_priv, v_obj;
      CONTINUE;
    END IF;

    -- the privilege name is mapped to a literal; nothing from the table reaches
    -- the statement text except the object, which is a resolved regclass
    EXECUTE format('GRANT %s ON %s TO anon',
                   CASE v_priv
                     WHEN 'SELECT'     THEN 'SELECT'
                     WHEN 'INSERT'     THEN 'INSERT'
                     WHEN 'UPDATE'     THEN 'UPDATE'
                     WHEN 'DELETE'     THEN 'DELETE'
                     WHEN 'TRUNCATE'   THEN 'TRUNCATE'
                     WHEN 'REFERENCES' THEN 'REFERENCES'
                     WHEN 'TRIGGER'    THEN 'TRIGGER'
                     ELSE NULL
                   END,
                   v_obj);
    IF NOT has_table_privilege('anon', v_obj, v_priv) THEN
      RAISE EXCEPTION 'ACL_GUARD: granted % on % to anon and anon does not have it', v_priv, v_obj;
    END IF;
    RAISE NOTICE '%: restored % on % to anon', p_migration, v_priv, v_obj;
    v_restored := v_restored + 1;
  END LOOP;

  -- The record survives its own consumption. Deleting it would leave the ledger
  -- saying 1049 is applied while the only description of the pre-migration state
  -- is gone, and the applier will not run the version again - so the revoke could
  -- never be restored by retrying. Marking it restored is what lets a re-apply
  -- reuse the same snapshot instead of inventing a new one.
  UPDATE public.ops_acl_guard_prestate
     SET restored_at = now()
   WHERE migration = p_migration;

  RETURN v_restored;
END
$function$;

-- nobody on the API surface may call it, and nobody may shadow it
REVOKE ALL ON FUNCTION public._acl_guard_restore(text) FROM PUBLIC, anon, authenticated, service_role;
