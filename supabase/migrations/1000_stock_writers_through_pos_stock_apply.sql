-- 1000_stock_writers_through_pos_stock_apply.sql
-- The twelve writers walk through pos_stock_apply.
--
-- Migration 967 (PR #968) built the door: pos_stock_batches / pos_stock_levels
-- are the truth, products.shelf_qty / store_qty / stock_quantity are totals
-- derived from them, pos_stock_apply is the single door, and a trigger refuses
-- a direct authenticated write to products.stock_quantity while translating a
-- legacy writer's delta into a batch movement. What 967 did NOT do, by its own
-- record, is the per-path matrix: nothing proved each of the twelve writers
-- walks through the door. Worse, three of them cannot survive 967 unchanged:
--   * cashier_return_undo inserts a ledger row with kind 'return_undo', which
--     967's kind check does not allow — the undo fails outright.
--   * _pos_void_core and cashier_return_sale both UPDATE products AND insert
--     their own ledger row. After 967 the trigger writes a second row for the
--     same movement, so the ledger books the restore twice.
-- This migration is that matrix, in code: every one of the twelve writers now
-- calls pos_stock_apply, and the manual ledger rows that would double-book are
-- gone. The trigger stays as the safety net for any path this migration did
-- not rewire; it is no longer any writer's primary path.
--
-- The twelve, checked for a later DROP at master (pharmacy_import_drug is
-- dropped by 435_pharmacy_purge.sql:629; auto_sync_product_inventory only ever
-- wrote product_inventory and goes with that table in 969):
--   1. _price_order_line        (234)  sale decrement      -> pos_stock_apply 'sale'
--   2. _pos_void_core           (442)  void restore        -> pos_stock_apply 'void_restore'
--   3. _finalize_order_cancel   (601)  cancel restock      -> pos_stock_apply 'return'
--   4. adjust_stock             (617)  absolute (count)    -> pos_stock_apply 'count'
--   5. set_stock_absolute       (617)  absolute (count)    -> pos_stock_apply 'count'
--   6. admin_upsert_product     (356)  absolute (count)    -> pos_stock_apply 'count'
--   7. cashier_add_product      (632)  product INSERT      -> no change (967 opening trigger)
--   8. cashier_return_sale      (856)  return restore      -> pos_stock_apply 'return'
--   9. cashier_return_undo      (856)  undo re-take        -> pos_stock_apply 'sale'
--  10. cashier_sync_push        (837)  sale + stock_count  -> pos_stock_apply 'sale'/'count'
--  11. staff_create_walk_in_sale(442)  sale decrement      -> pos_stock_apply 'sale'
--  12. merchant_apply_preset    (446)  preset INSERT NULL  -> no change (untracked)
--
-- Table that keeps stock_quantity: public.products. It is the single table
-- holding it after this migration; no new stock table is added, and
-- product_inventory is deliberately untouched here (migration 969, the lane's).
--
-- Two extensions to the lane's interface, both backward-compatible (optional
-- parameters, existing calls unchanged):
--   * pos_stock_apply / _pos_stock_consume / _pos_stock_raise gain
--     p_sale_id (uuid, DEFAULT NULL). The void and the walk-in sale need their
--     move rows linked to the sale: _pos_void_core restores by reading
--     pos_stock_moves WHERE sale_id = <the voided sale>. Without it, a void
--     after this migration would restore nothing. The old signatures are
--     dropped and recreated with the new one (a defaulted parameter cannot
--     replace a signature in place).
--   * pos_stock_apply gains op 'void_restore' (a raise that books kind
--     'void_restore', already in 967's allowed kind list). A void is not a
--     customer return; the ledger keeps its own kind.
-- No second stock/restock path is invented: every restock here is a
-- pos_stock_apply call.
--
-- Guard, extended (scope 3): 967's trigger fires only on UPDATE OF
-- stock_quantity, so a direct client write to shelf_qty or store_qty would
-- not have been refused. The trigger below fires on all three totals.
-- INSERT is still not refused: the merchant dashboard legitimately creates a
-- product with an opening quantity, and the AFTER INSERT trigger accounts it.
--
-- Untracked products (stock_quantity NULL): pos_stock_apply refuses them
-- (STOCK_NOT_TRACKED), which is correct for a decrement or a restore. The four
-- writers that SET an absolute level (adjust_stock, set_stock_absolute,
-- admin_upsert_product, cashier_sync_push stock_count) keep a direct UPDATE
-- for the untracked case only: that is the transition that makes a product
-- tracked, and the 967 trigger opens its first batch for it. That UPDATE is
-- the only direct stock write left in these twelve functions, and it is
-- labelled in place.
--
-- No BEGIN/COMMIT (repo lint). No product_inventory change (969 owns it).



-- The old signatures go first: a defaulted parameter cannot replace a
-- signature in place, and leaving both would leave two pos_stock_apply
-- functions for callers to resolve between.
DROP FUNCTION IF EXISTS public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid);
DROP FUNCTION IF EXISTS public._pos_stock_consume(uuid, numeric, text, text, text);
DROP FUNCTION IF EXISTS public._pos_stock_raise(uuid, numeric, text, text, bigint, text, text);


CREATE OR REPLACE FUNCTION public._pos_stock_consume(
  p_product_id uuid,
  p_qty numeric,
  p_kind text,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_sale_id uuid DEFAULT NULL
) RETURNS numeric
LANGUAGE plpgsql
AS $function$
DECLARE
  v_need numeric := p_qty;
  v_take numeric;
  v_left numeric;
  v_row record;
  v_merchant uuid;
  v_shortfall numeric := 0;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN 0;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  FOR v_row IN
    SELECT l.batch_id, l.place, l.qty
      FROM public.pos_stock_levels l
      JOIN public.pos_stock_batches b ON b.id = l.batch_id
     WHERE l.product_id = p_product_id
       AND l.qty > 0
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
    INSERT INTO public.pos_stock_moves
      (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by, sale_id)
    VALUES (v_merchant, p_product_id, v_row.batch_id, v_row.place, p_kind,
            -v_take, p_reason, p_note, auth.uid(), p_sale_id);
    v_need := v_need - v_take;
  END LOOP;

  IF v_need > 0 THEN
    -- The guarded UPDATE that called us already proved stock_quantity >= qty, so
    -- this only happens if the levels drifted from the total. Never block a sale
    -- that the till has already taken money for; record the gap instead.
    v_shortfall := v_need;
    INSERT INTO public.pos_stock_moves
      (merchant_id, product_id, kind, qty, reason, note, created_by, sale_id)
    VALUES (v_merchant, p_product_id, p_kind, 0, p_reason,
            format('shortfall %s: levels had %s of %s', v_shortfall, p_qty - v_shortfall, p_qty),
            auth.uid(), p_sale_id);
  END IF;

  RETURN p_qty - v_need;
END;
$function$;

CREATE OR REPLACE FUNCTION public._pos_stock_raise(
  p_product_id uuid,
  p_qty numeric,
  p_place text,
  p_kind text,
  p_batch_id bigint DEFAULT NULL,
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_sale_id uuid DEFAULT NULL
) RETURNS bigint
LANGUAGE plpgsql
AS $function$
DECLARE
  v_batch_id bigint := p_batch_id;
  v_place text := COALESCE(p_place, 'shelf');
  v_merchant uuid;
BEGIN
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RETURN NULL;
  END IF;
  IF v_place NOT IN ('shelf','store') THEN
    RAISE EXCEPTION 'BAD_PLACE: %', v_place;
  END IF;

  SELECT p.merchant_id INTO v_merchant FROM public.products p WHERE p.id = p_product_id;

  IF v_batch_id IS NULL THEN
    v_batch_id := public._pos_stock_batch_for_increment(p_product_id);
  ELSIF NOT EXISTS (SELECT 1 FROM public.pos_stock_batches b
                     WHERE b.id = v_batch_id AND b.product_id = p_product_id) THEN
    RAISE EXCEPTION 'BATCH_NOT_FOR_PRODUCT: % is not a batch of %', v_batch_id, p_product_id;
  END IF;

  INSERT INTO public.pos_stock_levels (batch_id, product_id, place, qty)
  VALUES (v_batch_id, p_product_id, v_place, p_qty)
  ON CONFLICT (batch_id, place) DO UPDATE
    SET qty = public.pos_stock_levels.qty + EXCLUDED.qty, updated_at = now();

  INSERT INTO public.pos_stock_moves
    (merchant_id, product_id, batch_id, place, kind, qty, reason, note, created_by, sale_id)
  VALUES (v_merchant, p_product_id, v_batch_id, v_place, p_kind, p_qty, p_reason, p_note, auth.uid(), p_sale_id);

  RETURN v_batch_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.pos_stock_apply(
  p_merchant_id uuid,
  p_product_id uuid,
  p_op text,                      -- 'sale','receive','move','count','write_off','return','return_supplier','restock'
  p_qty numeric,
  p_place text DEFAULT NULL,      -- shelf|store, where the quantity lands (or comes from for 'move')
  p_batch_id bigint DEFAULT NULL,
  p_from_place text DEFAULT NULL, -- 'move' only
  p_reason text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_production_date date DEFAULT NULL,
  p_expiry_date date DEFAULT NULL,
  p_unit_cost numeric DEFAULT NULL,
  p_batch_no text DEFAULT NULL,
  p_receipt_id bigint DEFAULT NULL,
  p_client_op_id uuid DEFAULT NULL,
  p_sale_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_product public.products%ROWTYPE;
  v_batch bigint := p_batch_id;
  v_batch_before numeric;
  v_prev_ctx text := COALESCE(current_setting('pos.stock_ctx', true), '');
  v_result jsonb;
BEGIN
  IF v_uid IS NULL AND current_user IN ('authenticated','anon') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_product FROM public.products WHERE id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PRODUCT_NOT_FOUND');
  END IF;
  IF v_product.merchant_id IS DISTINCT FROM p_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WRONG_MERCHANT');
  END IF;
  -- A client call is authorised here; a call from inside a definer function was
  -- already authorised by that function, and current_user proves which one it is.
  IF current_user IN ('authenticated','anon')
     AND NOT (public.is_merchant_owner(p_merchant_id) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_product.stock_quantity IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'STOCK_NOT_TRACKED');
  END IF;

  -- Idempotency for the offline queue: the same client op twice must not move
  -- stock twice. pos_stock_moves already carries the unique key.
  IF p_client_op_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.pos_stock_ops o
        WHERE o.merchant_id = p_merchant_id AND o.client_op_id = p_client_op_id) THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_APPLIED');
  END IF;

  PERFORM set_config('pos.stock_ctx', 'apply', true);

  IF p_op = 'receive' THEN
    -- A receipt line: a new batch with its own dates and cost.
    INSERT INTO public.pos_stock_batches
      (merchant_id, product_id, receipt_id, batch_no, production_date, expiry_date, unit_cost, created_by)
    VALUES (p_merchant_id, p_product_id, p_receipt_id, p_batch_no,
            p_production_date, p_expiry_date, p_unit_cost, v_uid)
    RETURNING id INTO v_batch;
    PERFORM public._pos_stock_raise(p_product_id, p_qty, COALESCE(p_place,'store'),
                                    'receive', v_batch, p_reason, p_note, p_sale_id);
    IF p_expiry_date IS NOT NULL AND NOT v_product.tracks_expiry THEN
      UPDATE public.products SET tracks_expiry = true WHERE id = p_product_id;
    END IF;

  ELSIF p_op = 'move' THEN
    PERFORM public._pos_stock_move_place(v_batch, p_qty,
              COALESCE(p_from_place,'store'), COALESCE(p_place,'shelf'), p_note);

  ELSIF p_op = 'count' THEN
    -- The counted number is absolute for the whole product; the difference is
    -- written with who and why, which is what a count correction has to say.
    IF p_reason IS NULL THEN
      PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);
      RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
    END IF;
    v_batch_before := COALESCE(v_product.shelf_qty,0) + COALESCE(v_product.store_qty,0);
    IF p_qty > v_batch_before THEN
      PERFORM public._pos_stock_raise(p_product_id, p_qty - v_batch_before,
                                      COALESCE(p_place,'shelf'), 'count_adjustment', v_batch, p_reason, p_note, p_sale_id);
    ELSIF p_qty < v_batch_before THEN
      PERFORM public._pos_stock_consume(p_product_id, v_batch_before - p_qty,
                                        'count_adjustment', p_reason, p_note, p_sale_id);
    END IF;

  ELSIF p_op = 'write_off' OR p_op = 'return_supplier' THEN
    PERFORM public._pos_stock_consume(p_product_id, p_qty, p_op, p_reason, p_note, p_sale_id);

  ELSIF p_op = 'sale' THEN
    PERFORM public._pos_stock_consume(p_product_id, p_qty, 'sale', p_reason, p_note, p_sale_id);

  ELSIF p_op IN ('restock','return') THEN
    PERFORM public._pos_stock_raise(p_product_id, p_qty, COALESCE(p_place,'shelf'),
                                    p_op, v_batch, p_reason, p_note, p_sale_id);

  ELSIF p_op = 'void_restore' THEN
    -- A voided sale puts its units back: same raise as a return, but the
    -- ledger keeps the void's own kind (it is in 967's allowed list).
    PERFORM public._pos_stock_raise(p_product_id, p_qty, COALESCE(p_place,'shelf'),
                                    'void_restore', v_batch, p_reason, p_note, p_sale_id);

  ELSE
    PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_OP');
  END IF;

  IF p_client_op_id IS NOT NULL THEN
    INSERT INTO public.pos_stock_ops (merchant_id, client_op_id, product_id, op, applied_by)
    VALUES (p_merchant_id, p_client_op_id, p_product_id, p_op, v_uid)
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  END IF;

  PERFORM public._pos_stock_write_totals(p_product_id);
  PERFORM set_config('pos.stock_ctx', v_prev_ctx, true);

  SELECT jsonb_build_object(
           'ok', true,
           'shelf', p2.shelf_qty,
           'store', p2.store_qty,
           'stock_quantity', p2.stock_quantity,
           'batch_id', v_batch)
    INTO v_result
    FROM public.products p2 WHERE p2.id = p_product_id;
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public._price_order_line(p_merchant_id uuid, p_item jsonb, p_decrement_stock boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product public.products%ROWTYPE;
  v_qty int;
  v_unit_price numeric;
  v_modifiers jsonb := '[]'::jsonb;
  v_modifier_id text;
  v_modifier record;
  v_selected_groups uuid[] := '{}'::uuid[];
  v_group record;
  v_stock_decremented boolean := false;
BEGIN
  v_qty := coalesce((p_item->>'quantity')::int, 0);
  IF v_qty < 1 OR v_qty > 50 THEN
    RAISE EXCEPTION 'INVALID_QUANTITY';
  END IF;

  SELECT * INTO v_product FROM public.products
   WHERE id = (p_item->>'product_id')::uuid AND merchant_id = p_merchant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND %', p_item->>'product_id';
  END IF;
  IF v_product.is_available IS NOT TRUE THEN
    RAISE EXCEPTION 'PRODUCT_UNAVAILABLE %', coalesce(v_product.name_ar, v_product.name);
  END IF;
  IF p_decrement_stock AND v_product.stock_quantity IS NOT NULL THEN
    -- 1000: the sale goes through pos_stock_apply (the single door). The product
    -- row is locked above (FOR UPDATE), so this check and the consume below are
    -- atomic: nothing can move this product's stock between them.
    IF v_product.stock_quantity < v_qty THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK %', coalesce(v_product.name_ar, v_product.name);
    END IF;
    PERFORM public.pos_stock_apply(
      p_merchant_id => p_merchant_id, p_product_id => v_product.id,
      p_op => 'sale', p_qty => v_qty,
      p_reason => 'sale', p_note => 'order line');
    v_stock_decremented := true;
  END IF;

  -- Modifier pricing + group rules (226/229): options must belong to
  -- this product's groups; required groups need a pick; max_selections
  -- is enforced; duplicate option ids are deduped.
  v_unit_price := v_product.price;
  IF p_item ? 'modifier_option_ids'
     AND jsonb_typeof(p_item->'modifier_option_ids') = 'array' THEN
    IF jsonb_array_length(p_item->'modifier_option_ids') > 20 THEN
      RAISE EXCEPTION 'TOO_MANY_MODIFIERS';
    END IF;
    FOR v_modifier_id IN SELECT DISTINCT value #>> '{}' FROM jsonb_array_elements(p_item->'modifier_option_ids')
    LOOP
      SELECT o.id, coalesce(o.name_ar, o.name) AS display_name, o.price_adjustment, g.id AS group_id
        INTO v_modifier
        FROM public.product_modifier_options o
        JOIN public.product_modifier_groups g ON g.id = o.group_id
       WHERE o.id = v_modifier_id::uuid
         AND g.product_id = v_product.id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'INVALID_MODIFIER %', v_modifier_id;
      END IF;
      v_selected_groups := v_selected_groups || v_modifier.group_id;
      v_unit_price := v_unit_price + coalesce(v_modifier.price_adjustment, 0);
      v_modifiers := v_modifiers || jsonb_build_object(
        'option_id', v_modifier.id,
        'name', v_modifier.display_name,
        'price_adjustment', coalesce(v_modifier.price_adjustment, 0)
      );
    END LOOP;
  END IF;

  FOR v_group IN
    SELECT g.id, coalesce(g.name_ar, g.name) AS gname, g.is_required,
           g.max_selections,
           (SELECT count(*) FROM unnest(v_selected_groups) AS s(gid)
             WHERE s.gid = g.id) AS picked
      FROM public.product_modifier_groups g
     WHERE g.product_id = v_product.id
  LOOP
    IF v_group.is_required AND v_group.picked = 0 THEN
      RAISE EXCEPTION 'REQUIRED_MODIFIER_MISSING %', v_group.gname;
    END IF;
    IF coalesce(v_group.max_selections, 0) > 0
       AND v_group.picked > v_group.max_selections THEN
      RAISE EXCEPTION 'MODIFIER_MAX_EXCEEDED %', v_group.gname;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'product_id', v_product.id,
    'product_name', coalesce(v_product.name_ar, v_product.name),
    'name', v_product.name,
    'name_ar', v_product.name_ar,
    'quantity', v_qty,
    'unit_price', v_unit_price,
    'total_price', v_unit_price * v_qty,
    'modifiers', v_modifiers,
    'stock_decremented', v_stock_decremented
  );
