-- 857: the till pulls only what changed, and a deletion reaches it.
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
--   2. A BEFORE UPDATE trigger on pos_customers that moves updated_at. The column
--      defaults to now() on INSERT and nothing in the codebase updates a customer,
--      so without this a customer cursor would never move and the till would never
--      hear that a customer was deactivated. It only sets the column when the
--      writer did not set it itself, so the sync push keeps whatever it records.
--   3. cashier_sync_pull gains a cursor: products_since, customers_since and
--      ledger_after (the ledger's bigint id, not a clock). Customers come back
--      INCLUDING is_active = false: absence from the list means nothing and
--      removes nothing on the till.
--   4. Retention is 30 days. A cursor older than that is treated as no cursor at
--      all, so a till that was off for two months comes back with a full pull
--      instead of a silently empty one. Nothing older than this window may be
--      purged from the tombstone table.
--
-- ORDER: this migration pins the 858 body of the pull function. Applying it before
-- 858 would install a body without the available-only filter and silently revert
-- 858. The pre-image guard below refuses to run against any other body.
--
-- Pre-image, pinned: cashier_sync_pull(uuid,timestamptz) md5 7a4d017ea0b277bd78b5d700a4310e70, length 1361 (the 858 body).
-- Post-image: md5 685f0dae0c3ba57b2820ea7511f8818f, length 5156.
-- No top-level BEGIN/COMMIT. Idempotent: a database already on the 857 body is left alone.
--
-- Why pos_customers_touch_updated_at is not optional (proven on staging, m3):
-- the customers filter is "updated_at >= cursor", so a row whose updated_at does
-- not move can only be found while the cursor is still on it. The moment another
-- customer moves the cursor past that row, a deactivation with a frozen
-- updated_at is invisible to every till, forever, and the shop keeps selling to a
-- customer the server has deactivated. Dropping this trigger is therefore not a
-- performance tweak: it silently freezes the only channel by which a customer
-- leaves a till. Do not drop it.
--
-- The first test written for this asserted the deactivation on a cursor that sat
-- exactly on the row, so it passed with the trigger dropped: it was measuring the
-- cursor, not the trigger. Assertion D2 is the one that holds the trigger to
-- account, with the cursor strictly past the row.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
  IF v_src IS NULL THEN
    -- Re-running over a database already on 857: the two-argument pull is gone.
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  END IF;
  ASSERT v_src IS NOT NULL,
    '857 A0: cashier_sync_pull is missing';
  ASSERT (md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361)
      OR (md5(v_src) = '685f0dae0c3ba57b2820ea7511f8818f' AND length(v_src) = 5156),
    '857 A0: cashier_sync_pull is not the body this migration was written against (858 expected) - apply 858 first';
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
  '857: products that were hard-deleted, so a changed-since pull can report the deletion. Never purged inside the 30-day cursor window; only the cashier_sync_pull function reads it.';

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

-- 2. pos_customers.updated_at must move on update ------------------------------

CREATE OR REPLACE FUNCTION public._pos_customers_touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- Only when the writer did not set it itself: a deliberate updated_at from the
  -- sync push must survive, or the server would record a time nobody chose.
  IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
    NEW.updated_at := now();
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS pos_customers_touch_updated_at ON public.pos_customers;
CREATE TRIGGER pos_customers_touch_updated_at
  BEFORE UPDATE ON public.pos_customers
  FOR EACH ROW EXECUTE FUNCTION public._pos_customers_touch_updated_at();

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

  -- Products: available only (858), changed since the cursor. ">=" not ">": a row
  -- whose updated_at equals the cursor is sent again rather than skipped, and the
  -- till upserts, so a repeated row costs nothing while a skipped one is a stale
  -- price on the shelf.
  v_products := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'name_ar', p.name_ar, 'price', p.price,
        'stock', p.stock_quantity, 'reorder_level', p.reorder_level, 'barcode', p.barcode,
        'updated_at', p.updated_at)), '[]'::jsonb)
       FROM public.products p
      WHERE p.merchant_id = p_merchant_id
        AND COALESCE(p.is_available, true)
        AND (v_products_since IS NULL OR p.updated_at >= v_products_since));

  -- A deleted product has no row left to report, so the tombstone trigger is the
  -- only way the till can learn it is gone (858 only covers is_available = false).
  v_products_deleted := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.product_id, 'deleted_at', t.deleted_at)), '[]'::jsonb)
       FROM public.pos_product_tombstones t
      WHERE t.merchant_id = p_merchant_id
        AND (v_products_since IS NULL OR t.deleted_at >= v_products_since));

  SELECT GREATEST(COALESCE(max(p.updated_at), p_since), p_since) INTO v_products_since
    FROM public.products p
   WHERE p.merchant_id = p_merchant_id
     AND COALESCE(p.is_available, true)
     AND (v_products_since IS NULL OR p.updated_at >= v_products_since);

  -- Customers: changed since the cursor, INCLUDING the ones the server has marked
  -- inactive. An inactive customer is the only way a customer ever leaves the till:
  -- absence from this list means nothing and removes nothing.
  v_customers := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'phone', c.phone, 'is_active', c.is_active,
        'updated_at', c.updated_at,
        'balance', COALESCE((SELECT sum(CASE WHEN l.kind='charge' THEN l.amount ELSE -l.amount END)
                              FROM public.pos_debt_ledger l WHERE l.customer_id = c.id), 0))), '[]'::jsonb)
       FROM public.pos_customers c
      WHERE c.merchant_id = p_merchant_id
        AND (v_customers_since IS NULL OR c.updated_at >= v_customers_since));

  SELECT GREATEST(COALESCE(max(c.updated_at), p_customers_since), p_customers_since) INTO v_customers_since
    FROM public.pos_customers c
   WHERE c.merchant_id = p_merchant_id
     AND (v_customers_since IS NULL OR c.updated_at >= v_customers_since);

  -- Debt: the ledger's own bigint id is the cursor, so no row can be missed by a
  -- clock that moved, and a late commit is still "after". 500 rows per pull; the
  -- cursor stops at the last row actually returned, never at the table's max.
  v_debt := (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', d.id, 'customer_id', d.customer_id, 'kind', d.kind, 'amount', d.amount,
        'created_at', d.created_at) ORDER BY d.id), '[]'::jsonb)
       FROM (SELECT l.id, l.customer_id, l.kind, l.amount, l.created_at
               FROM public.pos_debt_ledger l
              WHERE l.merchant_id = p_merchant_id
                AND (p_ledger_after IS NULL OR l.id > p_ledger_after)
              ORDER BY l.id
              LIMIT 500) d);

  SELECT max(d.id) INTO v_ledger_after
    FROM (SELECT l.id FROM public.pos_debt_ledger l
           WHERE l.merchant_id = p_merchant_id
             AND (p_ledger_after IS NULL OR l.id > p_ledger_after)
           ORDER BY l.id
           LIMIT 500) d;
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
  ASSERT v_src IS NOT NULL AND md5(v_src) = '685f0dae0c3ba57b2820ea7511f8818f' AND length(v_src) = 5156,
    '857 post: cashier_sync_pull body';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)') IS NULL,
    '857 post: the old two-argument pull is still there';
  SELECT pg_get_triggerdef(t.oid) INTO v_def FROM pg_trigger t
   WHERE t.tgrelid = 'public.products'::regclass AND t.tgname = 'products_record_tombstone';
  ASSERT v_def IS NOT NULL, '857 post: the products delete trigger is missing';
  SELECT pg_get_triggerdef(t.oid) INTO v_def FROM pg_trigger t
   WHERE t.tgrelid = 'public.pos_customers'::regclass AND t.tgname = 'pos_customers_touch_updated_at';
  ASSERT v_def IS NOT NULL, '857 post: the pos_customers updated_at trigger is missing';
END
$chk$;
