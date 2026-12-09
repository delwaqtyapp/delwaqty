-- 1264: the product model the catalogue import writes into, and the pull that carries it.
--
-- Number assigned by main on 2026-12-09. The till's import runner (#1390) parses,
-- validates, previews and applies a catalogue file, but it cannot be switched on until
-- this lands, and the reason is one word in the till: INSERT OR REPLACE.
--
-- cashier_sync_pull sends eight product fields today - id, name, name_ar, price, stock,
-- reorder_level, barcode, updated_at - and the till's cache writes a pulled row with
-- INSERT OR REPLACE. A column the pull does not carry is therefore not "left alone" at
-- the next sync, it is BLANKED. So an imported category, unit, sku, availability flag,
-- crossed-out price or picture disappears the first time the till syncs, silently, and
-- the shop only finds out when the customer app draws a blank card or the till sells a
-- kilo at a piece price. The model extension and the widened pull are one change for
-- that reason, and this is that change.
--
-- One file, not two, and the reason is the same one: the payload NAMES the column, so
-- the two halves cannot be applied in either order without an invalid state between
-- them. Adding products.unit and leaving the pull at eight fields is precisely the
-- blanking state above; widening the pull first is not possible, because the function
-- would not compile against a column that does not exist. Two files would also not be
-- easier to roll back: rolling back only the pull half leaves the column with nothing
-- reading it, which is the wipe state again, so the pair comes back in one rollback
-- file either way. Where the "which half broke" question gets answered is that rollback
-- file, which pins the body it restores by md5.
--
-- What this does NOT do: stock_quantity stays integer. The till's own model holds a
-- decimal stock, and this pull carries whatever the server holds, so a fractional stock
-- imported on the till is replaced by the server's whole number at the next sync. Making
-- the server column decimal touches the batch, expiry and ledger machinery of 1239-1251
-- and needs its own migration and its own proof; it is not smuggled in here.

DO $pre$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  v_src text;
BEGIN
  ASSERT v_oid IS NOT NULL,
    '1264 aborted: cashier_sync_pull(uuid,timestamptz,timestamptz,bigint) is missing - apply the chain first';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_src) = 'dc033faa878dc507bfbea3da3738217d' AND length(v_src) = 10047 THEN
    RAISE NOTICE '1264: the installed body is already this migration''s body (md5 %, % characters), nothing to widen',
      md5(v_src), length(v_src);
  ELSIF md5(v_src) <> 'b995e2c3405a48809e856e16f7d40b94' OR length(v_src) <> 9754 THEN
    RAISE EXCEPTION '1264 aborted: cashier_sync_pull is not the 1161 body (live md5 %, length %) - something else changed the pull and that change needs its own migration',
      md5(v_src), length(v_src);
  END IF;
END
$pre$;

-- 1. products.unit. A server column, because a widened pull cannot carry a column that
-- does not exist. NOT NULL with a default, because "no unit" is not a state the till has:
-- every product is sold as something, and piece is what every existing row already is.
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS unit text;
UPDATE public.products SET unit = 'piece' WHERE unit IS NULL;
ALTER TABLE public.products ALTER COLUMN unit SET DEFAULT 'piece';
ALTER TABLE public.products ALTER COLUMN unit SET NOT NULL;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_unit_check;
ALTER TABLE public.products ADD CONSTRAINT products_unit_check
  CHECK (unit IN ('piece', 'kg', 'g', 'litre', 'pack'));
COMMENT ON COLUMN public.products.unit IS
  'How the product is sold: piece, kg, g, litre or pack. The price is per unit, and a decimal stock_quantity is only meaningful for kg, g and litre.';

-- 2. One SKU per shop, held by the database and not only by the importer. The importer
-- rejects a duplicate SKU inside one file; without this index one merchant-form edit or
-- any second writer puts two products on one SKU, and from then on every import rejects
-- BOTH rows and nothing tells the shop which one is wrong.
--
-- The duplicate guard aborts with a count rather than resolving anything: two products
-- wearing one SKU is a shop decision, and a migration that silently nulls one of them has
-- thrown away a product's identity to make an index build. Same shape as 400, which did
-- this for the barcode.
DO $sku$
DECLARE v_dupe_groups int;
BEGIN
  SELECT count(*) INTO v_dupe_groups FROM (
    SELECT merchant_id, NULLIF(btrim(sku, E' \t\r\n'), '') AS s
      FROM public.products
     WHERE NULLIF(btrim(sku, E' \t\r\n'), '') IS NOT NULL
     GROUP BY merchant_id, s
    HAVING count(*) > 1
  ) d;
  IF v_dupe_groups > 0 THEN
    RAISE EXCEPTION '1264 aborted: % merchant/sku duplicate groups exist; resolve them before re-applying', v_dupe_groups;
  END IF;
