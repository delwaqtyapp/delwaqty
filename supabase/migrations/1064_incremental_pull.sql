-- 1064 is 865, renumbered. Production's registry high-water is 1023 and 865 has no
-- row there, so 865 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 865's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 7 of 18 in the renumber block; see the plan.
-- 865: the till pulls only what changed, and a deletion reaches it.
--
-- Until now cashier_sync_pull re-sent every product and EVERY customer on every
-- poll, and a product the merchant deleted left no trace at all: a changed-since
-- pull cannot report a row that no longer exists. This migration adds the pieces
-- the till needs to poll every 15 seconds without lying to itself:
--
--   1. pos_product_tombstones + an AFTER DELETE trigger on products, so a hard
--      delete is reported once instead of vanishing. 858 only covers
--      is_available = false; products are also hard-deleted by admin moderation,
--      region scope, the pharmacy purge, demo-shop removal and the merchant's own
--      delete policy, so a tombstone is the only way the till can hear about it.
--   2. Products that must leave the shelf are reported as one list: the tombstone
--      for a hard delete, and every is_available = false product that changed since
--      the cursor. To the till both mean the same thing, drop it.
--   3. cashier_sync_pull gains a cursor for products (updated_at) and for the debt
--      ledger (its bigint id, not a clock), both derived from the rows the response
--      actually carries. CUSTOMERS ARE NOT CURSORED: the whole list comes back on
--      every poll, including is_active = false, because a customer delta lost
--      customers three different ways (see the note below).
--   4. Retention is 30 days. A cursor older than that is treated as no cursor at
--      all, so a till that was off for two months comes back with a full pull
--      instead of a silently empty one. Nothing older than this window may be
--      purged from the tombstone table.
--
--   5. ONE boundary for both product lists. The removal list is filtered by the same
--      instant the product list was, never by the cursor the product list just
--      produced. With a cursor at 09:00, a product deleted at 10:00 and another
--      updated at 10:01, advancing the boundary first dropped the 10:00 deletion out
--      of the response, the till saved 10:01, and nothing ever sent that deletion
--      again until the 30-day window reset the cursor: the shop kept selling a
--      deleted product. THE RULE IS: a cursor may only move past data the SAME
--      response carried. Both queries below take v_boundary for that reason. Found
--      on review of PR #729, and it is the one thing in this file a well-meaning
--      optimisation will try to put back.
--
-- ORDER: this migration pins the 858 body of the pull function. Applying it before
-- 858 would install a body without the available-only filter and silently revert
-- 858. The pre-image guard below refuses to run against any other body.
--
-- Pre-image, pinned: cashier_sync_pull(uuid,timestamptz) md5 7a4d017ea0b277bd78b5d700a4310e70, length 1361 (the 858 body).
-- Post-image: md5 d1d3fa35b875ee1d861a1c91a9d5c6cc, length 7144.
-- No top-level BEGIN/COMMIT. Idempotent: a database already on the 865 body is left alone.
--
-- NO customer cursor, and therefore NO customer touch trigger: the pull returns the
-- whole customer list on every poll. The first design sent only customers changed
-- since a cursor, which needed a BEFORE UPDATE trigger to move updated_at, and that
-- design lost customers three ways - a change committed mid-pull, a balance-only
-- change, and every unchanged customer disappearing from a delta list. A shop has
-- few customers; correctness is worth the rows. If someone reintroduces a delta
-- here, they must reintroduce a truthful updated_at with it.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
  IF v_src IS NULL THEN
    -- Re-running over a database already on 865: the two-argument pull is gone.
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  END IF;
  ASSERT v_src IS NOT NULL,
    '865 A0: cashier_sync_pull is missing';
  ASSERT (md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361)
      OR (md5(v_src) = 'd1d3fa35b875ee1d861a1c91a9d5c6cc' AND length(v_src) = 7144),
    '865 A0: cashier_sync_pull is neither the 858 body this migration replaces '
    '(7a4d017e / 1361) nor the body it installs (d1d3fa35 / 7144). If 858 has not been '
    'applied, apply it first. If another migration changed this function since, this '
    'guard has to be re-pinned to the body it will actually replace - deliberately, and '
    'reviewed, not pasted until the error stops.';
