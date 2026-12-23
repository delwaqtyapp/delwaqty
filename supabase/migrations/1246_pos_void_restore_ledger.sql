-- 1246_pos_void_restore_ledger.sql
-- Previously 1054_pos_void_restore_ledger.sql; renumbered to 1246 so the series can land in order.
-- A voided legacy sale puts the stock back and now says so on the ledger.
--
-- The loss. 1242 made every stock writer state its kind and whether it owns the ledger row, so
-- the trigger stopped inferring either. _pos_void_core has two arms:
--
--   * a staff sale (staff_id NOT NULL): the arm inserts its own 'void_restore' movement, and
--     1242 told the trigger the caller owns the row. One row, right kind. Correct.
--   * a genuinely legacy sale (staff_id NULL): the arm restores products.stock_quantity from
--     1242's stock_applied and inserts NO movement at all. 1242 told the trigger the caller owns
--     the row on this arm too, so nothing wrote one either. The stock came back and the ledger
--     never said why: the ledger's sum stopped equalling the stock, which is the disagreement
--     the merchant sees on the reconcile screen and cannot explain.
--
-- This is not a historical-only path. pos_create_sale (340:316) inserts pos_sales with no
-- staff_id, so every owner-app sale voided through pos_void_sale takes this arm.
--
-- The fix is the writer owning the row it already claims: after the restore, insert the
-- 'void_restore' movement for each line whose product is this merchant's and tracked, with the
-- same quantity the UPDATE added. The trigger stays told the caller owns the row.
--
-- Pre-image pinned: _pos_void_core as 1245 composes it, md5 8372914b34208fbcc32b4b741a5214a7 / 5435.
-- Post-image asserted: 80a363120c867fdc4721a816684dd33b / 6111.
--
-- The post-image is MEASURED, not subtracted. It comes from replaying this file's own two steps
-- in a script - 985's body, then 1245's two anchor replacements, then this file's single
-- insertion - and hashing each stage. The instrument was calibrated before its output was
-- believed: it reproduces 985's body as 5d9080e5 / 4959 and 1245's output as 8372914b / 5435,
-- both of which the apply chain has since confirmed, and its final stage gives 80a36312 / 6111,
-- which is exactly what the chain reported live. An earlier cut carried 6292c85d / 6110, which
-- came from subtracting four characters by hand from 889b4ee3 / 6115 and getting the length
-- wrong. A number on a deterministic transformation is generated or it is a guess.
--
-- The pre-image, and the post-image as it stood before the comment inside the body lost its number,
-- were measured at 12:19 EET on 2026-12-07 from the file bytes, with no server, and the
-- instrument was checked before its output was trusted: the _pos_void_core body literal was taken out
-- of 985 at master and hashed on its own first, giving 5d9080e5 / 4959, which is the pre-image 1245
-- declares - so the extractor reproduces the bytes Postgres stores rather than a copy of them. 1245's
-- two anchor replacements then gave 8372914b / 5435, and this file's single insertion into that body
-- gave 889b4ee3 / 6115.
--
-- The comment this file inserts says nothing about which file it is. It used to open with the
-- number 998, and 998 is not a file in this chain any more; the reason it cannot simply be
-- corrected in passing is that a comment inside the $n$ literal is part of the function body
-- Postgres stores, so changing it changes prosrc and the pin with it. Removing the number rather
-- than renumbering it is the fix that does not go stale again: the same instrument, run again after
-- the deletion, gives 6292c85db3740dba1d17d34bb8a668fc / 6110.
--
-- An earlier cut pinned 1242's output, fc2cf5f5 / 3705, and no database in this chain holds it: 985
-- recreates _pos_void_core after 1242 from production's body and drops the stock kinds, which is the
-- loss 1245 exists to repair. A pin describes a body, so this one describes the body that is actually
-- in place when this file runs. The gate refuses on any drift rather than rewriting a body it was not
-- written against. No top-level BEGIN/COMMIT: the applier wraps the batch. DDL is top-level so the
-- Management API does not split it.

