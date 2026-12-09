-- 1065 is 929, renumbered. Production's registry high-water is 1023 and 929 has no
-- row there, so 929 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 929's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 8 of 18 in the renumber block; see the plan.
-- 929: the customer balance arithmetic lives in one place.
--
-- 340 wrote the balance as an inline subquery inside cashier_sync_pull, and the debts
-- work needs the same number in two more places (the customer list screen and the
-- owner's debt-payment RPC). Three copies of
--   sum(CASE WHEN kind='charge' THEN amount ELSE -amount END)
-- is three chances to get a reversal or a payment's sign wrong in exactly one of them,
-- and a ledger whose balance disagrees with itself is worse than no ledger.
--
-- So: one view, pos_customer_balances, and everything reads it.
--
-- SECURITY, and this is the reason the view is not a client surface. A view runs with
-- its OWNER's rights, so it does not inherit the RLS on pos_customers and
-- pos_debt_ledger. Granting SELECT on it to authenticated would let any signed-in user
-- read every shop's customers and every shop's debts, one `select *` away. It is
-- therefore revoked from PUBLIC, anon and authenticated, and reached only through
-- SECURITY DEFINER functions that gate on the shop owner: cashier_sync_pull (unchanged
-- contract) and the new pos_customers_list.
--
-- What does NOT change: cashier_sync_pull's response. Its customers array carries the
-- same six keys, because the Windows PullApplier reads exactly those and the till's
-- picker is rebuilt from that list on every pull.
--
-- Idempotent: CREATE OR REPLACE throughout. No top-level BEGIN/COMMIT.

DO $guard$
BEGIN
  ASSERT to_regclass('public.pos_customers') IS NOT NULL,
    '929 precondition failed: pos_customers is missing';
  ASSERT to_regclass('public.pos_debt_ledger') IS NOT NULL,
    '929 precondition failed: pos_debt_ledger is missing';
  ASSERT to_regprocedure('public._is_merchant_owner_only(uuid)') IS NOT NULL,
    '929 precondition failed: _is_merchant_owner_only is missing';
  ASSERT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NOT NULL,
    '929 precondition failed: the four-argument cashier_sync_pull is missing (903)';
END
$guard$;

-- ─── 1. the one place ────────────────────────────────────────────────────────
--
-- The CASE is 340's expression verbatim, deliberately: 'charge' adds, and everything
-- else subtracts. That covers 'payment' (a repayment) and 'reversal' (the void of a
-- credit sale, 442) with one rule, and it is the rule the till has been using since
-- 340, so no balance moves when this view replaces the inline copy.
CREATE OR REPLACE VIEW public.pos_customer_balances AS
SELECT c.id,
       c.merchant_id,
       c.name,
       c.phone,
       c.notes,
       c.is_active,
       c.created_at,
       c.updated_at,
       COALESCE(l.balance, 0)::numeric AS balance,
       l.last_activity_at
  FROM public.pos_customers c
  LEFT JOIN LATERAL (
    SELECT sum(CASE WHEN d.kind = 'charge' THEN d.amount ELSE -d.amount END) AS balance,
           max(d.created_at) AS last_activity_at
      FROM public.pos_debt_ledger d
     WHERE d.customer_id = c.id
  ) l ON true;

COMMENT ON VIEW public.pos_customer_balances IS
  'Customer debt balances, one row per pos_customers row. Runs with owner rights and '
  'deliberately bypasses the RLS on pos_customers/pos_debt_ledger: it must never be '
  'granted to a client role. Read it through cashier_sync_pull or pos_customers_list.';

REVOKE ALL ON public.pos_customer_balances FROM PUBLIC;
DO $rev$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON public.pos_customer_balances FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON public.pos_customer_balances FROM authenticated';
  END IF;
END
$rev$;

-- ─── 2. the shop's own read ──────────────────────────────────────────────────
--
-- Same gate as the pull, because it exposes the same rows: owner or admin only.
-- Sorted by what the screen needs: the biggest debt first, then by name, so the shop
-- opens on the person it is owed the most by.
CREATE OR REPLACE FUNCTION public.pos_customers_list(p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'customers', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', b.id, 'name', b.name, 'phone', b.phone, 'notes', b.notes,
        'is_active', b.is_active, 'balance', b.balance,
        'last_activity_at', b.last_activity_at, 'updated_at', b.updated_at)
        ORDER BY b.balance DESC, b.name), '[]'::jsonb)
       FROM public.pos_customer_balances b
      WHERE b.merchant_id = p_merchant_id));
END;
$function$;

REVOKE ALL ON FUNCTION public.pos_customers_list(uuid) FROM PUBLIC;
DO $rev2$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_customers_list(uuid) FROM anon';
  END IF;
END
$rev2$;
GRANT EXECUTE ON FUNCTION public.pos_customers_list(uuid) TO authenticated;

-- ─── 3. the pull reads it ────────────────────────────────────────────────────
--
-- Body of 903 with one block replaced: the customers array now comes from the view
-- instead of carrying its own copy of the arithmetic. Everything else, including the
-- single-snapshot CTE and the cursor rules, is byte-for-byte 903's, because those were
-- fought for and are not mine to touch here.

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

-- ─── 4. creating a customer is an authorized write ───────────────────────────
--
-- pos_customers' owner policy (340) does gate a plain insert, but a bare PostgREST
-- insert is a side effect the client reaches without passing anything that names the
-- gate it passed, and nothing on the server can tell a later change to that policy
-- from a bug. The shop's customers are the owner's data, so creation goes through the
-- same owner-or-admin check as the list, in one place, with its refusal in words.
--
-- It also closes the rollback hole: the RLS insert on pos_customers survives a
-- rollback of this file, so a deployed client could create a customer, be told it
-- succeeded, and then fail to reload the list - a merchant watching a customer they
-- just created disappear. With creation here, a rolled-back database refuses both
-- halves, and the failure is loud at the moment of the write.
CREATE OR REPLACE FUNCTION public.pos_create_customer(
  p_merchant_id uuid,
  p_name text,
  p_phone text DEFAULT NULL,
  p_notes text DEFAULT NULL
) RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
  v_name text := btrim(coalesce(p_name, ''));
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_name = '' THEN
    RAISE EXCEPTION 'A customer needs a name';
  END IF;
  INSERT INTO public.pos_customers(merchant_id, name, phone, notes)
    VALUES (p_merchant_id, v_name,
            nullif(btrim(coalesce(p_phone, '')), ''),
            nullif(btrim(coalesce(p_notes, '')), ''))
    RETURNING id INTO v_id;
  RETURN jsonb_build_object(
    'ok', true,
    'customer', (SELECT jsonb_build_object(
        'id', b.id, 'name', b.name, 'phone', b.phone, 'notes', b.notes,
        'is_active', b.is_active, 'balance', b.balance,
        'last_activity_at', b.last_activity_at, 'updated_at', b.updated_at)
       FROM public.pos_customer_balances b WHERE b.id = v_id));
END;
$function$;

REVOKE ALL ON FUNCTION public.pos_create_customer(uuid, text, text, text) FROM PUBLIC;
DO $rev4$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.pos_create_customer(uuid, text, text, text) FROM anon';
  END IF;
END
$rev4$;
GRANT EXECUTE ON FUNCTION public.pos_create_customer(uuid, text, text, text) TO authenticated;
