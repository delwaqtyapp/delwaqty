-- Rollback for migration 892: the anon/authenticated REFERENCES and TRIGGER
-- grants on public.service_reviews_public.
--
-- The records are dropped only after the restore is proven complete, and the
-- migration ledger is left to the apply tool, which prints the step at the end.
--
-- Two halves, both exact. A missing record is a refusal, not an empty restore: a
-- rollback that commits having restored nothing cannot tell "there was nothing to
-- restore" from "I did not restore anything", and it reports the second as the
-- first.
--
-- The grants: 892 recorded the (grantee, privilege) pairs it actually removed in
-- public._892_revoked. This file grants those pairs and no others. Granting to
-- both roles regardless of which held the privilege would restore more than 892
-- removed, which is the same defect in the other direction.
--
-- The pin: 892 re-takes this view's pin when the database pins it, because a
-- revoke moves the hash. Restoring the grant moves the hash again, so a rollback
-- that only asserts "no pin moved" fails in exactly the state 892 supports. This
-- file dumps the pin table before it touches anything, restores the grant, then
-- puts back the pin rows that the restore moved - as the values they held before,
-- copied from the dump, not recomputed from the live state. A row that moved for
-- any other reason is refused rather than restored, and the before/after dump is
-- printed for both.
--
-- The guard: 892 creates public._892_replay_guard(), which refuses a replay while
-- its record tables exist. This file drops it in the same gated block that drops
-- those tables, so a refused restore keeps the guard and its records together.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── precheck: nothing had drifted before this rollback ───────────────────
DO $rb$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892 rollback: no pin table in this database, nothing to assert';
    RETURN;
  END IF;
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '892 rollback: a cashier policy pin had already drifted before this rollback ('
    || v_drift || '); restoring the grant here would hide that change';
END
$rb$;

-- ─── the before dump ─────────────────────────────────────────────────────
DROP TABLE IF EXISTS pg_temp._892_pin_before;
CREATE TABLE pg_temp._892_pin_before (table_name text, pin text, pinned_at timestamptz);

DO $rb$
DECLARE
  v_rows int;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RETURN;
  END IF;
  INSERT INTO pg_temp._892_pin_before (table_name, pin, pinned_at)
  SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RAISE NOTICE '892 rollback: dumped % pin rows before restoring anything', v_rows;
END
$rb$;

-- ─── the grants, exactly the recorded pairs ──────────────────────────────
DO $rb$
DECLARE
  r        record;
  v_pairs  int := 0;
  v_replaced text;
