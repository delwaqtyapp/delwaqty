-- 1248: a named batch means that batch.
--
-- 1. _pos_stock_consume took whatever the batches' FEFO order gave it and ignored the batch
--    the caller named, so a merchant who withdrew batch X had the write-off take the nearest
--    expiring batch instead: the dead batch stayed on the shelf and the fresh one left the
--    books. The batch is now an eighth parameter, and the loop takes only that batch when it
--    is set.
--
--    The seven-argument signature is DROPPED rather than left beside the new one. A function
--    with a defaulted eighth argument makes every seven-argument call resolve to the new body,
--    but the old one would still exist and could be reached by an exact-arity lookup, so two
--    bodies would be installed for one rule - the defect 1243 exists to stop.
--
-- 2. _pos_stock_apply_internal's write_off and return_supplier arms now pass the p_batch_id the door
--    already proved belongs to this merchant and this product. The sale arm does not: a sale
--    draws from sellable stock and names no batch, and a count is about the total.
--    The arms are patched in _pos_stock_apply_internal, NOT in pos_stock_apply. Since 1243 the
--    public door only checks membership and ownership and hands the call to the internal, and the
--    internal is where the arms live. A patch aimed at the door finds no arm to replace, and
--    without the assertion in section 2 that would have been a silent no-op: the file would have
--    applied cleanly and changed nothing. That is the first thing this file's own assert caught.
--
-- Rollback: supabase/rollback/1248_pos_stock_consume_named_batch_rollback.sql drops the
-- eight-argument function, restores the SEVEN-argument signature AND the seven-argument body
-- exactly as 1243 installs it (md5 4e770a2bf70f268e1b7fff8e4348fec1, 3633 characters - asserted on the way out,
-- so a rollback that restores a body that is not the one 1243 emits stops instead of shipping),
-- and puts _pos_stock_apply_internal's arm back the way it was.
--
-- Order matters, and it is the only exact-arity hazard this drop creates. 1243's rollback
-- drops the SEVEN-argument signature with DROP FUNCTION IF EXISTS; once this file has run that
-- function is gone, so that DROP becomes a no-op and rolling 1243 back WITHOUT rolling 1248
-- back first would leave the eight-argument accountant installed beside the restored
-- six-argument one. Rollbacks run in reverse order, and this file's rollback is what puts the
-- seven-argument signature back where 1243's rollback expects to find it.
--
-- Enumerated before the drop, so the list is not a guess: `to_regprocedure` and `pronargs`
-- lookups of this function appear nowhere in the tree except this file's own guard and
-- post-image, no test asserts its signature set, and the remaining mentions are 1243's REVOKE
-- (seven arguments, at apply time), 1239's and 1243's rollback REVOKEs (six), and 1243's
-- rollback DROP (seven, discussed above). The only count-by-name assertion in the harness
-- (`451_harness.sh`) counts get_my_products_count, get_my_products_by_ids,
-- admin_get_merchants_count and get_my_merchant_profile, not this function.

-- ===================== 1. the accountant takes the batch it was given =====================

-- The entitlement to replace: the installed seven-argument body must BE 1243's body, by md5
-- and length. A body that merely looks like it is not it, and a re-pin on a guess is how a
-- file replaces somebody else's fix without noticing.
DO $consume_pre_image$
DECLARE
  v_oid oid := to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean)');
  v_src text;
BEGIN
  ASSERT v_oid IS NOT NULL,
    '1220: the seven-argument accountant is missing (1215 not applied)';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_src) <> '4e770a2bf70f268e1b7fff8e4348fec1' OR length(v_src) <> 3633 THEN
    RAISE EXCEPTION '1220: the installed seven-argument accountant is not the body this file was written against (live prosrc md5 %, prosrc length %; expected prosrc md5 4e770a2bf70f268e1b7fff8e4348fec1, prosrc length 3633) - re-pin before rewriting', md5(v_src), length(v_src);
  END IF;
END $consume_pre_image$;

DROP FUNCTION IF EXISTS public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean);