END;
$function$
;

CREATE FUNCTION public._pos_void_core(p_sale_id uuid, p_reason text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.pos_sales%ROWTYPE;
  v_move record;
  v_line jsonb;
BEGIN
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'sale not found';
  END IF;
  IF v_sale.voided_at IS NOT NULL OR v_sale.status = 'voided' THEN
    RAISE EXCEPTION 'sale already voided';
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(v_sale.staff_id::text, 442002));
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    -- Staff sale: the sale's OWN moves are authoritative (#251/S3).
    -- Untracked lines decremented nothing and recorded no move, so
    -- nothing is restored for them -- their stamped stock_applied is 0.
    FOR v_move IN
      SELECT m.product_id, -sum(m.qty) AS restore_qty
        FROM public.pos_stock_moves m
       WHERE m.sale_id = p_sale_id AND m.kind = 'sale' AND m.product_id IS NOT NULL
       GROUP BY m.product_id
    LOOP
      -- 1000: the restore goes through pos_stock_apply (the single door). It
      -- writes the ledger row itself (kind 'void_restore', linked to this
      -- sale), so the manual INSERT is gone: keeping both would book the
      -- restore twice.
      PERFORM public.pos_stock_apply(
        p_merchant_id => v_sale.merchant_id, p_product_id => v_move.product_id,
        p_op => 'void_restore', p_qty => v_move.restore_qty,
        p_place => 'shelf', p_reason => 'void', p_note => 'void ' || p_sale_id,
        p_sale_id => p_sale_id);
    END LOOP;
  ELSE
    -- Genuinely legacy sale (staff_id NULL, 365 semantics): restore the
    -- line's stamped stock_applied (clamped) decrement, merchant-scoped,
    -- tracked stock only.
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_sale.items) LOOP
      -- 1000: the restore goes through pos_stock_apply (the single door).
      PERFORM public.pos_stock_apply(
        p_merchant_id => v_sale.merchant_id,
        p_product_id => (v_line->>'product_id')::uuid,
        p_op => 'void_restore',
        p_qty => COALESCE((v_line->>'stock_applied')::numeric,
                          (v_line->>'qty')::numeric),
        p_place => 'shelf', p_reason => 'void', p_note => 'void ' || p_sale_id,
        p_sale_id => p_sale_id);
    END LOOP;
  END IF;
  -- Reverse the still-open platform commission posting, if any.
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE reference_type = 'pos_sale'
     AND reference_id = v_sale.id
     AND status = 'computed';
  -- Reverse deferred charges with explicit reversal rows (idempotent).
  INSERT INTO public.pos_debt_ledger
    (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
  SELECT d.merchant_id, d.customer_id, d.sale_id,
         md5('void-reversal:' || d.id::text)::uuid,
         'reversal', d.amount, 'عكس مديونية لإلغاء العملية', p_actor
    FROM public.pos_debt_ledger d
   WHERE d.sale_id = p_sale_id AND d.kind = 'charge'
     AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                      WHERE r.sale_id = d.sale_id AND r.kind = 'reversal')
  ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  UPDATE public.pos_sales
     SET voided_at = now(), voided_by = p_actor,
         void_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
         status = 'voided', updated_at = now()
   WHERE id = v_sale.id;
  RETURN jsonb_build_object('id', p_sale_id, 'voided', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_restock record;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  if p_restock and v_order.stock_decremented then
    -- 1000: the restock goes through pos_stock_apply (the single door), one
    -- call per product, op 'return' with the cancel as the reason. This is
    -- the lane's door, not a second restock path: the units go back on the
    -- shelf in their batch, and the ledger says the cancel put them there.
    -- The merchant comes from the product itself, so the call can never
    -- disagree with the row it restocks. Untracked products (NULL) are
    -- skipped by the query, exactly as the old UPDATE skipped them.
    for v_restock in
      select p.merchant_id, oi.product_id, sum(oi.quantity) as qty
        from public.order_items oi
        join public.products p on p.id = oi.product_id
       where oi.order_id = p_order_id
         and p.stock_quantity is not null
       group by p.merchant_id, oi.product_id
    loop
      perform public.pos_stock_apply(
        p_merchant_id => v_restock.merchant_id,
        p_product_id => v_restock.product_id,
        p_op => 'return', p_qty => v_restock.qty,
        p_place => 'shelf', p_reason => 'order_cancel',
        p_note => 'cancel ' || p_order_id::text);
    end loop;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_order.total_amount,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$
;

CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
  v_tracked integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_inv FROM public.product_inventory
   WHERE product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
    IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    INSERT INTO public.product_inventory
      (product_id, merchant_id, stock_quantity, reserved_quantity,
       low_stock_threshold, is_in_stock)
    VALUES (p_product_id, v_merchant, GREATEST(p_delta, 0), 0,
      COALESCE(p_low_stock_threshold, 10), GREATEST(p_delta, 0) > 0)
    -- Two concurrent first-adjusts can both take the NOT FOUND branch and
    -- both INSERT; without ON CONFLICT the loser dies with a unique
    -- violation on product_id. On conflict, apply this delta on top of
    -- the row the winner just inserted instead of failing.
    ON CONFLICT (product_id) DO UPDATE SET
      stock_quantity = GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
      is_in_stock = (GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0) > 0)
    RETURNING * INTO v_inv;
  ELSE
    IF NOT public._is_merchant_owner_only(v_inv.merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    UPDATE public.product_inventory SET
      stock_quantity = GREATEST(stock_quantity + p_delta, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, low_stock_threshold),
      is_in_stock = (GREATEST(stock_quantity + p_delta, 0) > 0)
     WHERE product_id = p_product_id
    RETURNING * INTO v_inv;
  END IF;
  -- 1000: products.stock_quantity is a total derived from the batch levels,
  -- so it is set through pos_stock_apply (op 'count': the absolute total),
  -- not by copying the inventory row. An untracked product (NULL) cannot go
  -- through pos_stock_apply, so it is set directly and the 967 trigger opens
  -- its first batch. product_inventory itself is untouched here; it goes
  -- with migration 969.
  SELECT stock_quantity INTO v_tracked FROM public.products WHERE id = p_product_id;
  IF v_tracked IS NOT NULL THEN
    PERFORM public.pos_stock_apply(
      p_merchant_id => v_inv.merchant_id, p_product_id => p_product_id,
      p_op => 'count', p_qty => v_inv.stock_quantity,
      p_reason => 'adjust_stock');
  ELSE
    UPDATE public.products SET stock_quantity = v_inv.stock_quantity
     WHERE id = p_product_id;
  END IF;
  UPDATE public.products SET is_available = v_inv.is_in_stock
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_inv.stock_quantity,
    'is_in_stock', v_inv.is_in_stock);
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
  v_qty int := GREATEST(p_quantity, 0);
  v_tracked integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  INSERT INTO public.product_inventory
    (product_id, merchant_id, stock_quantity, reserved_quantity,
     low_stock_threshold, is_in_stock)
  VALUES (p_product_id, v_merchant, v_qty, 0,
    COALESCE(p_low_stock_threshold, 10), v_qty > 0)
  ON CONFLICT (product_id) DO UPDATE SET
    stock_quantity = EXCLUDED.stock_quantity,
    low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
    is_in_stock = EXCLUDED.is_in_stock
  RETURNING * INTO v_inv;
  -- 1000: see adjust_stock above — the absolute total goes through
  -- pos_stock_apply (op 'count'); an untracked product is set directly and
  -- the 967 trigger opens its first batch.
  SELECT stock_quantity INTO v_tracked FROM public.products WHERE id = p_product_id;
  IF v_tracked IS NOT NULL THEN
    PERFORM public.pos_stock_apply(
      p_merchant_id => v_merchant, p_product_id => p_product_id,
      p_op => 'count', p_qty => v_qty, p_reason => 'set_stock_absolute');
  ELSE
    UPDATE public.products SET stock_quantity = v_qty WHERE id = p_product_id;
  END IF;
  UPDATE public.products SET is_available = (v_qty > 0)
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_qty,
    'is_in_stock', v_qty > 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true, p_stock_quantity integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product_id uuid;
  v_stock integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege';
  END IF;

  IF p_merchant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = p_merchant_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'merchant_not_found');
  END IF;

  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'outside_region_scope');
  END IF;

  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'name_required');
  END IF;

  IF p_id IS NOT NULL THEN
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    v_product_id := p_id;
    -- 1000: the stock level is set through pos_stock_apply (op 'count': the
    -- absolute total), not by writing the total directly. An untracked
    -- product (stock_quantity NULL) cannot go through pos_stock_apply, so it
    -- is set directly and the 967 trigger opens its first batch.
    SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_id FOR UPDATE;
    IF v_stock IS NOT NULL THEN
      PERFORM public.pos_stock_apply(
        p_merchant_id => p_merchant_id, p_product_id => p_id,
        p_op => 'count', p_qty => COALESCE(p_stock_quantity, 0),
        p_reason => 'admin_upsert_product');
    ELSE
      UPDATE public.products SET stock_quantity = COALESCE(p_stock_quantity, 0)
       WHERE id = p_id;
    END IF;
  ELSE
    INSERT INTO public.products (
      merchant_id, name, description, price, compare_at_price,
      category, image_url, is_available, stock_quantity
    ) VALUES (
      p_merchant_id, p_name, p_description, COALESCE(p_price, 0),
      p_compare_at_price, p_category, p_image_url,
      COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)
    )
    RETURNING id INTO v_product_id;
  END IF;

  INSERT INTO public.product_inventory (
    product_id, merchant_id, stock_quantity, is_in_stock, updated_at
  ) VALUES (
    v_product_id, p_merchant_id, COALESCE(p_stock_quantity, 0),
    COALESCE(p_stock_quantity, 0) > 0, NOW()
  )
  ON CONFLICT (product_id) DO UPDATE
    SET stock_quantity = EXCLUDED.stock_quantity,
        is_in_stock = EXCLUDED.stock_quantity > 0,
        updated_at = NOW();

  PERFORM public.write_audit(
    'ADMIN_PRODUCT_UPSERT', 'products', v_product_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'merchant_id', p_merchant_id::text));

  RETURN jsonb_build_object(
    'success', true,
    'product_id', v_product_id::text,
    'merchant_id', p_merchant_id::text
  );
