-- 1137_pos_void_core_stock_and_deferred.sql
-- Previously 1053_pos_void_core_stock_and_deferred.sql; renumbered to 1137 so the series can land in order.
-- _pos_void_core keeps 1134's stock kinds and 985's deferred commission reversal in one body.
--
-- Why this file exists. 1134 rewrites _pos_void_core by anchor replacement on production's live
-- body, adding pos.stock_kind = 'void_restore' and pos.stock_ledger = 'caller' around both
-- restores. 985 creates the same function from that same production body and changes the
-- platform_commissions reversal from status = 'computed' to status IN ('computed','deferred');
-- it contains no stock_kind at all. Numeric order is 1134, then 985, then 1138, so 985 installs a
-- body that has lost 1134's fix, 985's precondition only requires the function to exist, and
-- 985's postcheck then asserts the body 985 itself installed. Two green checks over a lost fix.
--
-- Provenance, one line each:
--   1134 (PR #1134): the two set_config pairs, 'pos.stock_kind' = 'void_restore' and
--     'pos.stock_ledger' = 'caller', around the staff arm's restore and the legacy arm's
--     restore. Lifted verbatim from 1134's own replace anchors.
--   985 (PR #933): the reversal widened to status IN ('computed','deferred'). It is already in
--     the body this file starts from, so it is not re-applied here: it is the pre-image.
--
-- 1138's pin exists because neither file could see the other. 1138 pins _pos_void_core at the body
-- it expects to find, so a body that drifted is refused rather than rewritten; before this file
-- that body was 1134's output, which 985 overwrites and which therefore can never be what a
-- database in this chain holds.
--
-- Chain and order, rehearsed end to end: 881, 945, 958, 984, 985, 1137, 1138. 985 pins
-- platform_commission_summary at 958's body, cashier_return_sale at 984's body and
-- pos_create_sale at 945's body, while 985's DEPENDENCIES line names only 984 and 945. The
-- declared dependency is wrong: 958 is in this chain, and anyone reading the manifest instead of
-- this line will order it wrong. 1134 pins cashier_sync_push at 837's body, which 881 installs,
-- so 881 is a prerequisite of this chain and not only of the cashier lane. 999, 1000 and 1001
-- do not pin _pos_void_core, so the chain stops at 1138.
--
-- The legacy arm's UPDATE ... AND stock_quantity IS NOT NULL is not restructured here. 1134 only
-- wraps set_config calls around it and 1138 replaces the text that follows it, so the anchor 1138
-- depends on survives this composition byte for byte.
--
-- Pins. Both are measured, out of pg_proc, on the rehearsal run of this file against a
-- production-shaped restore. The pre-image is 985's own postcheck value, the body 985 guarantees
-- it installed. The post-image is 8372914b34208fbcc32b4b741a5214a7 / 5435, what that run read
-- back after this file applied; 1138 pins its own output the same way, at
-- 889b4ee3a13792e75ad802f8697dcdc7 / 6115. The unfilled-slot guard below stays as an invariant:
-- an empty slot refuses rather than passing.
--
-- Rehearsal note. The run needed function ACLs and pin values seeded from production, because a
-- schema-only restore has neither. That is a property of the restore, not of this file, and the
-- next person to rehearse anything on it will hit the same wall.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch. DDL is top-level.

DO $g1053$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
  v_marker text;
  -- 985's postcheck value for the body 985 installs.
  c_pre_md5 constant text := '5d9080e5148a635e2c859d9ef54b385e';
  c_pre_len constant int := 4959;
  -- 1134 performs the same two replacements on this same body with the same anchor text, so on a
-- chain where 1134 has run first the block below finds the markers and skips; the body is
-- identical either way, and 1138 pins it. DEPENDENCIES.txt declares 1134 before this file so
-- the order is stated rather than incidental.
-- Measured out of pg_proc on the rehearsal run of this file.
  c_post_md5 constant text := '8372914b34208fbcc32b4b741a5214a7';
  c_post_len constant int := 5435;
BEGIN
  ASSERT v_oid IS NOT NULL, '1137: _pos_void_core is missing';
  IF c_post_md5 = '00000000000000000000000000000000' OR c_post_len = 0 THEN
    RAISE EXCEPTION '1137: the post-image pin is unfilled (placeholder 00000000000000000000000000000000 / 0) - the rehearsal run must measure the composed body and write its md5 and length into this file before it is applied';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%pos.stock_kind%' THEN
    RAISE NOTICE '1137: _pos_void_core already carries the stock kinds, skipped';
  ELSE
    IF md5(v_src) <> c_pre_md5 OR length(v_src) <> c_pre_len THEN
      RAISE EXCEPTION '1137: _pos_void_core is not the body 985 installs (live md5 %, length %) - re-pin before composing', md5(v_src), length(v_src);
    END IF;
    v_def := pg_get_functiondef(v_oid);
    ASSERT position($a1o$      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;$a1o$ IN v_def) > 0, '1137: 1134 anchor 1, the staff arm restore, is not in the body 985 installs';
    v_def := replace(v_def, $a1o$      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;$a1o$, $a1n$      PERFORM set_config('pos.stock_kind', 'void_restore', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$a1n$);
    ASSERT position($a2o$      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$a2o$ IN v_def) > 0, '1137: 1134 anchor 2, the legacy arm restore, is not in the body 985 installs';
    v_def := replace(v_def, $a2o$      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;$a2o$, $a2n$      PERFORM set_config('pos.stock_kind', 'void_restore', true);
      PERFORM set_config('pos.stock_ledger', 'caller', true);
      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;
      PERFORM set_config('pos.stock_kind', '', true);
      PERFORM set_config('pos.stock_ledger', '', true);$a2n$);
    EXECUTE v_def;
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_marker := $m$PERFORM set_config('pos.stock_kind', 'void_restore', true);$m$;
  IF (length(v_src) - length(replace(v_src, v_marker, ''))) / length(v_marker) <> 2 THEN
    RAISE EXCEPTION '1137: the composed body does not carry exactly two void_restore stock kinds';
  END IF;
  v_marker := $m$PERFORM set_config('pos.stock_ledger', 'caller', true);$m$;
  IF (length(v_src) - length(replace(v_src, v_marker, ''))) / length(v_marker) <> 2 THEN
    RAISE EXCEPTION '1137: the composed body does not carry exactly two caller-owned ledger pairs';
  END IF;
  IF position($m$AND status IN ('computed', 'deferred')$m$ IN v_src) = 0 THEN
    RAISE EXCEPTION '1137: the 985 deferred reversal is not in the composed body';
  END IF;
  IF md5(v_src) IS DISTINCT FROM c_post_md5 OR length(v_src) <> c_post_len THEN
    RAISE EXCEPTION '1137 postcheck: _pos_void_core is not the composed body this file installs (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
END
$g1053$;
