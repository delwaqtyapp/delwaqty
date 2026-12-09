-- Rollback for 1161: removals go back to the non-strict comparison.
--
-- A rollback pins the body the migration installs. The pin below is the 1161 body
-- (md5 b995e2c3405a48809e856e16f7d40b94, length 9754) and the body it restores is
-- the 929 body (md5 f83cc95c1b94c79a33b53d52f36348d3, length 8907), both computed
-- from the migration files' own text with the same extraction the 690/693/796
-- rollbacks use (bytes between AS $function$ and $function$;). A database holding
-- a different body refuses this rollback: the function was revised somewhere, and
-- the revision needs its own rollback.
--
-- The restore is dynamic on purpose. An earlier rollback had its CREATE OR REPLACE
-- inside a DO block and the Management API split the file at it; a statement built
-- by EXECUTE is not in the file text, so there is nothing for the splitter to find.
-- The guard and the postcheck stay DO blocks because neither contains DDL, and the
-- whole file runs in one transaction, so a guard that raises stops the restore from
-- committing.
--
-- Restoring this body means a removal at exactly the cursor boundary is re-sent on
-- every pull again, and a re-sent removal deletes an id on the till with no history
-- to judge it against. That is the pre-1161 state and it is what this file is for.
--
-- ACTION REQUIRED, per docs/migration-deployment.md: after this runs clean, the
-- operator removes the version row for 1161, or the environment still records it as
-- applied and the next deployment will not re-apply it.

-- One rollback at a time, on the object this file restores, for the same reason
-- the 1160 rollback takes one: two overlapping runs both pass the guard before
-- either commits, and the second then overwrites the first's restore with a
-- replacement prepared before the guard was satisfied. Transaction-scoped, so it
-- ends with this file's transaction. Namespaced by the migration number in the
-- form the tree already uses (version * 1000 + 1).
SELECT pg_advisory_xact_lock(
  hashtextextended('rollback:1161_pull_tombstone_strictly_after_cursor', 1161001));

-- WHAT THIS GUARD CANNOT TELL YOU: it matches the installed body, so it identifies the
-- VERSION of cashier_sync_pull, not which application of it this database is holding.
-- supabase_migrations.schema_migrations records version, name and statements, and every
-- application of 1161 writes the same row, so a database holding 1161 today cannot be
-- told apart from one holding it since a redeploy an hour ago. No column carries a
-- generation, and nothing else in the database does either: a reinstall restores every
-- object from the same files, so the whole schema is identical after it.
--
-- The race that follows, unobserved but real: rollback A completes and its version row is
-- removed, a deployment reinstalls 1161, and a rollback B queued from the older
-- deployment then passes this same guard and restores 929 over the newer application.
-- B cannot be refused by the database, because at that moment the body really is the 1161
-- body and the version row really is there.
--
-- The advisory lock above closes the concurrent half of this: two runs cannot overlap.
-- It does not close the queued half, and no file can, because a rollback cannot know
-- which deployment it was issued for. That fact lives in the operator's run record, so
-- the rule is: run a rollback against the deployment it was issued for, and if 1161 has
-- been reinstalled since that deployment, do not run the queued rollback at all.
--
-- The same finding as 1160's rollback in #1308, and the two are meant to be read together:
-- one guard documented and its twin silent would read as though the twin had nothing to
-- say.

-- Guard: the database must hold the 1161 body.
DO $guard$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  v_src text;
  c_1161_md5 constant text := 'b995e2c3405a48809e856e16f7d40b94';
  c_1161_len constant integer := 9754;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1161 rollback: cashier_sync_pull is absent; nothing to restore';
    RETURN;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_src) <> c_1161_md5 OR length(v_src) <> c_1161_len THEN
    RAISE EXCEPTION '1161 rollback: cashier_sync_pull is md5 % / % characters, not the 1161 body (% / %) - it was revised somewhere, and that revision needs its own rollback',
      md5(v_src), length(v_src), c_1161_md5, c_1161_len;
  END IF;
END $guard$;

-- Restore: the strict comparison and the comment that argues for it both go.
DO $restore$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  v_def text;
  v_new text;
  v_old text := $wide$       -- Removals take a strict comparison; products keep the non-strict one below.
       -- The two are different guarantees, not an inconsistency:
       --   * a tombstone at exactly the boundary was already delivered by the pull
       --     that set the cursor there, from the same single snapshot, so excluding
       --     it cannot skip a removal. Including it re-delivers the same tombstone
       --     on every pull for as long as nothing newer moves the cursor, and the
       --     till applies a removal by deleting the id with no history to judge it
       --     against, so a product the shop has since re-created disappears again.
       --   * a product at exactly the boundary must still come back, because a row
       --     written at the same instant as the cursor is a change the till has not
       --     seen yet.
       AND (v_boundary IS NULL OR t.deleted_at > v_boundary)$wide$;
  v_restored text := $narrow$       AND (v_boundary IS NULL OR t.deleted_at >= v_boundary)$narrow$;
BEGIN
  SELECT pg_get_functiondef(v_oid) INTO v_def;
  ASSERT position(v_old IN v_def) > 0,
    '1161 rollback: the strict removal comparison was not found, so this file would have restored nothing';
  v_new := replace(v_def, v_old, v_restored);
  ASSERT v_new IS DISTINCT FROM v_def, '1161 rollback: the restore changed nothing';
  EXECUTE v_new;
END $restore$;

-- Postcheck: the body is the 929 body again, byte for byte.
DO $postcheck$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  ASSERT md5(v_src) = 'f83cc95c1b94c79a33b53d52f36348d3' AND length(v_src) = 8907,
    format('1161 rollback: the restored body is md5 %s / %s characters, not the 929 body f83cc95c1b94c79a33b53d52f36348d3 / 8907',
      md5(v_src), length(v_src));
  ASSERT position($p$t.deleted_at >= v_boundary$p$ IN v_src) > 0,
    '1161 rollback: the restored body does not carry the non-strict removal comparison';
  ASSERT position($p$t.deleted_at > v_boundary$p$ IN v_src) = 0,
    '1161 rollback: the restored body still carries the strict removal comparison';
END $postcheck$;
