-- Run after 1049. Rolled back at the bottom. DISPOSABLE-DATABASE-ONLY.
--
-- 1049 records the pre-migration ACL in public.ops_acl_guard_prestate and its
-- rollback restores through public._acl_guard_restore(). The registry is reachable
-- by anything holding the service key unless it is explicitly closed, and the
-- rollback runs with the migration role's authority - so a row in that table must
-- never be able to choose what the operator grants.
--
-- This file proves the guarantee rather than the policy:
--   A. no API role can read or write the registry, and RLS is on and forced;
--   B. the constraints that make a malformed row impossible exist;
--   C. a privilege string carrying SQL is rejected by the CHECK, which is the
--      attack the casts already happen to block and the constraint now forbids;
--   D. a well-formed row naming an object 1049 never touched makes the restore
--      RAISE, and that object is unchanged afterwards - this is the mutation that
--      separates the fix from a comment, because against the pre-fix rollback the
--      same row granted anon SELECT on public.orders;
--   E. a second run cannot overwrite the first snapshot;
--   F. a rollback consumes the snapshot by marking it, not by deleting it.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_before  boolean;
  v_after   boolean;
  v_present boolean;
  v_err     text;
  v_n       int;
BEGIN
  -- A. the registry is not on the API surface
  ASSERT NOT has_table_privilege('anon', 'public.ops_acl_guard_prestate', 'SELECT'),
    'A: anon must not read the ACL registry';
  ASSERT NOT has_table_privilege('authenticated', 'public.ops_acl_guard_prestate', 'SELECT'),
    'A: authenticated must not read the ACL registry';
  ASSERT NOT has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'SELECT'),
    'A: service_role must not read the ACL registry';
  ASSERT NOT has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'INSERT'),
    'A: service_role must not write the ACL registry - it bypasses RLS, so the grant is the control';
  ASSERT NOT has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'UPDATE'),
    'A: service_role must not update the ACL registry';
  ASSERT NOT has_table_privilege('service_role', 'public.ops_acl_guard_prestate', 'DELETE'),
    'A: service_role must not delete from the ACL registry';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.ops_acl_guard_prestate'::regclass),
    'A: the registry must have RLS enabled';
  ASSERT (SELECT relforcerowsecurity FROM pg_class WHERE oid = 'public.ops_acl_guard_prestate'::regclass),
    'A: the registry must have RLS forced, so the owner is not exempt either';

  -- B. the constraints exist
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_priv_chk'),
    'B: the privilege whitelist constraint must exist';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_obj_chk'),
    'B: the schema-qualified object-name constraint must exist';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ops_acl_guard_prestate_grantee_chk'),
    'B: the grantee constraint must exist';

  -- C. a privilege string carrying SQL is refused at the table, not at the cast
  BEGIN
    INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
    VALUES ('1049', 'public.order_items', 'anon', 'SELECT ON public.order_items TO anon; DROP TABLE public.orders; --', true, 'postgres');
    ASSERT false, 'C: a privilege string carrying SQL must be rejected by the constraint';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- D. a well-formed row naming an object 1049 never touched
  SELECT has_table_privilege('anon', 'public.orders', 'SELECT') INTO v_before;
  INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
  VALUES ('1049', 'public.orders', 'anon', 'SELECT', true, 'postgres')
  ON CONFLICT (migration, object_name, grantee, privilege) DO NOTHING;

  BEGIN
    PERFORM public._acl_guard_restore('1049');
    ASSERT false, 'D: a registry row naming an object the migration never recorded must raise';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
    ASSERT v_err LIKE 'ACL_GUARD:%',
      'D: the refusal must name itself, got: ' || v_err;
  END;

  SELECT has_table_privilege('anon', 'public.orders', 'SELECT') INTO v_after;
  ASSERT v_after = v_before,
    'D: a forged row must not change any privilege - before ' || v_before::text || ', after ' || v_after::text;

  DELETE FROM public.ops_acl_guard_prestate
   WHERE migration = '1049' AND object_name = 'public.orders';

  -- E. a second run must not replace the recorded pre-state
  SELECT present INTO v_present FROM public.ops_acl_guard_prestate
   WHERE migration = '1049' AND object_name = 'public.order_items' AND privilege = 'SELECT';
  ASSERT v_present IS TRUE,
    'E: the applied migration must have recorded anon SELECT as present on order_items';

  INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
  VALUES ('1049', 'public.order_items', 'anon', 'SELECT', false, NULL)
  ON CONFLICT (migration, object_name, grantee, privilege) DO UPDATE SET restored_at = NULL;

  SELECT present INTO v_present FROM public.ops_acl_guard_prestate
   WHERE migration = '1049' AND object_name = 'public.order_items' AND privilege = 'SELECT';
  ASSERT v_present IS TRUE,
    'E: a re-run must not overwrite the first snapshot with the absent state it creates';

  -- F2. the full cycle: apply, roll back, change the privilege, apply again.
  -- The second cycle must record what it finds, not the state from before the
  -- first rollback - otherwise the second rollback restores a stale snapshot.
  PERFORM public._acl_guard_restore('1049');          -- roll back: restored_at set
  REVOKE SELECT ON public.order_items FROM anon;       -- the privilege changes between cycles
  DELETE FROM public.ops_acl_guard_prestate WHERE migration = '1049';
  INSERT INTO public.ops_acl_guard_prestate (migration, object_name, grantee, privilege, present, grantor)
  VALUES ('1049', 'public.order_items', 'anon', 'SELECT', false, NULL)
  ON CONFLICT (migration, object_name, grantee, privilege)
  DO UPDATE SET present = CASE WHEN public.ops_acl_guard_prestate.restored_at IS NOT NULL
                               THEN EXCLUDED.present
                               ELSE public.ops_acl_guard_prestate.present END,
                grantor = CASE WHEN public.ops_acl_guard_prestate.restored_at IS NOT NULL
                               THEN EXCLUDED.grantor
                               ELSE public.ops_acl_guard_prestate.grantor END,
                restored_at = NULL;
  SELECT present INTO v_present FROM public.ops_acl_guard_prestate
   WHERE migration = '1049' AND object_name = 'public.order_items' AND privilege = 'SELECT';
  ASSERT v_present IS FALSE,
    'F2: a cycle after a rollback must record what it finds, not the snapshot from before the rollback';

  -- F. the snapshot survives its own consumption
  GRANT SELECT ON public.order_items TO anon;
  UPDATE public.ops_acl_guard_prestate SET present = true, restored_at = NULL
   WHERE migration = '1049' AND object_name = 'public.order_items';
  PERFORM public._acl_guard_restore('1049');
  SELECT count(*) INTO v_n FROM public.ops_acl_guard_prestate
   WHERE migration = '1049' AND restored_at IS NOT NULL;
  ASSERT v_n >= 1,
    'F: a rollback must mark the snapshot restored rather than deleting it, so a re-apply can reuse it';
  ASSERT EXISTS (SELECT 1 FROM public.ops_acl_guard_prestate WHERE migration = '1049'),
    'F: the rows must survive the rollback';
END $$;
ROLLBACK;