END
$guard$;

-- 1. Tombstones for hard-deleted products -------------------------------------

CREATE TABLE IF NOT EXISTS public.pos_product_tombstones (
  merchant_id uuid NOT NULL,
  product_id  uuid NOT NULL,
  deleted_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, product_id)
);

COMMENT ON TABLE public.pos_product_tombstones IS
  '865: products that were hard-deleted, so a changed-since pull can report the deletion. Never purged inside the 30-day cursor window; only the cashier_sync_pull function reads it.';

ALTER TABLE public.pos_product_tombstones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.pos_product_tombstones FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._products_record_tombstone()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- A product deleted twice (re-created then deleted again) keeps the newest
  -- deletion time, so the till hears about the second one too.
  INSERT INTO public.pos_product_tombstones (merchant_id, product_id, deleted_at)
  VALUES (OLD.merchant_id, OLD.id, now())
  ON CONFLICT (merchant_id, product_id) DO UPDATE SET deleted_at = now();
  RETURN OLD;
END;
$fn$;

REVOKE ALL ON FUNCTION public._products_record_tombstone() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS products_record_tombstone ON public.products;
CREATE TRIGGER products_record_tombstone
  AFTER DELETE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_record_tombstone();

-- 3. The pull, with a cursor ---------------------------------------------------

DROP FUNCTION IF EXISTS public.cashier_sync_pull(uuid, timestamptz);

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
  WITH picked AS (
    SELECT p.id, p.name, p.name_ar, p.price, p.stock_quantity, p.reorder_level,
           p.barcode, p.updated_at
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary))
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', id, 'name', name, 'name_ar', name_ar, 'price', price,
           'stock', stock_quantity, 'reorder_level', reorder_level, 'barcode', barcode,
           'updated_at', updated_at)), '[]'::jsonb),
         max(updated_at)
    INTO v_products, v_products_max
    FROM picked;

  -- What the till must STOP selling: a hard delete leaves no row behind, so the
  -- tombstone trigger is the only report of it; a product the owner switched off
  -- (is_available = false) still exists but must leave the shelf. Both go in the same
  -- list, because to the till they are one instruction: drop it.
  -- Same boundary as the product list above, deliberately (see the comment there).
  WITH gone AS (
    SELECT t.product_id AS id, t.deleted_at AS gone_at
      FROM public.pos_product_tombstones t
     WHERE t.merchant_id = p_merchant_id
       AND (v_boundary IS NULL OR t.deleted_at >= v_boundary)
    UNION ALL
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary))
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'deleted_at', gone_at)), '[]'::jsonb),
         max(gone_at)
    INTO v_products_deleted, v_gone_max
    FROM gone;

  -- The outgoing cursor: the newest instant this response actually delivered, from
  -- either list. GREATEST ignores NULLs, so a full pull (boundary NULL) with an
  -- empty catalog leaves the cursor NULL rather than inventing one, and an
  -- incremental pull that carried only a removal still advances to that removal.
  v_products_since := GREATEST(v_products_max, v_gone_max, v_boundary);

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

DO $chk$
DECLARE
  v_src text;
  v_def text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = 'd1d3fa35b875ee1d861a1c91a9d5c6cc' AND length(v_src) = 7144,
    '865 post: cashier_sync_pull is not the body this file installs (d1d3fa35 / 7144). '
    'If the body was changed on purpose, update this assertion AND the pin in '
    'supabase/tests/858_cashier_pull_available_only_test.sql, which checks the same body '
    'from the outside and will fail next.';
  SELECT pg_get_triggerdef(t.oid) INTO v_def FROM pg_trigger t
   WHERE t.tgrelid = 'public.products'::regclass AND t.tgname = 'products_record_tombstone';
  ASSERT v_def IS NOT NULL, '865 post: the products delete trigger is missing';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '865 post: the old two-argument pull is still there';
END
$chk$;
