-- Rollback for 1160: the wallet trigger's stock exemption goes back to the two
-- columns it named before, stock_quantity and updated_at.
--
-- A rollback pins the body the migration installs. The pin below is the 1160 body
-- (md5 c85715d5872f9043841e9da022f01ae3, length 2624) and the body it restores is
-- the 533 body (md5 fba2b692a6430f2681c3ff31c04a9c1b, length 2019), both computed
-- from the migration files' own text with the same extraction the 690/693/796
-- rollbacks use (bytes between AS $function$ and $function$;). A database holding a
-- different body refuses this rollback: the function was revised somewhere, and the
-- revision needs its own rollback.
--
-- The restore is dynamic on purpose. A CREATE OR REPLACE inside a DO block is where
-- the Management API splits a file; a statement built by EXECUTE is not in the file
-- text, so there is nothing for the splitter to find. The guard and the postcheck
-- stay DO blocks because neither contains DDL, and the whole file runs in one
-- transaction, so a guard that raises stops the restore from committing.
--
-- Restoring this body means a merchant whose wallet is locked cannot complete a sale
-- again, because the stock accountant writes is_available and withdrawn_at beside
-- the number. That is the pre-1160 state and it is what this file is for. It is also
-- why 1160 lands before the stock series' availability work rather than with it.
--
-- ACTION REQUIRED, per docs/migration-deployment.md: after this runs clean, the
-- operator removes the version row for 1160, or the environment still records it as
-- applied and the next deployment will not re-apply it.

-- One rollback at a time, on the object this file restores. Two overlapping runs
-- both pass the guard below before either commits; the first restores 533 and
-- commits, and the second then overwrites that with a replacement it prepared
-- before the guard was even satisfied - which, if a redeploy happened in between,
-- puts 533 back over a reinstalled 1160 and lets its cleanup delete the version row
-- the redeploy just wrote. The lock makes that ordering impossible rather than
-- unlikely. Namespaced by the migration number in the form the tree already uses
-- (version * 1000 + 1, as 442001 and 856001 do), and it is a transaction-scoped
-- lock, so it is released when this file's transaction ends.
SELECT pg_advisory_xact_lock(
  hashtextextended('rollback:1160_locked_wallet_can_still_sell', 1160001));

-- WHAT THIS GUARD CANNOT TELL YOU: it matches the installed body, so it identifies the
-- VERSION of the trigger, not which application of it this database is holding.
-- supabase_migrations.schema_migrations records version, name and statements, and every
-- application of 1160 writes the same row, so a database holding 1160 today cannot be
-- told apart from one holding it since a redeploy an hour ago. No column carries a
-- generation, and nothing else in the database does either: a reinstall restores every
-- object from the same files, so the whole schema is identical after it.
--
-- The race that follows, unobserved but real: rollback A completes and its version row is
-- removed, a deployment reinstalls 1160, and a rollback B queued from the older
-- deployment then passes this same guard and restores 533 over the newer application.
-- B cannot be refused by the database, because at that moment the body really is the 1160
-- body and the version row really is there.
--
-- The advisory lock above closes the concurrent half of this: two runs cannot overlap.
-- It does not close the queued half, and no file can, because a rollback cannot know
-- which deployment it was issued for. That fact lives in the operator's run record, so
-- the rule is: run a rollback against the deployment it was issued for, and if 1160 has
-- been reinstalled since that deployment, do not run the queued rollback at all.

-- Guard: the database must hold the 1160 body.
DO $guard$
DECLARE
  v_oid oid := to_regprocedure('public._trg_wallet_lock_merchant_write()');
  v_src text;
  c_1160_md5 constant text := 'c85715d5872f9043841e9da022f01ae3';
  c_1160_len constant integer := 2624;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1160 rollback: _trg_wallet_lock_merchant_write is absent; nothing to restore';
    RETURN;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_src) <> c_1160_md5 OR length(v_src) <> c_1160_len THEN
    RAISE EXCEPTION '1160 rollback: _trg_wallet_lock_merchant_write is md5 % / % characters, not the 1160 body (% / %) - it was revised somewhere, and that revision needs its own rollback',
      md5(v_src), length(v_src), c_1160_md5, c_1160_len;
  END IF;
END $guard$;

-- Restore: the wide exemption and the comment that argues for it both go.
DO $restore$
DECLARE
  v_oid oid := to_regprocedure('public._trg_wallet_lock_merchant_write()');
  v_def text;
  v_new text;
  v_wide text := $wide$  -- The columns the stock accountant owns. A products write that changes only
  -- these is a stock write, and a stock write has to pass even when the merchant's
  -- wallet is locked: a lock stops money moving, it does not stop the shop trading.
  -- The set belongs to products_stock_accounting(); a column it starts writing must
  -- be added here in the same change that introduces it, or a locked shop silently
  -- stops selling again.
  -- Stock-only product changes (POS sale, void, restock) always pass.
  IF TG_TABLE_NAME = 'products' AND TG_OP = 'UPDATE'
     AND (to_jsonb(NEW) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty'
          - 'is_available' - 'withdrawn_at')
         IS NOT DISTINCT FROM
         (to_jsonb(OLD) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty'
          - 'is_available' - 'withdrawn_at') THEN
    RETURN NEW;
  END IF;$wide$;
  v_narrow text := $narrow$  -- Stock-only product changes (POS sale, void, restock) always pass.
  IF TG_TABLE_NAME = 'products' AND TG_OP = 'UPDATE'
     AND (to_jsonb(NEW) - 'stock_quantity' - 'updated_at') IS NOT DISTINCT FROM (to_jsonb(OLD) - 'stock_quantity' - 'updated_at') THEN
    RETURN NEW;
  END IF;$narrow$;
BEGIN
  SELECT pg_get_functiondef(v_oid) INTO v_def;
  ASSERT position(v_wide IN v_def) > 0,
    '1160 rollback: the wide exemption was not found, so this file would have restored nothing';
  v_new := replace(v_def, v_wide, v_narrow);
  ASSERT v_new IS DISTINCT FROM v_def, '1160 rollback: the restore changed nothing';
  EXECUTE v_new;
END $restore$;

-- Postcheck: the body is the 533 body again, byte for byte.
DO $postcheck$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._trg_wallet_lock_merchant_write()');
  ASSERT md5(v_src) = 'fba2b692a6430f2681c3ff31c04a9c1b' AND length(v_src) = 2019,
    format('1160 rollback: the restored body is md5 %s / %s characters, not the 533 body fba2b692a6430f2681c3ff31c04a9c1b / 2019',
      md5(v_src), length(v_src));
  ASSERT position($p$- 'withdrawn_at')$p$ IN v_src) = 0,
    '1160 rollback: the restored body still names withdrawn_at';
END $postcheck$;