END
$sku$;

UPDATE public.products
   SET sku = NULLIF(btrim(sku, E' \t\r\n'), '')
 WHERE sku IS NOT NULL
   AND sku IS DISTINCT FROM NULLIF(btrim(sku, E' \t\r\n'), '');

CREATE UNIQUE INDEX IF NOT EXISTS products_merchant_sku_uq
  ON public.products (merchant_id, sku)
  WHERE sku IS NOT NULL AND btrim(sku, E' \t\r\n') <> '';

-- 3. The widened payload. Whole body, because a reader has to be able to see the fields
-- the till receives in one place; the only change from the 1161 body is the product
-- select list and the jsonb object built from it.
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

    SELECT p.id, p.name, p.name_ar, p.category, p.unit, p.price, p.compare_at_price,
           p.stock_quantity, p.image_url, p.sku,
           COALESCE(p.is_available, true) AS is_available,
           p.reorder_level, p.barcode, p.updated_at
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS (

    SELECT t.product_id AS id, t.deleted_at AS gone_at
      FROM public.pos_product_tombstones t
     WHERE t.merchant_id = p_merchant_id
       -- Removals take a strict comparison; products keep the non-strict one below.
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
       AND (v_boundary IS NULL OR t.deleted_at > v_boundary)
    UNION ALL
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )
  SELECT (SELECT COALESCE(jsonb_agg(jsonb_build_object(
             'id', id, 'name', name, 'name_ar', name_ar, 'category', category,
             'unit', unit, 'price', price, 'compare_at_price', compare_at_price,
             'stock', stock_quantity, 'image_url', image_url, 'sku', sku,
             'available', is_available, 'reorder_level', reorder_level,
             'barcode', barcode, 'updated_at', updated_at)), '[]'::jsonb) FROM picked),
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
  -- 929: the balance now comes from pos_customer_balances, the single place the
  -- arithmetic lives. The JSON keys are unchanged on purpose: the Windows PullApplier
  -- reads exactly these six fields, and the till's customer picker is rebuilt from
  -- this list on every pull.
  v_customers := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', b.id, 'name', b.name, 'phone', b.phone, 'is_active', b.is_active,
        'updated_at', b.updated_at, 'balance', b.balance)
        ORDER BY b.name), '[]'::jsonb)
       FROM public.pos_customer_balances b
      WHERE b.merchant_id = p_merchant_id);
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
  'The till''s pull: products (fourteen fields), removals, customers, debt ledger, open shift and the outgoing cursor, from one snapshot. 1264 widens the product payload to every column the till''s model holds; a field dropped from here is blanked on the till at its next sync.';

-- Postcheck. Each assertion is false of the body and the schema this file found, so it can
-- only pass if this file did its work.
DO $post$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  ASSERT md5(v_src) = 'dc033faa878dc507bfbea3da3738217d' AND length(v_src) = 10047,
    format('1264: the installed body is md5 %s / %s characters, expected dc033faa878dc507bfbea3da3738217d / 10047',
      md5(v_src), length(v_src));
  ASSERT position($k$'unit', unit$k$ IN v_src) > 0,
    '1264: the pull does not send the unit, so every imported unit is blanked at the next sync';
  ASSERT position($k$'compare_at_price', compare_at_price$k$ IN v_src) > 0,
    '1264: the pull does not send the crossed-out price';
  ASSERT position($k$'sku', sku$k$ IN v_src) > 0,
    '1264: the pull does not send the sku';
  ASSERT position($k$'available', is_available$k$ IN v_src) > 0,
    '1264: the pull does not send the availability flag';
  ASSERT position($k$'image_url', image_url$k$ IN v_src) > 0,
    '1264: the pull does not send the picture';
  ASSERT position($k$'category', category$k$ IN v_src) > 0,
    '1264: the pull does not send the category';
  ASSERT position($k$'reorder_level', reorder_level$k$ IN v_src) > 0,
    '1264: the pull stopped sending the reorder level, which the shortage list still reads';

  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'unit'),
    '1264: products.unit was not added';
  ASSERT (SELECT is_nullable FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'unit') = 'NO',
    '1264: products.unit is nullable, so a product can be sold as nothing';
  ASSERT to_regclass('public.products_merchant_sku_uq') IS NOT NULL,
    '1264: products_merchant_sku_uq was not created, so the database does not hold the rule the importer enforces';
END
$post$;

-- The pin. _cashier_policy_set_md5 hashes the policy string, the RLS flags, table privileges for
-- anon and authenticated, and per-column privileges for every live column. Adding products.unit
-- therefore moves the products pin even though this file creates no policy and grants nothing on
-- the table, and 471/757/670/671/906/989 all assert that no pinned table drifts. A migration that
-- adds a column to a pinned table owes the re-pin in the same file.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