BEGIN
  -- A missing record is not "nothing to restore": it means this file cannot tell
  -- what 892 removed. Committing in that state would report success while leaving
  -- the privileges revoked, so it stops here and says which record is missing.
  IF to_regclass('public._892_revoked') IS NULL THEN
    RAISE EXCEPTION '892 rollback: public._892_revoked is missing, so the grants 892 removed are not '
      'recorded anywhere. Refusing to commit a rollback that would restore nothing.';
  END IF;
  -- A view that is gone with nothing recorded against it is a chain that stopped
  -- before 587: 892 revoked nothing, so there is nothing to put back. A view that is
  -- gone while grants are recorded against it is a restore that cannot happen.
  EXECUTE 'SELECT count(*) FROM public._892_revoked' INTO v_pairs;
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    IF v_pairs = 0 THEN
      RAISE NOTICE '892 rollback: service_reviews_public is absent and no grant was recorded against it, nothing to restore';
      RETURN;
    END IF;
    RAISE EXCEPTION '892 rollback: public.service_reviews_public is absent but % grant(s) are recorded as '
      'removed from it, so they cannot be restored. Refusing to commit a rollback that would restore nothing.', v_pairs;
  END IF;

  SELECT string_agg(DISTINCT x.schema_name || '.' || x.relname, ', ')
    INTO v_replaced
    FROM public._892_revoked x
   WHERE to_regclass(format('%I.%I', x.schema_name, x.relname)) IS DISTINCT FROM x.rel_oid;
  ASSERT v_replaced IS NULL,
    '892 rollback: these relations are no longer the ones 892 acted on, so they must not be given its '
    'grants: ' || coalesce(v_replaced, '');

  -- The relation check is in the SELECT, not only in the ASSERT above, so that a
  -- hand-run that carries on past that raise still cannot hand a replacement the
  -- grants recorded against the original.
  v_pairs := 0;
  -- WITH GRANT OPTION comes back too: it is part of the grant 892 removed, and
  -- neither has_table_privilege nor the 471 hash would notice it missing.
  FOR r IN SELECT grantee, privilege, column_name, is_grantable FROM public._892_revoked x
            WHERE to_regclass(format('%I.%I', x.schema_name, x.relname)) = x.rel_oid
            ORDER BY grantee, privilege, column_name LOOP
    IF r.column_name = '' THEN
      EXECUTE format('GRANT %s ON TABLE public.service_reviews_public TO %I%s',
                     r.privilege, r.grantee,
                     CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    ELSE
      -- a column-level grant the table-level revoke took with it
      EXECUTE format('GRANT %s (%I) ON TABLE public.service_reviews_public TO %I%s',
                     r.privilege, r.column_name, r.grantee,
                     CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    END IF;
    v_pairs := v_pairs + 1;
  END LOOP;
  RAISE NOTICE '892 rollback: re-granted % recorded grant(s) on public.service_reviews_public', v_pairs;
END
$rb$;

-- ─── the pins the restore moved, put back from the record ────────────────
-- The dump above is the before picture, printed and compared. The value that is
-- written back is the one 892 recorded before it moved the pin, because that is
-- the value that matches the surface this rollback just restored; recomputing it
-- from the live state would be a re-pin wearing a rollback's clothes.
DO $rb$
DECLARE
  v_other  text;
  v_unheld text;
  v_moved  int := 0;
  r        record;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RETURN;
  END IF;

  -- Only the view this rollback re-granted on may have moved. Anything else is
  -- somebody else's change and is not this file's to absorb.
  SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_other
    FROM public.cashier_policy_pins p
    JOIN pg_temp._892_pin_before b USING (table_name)
   WHERE p.pin IS DISTINCT FROM b.pin
     AND p.table_name <> 'service_reviews_public';
  ASSERT v_other IS NULL,
    '892 rollback: these pins moved while restoring the grant, and this rollback did not cause it: '
    || coalesce(v_other, '');

  -- The pins describe the surface. Restoring them while any recorded grant is
  -- still missing would make the pin say "restored" about a surface that was not
  -- restored, so this half checks its own precondition before it writes anything.
  SELECT string_agg(x.schema_name || '.' || x.relname || ':'
                    || CASE WHEN x.column_name = '' THEN '' ELSE x.column_name || ':' END
                    || x.grantee || ':' || x.privilege, ', ' ORDER BY 1)
    INTO v_unheld
    FROM public._892_revoked x
   WHERE NOT (CASE WHEN x.column_name = ''
                   THEN has_table_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname), x.privilege)
                   ELSE has_column_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname),
                                             x.column_name, x.privilege)
              END);
  IF v_unheld IS NOT NULL THEN
    RAISE EXCEPTION '892 rollback: these recorded grants are still not held (%), so the pins are not '
      'restored: they would then describe a surface this rollback did not restore.', v_unheld;
  END IF;

  -- A recorded pin row that no longer exists in cashier_policy_pins would make the
  -- UPDATE below match nothing, the comparison see nothing, and the rollback report
  -- success while the view is no longer monitored at all. That is not a restore, so
  -- it stops here.
  SELECT string_agg(b.table_name, ', ' ORDER BY b.table_name) INTO v_other
    FROM public._892_pin_before b
   WHERE NOT EXISTS (SELECT 1 FROM public.cashier_policy_pins p WHERE p.table_name = b.table_name);
  IF v_other IS NOT NULL THEN
    RAISE EXCEPTION '892 rollback: these pins were recorded before 892 and are no longer in '
      'cashier_policy_pins (%), so the recorded value cannot be put back. Re-add the pin row '
      'deliberately, or restore it by hand, then run this rollback again.', v_other;
  END IF;

  IF to_regclass('public._892_pin_before') IS NULL THEN
    RAISE EXCEPTION '892 rollback: public._892_pin_before is missing, so the pin 892 re-took is not '
      'recorded. Refusing to commit a rollback that would leave the pin describing the revoked surface.';
  ELSE
    FOR r IN SELECT p.table_name, p.pin AS pin_after, b.pin AS pin_recorded
               FROM public.cashier_policy_pins p
               JOIN public._892_pin_before b USING (table_name) LOOP
      RAISE NOTICE '892 rollback: pin for % reads % and was % before 892; restoring the recorded value',
        r.table_name, r.pin_after, r.pin_recorded;
    END LOOP;

    UPDATE public.cashier_policy_pins p
       SET pin = b.pin, pinned_at = b.pinned_at
      FROM public._892_pin_before b
     WHERE p.table_name = b.table_name
       AND (p.pin IS DISTINCT FROM b.pin OR p.pinned_at IS DISTINCT FROM b.pinned_at);
    GET DIAGNOSTICS v_moved = ROW_COUNT;
    RAISE NOTICE '892 rollback: restored % pin row(s) from the record', v_moved;

    SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_other
      FROM public.cashier_policy_pins p
      JOIN public._892_pin_before b USING (table_name)
     WHERE p.pin IS DISTINCT FROM b.pin;
    ASSERT v_other IS NULL,
      '892 rollback: these pins do not match the recorded value: ' || coalesce(v_other, '');
  END IF;

  SELECT string_agg(d, ', ' ORDER BY d) INTO v_other
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_other IS NULL,
    '892 rollback: a pin drifts after the restore: ' || coalesce(v_other, '');
