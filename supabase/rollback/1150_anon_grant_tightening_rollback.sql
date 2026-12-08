-- 1150_anon_grant_tightening_rollback.sql
--
-- Restores the pre-1150 state, and only what 1150 recorded that it found.
--
-- WHAT THE FIRST VERSION OF THIS FILE GOT WRONG. It decided everything from one predicate:
-- whether anon currently holds SELECT on public.restaurant_settings. That is a proxy for
-- "which world is this database in", and a proxy can disagree with the record. Where it
-- disagreed in the permissive direction it re-created a public-true policy on
-- public.service_reviews - and 1150 drops that policy without revoking anon's SELECT on the
-- table, so the policy is the only thing denying the read. Recreating it turns a grant that
-- was already sitting there into a live public read of user_id and booking_id, the two
-- columns the replacement view exists to omit.
--
-- THE RULE. A rollback restores what the migration recorded it found, and only what the
-- migration removed. A row recorded 'policy_unchanged' or 'grant_unchanged' is context for a
-- reader, never something this file puts back: 1150 records the review table's public policy as
-- 'policy_unchanged' because it does not drop it (588 does, on its own gate), and restoring it
-- here would be this file performing a change the migration never made. 1150 writes that record
-- into supabase_migrations.object_snapshot before it changes anything, one row per object:
-- present or absent, and the definition it found. This file restores exactly the rows recorded
-- present and now absent, and it restores nothing else. A grant 1150 did not remove is not
-- this file's to put back either - something else may have removed it after 1150, and
-- restoring it would undo that instead.
--
-- WHY IT REFUSES RATHER THAN GUESSES. A rollback that cannot find its record must not guess,
-- because the guess is in the permissive direction: assuming present grants access that may
-- never have existed, and assuming absent leaves a tightening half-undone while reporting
-- success. Both are worse than stopping, and the person running this file is by definition
-- already having a bad night.
--
-- 588. If 588 is recorded in the registry, this file refuses. 588 removes the same objects on
-- purpose and its intent is that they stay removed, so restoring them here would undo a later
-- sweep rather than undo 1150. Where 588 ran before 1150, 1150's own snapshot already records
-- the objects as absent and this file would restore nothing anyway; the 588 check is for the
-- other order, where 588 landed on top of 1150.
--
-- The PostGIS relations are not restored here because 1150 does not change them: they are
-- owned by supabase_admin, the applier is postgres, and the revoke the migration used to
-- attempt was a silent no-op. Re-granting them would have this file perform a change the
-- migration never made. That residue is owed to a supabase_admin run (864) and is recorded,
-- not restored.
--
-- Re-runnable: the restore is create-if-absent and grant-if-absent, keyed on the same record.
--
-- The ledger is not this file's to touch. Whether a pending-only deployment would select 1150
-- again is decided by two things this file reads and does not change: whether the 1150 row is
-- there, and the registry high-water, because the applier refuses a version at or below it even
-- when the row is absent (tool/apply_migration.py, plan). The closing notice reports both
-- readings instead of asserting one. A rolled-back tightening comes back as a new migration
-- number, reviewed against the state it finds, not by re-selecting this file.

DO $rb1150$
DECLARE
  v_rows int;
  v_588  boolean;
  r      record;
  v_sr   text;
  v_oi   text;
  v_rs   text;
  v_sr_pol text;
  v_rs_pol text;
  v_ledger_state text;
  v_ledger text;
  v_high bigint;
  v_high_without_1150 bigint;
