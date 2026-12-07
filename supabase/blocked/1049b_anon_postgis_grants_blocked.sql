-- BLOCKED: revoke anon's INSERT/UPDATE/DELETE on the three PostGIS catalogue
-- objects. This file is NOT in supabase/migrations and is NOT in the chain.
--
-- WHAT IT WOULD DO
--   REVOKE INSERT, UPDATE, DELETE ON public.spatial_ref_sys    FROM anon;
--   REVOKE INSERT, UPDATE, DELETE ON public.geometry_columns   FROM anon;
--   REVOKE INSERT, UPDATE, DELETE ON public.geography_columns  FROM anon;
--
-- WHY IT MATTERS
-- spatial_ref_sys is public, relkind r, RLS OFF, no policies, and production
-- grants anon SELECT, INSERT, UPDATE, DELETE on it. With RLS off there is no
-- policy in the way, so an unauthenticated caller holding the public anon key can
-- insert, update or delete SRID rows over /rest/v1/. That is the hole. The other
-- two are views: their anon DML grants are inert, and they are listed for tidiness
-- only. This hole is open today and stays open until the ownership question below
-- is resolved.
--
-- WHY IT IS BLOCKED
-- These three objects are members of the postgis extension (pg_depend deptype 'e')
-- and the extension is owned by supabase_admin. The chain connects with whatever
-- --target the operator passes, which in this project is postgres, and postgres
-- is not a member of supabase_admin. A REVOKE by a role that is neither the owner
-- nor the grantor does not fail: PostgreSQL raises a WARNING and the statement
-- succeeds, so the file would be recorded as applied with the grant untouched.
-- The guard below turns that silence into a refusal, which is why the file cannot
-- sit in the chain: a refusing migration stops every migration behind it.
--
-- Re-check the premise before re-arguing it. Two queries, both run as the role
-- that applies migrations:
--
--   select current_user, session_user,
--          pg_has_role(current_user, 'supabase_admin', 'USAGE');
--     -- expected while blocked: postgres | postgres | false
--
--   set role supabase_admin;
--     -- expected while blocked: ERROR: permission denied to set role "supabase_admin"
--
-- And the ownership facts it rests on:
--
--   select c.relname, pg_get_userbyid(c.relowner)
--     from pg_class c join pg_namespace n on n.oid = c.relnamespace
--    where n.nspname = 'public'
--      and c.relname in ('spatial_ref_sys','geometry_columns','geography_columns');
--     -- expected while blocked: supabase_admin for all three
--
-- WHAT IT WAITS ON
-- One of two things, both of which only Supabase can do:
--   1. Supabase revokes anon's INSERT, UPDATE, DELETE on the three objects; or
--   2. Supabase changes their owner (or the postgis extension's owner) to
--      postgres, after which the chain can run this file itself.
-- There is no route to it from our credentials: the Management API runs as
-- postgres, the dashboard SQL editor runs as postgres, an extension member's
-- ownership cannot be changed separately from the extension, and there is no
-- SECURITY DEFINER function owned by supabase_admin in public that executes
-- dynamic SQL, so nothing can be borrowed.
--
-- WHAT IS ALREADY KNOWN, SO NOBODY RE-DERIVES IT
-- 448:711, 712 and 758 revoke anon on these same three objects and have been
-- no-ops since they were written, for the same ownership reason. They never
-- worked; they were not superseded by anything.
-- No migration in the tree grants or revokes EXECUTE on any of the 574 public
-- functions owned by supabase_admin, so there is no privilege variant of this
-- hiding in the function surface. The exposure is these three objects and
-- nothing else: production has exactly six public objects owned by
-- supabase_admin, and only these three are named in any GRANT or REVOKE.
--
-- WHAT EACH ROUTE DOES TO THE GUARD
-- Route 1, Supabase revokes the three grants: the privileges are absent, so the
-- guard takes its "nothing to revoke" path and the file completes. Presence is
-- tested before authority for exactly this case - a file that refused a state
-- that is already correct would be documenting a route it then blocks.
-- Route 2, Supabase changes ownership to postgres: the privileges are still
-- present, the caller is the owner, and the guard revokes them itself.
-- Either way the file's job is done when anon no longer holds INSERT, UPDATE or
-- DELETE on the three objects, and the registry records which of the two routes
-- happened.
--
-- WHEN IT UNBLOCKS
-- Move this file into supabase/migrations under the next free number, keep the
-- guard, and run it. The guard is the same one 1049 uses: authority check,
-- recorded pre-state in public.ops_acl_guard_prestate, "nothing to revoke"
-- reported as a fact, post-revoke verification, and a grant-verify-revoke control
-- in the same transaction.

DO $acl1049b$
DECLARE
  v_cases constant text[][] := ARRAY[
    ['public.spatial_ref_sys',   'INSERT,UPDATE,DELETE'],
    ['public.geometry_columns',  'INSERT,UPDATE,DELETE'],
    ['public.geography_columns', 'INSERT,UPDATE,DELETE']
  ];
  v_case    text[];
  v_obj     regclass;
  v_priv    text;
  v_owner   name;
  v_grantor name;
  v_present boolean;
  v_objname text;
  v_left    int;
BEGIN
  IF to_regclass('public.ops_acl_guard_prestate') IS NULL THEN
    RAISE EXCEPTION 'ACL_GUARD: run 1049 first - public.ops_acl_guard_prestate is where this file records its pre-state';
  END IF;

  -- The registry outlives 1049's rollback and its writer does not, so "the table is
  -- there" is not the same as "1049 is installed". Say which state this is instead of
  -- failing at the PERFORM below with a missing-function error that reads like a bug.
  IF to_regprocedure('public._acl_guard_record(text, text, text, boolean, name)') IS NULL THEN
    RAISE EXCEPTION 'ACL_GUARD: public.ops_acl_guard_prestate exists but its writer public._acl_guard_record does not, which is the state 1049''s rollback leaves: the registry is shared and kept, the helpers are dropped. Re-apply 1049 before this file.';
  END IF;

  FOREACH v_case SLICE 1 IN ARRAY v_cases LOOP
    v_obj   := v_case[1]::regclass;
    v_owner := (SELECT pg_get_userbyid(relowner)::name FROM pg_class WHERE oid = v_obj);

    FOREACH v_priv IN ARRAY string_to_array(v_case[2], ',') LOOP
      -- Presence first, and authority only when there is something to do. If
      -- Supabase has already revoked these privileges - the first route in the
      -- header - this file must complete as "nothing to revoke", not refuse
      -- because the caller is not the owner. Refusing a state that is already
      -- correct is the failure this ordering removes.
      v_present := has_table_privilege('anon', v_obj, v_priv);

      SELECT a.grantor::regrole::name INTO v_grantor
        FROM pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
       WHERE c.oid = v_obj
         AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'anon')
         AND a.privilege_type = v_priv
       LIMIT 1;

      -- the registry stores schema-qualified names: v_obj::text renders unqualified
      -- whenever public is on search_path - which is always, in the chain - and the
      -- object_name CHECK requires the qualified form.
      SELECT format('%I.%I', n.nspname, c.relname) INTO v_objname
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = v_obj;

      PERFORM public._acl_guard_record('1049b', v_objname, v_priv, v_present, v_grantor);

      IF NOT v_present THEN
        RAISE NOTICE '1049b: nothing to revoke - anon has no % on %', v_priv, v_obj;
        CONTINUE;
      END IF;

      IF NOT (pg_has_role(current_user, v_owner, 'USAGE')
              OR (v_grantor IS NOT NULL AND pg_has_role(current_user, v_grantor, 'USAGE'))) THEN
        RAISE EXCEPTION
          'ACL_GUARD: cannot revoke % on % from anon as % - owner is %, the anon grant was made by %, and this role is neither and is not a member of either. This file is blocked on ownership; see its header.',
          v_priv, v_obj, current_user, v_owner, coalesce(v_grantor::text, 'nobody');
      END IF;

      EXECUTE format('REVOKE %s ON %s FROM anon', v_priv, v_obj);
      IF has_table_privilege('anon', v_obj, v_priv) THEN
        RAISE EXCEPTION 'ACL_GUARD: revoked % on % from anon and anon still has it', v_priv, v_obj;
      END IF;

      EXECUTE format('GRANT %s ON %s TO anon', v_priv, v_obj);
      IF NOT has_table_privilege('anon', v_obj, v_priv) THEN
        RAISE EXCEPTION 'ACL_GUARD: granted % on % back to anon and anon does not have it - the revoke above proved nothing', v_priv, v_obj;
      END IF;
      EXECUTE format('REVOKE %s ON %s FROM anon', v_priv, v_obj);
      IF has_table_privilege('anon', v_obj, v_priv) THEN
        RAISE EXCEPTION 'ACL_GUARD: after the control, anon still has % on %', v_priv, v_obj;
      END IF;

      RAISE NOTICE '1049b: revoked % on % from anon (was present, verified gone, control round-tripped)', v_priv, v_obj;
    END LOOP;
  END LOOP;

  SELECT count(*) INTO v_left
    FROM public.ops_acl_guard_prestate p
   WHERE p.migration = '1049b' AND p.present
     AND has_table_privilege('anon', p.object_name::regclass, p.privilege);
  IF v_left > 0 THEN
    RAISE EXCEPTION 'ACL_GUARD: % anon privilege(s) recorded as present still resolve after 1049b', v_left;
  END IF;
END
$acl1049b$;