CREATE OR REPLACE FUNCTION public._pos_stock_consume(
  p_product_id uuid,
  p_qty numeric,
  p_kind text,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_write_ledger boolean DEFAULT true,
  p_allow_expired boolean DEFAULT false,
  p_batch_id bigint DEFAULT NULL
) RETURNS numeric
LANGUAGE plpgsql
AS $function$
DECLARE
  v_need numeric := p_qty;
  v_take numeric;
  v_left numeric;
  v_row record;
  v_merchant uuid;
  v_dead numeric;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN 0;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  FOR v_row IN
    SELECT l.batch_id, l.place, l.qty, b.expiry_date
      FROM public.pos_stock_levels l
      JOIN public.pos_stock_batches b ON b.id = l.batch_id
     WHERE l.product_id = p_product_id
       AND l.qty > 0
       -- A named batch is the only batch this call may take from. The write-off and the
       -- supplier return name one; a sale and a count do not.
       AND (p_batch_id IS NULL OR l.batch_id = p_batch_id)
       -- A dead batch is not stock a sale can take. The callers that must reach it
       -- (write-off, supplier return, count, and a sale that already happened offline)
       -- pass p_allow_expired.
       AND (p_allow_expired
            OR b.expiry_date IS NULL
            OR b.expiry_date >= current_date)
     ORDER BY (l.place = 'shelf') DESC,        -- shelf before store
              (b.expiry_date IS NULL),         -- dated before undated
              b.expiry_date,                   -- FEFO
              b.production_date NULLS LAST,
              b.id
  LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(v_row.qty, v_need);
    UPDATE public.pos_stock_levels
       SET qty = qty - v_take, updated_at = now()
     WHERE batch_id = v_row.batch_id AND place = v_row.place;
    -- Only a sale out of a dead batch is an exception. A write-off or a count that
    -- clears expired stock is the expected action and is not flagged.
    IF p_kind = 'sale'
       AND v_row.expiry_date IS NOT NULL AND v_row.expiry_date < current_date THEN
      INSERT INTO public.pos_stock_flags
        (merchant_id, product_id, batch_id, kind, qty, place, created_by)
      VALUES (v_merchant, p_product_id, v_row.batch_id, 'expired_sale', v_take,
              v_row.place, auth.uid());
    END IF;
    IF p_write_ledger THEN
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by)
      -- An offline sale that already happened is allowed to take expired stock, and
      -- the row says so in words a person reads on the ledger, because a flag nobody
      -- sees is a silent exception.
      VALUES (v_merchant, p_product_id, v_row.batch_id, v_row.place, p_kind,
              -v_take, p_reason,
              CASE WHEN p_kind = 'sale'
                    AND v_row.expiry_date IS NOT NULL AND v_row.expiry_date < current_date
                   THEN COALESCE(p_note || ' | ', '') || 'sold from a batch that expired ' || to_char(v_row.expiry_date, 'YYYY-MM-DD')
                   ELSE p_note END,
              auth.uid());
    END IF;
    v_need := v_need - v_take;
  END LOOP;

  IF v_need > 0 THEN
    IF NOT p_allow_expired THEN
      SELECT COALESCE(SUM(l.qty), 0) INTO v_dead
        FROM public.pos_stock_levels l
        JOIN public.pos_stock_batches b ON b.id = l.batch_id
       WHERE l.product_id = p_product_id
         AND l.qty > 0
         AND b.expiry_date IS NOT NULL
         AND b.expiry_date < current_date;
      IF v_dead > 0 THEN
        RAISE EXCEPTION 'EXPIRED_ONLY: asked %, % of it is past its date. Withdraw the expired batch (write_off) and receive a fresh one before selling it.',
          p_qty, v_dead
          USING ERRCODE = '22023';
      END IF;
    END IF;
    -- The levels did not hold what the caller asked to remove. Say so and take
    -- nothing: a partial consumption that reports success is a stock number that
    -- silently disagrees with the shop.
    RAISE EXCEPTION 'INSUFFICIENT_STOCK: asked %, found %', p_qty, p_qty - v_need
      USING ERRCODE = '22023';
  END IF;

  RETURN p_qty;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint) FROM PUBLIC;


-- ===================== 2. the two arms that name a batch pass it =====================

