-- 903: cashier_sync_pull reads products and removals in ONE statement.
--
-- 865 (and 900 on top of it) compute the product list and the removal list in two
-- statements. In READ COMMITTED each statement gets its own snapshot, so a product that
-- is unavailable when the first statement runs and available again when the second runs
-- appears in NEITHER list: the product read ran before it came back, and the removal read
-- no longer sees it as removed. The cursor still advances, because another row in either
-- list carries a later updated_at, and it moves past that product's own updated_at - so
-- the till does not learn the product came back until the 30-day retention reset turns the
-- cursor into a full pull. Thirty days of a till selling from a catalogue that says sold
-- out is a shop that cannot sell what it has.
--
-- SET TRANSACTION ISOLATION LEVEL REPEATABLE READ cannot fix this from inside the
-- function: a request has already opened the transaction, and the isolation level may only
-- be set before any statement runs in it. The fix is to make both lists come from ONE
-- statement, which is one snapshot by definition: the two CTEs are read by a single
-- SELECT that produces both payloads and both maxima.
--
-- No top-level BEGIN/COMMIT. Idempotent: CREATE OR REPLACE with the same signature.

DO $guard$
BEGIN
  -- RAISE, never ASSERT: plpgsql.check_asserts is a session setting, and an applier that
  -- switches it off would skip an ASSERT and run the rest of this file against a database
  -- that is missing what the guard is about. 1001:52, 881:51, 985:68 and 999:155 state the
  -- same rule for the same reason.
  IF NOT (to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NOT NULL) THEN
    RAISE EXCEPTION '903: cashier_sync_pull is missing, so there is nothing to read in one snapshot';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.cashier_sync_pull(
  p_merchant_id uuid,
  p_since timestamptz DEFAULT NULL,
  p_customers_since timestamptz DEFAULT NULL,
  p_ledger_after bigint DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_products jsonb;
  v_products_deleted jsonb;
  v_customers jsonb;
  v_debt jsonb;
  v_products_since timestamptz := p_since;
  v_boundary timestamptz;      -- the instant BOTH product lists are filtered by
  v_products_max timestamptz;  -- newest updated_at among the products returned
  v_gone_max timestamptz;      -- newest deletion among the removals returned
  v_customers_since timestamptz := p_customers_since;
  v_ledger_after bigint := p_ledger_after;
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  -- Retention (30 days): a cursor older than the window is treated as "no cursor",
  -- so a till that was switched off for two months comes back with a full pull
  -- instead of a silently empty one. This is also what makes a tombstone sweep
  -- safe: nothing older than this window may ever be purged.
  IF p_since IS NOT NULL AND p_since < now() - interval '30 days' THEN
    v_products_since := NULL;
  END IF;
  IF p_customers_since IS NOT NULL AND p_customers_since < now() - interval '30 days' THEN
    v_customers_since := NULL;
  END IF;

  -- ONE boundary for BOTH lists below, taken before either of them runs.
  -- The removal list must be filtered by the instant the product list was filtered
  -- by, NOT by the cursor the product list just produced. With a cursor at 09:00, a
  -- product deleted at 10:00 and another updated at 10:01, advancing the boundary
  -- first made the removal query filter on 10:01: the 10:00 deletion fell out of the
  -- response, the till saved 10:01, and nothing ever sent that deletion again until
  -- the 30-day retention reset the cursor. The shop kept selling a deleted product.
  -- The rule this encodes: a cursor may only move past data THE SAME RESPONSE
  -- carried. If you are here to make the boundary advance earlier, read that again.
  v_boundary := v_products_since;

  -- Products: available only (858), changed since the boundary, and the newest
  -- updated_at among the rows THIS response carries. Deriving it from the returned
  -- set inside one statement is the whole point: a second query runs on a later
  -- snapshot, can see a row the payload never included, and would then move the
  -- till past a product it never received.
  -- ">=" not ">": a row whose updated_at equals the cursor is sent again rather than
  -- skipped; the till upserts, so a repeat costs nothing and a skip is a stale price.

  -- What the till must STOP selling: a hard delete leaves no row behind, so the
  -- tombstone trigger is the only report of it; a product the owner switched off
  -- (is_available = false) still exists but must leave the shelf. Both go in the same
  -- list, because to the till they are one instruction: drop it.
  -- Same boundary as the product list above, deliberately (see the comment there).
  -- ONE statement for both lists, deliberately. Two statements run on two snapshots,
  -- and a product that is unavailable at the first and available again at the second is
  -- then in NEITHER list: the product read ran before it came back, and the removal read
  -- no longer sees it as removed. The cursor still advances (another row in either list
  -- carries a later stamp), so the till does not learn the product came back until the
  -- 30-day retention reset - a shop selling from a catalogue that says sold out for a
  -- month. Both CTEs below are read by ONE SELECT, so they share one snapshot.
  WITH picked AS (

    SELECT p.id, p.name, p.name_ar, p.price, p.stock_quantity, p.reorder_level,
           p.barcode, p.updated_at
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS (

    SELECT t.product_id AS id, t.deleted_at AS gone_at
      FROM public.pos_product_tombstones t
     WHERE t.merchant_id = p_merchant_id
       AND (v_boundary IS NULL OR t.deleted_at >= v_boundary)
    UNION ALL
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )
  SELECT (SELECT COALESCE(jsonb_agg(jsonb_build_object(
             'id', id, 'name', name, 'name_ar', name_ar, 'price', price,
             'stock', stock_quantity, 'reorder_level', reorder_level, 'barcode', barcode,
             'updated_at', updated_at)), '[]'::jsonb) FROM picked),
         (SELECT max(updated_at) FROM picked),
         (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'deleted_at', gone_at)), '[]'::jsonb) FROM gone),
         (SELECT max(gone_at) FROM gone)
    INTO v_products, v_products_max, v_products_deleted, v_gone_max;

  -- The outgoing cursor: the newest instant this response actually delivered, from
  -- either list. GREATEST ignores NULLs, so a full pull (boundary NULL) with an
  -- empty catalog leaves the cursor NULL rather than inventing one, and an
  -- incremental pull that carried only a removal still advances to that removal.
  -- 900: and never ahead of the server's clock. The cursor above is derived from the
  -- data, so a row stamped in the future drags it into the future: the next real write
  -- stamps now(), fails ">= cursor", and is never delivered until the clock catches up -
  -- a stock change the till simply does not see. Capping at now() costs a re-delivery of
  -- the future row on every pull until time passes it, which is the safe direction: a
  -- duplicate upsert costs nothing, a skipped stock change sells what the shop lacks.
  v_products_since := GREATEST(v_products_max, v_gone_max, v_boundary);
  -- And never ahead of the server's clock - but only when there is something to cap.
  -- GREATEST over three NULLs is NULL and LEAST ignores NULLs, so a bare LEAST would
  -- turn an empty, cursorless pull's "nothing to resume from" into now(), and a write in
  -- flight that commits after that pull would sit behind the cursor the till then saved.
  IF v_products_since IS NOT NULL THEN
    v_products_since := LEAST(v_products_since, now());
  END IF;

  -- Customers: the WHOLE list on every pull, including the ones the server marked
  -- inactive. A delta on customers was wrong twice over: a shop has few of them, and
  -- a delta silently hides every customer that did not change, so the till's picker
  -- empties itself pull by pull and a restart starts from nothing. The cursor comes
  -- back NULL so a till cannot be tempted to ask for a delta again.
  v_customers := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'phone', c.phone, 'is_active', c.is_active,
        'updated_at', c.updated_at,
        'balance', COALESCE((SELECT sum(CASE WHEN l.kind='charge' THEN l.amount ELSE -l.amount END)
                              FROM public.pos_debt_ledger l WHERE l.customer_id = c.id), 0))
        ORDER BY c.name), '[]'::jsonb)
       FROM public.pos_customers c
      WHERE c.merchant_id = p_merchant_id);
  v_customers_since := NULL;

  -- Debt: the ledger's own bigint id, 500 rows per pull, and the cursor is the id of
  -- the LAST ROW RETURNED, from the same statement that built the payload. Ids come
  -- from a sequence, so a transaction that took a lower id and commits later can land
  -- behind a cursor that already passed it; the till closes that window by ignoring
  -- its ledger cursor once at every launch and paging the ledger from the start.
  WITH picked AS (
    SELECT l.id, l.customer_id, l.kind, l.amount, l.created_at
      FROM public.pos_debt_ledger l
     WHERE l.merchant_id = p_merchant_id
       AND (v_ledger_after IS NULL OR l.id > v_ledger_after)
     ORDER BY l.id
     LIMIT 500)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', id, 'customer_id', customer_id, 'kind', kind, 'amount', amount,
           'created_at', created_at) ORDER BY id), '[]'::jsonb),
         max(id)
    INTO v_debt, v_ledger_after
    FROM picked;
  IF v_ledger_after IS NULL THEN v_ledger_after := p_ledger_after; END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'server_time', now(),
    'products', v_products,
    'products_deleted', v_products_deleted,
    'customers', v_customers,
    'debt', v_debt,
    'open_shift', (SELECT jsonb_build_object('id', s.id, 'opened_at', s.opened_at, 'opening_float', s.opening_float)
       FROM public.pos_shifts s WHERE s.merchant_id = p_merchant_id AND s.closed_at IS NULL
       ORDER BY s.opened_at DESC LIMIT 1),
    'cursor', jsonb_build_object(
        'products_since', v_products_since,
        'customers_since', v_customers_since,
        'ledger_after', v_ledger_after));
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_sync_pull(uuid, timestamptz, timestamptz, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_sync_pull(uuid, timestamptz, timestamptz, bigint) TO authenticated;

COMMENT ON FUNCTION public.cashier_sync_pull(uuid, timestamptz, timestamptz, bigint) IS
  '903: products and removals are read in one statement, so a product that returns cannot stay invisible until the 30-day reset.';



DO $chk$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc p
    WHERE p.oid = 'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure
    AND pg_get_functiondef(p.oid) LIKE '%INTO v_products, v_products_max, v_products_deleted, v_gone_max%') THEN
    RAISE EXCEPTION 'cashier_sync_pull must read products and removals in one statement, or a product that returns is invisible for the reset window (903 post)';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p
    WHERE p.oid = 'public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure
    AND pg_get_functiondef(p.oid) LIKE '%INTO v_products_deleted, v_gone_max%') THEN
    RAISE EXCEPTION '903 post: the removal list is still read by its own statement, so the two lists are back on two snapshots';
  END IF;
END
$chk$;
