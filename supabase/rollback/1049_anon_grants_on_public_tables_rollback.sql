-- 1049 rollback: restore the anon privilege 1049 recorded as present.
--
-- It does not restore "what production had on 2026-12-07", because that is a
-- remembered state and this file may run on a database where an earlier sweep
-- already removed the grant. Granting it back would leave more access than the
-- database had - a rollback that widens is worse than no rollback. So it reads
-- public.ops_acl_guard_prestate, which 1049 wrote in the same transaction that
-- revoked, and restores exactly what was recorded present.
--
-- The registry itself is shared by every guarded migration and is left in place;
-- only this migration's rows are removed.

DO $acl1049r$
DECLARE
  r         record;
  v_owner   name;
  v_rows    int;
BEGIN
  IF to_regclass('public.ops_acl_guard_prestate') IS NULL THEN
    RAISE EXCEPTION 'ACL_GUARD: 1049 rollback found no public.ops_acl_guard_prestate - nothing recorded, so there is no pre-state to restore';
  END IF;

  SELECT count(*) INTO v_rows FROM public.ops_acl_guard_prestate WHERE migration = '1049';
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'ACL_GUARD: 1049 rollback found no rows for 1049 - the pre-state was never recorded, so restoring nothing is the only honest action and it is not a rollback';
  END IF;

  FOR r IN
    SELECT * FROM public.ops_acl_guard_prestate
     WHERE migration = '1049' AND present
     ORDER BY object_name, privilege
  LOOP
    v_owner := (SELECT pg_get_userbyid(relowner)::name FROM pg_class WHERE oid = r.object_name::regclass);

    IF NOT (pg_has_role(current_user, v_owner, 'USAGE')
            OR (r.grantor IS NOT NULL AND pg_has_role(current_user, r.grantor, 'USAGE'))) THEN
      RAISE EXCEPTION
        'ACL_GUARD: cannot restore % on % to anon as % - owner is %, recorded grantor is %, and this role is neither and is not a member of either',
        r.privilege, r.object_name, current_user, v_owner, coalesce(r.grantor::text, 'nobody');
    END IF;

    IF has_table_privilege('anon', r.object_name::regclass, r.privilege) THEN
      RAISE NOTICE '1049 rollback: anon already has % on % - nothing to restore', r.privilege, r.object_name;
      CONTINUE;
    END IF;

    EXECUTE format('GRANT %s ON %s TO anon', r.privilege, r.object_name);
    IF NOT has_table_privilege('anon', r.object_name::regclass, r.privilege) THEN
      RAISE EXCEPTION 'ACL_GUARD: granted % on % to anon and anon does not have it', r.privilege, r.object_name;
    END IF;
    RAISE NOTICE '1049 rollback: restored % on % to anon', r.privilege, r.object_name;
  END LOOP;

  DELETE FROM public.ops_acl_guard_prestate WHERE migration = '1049';
END
$acl1049r$;