DO $apply_arms$
DECLARE
  v_oid oid;
  v_def text;
  v_n int;
  v_old text := $o$    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note,
                                      p_allow_expired => true);$o$;
  v_new text := $n$    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note,
                                      p_allow_expired => true, p_batch_id => p_batch_id);$n$;
BEGIN
  SELECT p.oid INTO v_oid
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_pos_stock_apply_internal';
  ASSERT v_oid IS NOT NULL, '1220: _pos_stock_apply_internal is missing';
  v_def := pg_get_functiondef(v_oid);
  -- Printed so the pin can be taken from a real run instead of guessed: the next revision of
  -- this file asserts these two numbers, which is what stops it patching a body that changed
  -- under it. Until then this line is the only record of what it patched.
  -- The pin, taken from real runs rather than computed by hand. If a later file rewrites this
  -- function, this refuses instead of replacing nothing and asserting nothing - the silent no-op
  -- this file's own first application was one line away from.
  -- Re-measured again at the +18 renumber: one comment in 1215's body names 1211 now (was 1193),
  -- same length, new digest; 0a1d3cb2 / 6215 is the value CI measured (chain job 147349756998).
  -- Re-measured after the renumber (14e8ac4f), which swapped the migration numbers embedded in
  -- this body: same length, different text, so the previous pin still agreed on length and
  -- only the digest had moved. Measured twice, from two orders: the chain run 48014195977 and
  -- the pgTAP job 147300467410, both d348ea23 / 6215. THIS IS A pg_get_functiondef DIGEST: 6215
  -- is comparable only to another def length, never to the 5555 prosrc figure for the same
  -- function - 615 characters of signature and footer ride along.
  IF md5(v_def) <> '0a1d3cb28779bc02f861103d2e5191de' OR length(v_def) <> 6215 THEN
    RAISE EXCEPTION '1220: pg_get_functiondef(_pos_stock_apply_internal) is not the definition this file was written against (live md5 %, def length %; expected md5 0a1d3cb28779bc02f861103d2e5191de, def length 6215 - a def length is not comparable to a prosrc length) - re-pin before patching', md5(v_def), length(v_def);
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  ASSERT v_n = 1,
    format('1220: the write_off/return_supplier arm appears %s times in _pos_stock_apply_internal, expected exactly 1', v_n);
  ASSERT position(v_new IN v_def) = 0,
    '1220: _pos_stock_apply_internal already passes the batch, so this file is being applied twice or something else changed it';
  EXECUTE replace(v_def, v_old, v_new);
  -- Read back what was written, not what was read: an assert on the pre-image only proves the
  -- file this migration read, and a replace that matched nothing is a silent no-op.
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_pos_stock_apply_internal';
  ASSERT position(v_old IN v_def) = 0,
    '1220: _pos_stock_apply_internal still carries the call that names no batch after the replace';
  ASSERT position(v_new IN v_def) > 0,
    '1220: the named-batch call is not in the installed _pos_stock_apply_internal';
END $apply_arms$;


-- ===================== 3. what is installed, read back =====================

DO $post_image$
DECLARE
  v_src text;
  v_def text;
BEGIN
  ASSERT to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean)') IS NULL,
    '1220: the seven-argument accountant survived; two bodies for one rule is the defect, not the fix';
  ASSERT to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint)') IS NOT NULL,
    '1220: the eight-argument accountant was not installed';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_stock_consume(uuid, numeric, text, text, text, boolean, boolean, bigint)');
  ASSERT position($p$AND (p_batch_id IS NULL OR l.batch_id = p_batch_id)$p$ IN v_src) > 0,
    '1220: the installed accountant does not restrict the loop to the named batch';
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.oid = (SELECT p2.oid FROM pg_proc p2 JOIN pg_namespace n ON n.oid = p2.pronamespace
                   WHERE n.nspname = 'public' AND p2.proname = '_pos_stock_apply_internal');
  ASSERT position($p$p_allow_expired => true, p_batch_id => p_batch_id$p$ IN v_def) > 0,
    '1220: _pos_stock_apply_internal still writes off the wrong batch';
END $post_image$;