END;
$function$;

CREATE FUNCTION public.cashier_return_sale(p_merchant_id uuid, p_sale_ref text, p_lines jsonb,
                                           p_reason text DEFAULT NULL, p_client_op_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_el jsonb; v_idx int; v_qty numeric; v_seen int[] := '{}';
  v_item jsonb; v_q numeric; v_n numeric; v_cprev numeric; v_amt numeric;
  v_applied numeric; v_restore numeric; v_prod uuid;
  v_plan jsonb := '[]'::jsonb; v_row jsonb;
  v_res jsonb;
  v_total numeric := 0;
  v_t numeric; v_rprev numeric; v_rnew numeric;
  v_cash_pay numeric := 0; v_def_pay numeric := 0; v_has_pay boolean;
  v_cash numeric := 0; v_def numeric := 0; v_other numeric;
  v_open_debt numeric := 0;
  v_cstat text; v_flag boolean := false; v_comm numeric; v_msg text; v_pc_rate numeric;
  v_remaining jsonb;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF v_merchant.status IN ('suspended', 'rejected') OR EXISTS (
       SELECT 1 FROM public.users u WHERE u.id = v_merchant.owner_user_id
          AND u.account_status IN ('suspended', 'banned', 'deactivated')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_SUSPENDED');
  END IF;
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;

  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT'); END IF;
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'sale_id', v_ex.sale_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash,
      'refund_debt', v_ex.refund_debt, 'refund_other', v_ex.refund_other);
  END IF;

  SELECT * INTO v_sale FROM public.pos_sales
   WHERE merchant_id = p_merchant_id AND (id::text = p_sale_ref OR idempotency_key = p_sale_ref)
   ORDER BY (id::text = p_sale_ref) DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_NOT_FOUND'); END IF;
  IF v_sale.status = 'voided' THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_VOIDED'); END IF;
  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_TO_RETURN');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE merchant_id = p_merchant_id AND closed_at IS NULL ORDER BY opened_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_SHIFT'); END IF;

  v_t := v_sale.total_amount;
  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rprev FROM public.pos_returns r WHERE r.sale_id = v_sale.id;

  -- Validate and price every line first; nothing is written until all pass.
  FOR v_el IN SELECT * FROM jsonb_array_elements(p_lines) LOOP
    IF jsonb_typeof(v_el) <> 'object'
       OR COALESCE(v_el->>'line_index', '') !~ '^[0-9]{1,6}$'
       OR COALESCE(v_el->>'qty', '') !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY');
    END IF;
    v_idx := (v_el->>'line_index')::int;
    v_qty := (v_el->>'qty')::numeric;
    IF v_idx = ANY (v_seen) THEN RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_LINE', 'line_index', v_idx); END IF;
    v_seen := v_seen || v_idx;
    IF v_idx >= jsonb_array_length(v_sale.items) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx);
    END IF;
    v_item := v_sale.items -> v_idx;
    v_q := COALESCE(NULLIF(v_item->>'qty', '')::numeric, 0);
    IF v_q <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx); END IF;
    IF v_qty <= 0 OR (NOT COALESCE((v_item->>'is_weight_based')::boolean, false) AND v_qty <> trunc(v_qty)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY', 'line_index', v_idx);
    END IF;
    SELECT COALESCE(sum(rl.qty), 0) INTO v_cprev FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    IF v_qty > v_q - v_cprev THEN
      RETURN jsonb_build_object('ok', false, 'code', 'QTY_EXCEEDS_REFUNDABLE', 'line_index', v_idx,
                                'refundable_qty', v_q - v_cprev);
    END IF;
    v_n := public._pos_line_net(v_sale.items, v_t, v_idx);
    v_amt := round(v_n * (v_cprev + v_qty) / v_q, 2) - round(v_n * v_cprev / v_q, 2);
    v_prod := NULLIF(v_item->>'product_id', '')::uuid;
    v_applied := COALESCE(NULLIF(v_item->>'stock_applied', '')::numeric, v_q);
    v_restore := round(v_applied * (v_cprev + v_qty) / v_q, 0) - round(v_applied * v_cprev / v_q, 0);
    v_total := v_total + v_amt;
    v_plan := v_plan || jsonb_build_object('line_index', v_idx, 'name', v_item->>'name', 'qty', v_qty,
                                            'amount', v_amt, 'product_id', v_prod, 'restore', GREATEST(v_restore, 0));
  END LOOP;
  IF v_total <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE'); END IF;
  v_rnew := v_rprev + v_total;

  -- Split the refund by how the sale was paid, cumulatively so visits sum exactly.
  SELECT COALESCE(sum(p.amount) FILTER (WHERE p.method = 'cash'), 0),
         COALESCE(sum(p.amount) FILTER (WHERE p.method = 'deferred'), 0),
         count(*) > 0
    INTO v_cash_pay, v_def_pay, v_has_pay
    FROM public.pos_sale_payments p WHERE p.sale_id = v_sale.id;
  IF NOT v_has_pay THEN
    v_cash_pay := CASE WHEN v_sale.payment_method = 'cash' THEN v_t ELSE 0 END;
    v_def_pay := CASE WHEN v_sale.payment_method = 'deferred' THEN v_t ELSE 0 END;
  END IF;
  IF v_t > 0 THEN
    v_cash := round(v_rnew * v_cash_pay / v_t, 2) - round(v_rprev * v_cash_pay / v_t, 2);
    v_def := round(v_rnew * v_def_pay / v_t, 2) - round(v_rprev * v_def_pay / v_t, 2);
  END IF;
  IF v_def > 0 THEN
    IF v_sale.pos_customer_id IS NOT NULL THEN
      SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'reversal' THEN -d.amount ELSE 0 END), 0)
        INTO v_open_debt FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale.id;
    END IF;
    v_open_debt := GREATEST(v_open_debt, 0);
    IF v_def > v_open_debt THEN
      v_cash := v_cash + (v_def - v_open_debt);   -- debt already paid off: the customer is owed cash
      v_def := v_open_debt;
    END IF;
  END IF;
  v_other := v_total - v_cash - v_def;
  IF v_other < 0 THEN v_cash := v_cash + v_other; v_other := 0; END IF;

  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return', v_sale.id, v_shift.id, p_client_op_id,
          NULLIF(btrim(coalesce(p_reason, '')), ''), v_total, v_cash, v_def, v_other, v_uid);

  FOR v_row IN SELECT * FROM jsonb_array_elements(v_plan) LOOP
    v_restore := 0;
    IF NULLIF(v_row->>'product_id', '') IS NOT NULL AND (v_row->>'restore')::numeric > 0 THEN
      -- 1000: the restore goes through pos_stock_apply (the single door). It
      -- writes the ledger row itself (kind 'return', linked to this sale), so
      -- the manual INSERT is gone: keeping both would book the restore twice.
      v_res := public.pos_stock_apply(
        p_merchant_id => p_merchant_id,
        p_product_id => (v_row->>'product_id')::uuid,
        p_op => 'return', p_qty => (v_row->>'restore')::numeric,
        p_place => 'shelf', p_reason => 'return',
        p_note => 'مرتجع رقم ' || v_num, p_sale_id => v_sale.id);
      IF (v_res->>'ok')::boolean THEN
        v_restore := (v_row->>'restore')::numeric;
      END IF;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_sale.id, (v_row->>'line_index')::int, v_row->>'name', (v_row->>'qty')::numeric,
            (v_row->>'amount')::numeric, v_restore);
  END LOOP;

  IF v_def > 0 THEN
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-debt:' || v_id::text)::uuid,
            'reversal', v_def, 'مرتجع رقم ' || v_num, v_uid);
  END IF;

  v_cstat := public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew);
  IF v_cstat = 'settled' THEN
    SELECT commission_rate INTO v_pc_rate FROM public.platform_commissions
     WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id;
    v_comm := public.calculate_commission(v_total, v_pc_rate);
    v_msg := 'مرتجع رقم ' || v_num || ' بقيمة ' || trim(trailing '.' from trim(trailing '0' from v_total::text))
      || ' ج.م على عملية سبقت تسوية عمولتها مع المنصة. عمولة المنصة على هذا المبلغ ('
      || trim(trailing '.' from trim(trailing '0' from v_comm::text))
      || ' ج.م) خُصمت من قبل ولن تُرد تلقائياً. لا يترتب عليك أي مبلغ للمنصة بسبب هذا المرتجع. لاسترداد العمولة تواصل مع الدعم.';
    INSERT INTO public.pos_return_flags (merchant_id, return_id, kind, message_ar)
    VALUES (p_merchant_id, v_id, 'commission_settled', v_msg);
    v_flag := true;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('line_index', t.i - 1,
           'refundable_qty', (t.l->>'qty')::numeric - COALESCE((SELECT sum(rl.qty) FROM public.pos_return_lines rl
                                WHERE rl.sale_id = v_sale.id AND rl.line_index = t.i - 1), 0)) ORDER BY t.i), '[]'::jsonb)
    INTO v_remaining FROM jsonb_array_elements(v_sale.items) WITH ORDINALITY AS t(l, i);

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'sale_id', v_sale.id,
    'shop_name', v_merchant.name, 'sale_created_at', v_sale.created_at, 'created_at', now(),
    'reason', NULLIF(btrim(coalesce(p_reason, '')), ''),
    'total_refund', v_total, 'refund_cash', v_cash, 'refund_debt', v_def, 'refund_other', v_other,
    'lines', (SELECT jsonb_agg(jsonb_build_object('line_index', x->'line_index', 'name', x->'name',
                'qty', x->'qty', 'amount', x->'amount')) FROM jsonb_array_elements(v_plan) x),
    'remaining', v_remaining, 'commission_flag', v_flag,
    'returned_total', v_rnew, 'sale_total', v_t);