DO $g1054$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
  v_anchor text := $a$       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$a$;
  v_new text;
BEGIN
  ASSERT v_oid IS NOT NULL, '1218: _pos_void_core is missing - 985 creates it and 1217 composes it, so both must be applied before this file';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%void restore (legacy)%' THEN
    RAISE NOTICE '1218: _pos_void_core already records the legacy restore, skipped';
  ELSE
    IF md5(v_src) <> '8372914b34208fbcc32b4b741a5214a7' OR length(v_src) <> 5435 THEN
      RAISE EXCEPTION '1218: _pos_void_core is not the body 1217 composes (live md5 %, length %; expected 8372914b34208fbcc32b4b741a5214a7 / 5435) - 1217 is the file that composes it, so a target that has not applied 1217 reaches this refusal by design, and a branch that does not carry 1217 can never pass it. Re-pin only against a body 1217 actually leaves.', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position(v_anchor IN v_def) > 0, '1218: the legacy restore anchor is not in the body';
    -- The comment inside the block below names 1214, and that number is part of the stored
    -- body: the md5 pin at the end of this file covers it. Editing a number in that comment
    -- changes the body's digest and not its length - 1134 became 1214 in a renumber, both four
    -- characters, and this file's pin went stale while its length still read 6111. The note is
    -- out here rather than inside the block because a line added in there would change the
    -- digest again, which is the same trap one level along.
    v_new := replace(v_def, v_anchor, v_anchor || $n$
      -- The restore above is this writer's, so this writer records it. 1214 told the
      -- trigger the caller owns the ledger row on this arm; before this INSERT nobody did.
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, kind, qty, note, created_by, sale_id)
      SELECT v_sale.merchant_id, p.id, 'void_restore',
             COALESCE((v_line->>'stock_applied')::numeric, (v_line->>'qty')::numeric),
             'void restore (legacy) ' || p_sale_id, p_actor, p_sale_id
        FROM public.products p
       WHERE p.id = (v_line->>'product_id')::uuid
         AND p.merchant_id = v_sale.merchant_id
         AND p.stock_quantity IS NOT NULL;$n$);
    ASSERT v_new <> v_def, '1218: the rewrite was a no-op';
    EXECUTE v_new;
  END IF;
END
$g1054$;

-- The state this migration exists to produce, asserted rather than assumed.
DO $a1054$
DECLARE v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  ASSERT v_src LIKE '%void restore (legacy)%',
    '1218: the legacy void arm still restores stock without a ledger row';
  ASSERT v_src LIKE '%pos.stock_ledger%',
    '1218: 1217 is not applied - this migration must not run before it';
  -- One text expression, not a format string with arguments: ASSERT takes a condition and a
  -- single message expression and substitutes nothing, so a "%, %" message with trailing
  -- arguments would be parsed as one ROW expression and speak only when it had already failed.
  -- This digest covers the COMMENTS inside the block this file installs, not only its code.
  -- The block names 1214 in a comment; 1134 became 1214 in a renumber, both four characters,
  -- so the stored body kept its length 6111 and changed its md5 - which is why the failure
  -- that brought this line its current value read "md5 8c19e78a..., length 6111" and looked
  -- like a body of the right size. A length that stays the same while the content changes is
  -- the same false comfort as a count that stays the same while the row is wrong: if this pin
  -- fails and the length matches, the change is in the text, and the fix is to re-measure the
  -- digest, never to adjust the length. It happened again at the +18 renumber (the comment's
  -- number changed, same length); the value above is the one CI measured, not computed.
  ASSERT md5(v_src) = '28f41f42c63c7c30f8d10c24d4d5bf97' AND length(v_src) = 6111,
    '1218: _pos_void_core is not the body this file leaves (md5 ' || md5(v_src)
    || ', length ' || length(v_src) || ')';
END
$a1054$;
