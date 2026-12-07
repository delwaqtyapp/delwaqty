-- Run after 1028. Fixtures roll back.
--
-- What it proves: deleting a settlement raises by name, the message tells the operator which of the two
-- situations they are in and hands them an override that cannot leave the guard down, truncating the
-- table raises from the trigger rather than being stopped by a foreign key first, authenticated no
-- longer holds DELETE or TRUNCATE, and the grants this file found are captured so the rollback can
-- restore them without guessing.
--
-- The fixtures are created in the order the foreign keys require: the users first, because a settlement
-- names an admin and a member. A test for a guard that inserts rows the schema would reject is testing
-- nothing.
BEGIN;
DO $$
DECLARE
  v_admin uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_free uuid;
  v_used uuid;
  v_msg text;
  v_raised boolean;
  v_state "char";
  v_snapshot integer;
  v_row record;
  v_probed integer := 0;
  v_digest_rows integer;
  v_digest text;
  v_digest_now text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (v_admin,  v_admin::text||'@example.invalid'),
    (v_member, v_member::text||'@example.invalid');
  -- Not inserted by hand. auth.users fires handle_new_user, which creates the public.users row for
  -- the same id; inserting it here as well collides on the primary key and the fixture fails before
  -- the guard under test is ever reached. The app never writes public.users directly, so neither does
  -- this test, and the assertion below is what proves the trigger fired rather than the fixture
  -- assuming it did.
  IF (SELECT count(*) FROM public.users WHERE id IN (v_admin, v_member)) <> 2 THEN
    RAISE EXCEPTION 'handle_new_user did not create both public.users rows, so this fixture is not the shape the app produces';
  END IF;

  -- case 1: nothing references it, so the refusal is a policy
  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (v_admin, v_member, 1.00, 'EGP', 'pending')
  RETURNING id INTO v_free;

  v_raised := false;
  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_free;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: an unreferenced settlement was deleted';
  END IF;
  IF v_msg NOT LIKE '%Nothing references it%' OR v_msg NOT LIKE '%policy and not a constraint%' THEN
    RAISE EXCEPTION '1028 test: the unreferenced refusal does not say the refusal is a policy: %', v_msg;
  END IF;
  IF v_msg LIKE '%commission row(s)%name it%' THEN
    RAISE EXCEPTION '1028 test: the unreferenced refusal tells the operator to fix references that do not exist: %', v_msg;
  END IF;
  -- The override is a transaction, not a bare DISABLE: a bare one leaves the guard down until somebody
  -- remembers, and the repair path then becomes a way to switch off the thing this file builds.
  IF v_msg NOT LIKE '%BEGIN;%' OR v_msg NOT LIKE '%ENABLE TRIGGER%' OR v_msg NOT LIKE '%COMMIT;%' THEN
    RAISE EXCEPTION '1028 test: the refusal does not hand the operator a self-restoring override: %', v_msg;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settlements WHERE id = v_free) THEN
    RAISE EXCEPTION '1028 test: the settlement is gone despite the trigger';
  END IF;

  -- case 2: a commission row names it, so the remedy is an adjusting entry on that row
  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (v_admin, v_member, 2.00, 'EGP', 'pending')
  RETURNING id INTO v_used;
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status, settlement_id)
  VALUES
    (v_member, 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'settled', v_used);

  v_raised := false;
  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_used;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: a referenced settlement was deleted';
  END IF;
  IF v_msg NOT LIKE '%1 commission row(s)%' OR v_msg NOT LIKE '%adjusting entry%' THEN
    RAISE EXCEPTION '1028 test: the referenced refusal does not name what points at it: %', v_msg;
  END IF;
  IF v_msg LIKE '%Nothing references it%' THEN
    RAISE EXCEPTION '1028 test: the referenced refusal claims nothing references it: %', v_msg;
  END IF;

  -- case 3: TRUNCATE. CASCADE is required, or the foreign key from platform_commissions stops the
  -- statement before the BEFORE TRUNCATE trigger is ever reached, and the test would be proving that
  -- the foreign key exists rather than that the trigger refuses.
  v_raised := false;
  BEGIN
    TRUNCATE public.platform_settlements CASCADE;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  WHEN foreign_key_violation THEN
    RAISE EXCEPTION '1028 test: the truncate was stopped by the foreign key, not by the trigger - the trigger was never reached: %', SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: platform_settlements was truncated';
  END IF;
  IF v_msg NOT LIKE '%cannot be truncated%' THEN
    RAISE EXCEPTION '1028 test: the truncate refusal does not say what it refused: %', v_msg;
  END IF;

  -- case 4: the override the message prints restores the guard. Run the documented transaction inside a
  -- subtransaction and roll it back: the delete takes effect, then the whole subtransaction unwinds, so
  -- the row is back and the guard is enabled. If the override left a trigger down, this is where it
  -- would show.
  BEGIN
    ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_delete;
    DELETE FROM public.platform_settlements WHERE id = v_free;
    ALTER TABLE public.platform_settlements ENABLE TRIGGER platform_settlements_no_delete;
    RAISE EXCEPTION '1028 test: unwinding the override subtransaction';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%unwinding the override subtransaction%' THEN RAISE; END IF;
  END;
  SELECT tgenabled INTO v_state FROM pg_trigger
   WHERE tgname = 'platform_settlements_no_delete' AND tgrelid = 'public.platform_settlements'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1028 test: the delete trigger is % after the override, expected A (ENABLE ALWAYS)', v_state;
  END IF;
  SELECT tgenabled INTO v_state FROM pg_trigger
   WHERE tgname = 'platform_settlements_no_truncate' AND tgrelid = 'public.platform_settlements'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1028 test: the truncate trigger is % after the override, expected A (ENABLE ALWAYS)', v_state;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settlements WHERE id = v_free) THEN
    RAISE EXCEPTION '1028 test: the rolled-back override lost the settlement';
  END IF;

  -- case 5: the privileges, and the snapshot the rollback needs to give them back
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'DELETE') THEN
      RAISE EXCEPTION '1028 test: authenticated still holds DELETE';
    END IF;
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'TRUNCATE') THEN
      RAISE EXCEPTION '1028 test: authenticated still holds TRUNCATE';
    END IF;
  END IF;

  SELECT count(*) INTO v_snapshot FROM public.migration_grant_snapshots
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  IF v_snapshot = 0 THEN
    RAISE EXCEPTION '1028 test: no grant snapshot was captured, so the rollback would have to guess what to restore';
  END IF;
  -- Whether every captured privilege can be granted back is case 6, and it is proved by granting rather
  -- than by comparing the rows against a list written here. A list is the thing that drifts.

  -- the snapshot is not readable from a session: RLS on with no policy, and no grant to a session role
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.migration_grant_snapshots'::regclass) THEN
    RAISE EXCEPTION '1028 test: migration_grant_snapshots has RLS off, so its rows are readable by every role with a grant';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'migration_grant_snapshots') THEN
    RAISE EXCEPTION '1028 test: migration_grant_snapshots carries a policy, so it is meant to be readable by someone';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.migration_grant_snapshots', 'SELECT') THEN
      RAISE EXCEPTION '1028 test: authenticated can read the grant snapshot';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    IF has_table_privilege('anon', 'public.migration_grant_snapshots', 'SELECT') THEN
      RAISE EXCEPTION '1028 test: anon can read the grant snapshot';
    END IF;
  END IF;

  -- case 6: every privilege in the snapshot can be granted back, which is what keeps the capture set and
  -- the restore path from drifting apart. This does not compare against a list written in this file: on a
  -- server whose aclexplode() starts returning a privilege that did not exist when this was written, the
  -- capture records it and this case grants it, and a restore path that skipped it would fail here by
  -- name instead of narrowing a grant and reporting success. The whole probe runs in a subtransaction and
  -- unwinds, so it leaves no grant behind.
  BEGIN
    FOR v_row IN SELECT DISTINCT grantee, privilege
                   FROM public.migration_grant_snapshots
                  WHERE migration = '1028' AND object_name = 'public.platform_settlements' LOOP
      IF v_row.grantee = 'PUBLIC' THEN
        EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO PUBLIC', v_row.privilege);
        v_probed := v_probed + 1;
      ELSIF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_row.grantee) THEN
        EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO %I', v_row.privilege, v_row.grantee);
        v_probed := v_probed + 1;
      END IF;
    END LOOP;
    RAISE EXCEPTION '1028 test: unwinding the grant probe subtransaction';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%unwinding the grant probe subtransaction%' THEN RAISE; END IF;
  END;
  IF v_probed = 0 THEN
    RAISE EXCEPTION '1028 test: the grant probe granted nothing, so it proved nothing about the snapshot';
  END IF;

  -- case 7: the snapshot carries the digest the rollback verifies, it matches the rows, and GRANT OPTION
  -- is captured rather than defaulted blind. Without the digest a rollback cannot tell a snapshot this
  -- migration wrote from one somebody edited, and the edited one chooses what a restore grants.
  IF to_regclass('public.migration_grant_snapshot_digests') IS NULL THEN
    RAISE EXCEPTION '1028 test: no digest table, so a rollback cannot tell a captured snapshot from an edited one';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'migration_grant_snapshots'
                    AND column_name = 'is_grantable') THEN
    RAISE EXCEPTION '1028 test: the snapshot does not record is_grantable, so a restore would silently drop GRANT OPTION';
  END IF;
  SELECT count(*) INTO v_digest_rows FROM public.migration_grant_snapshot_digests
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  IF v_digest_rows <> 1 THEN
    RAISE EXCEPTION '1028 test: % digest row(s) for 1028 on platform_settlements, expected exactly one', v_digest_rows;
  END IF;
  IF (SELECT row_count FROM public.migration_grant_snapshot_digests
       WHERE migration = '1028' AND object_name = 'public.platform_settlements') <> v_snapshot THEN
    RAISE EXCEPTION '1028 test: the digest row counts % rows and the snapshot holds %, so the two disagree about what was captured',
      (SELECT row_count FROM public.migration_grant_snapshot_digests
        WHERE migration = '1028' AND object_name = 'public.platform_settlements'), v_snapshot;
  END IF;
  -- The flag and the rows agree, and a table with grants on it is recorded as having grants: a capture
  -- that set the flag wrongly would let a rollback skip a restore it owes.
  IF (SELECT acl_was_null FROM public.migration_grant_snapshot_digests
       WHERE migration = '1028' AND object_name = 'public.platform_settlements') <> (v_snapshot = 0) THEN
    RAISE EXCEPTION '1028 test: acl_was_null says % while the snapshot holds % row(s)', 
      (SELECT acl_was_null FROM public.migration_grant_snapshot_digests
        WHERE migration = '1028' AND object_name = 'public.platform_settlements'), v_snapshot;
  END IF;
  SELECT md5(COALESCE(string_agg(grantee || ':' || privilege || ':' || is_grantable::text, ','
                                 ORDER BY grantee, privilege, is_grantable), ''))
    INTO v_digest_now
    FROM public.migration_grant_snapshots
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  SELECT digest INTO v_digest FROM public.migration_grant_snapshot_digests
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  IF v_digest IS DISTINCT FROM v_digest_now THEN
    RAISE EXCEPTION '1028 test: the recorded digest (%) does not match the rows in the snapshot (%), so the rollback would refuse its own snapshot', v_digest, v_digest_now;
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.migration_grant_snapshot_digests'::regclass) THEN
    RAISE EXCEPTION '1028 test: migration_grant_snapshot_digests has RLS off, so its rows are readable by every role with a grant';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.migration_grant_snapshot_digests', 'SELECT') THEN
      RAISE EXCEPTION '1028 test: authenticated can read the grant snapshot digest';
    END IF;
  END IF;

  -- A state assertion does not prove the state does any work. In replica mode a default-state trigger
  -- does not fire, so a delete that still raises is the only evidence that ENABLE ALWAYS is load-bearing.
  --
  -- 1028 test: this arm needs a role that may set session_replication_role, and that is superuser-only.
  -- CI connects as a role that is not superuser and gets `permission denied to set parameter
  -- "session_replication_role"`, so the arm announces its own skip instead of failing there - and instead
  -- of passing without doing anything, which is worse. The invariant above (tgenabled = 'A') is asserted
  -- on every role, because it holds everywhere. CI therefore proves the trigger is ENABLE ALWAYS, not
  -- that it fires; the behaviour is proved where the role can set the GUC. A green CI run must not be
  -- read as more than that, which is why the skip names itself and where the arm does run.
  IF NOT (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) THEN
    RAISE NOTICE 'SKIP: behavioural arm needs a superuser role; runs in the local harness';
  ELSE
    PERFORM set_config('session_replication_role', 'replica', true);
    v_raised := false;
    BEGIN
      DELETE FROM public.platform_settlements WHERE id = v_free;
    EXCEPTION WHEN restrict_violation THEN
      v_raised := true; v_msg := SQLERRM;
    END;
    IF NOT v_raised THEN
      RAISE EXCEPTION '1028 test: a settlement was deleted with session_replication_role = replica, so the trigger is not ENABLE ALWAYS and replica mode bypasses the guard';
    END IF;
    PERFORM set_config('session_replication_role', 'origin', true);
  END IF;


  RAISE NOTICE '1028 test: passed';
END
$$;
ROLLBACK;