END;
$function$;

CREATE FUNCTION public.cashier_return_undo(p_merchant_id uuid, p_return_id uuid, p_client_op_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_r public.pos_returns%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_line record;
  v_rbefore numeric; v_rafter numeric;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;
  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return_undo' OR v_ex.undoes_return_id IS DISTINCT FROM p_return_id THEN
      RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
    END IF;
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'undoes_return_id', v_ex.undoes_return_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash);
  END IF;
  SELECT * INTO v_r FROM public.pos_returns WHERE id = p_return_id AND merchant_id = p_merchant_id FOR UPDATE;
  IF NOT FOUND OR v_r.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'RETURN_NOT_FOUND'); END IF;
  IF EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = v_r.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_UNDONE');
  END IF;
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = v_r.sale_id FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts WHERE id = v_r.shift_id FOR UPDATE;
  IF v_shift.closed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNDO_SHIFT_CLOSED');
  END IF;

  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rbefore FROM public.pos_returns r WHERE r.sale_id = v_sale.id;
  v_rafter := v_rbefore - v_r.total_refund;
  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, undoes_return_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return_undo', v_r.sale_id, v_r.shift_id, v_r.id, p_client_op_id,
          'إلغاء مرتجع رقم ' || v_r.number, -v_r.total_refund, -v_r.refund_cash, -v_r.refund_debt, -v_r.refund_other, v_uid);

  FOR v_line IN SELECT * FROM public.pos_return_lines WHERE return_id = v_r.id ORDER BY id LOOP
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_line.sale_id, v_line.line_index, v_line.name, -v_line.qty, -v_line.amount, -v_line.stock_restored);
    IF v_line.stock_restored > 0 THEN
      -- 1000: the re-take goes through pos_stock_apply (the single door),
      -- op 'sale'. The old manual row used kind 'return_undo', which migration
      -- 967 does not allow in the ledger; the undo is carried in the note.
      -- (The old code also floored the total at 0; the levels cannot go below
      -- 0 either, so the floor is preserved.)
      PERFORM public.pos_stock_apply(
        p_merchant_id => p_merchant_id,
        p_product_id => NULLIF(v_sale.items -> v_line.line_index ->> 'product_id', '')::uuid,
        p_op => 'sale', p_qty => v_line.stock_restored,
        p_reason => 'return_undo', p_note => 'إلغاء مرتجع رقم ' || v_r.number,
        p_sale_id => v_sale.id);
    END IF;
  END LOOP;

  IF v_r.refund_debt > 0 THEN
    -- the debt the return took off comes back as an ordinary charge; the reversal row stays as history
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-undo-debt:' || v_r.id::text)::uuid,
            'charge', v_r.refund_debt, 'إلغاء مرتجع رقم ' || v_r.number, v_uid);
  END IF;

  PERFORM public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter);
  UPDATE public.pos_return_flags SET undone_at = now() WHERE return_id = v_r.id AND undone_at IS NULL;

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'undoes_return_id', v_r.id,
    'total_refund', -v_r.total_refund, 'refund_cash', -v_r.refund_cash, 'refund_debt', -v_r.refund_debt,
    'refund_other', -v_r.refund_other, 'returned_total', v_rafter, 'sale_total', v_sale.total_amount);
END;
$function$;