BEGIN
  -- The one rule, and it is the whole file: restore what the migration recorded it found.
  -- Never "assume absent", never "assume present" - refuse, and name the record that is missing.
  IF to_regclass('supabase_migrations.object_snapshot') IS NULL THEN
    RAISE EXCEPTION '1150 rollback: supabase_migrations.object_snapshot does not exist here, so there is no record of what 1150 found and nothing can be restored without guessing which direction to guess in. Nothing was changed.';
  END IF;

  SELECT count(*) INTO v_rows
    FROM supabase_migrations.object_snapshot WHERE version = '1150';

  IF v_rows = 0 THEN
    RAISE EXCEPTION '1150 rollback: no snapshot row for version 1150. 1150 records what it found before it changes anything and this file restores only that record. A missing record means either the migration did not run here or it ran from a version that wrote none, and in both cases the objects it would restore are unknown. Nothing was changed.';
  END IF;

  SELECT exists (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '588')
    INTO v_588;

  IF v_588 THEN
    RAISE EXCEPTION '1150 rollback: 588 is recorded on this database. 588 removes the same objects on purpose and its intent is that they stay removed, so restoring them here would undo that sweep rather than undo 1150. Nothing was changed.';
  END IF;

  FOR r IN
    SELECT * FROM supabase_migrations.object_snapshot
     WHERE version = '1150'
       AND present
       AND object_kind IN ('policy', 'grant')
     ORDER BY object_kind, relname, object_name
  LOOP
    IF r.object_kind = 'policy' THEN
      IF to_regclass(r.relname) IS NULL THEN
        RAISE NOTICE '1150 rollback: % no longer exists, so policy % cannot be restored and is left alone', r.relname, r.object_name;
      ELSIF EXISTS (SELECT 1 FROM pg_policy
                     WHERE polrelid = to_regclass(r.relname) AND polname = r.object_name) THEN
        RAISE NOTICE '1150 rollback: policy % on % is already present, left as it is', r.object_name, r.relname;
      ELSE
        EXECUTE format('CREATE POLICY %I ON %s %s',
                       r.object_name, r.relname,
                       coalesce(r.definition, 'FOR SELECT TO public USING (true)'));
        RAISE NOTICE '1150 rollback: recreated policy % on % as recorded at 1150: %',
          r.object_name, r.relname, coalesce(r.definition, '(no definition was recorded)');
      END IF;

    ELSIF r.object_kind = 'grant' AND r.object_name = 'anon_select' THEN
      IF to_regclass(r.relname) IS NULL THEN
        RAISE NOTICE '1150 rollback: % no longer exists, no grant restored', r.relname;
      ELSIF has_table_privilege('anon', r.relname, 'select') THEN
        RAISE NOTICE '1150 rollback: anon already holds SELECT on %, left as it is', r.relname;
      ELSE
        EXECUTE format('GRANT SELECT ON TABLE %s TO anon', r.relname);
        RAISE NOTICE '1150 rollback: granted anon SELECT on % as recorded at 1150', r.relname;
      END IF;
    END IF;
  END LOOP;

  -- Measured after the restore, not a claim about it: what this file did is the statements
  -- above, and what it left is these five values. Every value is read through the same
  -- to_regclass guard the restore loop uses, and that is not tidiness: the loop is written to
  -- tolerate a relation that is not there, so the block that reports on it must be too. Before
  -- this, the five reads below resolved their names directly, and on a database missing either
  -- review table the file did its restores and then died at this line with
  -- 'relation "public.service_reviews" does not exist' - the whole block aborts, so the restores
  -- above it never commit, and the operator sees a relation-not-found from the last line of a
  -- rollback whose loop had just done the work. Measured on a database with restaurant_settings
  -- absent: 42P01 at the RAISE. A relation that is not there now reads 'absent'.
  SELECT
    coalesce((SELECT has_table_privilege('anon', 'public.service_reviews', 'select')::text
                FROM pg_class WHERE oid = to_regclass('public.service_reviews')), 'absent'),
    coalesce((SELECT has_table_privilege('anon', 'public.order_items', 'select')::text
                FROM pg_class WHERE oid = to_regclass('public.order_items')), 'absent'),
    coalesce((SELECT has_table_privilege('anon', 'public.restaurant_settings', 'select')::text
                FROM pg_class WHERE oid = to_regclass('public.restaurant_settings')), 'absent'),
    coalesce((SELECT (SELECT count(*)::text FROM pg_policy p
                       WHERE p.polrelid = c.oid AND 0 = ANY (p.polroles)
                         AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') = 'true')
                FROM pg_class c WHERE c.oid = to_regclass('public.service_reviews')), 'absent'),
    coalesce((SELECT (SELECT count(*)::text FROM pg_policy p
                       WHERE p.polrelid = c.oid AND 0 = ANY (p.polroles)
                         AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') = 'true')
                FROM pg_class c WHERE c.oid = to_regclass('public.restaurant_settings')), 'absent')
    INTO v_sr, v_oi, v_rs, v_sr_pol, v_rs_pol;

  RAISE NOTICE '1150 rollback, measured after the statements above: anon SELECT on service_reviews = %, on order_items = %, on restaurant_settings = %; public-true policies on service_reviews = %, on restaurant_settings = %.',
    v_sr, v_oi, v_rs, v_sr_pol, v_rs_pol;

  -- The ledger is read here, never written, and the notices below report what the read returned
  -- rather than describing the row this file assumes is there. A read that fails is caught: an
  -- unreadable ledger must not abort a restore that has already happened, and it must not be
  -- reported as a row this file saw.
  BEGIN
    IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
      v_ledger_state := 'no_table';
      v_ledger := 'this database has no supabase_migrations.schema_migrations table, so this file did not check for a 1150 row';
    ELSE
      -- The high-water is what decides whether the row's presence matters to the next
      -- pending-only deployment, and the answer is not the obvious one: the applier refuses a
      -- version at or below it even when the row is absent, and rolling back never lowers it.
      SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
        INTO v_high
        FROM supabase_migrations.schema_migrations
       WHERE version ~ '^[0-9]';
      -- The same high-water with the 1150 row removed, because that is the state deleting the
      -- row would leave: the high-water is the highest recorded version, so when 1150 is that
      -- version its removal lowers it, and 1150 <= that value is the applier's own select
      -- condition. One comparison, used by both branches below.
      SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
        INTO v_high_without_1150
        FROM supabase_migrations.schema_migrations
       WHERE version ~ '^[0-9]'
         AND (regexp_match(version, '^([0-9]+)'))[1]::bigint <> 1150;
      IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1150') THEN
        v_ledger_state := 'recorded';
        v_ledger := format('the 1150 row is still in supabase_migrations.schema_migrations, and the registry high-water here is %s', v_high);
      ELSE
        v_ledger_state := 'absent';
        v_ledger := format('there is no 1150 row in supabase_migrations.schema_migrations, and the registry high-water here is %s', v_high);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_ledger_state := 'unknown';
    v_ledger := format('this file could not read supabase_migrations.schema_migrations (SQLSTATE %s: %s), so it does not know whether a 1150 row exists', SQLSTATE, SQLERRM);
  END;

  IF v_ledger_state = 'recorded' THEN
    RAISE NOTICE '1150 rollback did not touch supabase_migrations.schema_migrations, read after the statements above: %s. With that row present a pending-only deployment has nothing to select for 1150. Deleting the row leaves the high-water at %s, the highest version in the registry once the 1150 row is gone, and that is the number the applier''s own condition compares 1150 against: %s',
      v_ledger,
      v_high_without_1150,
      CASE WHEN 1150 <= v_high_without_1150
           THEN format('The high-water is %s, at or above 1150, so a pending-only deployment will not select 1150 even without its row: the applier refuses a version at or below the high-water. The tightening comes back only as a new migration number.', v_high_without_1150)
           ELSE format('The high-water is %s, below 1150, so a pending-only deployment will select 1150 again while its file is in the tree, and the tightening returns with it. That holds only while the high-water stays below 1150: a migration landing above it before that deployment makes the applier refuse 1150 instead.', v_high_without_1150)
      END;
  ELSIF v_ledger_state = 'absent' THEN
    RAISE NOTICE '1150 rollback did not touch supabase_migrations.schema_migrations, read after the statements above: %s. %s',
      v_ledger,
      CASE WHEN 1150 <= v_high
           THEN format('The high-water is %s, at or above 1150, so a pending-only deployment will not select 1150 even without its row: the applier refuses a version at or below the high-water. The tightening comes back only as a new migration number.', v_high)
           ELSE format('The high-water is %s, below 1150, so a pending-only deployment will select 1150 again while its file is in the tree, and the tightening returns with it. That holds only while the high-water stays below 1150: a migration landing above it before that deployment makes the applier refuse 1150 instead.', v_high)
      END;
  ELSE
    RAISE NOTICE '1150 rollback did not touch supabase_migrations.schema_migrations. On the ledger this file can only report what it saw, and %s. If a 1150 row is there, a pending-only deployment has nothing to select for 1150; if there is no row and the registry high-water is below 1150, it will select 1150 again while its file is in the tree. Confirm the row before acting: select version from supabase_migrations.schema_migrations where version = ''1150'';',
      v_ledger;
  END IF;
END
$rb1150$;