END
$rb$;

-- ─── the records go only after the restore is complete ───────────────────
-- These drops used to be plain statements at the end of the file. Applied by hand
-- without a transaction, a raise in either block above would print and the drops
-- would still run, leaving the grants unrestored and the records that a second
-- attempt needs gone. So the drops are gated on the postconditions themselves, in
-- one block with them: if any check fails, both tables stay.
DO $drop$
DECLARE
  v_unheld       text;
  v_pinbad       text;
  v_replaced     text;
  v_ledger_state text;
  v_ledger       text;
  v_high         int;
BEGIN
  IF to_regclass('public._892_revoked') IS NULL AND to_regclass('public._892_pin_before') IS NULL THEN
    RAISE NOTICE '892 rollback: no recovery records to drop';
    RETURN;
  END IF;

  -- A relation that is no longer the one 892 acted on means the restore above refused.
  -- A hand-run that carried on past that raise would find the replacement holding the
  -- recorded privileges by name, pass the check below, and drop the only record of
  -- what was removed. The record is kept unless every name still resolves to its oid.
  SELECT string_agg(DISTINCT x.schema_name || '.' || x.relname, ', ' ORDER BY x.schema_name || '.' || x.relname)
    INTO v_replaced
    FROM public._892_revoked x
   WHERE to_regclass(format('%I.%I', x.schema_name, x.relname)) IS DISTINCT FROM x.rel_oid;
  IF v_replaced IS NOT NULL THEN
    RAISE EXCEPTION '892 rollback: a recorded relation is no longer the one 892 acted on (%), so the '
      'recovery records are kept and this rollback has not completed.', v_replaced;
  END IF;

  SELECT string_agg(x.schema_name || '.' || x.relname || ':'
                    || CASE WHEN x.column_name = '' THEN '' ELSE x.column_name || ':' END
                    || x.grantee || ':' || x.privilege, ', ' ORDER BY 1)
    INTO v_unheld
    FROM public._892_revoked x
   WHERE NOT (CASE WHEN x.column_name = ''
                   THEN has_table_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname), x.privilege)
                   ELSE has_column_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname),
                                             x.column_name, x.privilege)
              END);
  IF v_unheld IS NOT NULL THEN
    RAISE EXCEPTION '892 rollback: these recorded grants are still not held (%), so the recovery records '
      'are kept and this rollback has not completed.', v_unheld;
  END IF;

  -- Both tables, because either can be absent on its own: 892 creates
  -- _892_pin_before even when the database has no pin table, and the pin check below
  -- would then fail with a missing-relation error instead of finishing the rollback.
  IF to_regclass('public._892_pin_before') IS NOT NULL
     AND to_regclass('public.cashier_policy_pins') IS NOT NULL THEN
    SELECT string_agg(b.table_name, ', ' ORDER BY b.table_name) INTO v_pinbad
      FROM public._892_pin_before b
     WHERE NOT EXISTS (SELECT 1 FROM public.cashier_policy_pins p
                        WHERE p.table_name = b.table_name AND p.pin = b.pin);
    IF v_pinbad IS NOT NULL THEN
      RAISE EXCEPTION '892 rollback: these pins do not match the recorded value (%), so the recovery '
        'records are kept and this rollback has not completed.', v_pinbad;
    END IF;
  END IF;

  DROP TABLE public._892_revoked;
  DROP TABLE public._892_pin_before;
  DROP TABLE IF EXISTS public._892_baseline;
  -- The guard goes with the records it reads: with both tables absent it returns
  -- immediately, so leaving it behind would be a function nothing can reach and
  -- nothing removes. It stays whenever the restore above refused, because then the
  -- records stay and the guard is what refuses a replay against them.
  DROP FUNCTION IF EXISTS public._892_replay_guard();
  RAISE NOTICE '892 rollback: restore complete, recovery records and the replay guard dropped';

  -- The migration ledger is the apply tool's, not this file's: no rollback in this
  -- repo writes schema_migrations (179 of them, checked), and
  -- docs/migration-deployment.md, "Rolling back a migration", says why. But the next
  -- pending-only deployment will not re-apply 892 while its row is there, so the
  -- revocation would never come back. That step is the operator's, and it is printed
  -- loudly rather than taken.
  -- Conditional on the commit on purpose. This notice is printed inside the rollback's
  -- own transaction, and a connection lost at COMMIT leaves the operator holding both
  -- this instruction and an unknown-outcome warning. Removing the 892 row when the
  -- rollback did not commit leaves the baseline in place, and a pending-only deployment
  -- then selects 892 and its replay guard refuses.
  --
  -- The ledger is read here, never written, and the notice below reports what the read
  -- returned rather than describing the row this file assumes is there. A read that fails is
  -- caught: an unreadable ledger must not abort a restore that has already happened, and it
  -- must not be reported as a row this file saw.
  BEGIN
    IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
      v_ledger_state := 'no_table';
      v_ledger := 'this database has no supabase_migrations.schema_migrations table, so this file did not check for an 892 row';
    ELSE
      -- The high-water is what decides whether a missing row makes 892 applicable again, and
      -- the answer is not the obvious one: the applier refuses a version at or below it even
      -- when the row is absent (tool/apply_migration.py, plan), and rolling back never lowers
      -- it. It is read here so the notice reports it instead of promising a reapplication the
      -- tool would refuse.
      SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
        INTO v_high
        FROM supabase_migrations.schema_migrations
       WHERE version ~ '^[0-9]';
      IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '892') THEN
        v_ledger_state := 'recorded';
        v_ledger := 'the 892 row is still in supabase_migrations.schema_migrations';
      ELSE
        v_ledger_state := 'absent';
        v_ledger := format('there is no 892 row in supabase_migrations.schema_migrations, and the registry high-water here is %s', v_high);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_ledger_state := 'unknown';
    v_ledger := format('this file could not read supabase_migrations.schema_migrations (SQLSTATE %s: %s), so it does not know whether an 892 row exists', SQLSTATE, SQLERRM);
  END;

  IF v_ledger_state = 'recorded' THEN
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the grants and did NOT '
      'touch supabase_migrations.schema_migrations. The 892 row is still there, read after the restore, '
      'so the next pending-only deployment WILL NOT re-apply 892 and these grants will stay restored. '
      'Remove the 892 row before the next deployment if you want the revocation back - but confirm this '
      'rollback committed first: if the connection died at COMMIT, removing the row now leaves the 892 '
      'baseline behind and the next deployment will select 892 and refuse to replay it.';
  ELSIF v_ledger_state = 'absent' THEN
    RAISE NOTICE '892 rollback: the grants are restored, and there is no 892 row in '
      'supabase_migrations.schema_migrations, so there is nothing in the ledger to keep or delete. If you '
      'expected an 892 row here, find out why it is gone before doing anything else: a row deleted by hand '
      'looks exactly like this. %s',
      CASE WHEN 892 <= v_high
           THEN format('This registry''s high-water is %s, at or above 892, so a pending-only deployment will not select 892 even though its row is missing: the applier refuses a version at or below the high-water, and rolling back never lowers it. Nothing this rollback does lowers the high-water - it restores grants - so that reading stands unless a migration above 892 lands first. The revocation therefore has to come back as a new migration number, reviewed with its own pre-image guard, and until it does these grants stay restored.', v_high)
           ELSE format('This registry''s high-water is %s, below 892, so as things stand a pending-only deployment will select 892 again if its file is still in the tree, and the revocation comes back with it; nothing in the ledger has to change for that to happen. That holds only while the high-water stays below 892: it was read at this moment, and a migration that lands above it before that deployment makes the applier refuse 892 instead. If that is not what you want, the alternative is a new migration number, reviewed with its own pre-image guard.', v_high)
      END;
  ELSE
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the grants and did NOT '
      'touch supabase_migrations.schema_migrations. On the ledger this file can only report what it saw, '
      'and %. If an 892 row is there, the next pending-only deployment WILL NOT re-apply 892 and these '
      'grants will stay restored, so remove it before the next deployment if you want the revocation back '
      '- after confirming this rollback committed, because removing the row now leaves the 892 baseline '
      'behind and the next deployment will select 892 and refuse to replay it. Confirm the row first: '
      'select version from supabase_migrations.schema_migrations where version = ''892'';', v_ledger;
  END IF;
END
$drop$;

-- THE RECORD. 1038's table is the only place that can say this fix is gone: the
-- registry row stays on purpose, so it cannot. Guarded by to_regclass() because a
-- database that predates 1038 has no table and this rollback must still run there,
-- and an upsert because this file is written to survive a second run - a bare
-- INSERT would be the one statement in it that cannot.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('892', 'rolled back 892: the anon and authenticated grants 892 removed are restored on public.service_reviews_public')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