CREATE OR REPLACE FUNCTION public.cashier_sync_push(p_merchant_id uuid, p_ops jsonb, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- 631: per-op flags and the quarantine list; body derived from the
  -- 615-reviewed definition.
  v_uid uuid := auth.uid();
  v_op jsonb;
  v_type text;
  v_op_id uuid;
  v_results jsonb := '[]'::jsonb;
  v_sale_id uuid;
  v_sale_status text;
  v_shift_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_item jsonb;
  v_pay jsonb;
  v_deferred numeric;
  v_prod uuid;
  v_qty numeric;
  v_old_price numeric;
  v_new_price numeric;
  v_pct numeric;
  v_lines jsonb;
  v_subtotal numeric;
  v_rate numeric;
  v_rate_missing boolean := false;
  v_missing jsonb := '[]'::jsonb;
  v_primary_method text;
  v_company uuid;
  v_server_price numeric;
  v_unit numeric;
  v_line_disc numeric;
  v_discount numeric;
  v_total numeric;
  v_applied numeric;
  v_prev_stock integer;
  v_idx integer;
  v_foreign boolean;
  v_cp boolean;
  v_line_repriced boolean;
  v_client_priced integer;
  v_repriced integer;
  v_server_total numeric;
  v_mismatch boolean;
  v_license_code text;
  v_cust uuid;
  v_inserted integer;
  -- 631: per-op permission state
  v_actor public.cashier_actor_t;
  v_flag text;
  v_perm jsonb;
  v_gross numeric;
  v_disc_total numeric;
  v_disc_pct numeric;
  v_has_return boolean;
BEGIN
  -- 631: 589's coarse owner-only gate is replaced by 471's actor choke
  -- point. Admins still never pass (471's _cashier_actor knows owner and
  -- staff only).
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 419 v2 (review #128): license state is computed ONCE per call and
  -- enforced per op below; recovery ops (sale_void, debt_payment) stay
  -- allowed while locked so a locked merchant can still reverse/collect.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    v_license_code := public.cashier_license_check(p_merchant_id);
    -- 631: the owner IS the owner. No actor call on this path, so 419's
    -- recovery ops keep working on a locked shop and no entitlement gate is
    -- added for the owner.
    v_actor.actor_kind := 'owner';
    v_actor.user_id := v_uid;
    v_actor.merchant_id := p_merchant_id;
  ELSE
    -- 631: staff path. The actor decides HERE (live staff row, live account,
    -- entitled shop, verified device) because 419's cashier_license_check
    -- refuses non-owners by design. No device, no staff ops.
    v_actor := public._cashier_actor(p_merchant_id, NULL, p_device_id, p_device_secret, false);
    IF v_actor.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
    v_license_code := NULL;
  END IF;
  IF jsonb_typeof(p_ops) <> 'array' THEN RAISE EXCEPTION 'ops must be an array'; END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;

  FOR v_op IN SELECT * FROM jsonb_array_elements(p_ops) LOOP
    v_type := v_op->>'type';
    v_op_id := (v_op->>'op_id')::uuid;
    -- 419 v2: while locked, refuse everything except the recovery ops;
    -- the refusal is THIS op's result, never a batch-level abort.
    IF v_license_code IS NOT NULL AND v_type NOT IN ('sale_void','debt_payment') THEN
      v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false, 'reason', v_license_code);
      CONTINUE;
    END IF;
    -- 631: the op's own flag. Owner flags are all-on by construction, so the
    -- owner path is unchanged.
    --
    -- A staff op that the till already carried out is NOT refused: a refusal
    -- cannot undo the cash in the drawer, it only makes the books disagree
    -- and leaves the op pending in the outbox (which would block the shift
    -- close). Such an op is ACCEPTED and QUARANTINED: it is written with
    -- perm_violation set to the flags the actor lacked, and the result comes
    -- back ok = true with the same list so the client marks it synced.
    -- Only ops with no external effect (a customer record, a stock count) are
    -- refused outright.
    v_perm := '[]'::jsonb;
    IF v_actor.actor_kind = 'staff' THEN
      v_flag := CASE v_type
                  WHEN 'customer'       THEN 'can_sell'
                  WHEN 'sale'           THEN 'can_sell'
                  WHEN 'sale_void'      THEN 'can_void'
                  WHEN 'debt_payment'   THEN 'can_sell'
                  WHEN 'stock_count'    THEN 'can_stock_count'
                  WHEN 'price_change'   THEN 'can_change_price'
                  WHEN 'bulk_price_pct' THEN 'can_change_price'
                  WHEN 'insurance_sale' THEN 'can_sell'
                  WHEN 'shift_open'     THEN 'can_close_shift'
                  ELSE NULL END;
      IF v_flag IS NOT NULL
         AND COALESCE((v_actor.flags ->> v_flag)::boolean, false) IS NOT TRUE THEN
        -- Nothing has happened yet for these three, so refuse them outright.
        IF v_type IN ('price_change', 'bulk_price_pct', 'stock_count') THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false, 'reason', 'PERM_' || v_flag);
          CONTINUE;
        END IF;
        v_perm := v_perm || to_jsonb(v_flag);
      END IF;
    END IF;
    BEGIN
      CASE v_type
      WHEN 'customer' THEN
        INSERT INTO public.pos_customers (merchant_id, client_op_id, name, phone, notes)
        VALUES (p_merchant_id, v_op_id, v_op->'payload'->>'name', v_op->'payload'->>'phone', v_op->'payload'->>'notes')
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
        -- #1327: accepted, never refused. pos_customers has no perm_violation
        -- column and does not need one; the audit row is the trace.
        IF NULLIF(v_perm, '[]'::jsonb) IS NOT NULL THEN
          PERFORM public._cashier_audit(v_actor, 'sync.customer_quarantined', 'pos_customer', v_op_id::text,
            jsonb_build_object('perm_violation', v_perm));
        END IF;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'shift_open' THEN
        v_shift_id := NULL;
        INSERT INTO public.pos_shifts (merchant_id, client_op_id, opened_by, opening_float, created_offline_at, perm_violation)
        VALUES (p_merchant_id, v_op_id, v_uid, COALESCE((v_op->'payload'->>'opening_float')::numeric, 0),
                (v_op->>'created_offline_at')::timestamptz, NULLIF(v_perm, '[]'::jsonb))
        ON CONFLICT (merchant_id, client_op_id) DO UPDATE
          SET opening_float = EXCLUDED.opening_float
          WHERE pos_shifts.closed_at IS NULL
            AND pos_shifts.opening_float IS DISTINCT FROM EXCLUDED.opening_float
        RETURNING id INTO v_shift_id;
        -- 837: the same till corrects its own opening float while the shift is
        -- still open (the first sale opens it at zero, the cashier then counts
        -- the drawer). DO NOTHING kept the first figure and answered ok, so the
        -- correction was lost without a word. A closed shift is never touched,
        -- and an unchanged float updates nothing.
        -- 420 (review #117b): on a duplicate, return the EXISTING shift id
        -- resolved by the same dedupe key, so a client that crashed before
        -- saving its local->server map recovers the mapping on retry.
        IF v_shift_id IS NULL THEN
          SELECT s.id INTO v_shift_id FROM public.pos_shifts s
           WHERE s.merchant_id = p_merchant_id AND s.client_op_id = v_op_id;
        END IF;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true, 'shift_id', v_shift_id,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'sale' THEN
        -- #36: reject any sale carrying a product id that belongs to another
        -- store; the stock writer below would otherwise decrement the foreign
        -- store's inventory. Unknown (deleted/offline-catalog) ids stay
        -- client-priced as before.
        v_foreign := false;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'items') LOOP
          v_prod := NULLIF(v_item->>'product_id','')::uuid;
          IF v_prod IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.products fp
             WHERE fp.id = v_prod AND fp.merchant_id <> p_merchant_id
          ) THEN
            v_foreign := true;
            EXIT;
          END IF;
        END LOOP;
        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;
        -- 420 (review #118): a deferred sale to a customer created OFFLINE
        -- references the customer op's client id; resolve it to the server
        -- id (the customer op always arrives earlier in this batch/order).
        v_cust := NULLIF(v_op->'payload'->>'customer_id','')::uuid;
        IF v_cust IS NOT NULL THEN
          SELECT c.id INTO v_cust FROM public.pos_customers c
           WHERE c.merchant_id = p_merchant_id
             AND (c.id = v_cust OR c.client_op_id = v_cust);
        END IF;
        -- Offline sale recorded as fact into the shared pos_sales table, but
        -- money is repriced SERVER-SIDE (review #26): any line whose
        -- product_id resolves is priced from public.products (through the
        -- shared _price_order_line helper for whole-number quantities), and
        -- commission is charged on the server total. Lines only the client
        -- could price (catalog-only offline drugs) are flagged client_priced
        -- and counted in the result for quarantine review.
        v_sale_id := NULL;
        v_lines := '[]'::jsonb;
        v_subtotal := 0;
        v_deferred := 0;
        v_primary_method := NULL;
        v_client_priced := 0;
        v_repriced := 0;
        v_gross := 0;
        v_disc_total := 0;
        v_has_return := false;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'items') LOOP
          v_prod := NULLIF(v_item->>'product_id','')::uuid;
          v_qty := (v_item->>'qty')::numeric;
          v_unit := NULL;
          v_cp := false;
          v_line_repriced := false;
          IF v_prod IS NOT NULL THEN
            SELECT p.price INTO v_server_price
              FROM public.products p
             WHERE p.id = v_prod AND p.merchant_id = p_merchant_id;
            IF FOUND THEN
              v_unit := v_server_price;
              IF v_qty = trunc(v_qty) AND v_qty BETWEEN 1 AND 50 THEN
                BEGIN
                  v_unit := (public._price_order_line(p_merchant_id,
                    jsonb_build_object('product_id', v_prod, 'quantity', v_qty::int),
                    false)->>'unit_price')::numeric;
                EXCEPTION WHEN OTHERS THEN
                  -- Delisted or edge product: fall back to its last known price.
                  v_unit := v_server_price;
                END;
              END IF;
              IF v_unit IS DISTINCT FROM (v_item->>'unit_price')::numeric THEN
                v_line_repriced := true;
                v_repriced := v_repriced + 1;
              END IF;
            END IF;
          END IF;
          IF v_unit IS NULL THEN
            -- Offline-only drug with no store product row: only the client
            -- could price it. Keep the claimed price, flag the line.
            v_unit := (v_item->>'unit_price')::numeric;
            v_cp := true;
            v_client_priced := v_client_priced + 1;
          END IF;
          v_line_disc := LEAST(GREATEST(COALESCE((v_item->>'discount_amount')::numeric, 0), 0),
                               v_unit * v_qty);
          v_lines := v_lines || jsonb_build_object(
            'product_id', v_prod,
            'drug_catalog_id', NULLIF(v_item->>'drug_catalog_id','')::uuid,
            'name', v_item->>'name',
            'qty', v_qty,
            'unit_price', v_unit,
            'discount', v_line_disc,
            'line_total', v_unit * v_qty - v_line_disc,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
            'client_priced', v_cp,
            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + (v_unit * v_qty - v_line_disc);
          v_gross := v_gross + (v_unit * v_qty);
          v_disc_total := v_disc_total + v_line_disc;
          IF v_qty < 0 THEN v_has_return := true; END IF;
        END LOOP;
        v_discount := LEAST(GREATEST(COALESCE((v_op->'payload'->>'discount_amount')::numeric, 0), 0),
                            v_subtotal);
        v_total := v_subtotal - v_discount;
        -- 631: the limits that live INSIDE a sale. A staff sale that already
        -- happened is never refused here; the missing flags are recorded on
        -- the row instead.
        IF v_actor.actor_kind = 'staff' THEN
          IF v_has_return AND COALESCE((v_actor.flags ->> 'can_return')::boolean, false) IS NOT TRUE THEN
            v_perm := v_perm || to_jsonb('can_return'::text);
          END IF;
          IF v_client_priced > 0 AND COALESCE((v_actor.flags ->> 'can_change_price')::boolean, false) IS NOT TRUE THEN
            v_perm := v_perm || to_jsonb('can_change_price'::text);
          END IF;
          v_disc_pct := CASE WHEN v_gross > 0 THEN (v_disc_total + v_discount) * 100 / v_gross ELSE 0 END;
          IF v_disc_pct > COALESCE((v_actor.flags ->> 'can_discount_pct')::integer, 0) THEN
            v_perm := v_perm || to_jsonb('can_discount_pct'::text);
          END IF;
        END IF;
        INSERT INTO public.pos_sales
          (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
           payment_method, customer_name, notes, idempotency_key,
           shift_id, pos_customer_id, created_offline_at, created_at,
           client_priced_lines, perm_violation)
        VALUES
          (p_merchant_id, v_uid, v_lines,
           v_subtotal, v_discount, v_total,
           COALESCE(v_op->'payload'->'payments'->0->>'method', 'cash'),
           v_op->'payload'->>'customer_name',
           v_op->'payload'->>'notes', v_op_id::text,
           NULLIF(v_op->'payload'->>'shift_id','')::uuid,
           v_cust,
           (v_op->>'created_offline_at')::timestamptz,
           now(),
           v_client_priced,
           NULLIF(v_perm, '[]'::jsonb))
        ON CONFLICT (merchant_id, idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
        RETURNING id INTO v_sale_id;
        IF v_sale_id IS NULL THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true, 'duplicate', true);
          CONTINUE;
        END IF;
        -- Stock: best-effort decrement for tracked products. The APPLIED
        -- (clamped) decrement goes into the move so جرد reconciles, and the
        -- line carries stock_applied so a later void can't over-restore
        -- (review #31).
        FOR v_idx, v_item IN SELECT (t.ord - 1), t.value
              FROM jsonb_array_elements(v_op->'payload'->'items') WITH ORDINALITY AS t(value, ord) LOOP
          v_prod := NULLIF(v_item->>'product_id','')::uuid;
          v_qty := (v_item->>'qty')::numeric;
          IF v_prod IS NOT NULL THEN
            SELECT p.stock_quantity INTO v_prev_stock FROM public.products p
             WHERE p.id = v_prod AND p.merchant_id = p_merchant_id
             FOR UPDATE OF p;
            IF v_prev_stock IS NOT NULL THEN
              v_applied := LEAST(v_prev_stock, v_qty);
              -- 1000: the decrement goes through pos_stock_apply (the single
              -- door). It writes the ledger row itself (kind 'sale'), so the
              -- manual INSERT is gone: keeping both would book the sale twice.
              -- The stock_applied stamp on the line is kept: the void reads it,
              -- not the ledger. No client_op_id is passed here: the sale op's
              -- own duplicate detection (the sale INSERT above) already skips
              -- a replay of this whole loop, and one op id cannot be reused
              -- across the op's several items.
              PERFORM public.pos_stock_apply(
                p_merchant_id => p_merchant_id, p_product_id => v_prod,
                p_op => 'sale', p_qty => v_qty,
                p_reason => 'sale', p_note => 'sync sale');
              -- (created_offline_at on the old manual row is not carried: the
              -- sale row itself carries it, and the lane's accountant does not
              -- take it.)
              -- #37: stamp ONLY this line's ordinal; matching by product id
              -- stamped every unmarked duplicate line with the first line's
              -- applied amount, over-restoring on void.
              UPDATE public.pos_sales s
                 SET items = (SELECT jsonb_agg(CASE WHEN (t.ord - 1) = v_idx
                                                    THEN l || jsonb_build_object('stock_applied', v_applied)
                                                    ELSE l END ORDER BY t.ord)
                                FROM jsonb_array_elements(s.items) WITH ORDINALITY AS t(l, ord))
               WHERE s.id = v_sale_id;
            END IF;
          END IF;
        END LOOP;
        FOR v_pay IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'payments') LOOP
          INSERT INTO public.pos_sale_payments (sale_id, method, amount)
          VALUES (v_sale_id, v_pay->>'method', (v_pay->>'amount')::numeric);
          IF v_pay->>'method' = 'deferred' THEN v_deferred := v_deferred + (v_pay->>'amount')::numeric; END IF;
        END LOOP;
        -- 420 v2 (review #129): ANY deferred amount without a resolved
        -- customer fails the whole op (omitted, null, blank, unknown or
        -- foreign reference alike) - the subtransaction rolls the sale,
        -- payments, stock moves and commission back, and the op stays
        -- queued instead of writing debtor-less money rows.
        IF v_deferred > 0 AND v_cust IS NULL THEN
          RAISE EXCEPTION 'CUSTOMER_UNRESOLVED';
        END IF;
        IF v_deferred > 0 THEN
          INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, kind, amount, created_by, created_offline_at)
          VALUES (p_merchant_id, v_cust,
                  v_sale_id, 'charge', v_deferred, v_uid, (v_op->>'created_offline_at')::timestamptz);
        END IF;
        -- Same commission posting as pos_create_sale, on the SERVER total.
        v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
        v_rate_missing := (v_rate IS NULL);
        IF v_rate_missing THEN
          -- No rule: do not fail the sale (it already happened at the till) and do not record 0%.
          -- The sale is listed in the result and audit-logged so the gap is visible and fixable.
          v_missing := v_missing || to_jsonb(v_sale_id);
          INSERT INTO public.audit_log (actor, actor_role, scope, action, resource, resource_id, after, reason)
          VALUES (v_uid,
                  COALESCE((SELECT u.role FROM public.users u WHERE u.id = v_uid), 'unknown'),
                  'GLOBAL',
                  'COMMISSION_MISSING',
                  'pos_sale',
                  v_sale_id::text,
                  jsonb_build_object('merchant_id', p_merchant_id, 'total', v_total),
                  'no active commission rule matched; commission row skipped, backfill manually (see migration 596 header)');
        ELSIF v_rate > 0 THEN
          INSERT INTO public.platform_commissions
            (member_id, reference_type, reference_id, gross_amount, commission_rate,
             commission_amount, net_amount, currency, status)
          VALUES (v_merchant.owner_user_id, 'pos_sale', v_sale_id,
                  v_total, v_rate,
                  public.calculate_commission(v_total, v_rate),
                  v_total - public.calculate_commission(v_total, v_rate),
                  'EGP', 'computed')
          ON CONFLICT (reference_type, reference_id) DO NOTHING;
        END IF;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'sale_id', v_sale_id, 'total', v_total,
          'repriced', v_repriced, 'client_priced', v_client_priced,
          'commission_missing', v_rate_missing,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'sale_void' THEN
        -- 631 (security finding): resolve by idempotency key with NO status filter, then
        -- branch. A replayed void (outbox resend after a dropped response)
        -- finds the already voided sale and answers ok, with no second void.
        SELECT id, status INTO v_sale_id, v_sale_status FROM public.pos_sales
         WHERE merchant_id = p_merchant_id AND idempotency_key = (v_op->'payload'->>'sale_op_id');
        IF v_sale_id IS NOT NULL AND v_sale_status = 'voided' THEN
          IF NULLIF(v_perm, '[]'::jsonb) IS NOT NULL THEN
            UPDATE public.pos_sales s
               SET perm_violation = (
                     SELECT jsonb_agg(DISTINCT f ORDER BY f)
                       FROM jsonb_array_elements(COALESCE(s.perm_violation, '[]'::jsonb) || v_perm) AS f)
             WHERE s.id = v_sale_id;
          END IF;
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true, 'sale_id', v_sale_id,
            'replayed', true, 'perm_violation', NULLIF(v_perm, '[]'::jsonb));
        ELSIF v_sale_id IS NOT NULL AND v_sale_status IS DISTINCT FROM 'completed' THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'SALE_STATE_UNSUPPORTED', 'perm_violation', NULLIF(v_perm, '[]'::jsonb));
        ELSIF v_sale_id IS NOT NULL THEN
          -- 631: pos_void_sale refuses merchant_staff identities by design
          -- (442: staff void through the mobile staff RPC). The sync lane
          -- calls the shared accounting core instead and quarantines the
          -- missing flag below; the owner path is unchanged.
          IF v_actor.actor_kind = 'staff' THEN
            PERFORM public._pos_void_core(v_sale_id, v_op->'payload'->>'reason', v_uid);
          ELSE
            PERFORM public.pos_void_sale(v_sale_id, v_op->'payload'->>'reason');
          END IF;
          -- #28: reverse أجل charges with explicit reversal entries (the old
          -- code flipped charges to payments, driving the balance negative).
          INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, kind, amount, note, created_by)
          SELECT d.merchant_id, d.customer_id, d.sale_id, 'reversal', d.amount,
                 'عكس مديونية لإلغاء العملية', v_uid
            FROM public.pos_debt_ledger d
           WHERE d.sale_id = v_sale_id AND d.kind = 'charge'
             AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                              WHERE r.sale_id = d.sale_id AND r.kind = 'reversal');
          -- #37: pos_void_sale now restores each line's stamped
          -- stock_applied amount itself, so no post-void correction here.
          INSERT INTO public.pos_stock_moves (merchant_id, kind, qty, note, created_by)
          VALUES (p_merchant_id, 'void_restore', 0, 'void of sale ' || v_sale_id::text, v_uid);
          -- 631: the reversal already happened on the till; the missing flag
          -- is recorded on the voided sale, never refused.
          IF NULLIF(v_perm, '[]'::jsonb) IS NOT NULL THEN
            -- #1330: MERGE with the sale's own list, never overwrite it.
            UPDATE public.pos_sales s
               SET perm_violation = (
                     SELECT jsonb_agg(DISTINCT f ORDER BY f)
                       FROM jsonb_array_elements(COALESCE(s.perm_violation, '[]'::jsonb) || v_perm) AS f)
             WHERE s.id = v_sale_id;
          END IF;
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true, 'sale_id', v_sale_id,
            'perm_violation', NULLIF(v_perm, '[]'::jsonb));
        ELSE
          -- #1341: a void whose sale cannot be resolved must NOT report
          -- success. The outbox would mark it done and the sale would stay on
          -- the books with no trace of the void. Report it and keep it in the
          -- outbox for a human; the missing flag is recorded in the audit log.
          IF NULLIF(v_perm, '[]'::jsonb) IS NOT NULL THEN
            PERFORM public._cashier_audit(v_actor, 'sync.sale_void_unresolved', 'pos_sale', v_op_id::text,
              jsonb_build_object('perm_violation', v_perm,
                                 'sale_op_id', v_op->'payload'->>'sale_op_id'));
          END IF;
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'SALE_NOT_FOUND', 'perm_violation', NULLIF(v_perm, '[]'::jsonb));
        END IF;
      WHEN 'debt_payment' THEN
        -- 420: same client-id resolution as the sale arm; a payment with no
        -- resolvable debtor fails and stays queued.
        v_cust := NULLIF(v_op->'payload'->>'customer_id','')::uuid;
        IF v_cust IS NOT NULL THEN
          SELECT c.id INTO v_cust FROM public.pos_customers c
           WHERE c.merchant_id = p_merchant_id
             AND (c.id = v_cust OR c.client_op_id = v_cust);
        END IF;
        IF v_cust IS NULL THEN
          RAISE EXCEPTION 'CUSTOMER_UNRESOLVED';
        END IF;
        INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, client_op_id, kind, amount, note, created_by, created_offline_at, perm_violation)
        VALUES (p_merchant_id, v_cust, v_op_id, 'payment',
                (v_op->'payload'->>'amount')::numeric, v_op->'payload'->>'note', v_uid,
                (v_op->>'created_offline_at')::timestamptz,
                NULLIF(v_perm, '[]'::jsonb))
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'stock_count' THEN
        v_prod := (v_op->'payload'->>'product_id')::uuid;
        v_qty := (v_op->'payload'->>'counted')::numeric;
        -- 1000: the count goes through pos_stock_apply (the single door), op
        -- 'count' with the counted total. It writes the ledger row itself
        -- (kind 'count_adjustment') and is idempotent on the client op id, so
        -- the manual INSERT and the UPDATE are gone. An untracked product
        -- cannot go through pos_stock_apply; it is set directly and the 967
        -- trigger opens its first batch.
        SELECT stock_quantity INTO v_prev_stock FROM public.products
         WHERE id = v_prod AND merchant_id = p_merchant_id;
        IF v_prev_stock IS NOT NULL THEN
          PERFORM public.pos_stock_apply(
            p_merchant_id => p_merchant_id, p_product_id => v_prod,
            p_op => 'count', p_qty => v_qty,
            p_reason => COALESCE(NULLIF(btrim(v_op->'payload'->>'note'), ''), 'stock_count'),
            p_note => v_op->'payload'->>'note',
            p_client_op_id => v_op_id);
        ELSE
          UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
           WHERE id = v_prod AND merchant_id = p_merchant_id;
        END IF;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true);
      WHEN 'price_change' THEN
        v_prod := (v_op->'payload'->>'product_id')::uuid;
        v_new_price := (v_op->'payload'->>'new_price')::numeric;
        SELECT price INTO v_old_price FROM public.products WHERE id = v_prod AND merchant_id = p_merchant_id;
        UPDATE public.products SET price = v_new_price, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;
        INSERT INTO public.pos_price_history (merchant_id, product_id, old_price, new_price, source, changed_by, perm_violation)
        VALUES (p_merchant_id, v_prod, v_old_price, v_new_price, COALESCE(v_op->'payload'->>'source','manual'), v_uid,
                NULLIF(v_perm, '[]'::jsonb));
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'bulk_price_pct' THEN
        v_pct := (v_op->'payload'->>'pct')::numeric;
        -- 615: dedupe on the client op id. One marker row (product_id NULL)
        -- per (merchant, op) sits under the partial unique index, so a resent
        -- or concurrently-delivered op conflicts on the marker and is
        -- reported duplicate without touching prices. The per-product history
        -- rows keep the op id too; the index only covers marker rows, so no
        -- history row is lost. A NULL op id never dedupes, matching the
        -- other op types.
        IF v_op_id IS NOT NULL THEN
          INSERT INTO public.pos_price_history (merchant_id, product_id, old_price, new_price, source, changed_by, client_op_id, perm_violation)
          VALUES (p_merchant_id, NULL, NULL, 0, 'bulk_pct', v_uid, v_op_id, NULLIF(v_perm, '[]'::jsonb))
          ON CONFLICT (merchant_id, client_op_id) WHERE client_op_id IS NOT NULL AND product_id IS NULL DO NOTHING;
          GET DIAGNOSTICS v_inserted = ROW_COUNT;
          IF v_inserted = 0 THEN
            v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true, 'duplicate', true);
            CONTINUE;
          END IF;
        END IF;
        INSERT INTO public.pos_price_history (merchant_id, product_id, old_price, new_price, source, changed_by, client_op_id, perm_violation)
        SELECT p_merchant_id, id, price, round(price * (1 + v_pct / 100), 2), 'bulk_pct', v_uid, v_op_id,
               NULLIF(v_perm, '[]'::jsonb)
          FROM public.products WHERE merchant_id = p_merchant_id AND is_available;
        UPDATE public.products
           SET price = round(price * (1 + v_pct / 100), 2), updated_at = now()
         WHERE merchant_id = p_merchant_id AND is_available;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      WHEN 'insurance_sale' THEN
        -- 631: an insured sale posts money the platform cannot verify; a
        -- staff actor without can_change_price has it quarantined, not
        -- refused (the sale already happened at the counter).
        IF v_actor.actor_kind = 'staff'
           AND COALESCE((v_actor.flags ->> 'can_change_price')::boolean, false) IS NOT TRUE THEN
          v_perm := v_perm || to_jsonb('can_change_price'::text);
        END IF;
        IF NOT public._cashier_has_pro(p_merchant_id) THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'PRO_REQUIRED');
          CONTINUE;
        END IF;
        -- Insured sale (تأمين): the insured part is billed to the company,
        -- the patient pays their share. Idempotent on the client op id.
        v_company := (v_op->'payload'->>'company_id')::uuid;
        v_sale_id := NULL;
        IF NULLIF(v_op->'payload'->>'sale_op_id','') IS NOT NULL THEN
          SELECT id INTO v_sale_id FROM public.pos_sales
           WHERE merchant_id = p_merchant_id
             AND idempotency_key = (v_op->'payload'->>'sale_op_id');
        END IF;
        -- Review #32: the shares are client-claimed and feed
        -- pos_insurance_statement. They must at least sum to the claimed
        -- total; otherwise the op is rejected.
        IF abs(COALESCE((v_op->'payload'->>'company_share')::numeric, 0)
             + COALESCE((v_op->'payload'->>'patient_share')::numeric, 0)
             - (v_op->'payload'->>'total')::numeric) > 0.01 THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'INSURANCE_SHARE_MISMATCH');
          CONTINUE;
        END IF;
        -- Review #32: when the linked sale resolved, compare the claimed
        -- total with the SERVER-repriced pos_sales total. A mismatch is
        -- quarantined (recorded with total_mismatch + the server total),
        -- same pattern as client_priced, never silently trusted.
        v_server_total := NULL;
        v_mismatch := false;
        IF v_sale_id IS NOT NULL THEN
          SELECT s.total_amount INTO v_server_total
            FROM public.pos_sales s WHERE s.id = v_sale_id;
          IF v_server_total IS NOT NULL
             AND abs(v_server_total - (v_op->'payload'->>'total')::numeric) > 0.01 THEN
            v_mismatch := true;
          END IF;
        END IF;
        INSERT INTO public.pos_insurance_sales
          (merchant_id, company_id, sale_id, client_op_id, member_name, member_card_no,
           total, company_share, patient_share, created_by, created_offline_at,
           server_total, total_mismatch, perm_violation)
        VALUES
          (p_merchant_id, v_company, v_sale_id, v_op_id,
           v_op->'payload'->>'member_name', v_op->'payload'->>'member_card_no',
           (v_op->'payload'->>'total')::numeric,
           (v_op->'payload'->>'company_share')::numeric,
           (v_op->'payload'->>'patient_share')::numeric,
           v_uid, (v_op->>'created_offline_at')::timestamptz,
           v_server_total, v_mismatch, NULLIF(v_perm, '[]'::jsonb))
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', true,
          'server_total', v_server_total, 'total_mismatch', v_mismatch,
          'perm_violation', NULLIF(v_perm, '[]'::jsonb));
      ELSE
        v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false, 'reason', 'UNKNOWN_OP');
      END CASE;
    EXCEPTION WHEN OTHERS THEN
      v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false, 'reason', SQLERRM);
    END;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'results', v_results, 'commission_missing', v_missing);
