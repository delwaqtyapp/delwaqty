-- A removal is delivered once. The pull was delivering the newest one forever.
--
-- cashier_sync_pull selects removals with "deleted_at >= v_boundary" and then sets
-- the returned cursor to GREATEST(products_max, gone_max, boundary). Those two
-- lines contradict each other: the cursor is advanced to the tombstone's own
-- timestamp, and the filter then re-delivers every tombstone whose timestamp
-- equals the cursor. A removal is therefore re-sent on every pull until some
-- newer product write moves the cursor past it.
--
-- On the till that is not noise. PullApplier applies a removal with cache.Delete
-- and keeps no history to judge it against; its only guard is that a live row
-- wins when the same id is in the same response's product list. A removal older
-- than the cursor, for a product that was deleted and then re-created and has not
-- changed since, is not in that list - so every pull deletes a product the shop
-- still sells, and nothing puts it back until that product changes again.
--
-- The fix is one character and it is not a guess: removals take ">", products
-- keep ">=". A tombstone at exactly the boundary was already delivered by the
-- pull that set the cursor there, from the same single snapshot, so strict ">"
-- cannot skip one. A product at exactly the boundary must still come back,
-- because a row written at the same instant as the cursor is a change the till
-- has not seen. Two comparisons for two different guarantees, and the comment in
-- the body says which guarantee each one serves so the next reader does not
-- "fix" the inconsistency.
--
-- Whole-body re-emission of a landed function: pre-image pin for entitlement,
-- postcheck for what is installed.
DO $pull_tombstone$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  v_src text;
  v_def text;
  v_new text;
  v_old text := $anchor$       AND (v_boundary IS NULL OR t.deleted_at >= v_boundary)$anchor$;
  v_new_removal text := $wide$       -- Removals take a strict comparison; products keep the non-strict one below.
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
BEGIN
  IF NOT (v_oid IS NOT NULL) THEN
    RAISE EXCEPTION 'pull tombstone: cashier_sync_pull(uuid,timestamptz,timestamptz,bigint) is missing - the fourth parameter is the ledger cursor and it is a bigint';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  -- Skip only when the live body IS this migration's body, for the same reason the
  -- wallet exemption does: a body that merely mentions the strict comparison is not
  -- this body, and skipping it would leave the postcondition unrun.
  IF md5(v_src) = 'b995e2c3405a48809e856e16f7d40b94' AND length(v_src) = 9754 THEN
    RAISE NOTICE 'pull tombstone: the installed body is already this migration''s body (md5 %, % characters), skipped',
      md5(v_src), length(v_src);
  ELSIF position($p$t.deleted_at > v_boundary$p$ IN v_src) > 0 THEN
    RAISE EXCEPTION 'pull tombstone: the live body compares removals strictly but is not the body this migration installs (live md5 %, length %; expected md5 b995e2c3405a48809e856e16f7d40b94, length 9754) - the pull was changed by something else, and that change needs its own migration',
      md5(v_src), length(v_src);
  ELSE
    -- Entitlement: replace exactly the body that is there.
    IF md5(v_src) <> 'f83cc95c1b94c79a33b53d52f36348d3' OR length(v_src) <> 8907 THEN
      RAISE EXCEPTION 'pull tombstone: cashier_sync_pull is not the 929 body (live md5 %, length %) - re-pin before rewriting',
        md5(v_src), length(v_src);
    END IF;

    v_def := pg_get_functiondef(v_oid);
    IF NOT (position(v_old IN v_def) > 0) THEN
      RAISE EXCEPTION 'pull tombstone: the removal boundary anchor was not found, so this patch would have matched nothing';
    END IF;
    v_new := replace(v_def, v_old, v_new_removal);
    IF NOT (v_new IS DISTINCT FROM v_def) THEN
      RAISE EXCEPTION 'pull tombstone: the rewrite changed nothing';
    END IF;
    EXECUTE v_new;

    SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
    IF NOT (position($p$t.deleted_at > v_boundary$p$ IN v_src) > 0) THEN
      RAISE EXCEPTION 'pull tombstone: the installed body still re-delivers a removal at the boundary';
    END IF;
    IF NOT (position($p$t.deleted_at >= v_boundary$p$ IN v_src) = 0) THEN
      RAISE EXCEPTION 'pull tombstone: the installed body still carries the non-strict removal comparison';
    END IF;
    IF NOT (position($p$p.updated_at >= v_boundary$p$ IN v_src) > 0) THEN
      RAISE EXCEPTION 'pull tombstone: the product comparison is no longer non-strict, so a row written at the cursor can be skipped';
    END IF;
    -- The exact body, not a fragment count: this is what the rollback pins too.
    IF NOT (md5(v_src) = 'b995e2c3405a48809e856e16f7d40b94' AND length(v_src) = 9754) THEN
      RAISE EXCEPTION '%', format('pull tombstone: the installed body is md5 %s / %s characters, expected b995e2c3405a48809e856e16f7d40b94 / 9754',
        md5(v_src), length(v_src));
    END IF;
  END IF;
END
$pull_tombstone$;
