-- 987_pos_void_restore_ledger.sql
-- A voided legacy sale puts the stock back and now says so on the ledger.
--
-- The loss. 983 made every stock writer state its kind and whether it owns the ledger row, so
-- the trigger stopped inferring either. _pos_void_core has two arms:
--
--   * a staff sale (staff_id NOT NULL): the arm inserts its own 'void_restore' movement, and
--     983 told the trigger the caller owns the row. One row, right kind. Correct.
--   * a genuinely legacy sale (staff_id NULL): the arm restores products.stock_quantity from
--     983's stock_applied and inserts NO movement at all. 983 told the trigger the caller owns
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
-- Pre-image pinned: _pos_void_core as 983 leaves it, md5 fc2cf5f5f9a5ab3de1e9e3da5c9d3d32 / 3705. There is no database in the
-- environment this migration was written in, so the pin was derived by applying 983's own two
-- replace anchors to the 442 body and hashing the result; the gate refuses on any drift rather
-- than rewriting a body it was not written against. No top-level BEGIN/COMMIT: the applier
-- wraps the batch. DDL is top-level so the Management API does not split it.

DO $g987$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
  v_anchor text := $a$       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$a$;
  v_new text;
BEGIN
  ASSERT v_oid IS NOT NULL, '987: _pos_void_core is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%void restore (legacy)%' THEN
    RAISE NOTICE '987: _pos_void_core already records the legacy restore, skipped';
  ELSE
    IF md5(v_src) <> 'fc2cf5f5f9a5ab3de1e9e3da5c9d3d32' OR length(v_src) <> 3705 THEN
      RAISE EXCEPTION '987: _pos_void_core is not the body 983 leaves (live md5 %, length %) - re-pin before rewriting', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position(v_anchor IN v_def) > 0, '987: the legacy restore anchor is not in the body';
    v_new := replace(v_def, v_anchor, v_anchor || $n$
      -- 987: the restore above is this writer's, so this writer records it. 983 told the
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
    ASSERT v_new <> v_def, '987: the rewrite was a no-op';
    EXECUTE v_new;
  END IF;
END
$g987$;

-- The state this migration exists to produce, asserted rather than assumed.
DO $a987$
DECLARE v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  ASSERT v_src LIKE '%void restore (legacy)%',
    '987: the legacy void arm still restores stock without a ledger row';
  ASSERT v_src LIKE '%pos.stock_ledger%',
    '987: 983 is not applied - this migration must not run before it';
END
$a987$;