END;
$function$;

CREATE FUNCTION public.staff_create_walk_in_sale(
  p_items jsonb,
  p_payments jsonb,
  p_client_op_id uuid,
  p_discount numeric DEFAULT 0,
  p_pos_customer_id uuid DEFAULT NULL,
  p_branch_id uuid DEFAULT NULL,
  p_notes text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_staff public.merchant_staff%ROWTYPE;
  v_merchant public.merchants%ROWTYPE;
  v_branch uuid;
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_label text;
  v_qty numeric;
  v_price numeric;
  v_subtotal numeric := 0;
  v_discount numeric := round(coalesce(p_discount, 0), 2);
  v_total numeric;
  v_pay jsonb;
  v_pay_sum numeric := 0;
  v_pay_amount numeric;
  v_methods text[] := '{}';
  v_deferred numeric := 0;
  v_sale_id uuid;
  v_shift uuid;
  v_normalized jsonb := '[]'::jsonb;
  v_stock_ops jsonb := '[]'::jsonb;
  v_cur_stock integer;
  v_applied numeric := 0;
  v_op jsonb;
  v_existing public.pos_sales%ROWTYPE;
  v_request_hash text;
  v_custom_cap numeric;
  v_charge_id bigint;
  CASHIER_DISCOUNT_CAP constant numeric := 0.10;
  MANAGER_DISCOUNT_CAP constant numeric := 0.50;
BEGIN
  v_staff := public._authorize_staff('cashier_mode_mobile', ARRAY['cashier','branch_manager']);

  -- Branch: derived from the staff row; a manager over all branches must
  -- pass one and it is validated against the merchant.
  v_branch := v_staff.branch_id;
  IF v_branch IS NULL THEN
    IF p_branch_id IS NULL THEN
      RAISE EXCEPTION 'branch required for an all-branches manager';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.branches b
                    WHERE b.id = p_branch_id AND b.merchant_id = v_staff.merchant_id) THEN
      RAISE EXCEPTION 'branch does not belong to this shop';
    END IF;
    v_branch := p_branch_id;
  END IF;

  IF p_client_op_id IS NULL THEN
    RAISE EXCEPTION 'client op id required';
  END IF;

  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_staff.merchant_id;

  -- Canonical request fingerprint (#256): the replay contract compares the
  -- WHOLE request, not just the op id.
  v_request_hash := md5(jsonb_build_object(
    'items', p_items, 'payments', p_payments, 'discount', v_discount,
    'customer', p_pos_customer_id, 'branch', v_branch, 'notes', p_notes)::text);

  -- Same-staff serialization for this op id: concurrent first calls queue
  -- here instead of racing to unique_violation (#256).
  PERFORM pg_advisory_xact_lock(hashtextextended(v_staff.merchant_id::text || ':' || p_client_op_id::text, 442001));

  -- Idempotency: replay only for the SAME staff member with the SAME
  -- payload; anything else with this op id is a conflict.
  SELECT * INTO v_existing FROM public.pos_sales s
   WHERE s.merchant_id = v_staff.merchant_id
     AND s.idempotency_key = p_client_op_id::text
   LIMIT 1;
  IF FOUND THEN
    IF v_existing.staff_id IS DISTINCT FROM v_staff.id
       OR v_existing.branch_id IS DISTINCT FROM v_branch
       OR v_existing.request_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'idempotency key reused with a different request';
    END IF;
    RETURN jsonb_build_object('id', v_existing.id, 'total', v_existing.total_amount,
                              'idempotent_replay', true);
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'items required';
  END IF;

  v_custom_cap := coalesce(
    (SELECT public._num_or_null(feature_flags ->> 'custom_line_cap')
       FROM public.platform_settings WHERE id = 'default'), 50000);

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    v_applied := 0;
    IF v_item ? 'product_id' THEN
      -- S2/#255: a product_id key is a catalog line, ALWAYS. Malformed or
      -- unknown ids refuse; they never fall through to free-text pricing.
      IF (v_item ->> 'product_id') !~ '^[0-9a-fA-F-]{36}$' THEN
        RAISE EXCEPTION 'malformed product_id %', v_item ->> 'product_id';
      END IF;
      v_qty := public._num_or_null(v_item ->> 'qty');
      IF v_qty IS NULL OR v_qty <= 0 OR v_qty <> trunc(v_qty) THEN
        RAISE EXCEPTION 'catalog qty must be a positive integer';
      END IF;
      SELECT * INTO v_product FROM public.products
       WHERE id = (v_item ->> 'product_id')::uuid
         AND merchant_id = v_staff.merchant_id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'unknown product %', v_item ->> 'product_id';
      END IF;
      IF v_product.is_available IS NOT TRUE THEN
        RAISE EXCEPTION 'product unavailable %', coalesce(v_product.name_ar, v_product.name);
      END IF;
      -- Server-side price: the client never names a price for catalog items.
      v_price := v_product.price;
      v_label := coalesce(v_product.name_ar, v_product.name);
      -- Stock ops are collected and applied after the sale row exists so
      -- the moves can link back to it (S3); same transaction = atomic.
      IF v_product.stock_quantity IS NOT NULL THEN
        v_applied := v_qty;
        v_stock_ops := v_stock_ops || jsonb_build_object(
          'product_id', v_product.id, 'qty', v_qty, 'label', v_label);
      END IF;
    ELSE
      -- Free-text line (service-shop simple invoice): EXPLICIT custom only
      -- (S2), price > 0, manager or service-type shop, value-capped.
      IF coalesce((v_item ->> 'custom')::boolean, false) IS NOT TRUE THEN
        RAISE EXCEPTION 'non-catalog lines must be explicit custom items';
      END IF;
      IF v_staff.role <> 'branch_manager' AND v_merchant.type <> 'service' THEN
        RAISE EXCEPTION 'custom lines need a branch manager or a service-type shop';
      END IF;
      v_label := nullif(btrim(coalesce(v_item ->> 'label', '')), '');
      IF v_label IS NULL THEN
        RAISE EXCEPTION 'custom item label required';
      END IF;
      v_price := round(coalesce(public._num_or_null(v_item ->> 'price'), -1), 2);
      IF v_price <= 0 THEN
        RAISE EXCEPTION 'custom item price must be a number > 0';
      END IF;
      v_qty := round(coalesce(public._num_or_null(v_item ->> 'qty'), 0), 3);
      IF v_qty <= 0 THEN
        RAISE EXCEPTION 'qty must be a positive number';
      END IF;
      IF v_price * v_qty > v_custom_cap THEN
        RAISE EXCEPTION 'custom line exceeds the % cap', v_custom_cap;
      END IF;
    END IF;
    v_subtotal := v_subtotal + round(v_price * v_qty, 2);
    -- Applied-stock metadata (#251): every staff-sale line records what
    -- the sale ACTUALLY decremented -- the qty for tracked catalog lines,
    -- an explicit 0 for untracked and custom lines -- so a later void
    -- (either gate) never has to guess, and tracking that starts after
    -- the sale cannot credit invented stock.
    v_normalized := v_normalized || jsonb_build_object(
      'product_id', v_item ->> 'product_id', 'label', v_label,
      'qty', v_qty, 'unit_price', v_price, 'stock_applied', v_applied);
  END LOOP;

  IF v_discount < 0 OR v_discount > v_subtotal * (CASE v_staff.role
        WHEN 'cashier' THEN CASHIER_DISCOUNT_CAP
        ELSE MANAGER_DISCOUNT_CAP END) THEN
    RAISE EXCEPTION 'discount exceeds the % cap', v_staff.role;
  END IF;
  v_total := round(v_subtotal - v_discount, 2);

  IF p_payments IS NULL OR jsonb_typeof(p_payments) <> 'array'
     OR jsonb_array_length(p_payments) = 0 THEN
    RAISE EXCEPTION 'payments required';
  END IF;
  FOR v_pay IN SELECT value FROM jsonb_array_elements(p_payments) LOOP
    IF (v_pay ->> 'method') NOT IN ('cash','instapay','vodafone_cash','card','deferred') THEN
      RAISE EXCEPTION 'unknown payment method %', v_pay ->> 'method';
    END IF;
    v_pay_amount := round(coalesce(public._num_or_null(v_pay ->> 'amount'), -1), 2);
    IF v_pay_amount < 0 THEN
      RAISE EXCEPTION 'payment amount must be a number >= 0';
    END IF;
    v_pay_sum := v_pay_sum + v_pay_amount;
    v_methods := v_methods || (v_pay ->> 'method');
    IF (v_pay ->> 'method') = 'deferred' THEN
      v_deferred := v_deferred + v_pay_amount;
    END IF;
  END LOOP;
  IF abs(v_pay_sum - v_total) > 0.001 THEN
    RAISE EXCEPTION 'payments (%) must sum to the total (%)', v_pay_sum, v_total;
  END IF;
  IF v_deferred > 0 AND p_pos_customer_id IS NULL THEN
    RAISE EXCEPTION 'deferred payment requires a customer';
  END IF;
  IF p_pos_customer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.pos_customers c
     WHERE c.id = p_pos_customer_id AND c.merchant_id = v_staff.merchant_id
  ) THEN
    RAISE EXCEPTION 'customer does not belong to this shop';
  END IF;

  -- Shift (#252/S7): one shared advisory lock serializes open/sale/close
  -- per staff member; cash sales REQUIRE an open shift.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_staff.id::text, 442002));
  SELECT s.id INTO v_shift FROM public.pos_shifts s
   WHERE s.merchant_id = v_staff.merchant_id
     AND s.opened_by_staff = v_staff.id AND s.closed_at IS NULL
   ORDER BY s.opened_at DESC LIMIT 1;
  IF 'cash' = ANY(v_methods) AND v_shift IS NULL THEN
    RAISE EXCEPTION 'open a shift before taking cash';
  END IF;

  INSERT INTO public.pos_sales
    (merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, notes, status, idempotency_key, shift_id, branch_id,
     staff_id, pos_customer_id, request_hash)
  VALUES
    (v_staff.merchant_id, auth.uid(), v_normalized, v_subtotal, v_discount,
     v_total, CASE WHEN array_length(v_methods, 1) = 1 THEN v_methods[1] ELSE 'mixed' END,
     p_notes, 'completed', p_client_op_id::text, v_shift, v_branch,
     v_staff.id, p_pos_customer_id, v_request_hash)
  RETURNING id INTO v_sale_id;

  -- Canonical stock (S12): atomic guarded decrement on
  -- products.stock_quantity; the move records what was ACTUALLY applied
  -- and links to the sale for exact void restore (S3).
  FOR v_op IN SELECT value FROM jsonb_array_elements(v_stock_ops) LOOP
    -- 1000: the decrement goes through pos_stock_apply (the single door). The
    -- insufficient-stock check is kept, on the locked row, before the call:
    -- pos_stock_apply consumes what the levels hold and records a shortfall
    -- instead of raising, which would let a walk-in sale through with no
    -- stock. The sale_id is passed so the move row stays linked to this sale:
    -- the void reads it to restore exactly what this sale took.
    SELECT stock_quantity INTO v_cur_stock FROM public.products
     WHERE id = (v_op ->> 'product_id')::uuid FOR UPDATE;
    IF v_cur_stock < (v_op ->> 'qty')::int THEN
      RAISE EXCEPTION 'insufficient stock for %', v_op ->> 'label';
    END IF;
    PERFORM public.pos_stock_apply(
      p_merchant_id => v_staff.merchant_id,
      p_product_id => (v_op ->> 'product_id')::uuid,
      p_op => 'sale', p_qty => (v_op ->> 'qty')::numeric,
      p_reason => 'sale', p_note => 'walk-in sale', p_sale_id => v_sale_id);
  END LOOP;

  FOR v_pay IN SELECT value FROM jsonb_array_elements(p_payments) LOOP
    INSERT INTO public.pos_sale_payments (sale_id, method, amount)
    VALUES (v_sale_id, v_pay ->> 'method', round(public._num_or_null(v_pay ->> 'amount'), 2));
  END LOOP;

  -- أجل (S1): ONE summed charge per sale under its OWN derived key from
  -- the sale id — it can never collide with a debt payment's op id, and a
  -- conflict raises instead of silently dropping the charge.
  IF v_deferred > 0 THEN
    INSERT INTO public.pos_debt_ledger
      (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES
      (v_staff.merchant_id, p_pos_customer_id, v_sale_id,
       md5('charge:' || v_sale_id::text)::uuid, 'charge', v_deferred,
       'أجل - بيع محلي', auth.uid())
    ON CONFLICT (merchant_id, client_op_id) DO NOTHING
    RETURNING id INTO v_charge_id;
    IF v_charge_id IS NULL THEN
      RAISE EXCEPTION 'deferred charge conflict for sale %', v_sale_id;
    END IF;
  END IF;

  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (v_staff.id, v_staff.merchant_id, 'walk_in_sale',
          jsonb_build_object('sale_id', v_sale_id, 'total', v_total,
                             'methods', v_methods, 'branch_id', v_branch),
          auth.uid());

  RETURN jsonb_build_object('id', v_sale_id, 'total', v_total, 'idempotent_replay', false);
EXCEPTION WHEN unique_violation THEN
  -- A concurrent first call slipped past the advisory lock window or the
  -- op id is already taken by a different request (#256): never mask it.
  SELECT * INTO v_existing FROM public.pos_sales s
   WHERE s.merchant_id = v_staff.merchant_id
     AND s.idempotency_key = p_client_op_id::text
   LIMIT 1;
  IF FOUND AND v_existing.staff_id IS NOT DISTINCT FROM v_staff.id
     AND v_existing.branch_id IS NOT DISTINCT FROM v_branch
     AND v_existing.request_hash IS NOT DISTINCT FROM v_request_hash THEN
    RETURN jsonb_build_object('id', v_existing.id, 'total', v_existing.total_amount,
                              'idempotent_replay', true);
  END IF;
  RAISE EXCEPTION 'idempotency key reused with a different request';
END;
$function$;


REVOKE ALL ON FUNCTION public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public._pos_stock_consume(uuid, numeric, text, text, text, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._pos_stock_raise(uuid, numeric, text, text, bigint, text, text, uuid) FROM PUBLIC;



-- Guard, extended: refuse a direct client write to ANY of the three totals.
-- The function is unchanged (967's products_stock_accounting): it refuses on
-- current_user before anything else, so a definer writer and the till's RPCs
-- still pass while PostgREST does not.
DROP TRIGGER IF EXISTS trg_products_stock_accounting ON public.products;
CREATE TRIGGER trg_products_stock_accounting
  BEFORE UPDATE OF stock_quantity, shelf_qty, store_qty ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_stock_accounting();



NOTIFY pgrst, 'reload schema';
