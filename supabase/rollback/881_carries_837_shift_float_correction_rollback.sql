-- Rollback for 881: cashier_sync_push and cashier_daily_close go back to their pre-837 bodies,
-- which are the bodies 881 replaced.
--
-- A rollback pins the bodies the migration installs. The PR that changes a body re-pins its
-- rollback in the same commit. The guard below holds the 881 bodies (sync_push
-- 9eefe3f5d4983c5801d31aaa22a4a7f1/32534; six-argument close b5a02ce2d41829d4254e5bb5ffc9d3ac/5315).
-- A database holding anything else was revised after 881 and needs its own rollback.
--
-- One DO block, not a sequence of top-level statements. The runner applies this file with
-- ON_ERROR_STOP=1 and --single-transaction, so on that path top-level statements would be atomic
-- too, but CONTRIBUTING.md asks a rollback not to depend on how it is invoked: applied with psql
-- directly, top-level statements commit one at a time, and a failure after the drop would leave
-- the six-argument close gone with nothing put back. Inside one block the restores, the drop and
-- the postcheck commit together or not at all. The block is not wrapped in BEGIN/COMMIT, which
-- would end the caller's transaction.
--
-- Order: restores first, drops last, as CONTRIBUTING.md requires. The five-argument close is
-- re-created and the six-argument one is dropped after it, so a failure in the drop leaves the
-- database holding both, which the postcheck refuses, rather than holding neither.
--
-- This rollback DOES re-create the five-argument cashier_daily_close, with its grants. The
-- forward migration may not: it must never sit beside the six-argument one. A rollback that
-- cannot put back the function it replaced leaves the database in a state that never existed, so
-- here the restore wins.
--
-- It refuses unless 881 left its markers. 881 writes the comment '881: carried from 837' on each
-- function it installs - on cashier_sync_push and on the six-argument cashier_daily_close - and
-- writes nothing at all on a function whose body is already 837's. The bodies are identical
-- either way, so the comments are the only thing that says whether undoing them is this file's
-- job; without them a rollback of a no-op would revert content 837 owns. They are separate
-- markers because the two functions are decided separately: 881 can install the sync_push and
-- leave the close alone, and the sync_push marker must not stand in for the close's.
--
-- What this rollback cannot restore, named:
--   1. It refuses on a database where 984 or 856 has run and is still in place. Both install the
--      returns-aware six-argument body (103f581a16fb5ae132d9fa9e38b5abda / 6462); restoring
--      837's older body over it would undo a newer fix. Run 984's rollback first. That rollback
--      is what makes the pair unwindable in reverse order: where 837 never ran it restores the
--      five-argument close and drops the six-argument one, so this file then finds the close
--      already at its pre-837 body and undoes only the sync_push body. It refuses only if the
--      close is in some third shape.
--   2. It cannot undo shift rows already corrected through the new path. It puts the old bodies
--      back; it does not move cash. A close already recorded with a corrected opening stays
--      recorded, and the books will disagree with the drawer until someone reconciles them by
--      hand.
--   3. It cannot restore an opening float the server has already overwritten. The pre-837 code
--      lost late corrections silently; this rollback brings that behaviour back, it does not
--      recover a figure that was never stored.
--
-- Restoring means a corrected opening float is again lost without a word when the server already
-- holds the opening. A till built before 837 calls the close with five arguments and keeps working
-- either way; a till built after 837 - or after 856 or 881, which install the same six-argument
-- body - sends p_opening_float and needs the six-argument close, so roll the till back with it.

DO $rb881$
DECLARE
  v_src text;
  v_marker text;
  v_close_action text := 'restore';
BEGIN
  -- The applier takes this lock for the length of its transaction. A rollback that reads a body
  -- and then drops a function by signature has a window in between, and a 984 apply committing
  -- inside that window would leave the rollback dropping a function 984 had just installed. The
  -- same lock closes it: a rollback and an apply cannot be in that window at the same time.
  PERFORM pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));

  v_marker := obj_description(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'), 'pg_proc');
  IF v_marker IS DISTINCT FROM '881: carried from 837' THEN
    RAISE EXCEPTION '881 rollback: cashier_sync_push does not carry 881''s marker (comment %), so 881 did not install it on this database. The bodies here belong to 837, and undoing them is 837''s rollback, not this one', COALESCE(v_marker, 'none');
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  IF v_src IS NULL OR md5(v_src) <> '9eefe3f5d4983c5801d31aaa22a4a7f1' OR length(v_src) <> 32534 THEN
    RAISE EXCEPTION '881 rollback: cashier_sync_push is not the 881 body (live md5 %, length %)', COALESCE(md5(v_src), 'none'), COALESCE(length(v_src), 0);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF v_src IS NULL THEN
    -- The six-argument close is gone and the five-argument one is back: 984''s rollback ran first,
    -- and on a database where 837 never ran it restores the five-argument close and drops the
    -- six-argument one. That is the pre-837 close, so there is nothing for this file to restore
    -- there; only the sync_push body is left to undo. Refusing instead would make the batch
    -- impossible to unwind in reverse order, which is the order a rollback is actually run in.
    IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NULL THEN
      RAISE EXCEPTION '881 rollback: cashier_daily_close exists in neither form; the database is not in the 881 state';
    END IF;
    v_close_action := 'already';
  ELSE
    IF md5(v_src) = '103f581a16fb5ae132d9fa9e38b5abda' THEN
      RAISE EXCEPTION '881 rollback: the six-argument close holds the returns-aware body (856 or 984 installed it after 881), so restoring 837''s older body over it would undo a newer fix - run that file''s rollback first';
    END IF;
    IF md5(v_src) <> 'b5a02ce2d41829d4254e5bb5ffc9d3ac' OR length(v_src) <> 5315 THEN
      RAISE EXCEPTION '881 rollback: the six-argument cashier_daily_close is not the 881 body (live md5 %, length %)', md5(v_src), length(v_src);
    END IF;
    IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NOT NULL THEN
      RAISE EXCEPTION '881 rollback: both the five-argument and the six-argument close exist; that is not a state this file knows';
    END IF;
    -- The close has its own marker. The sync_push marker says 881 installed the sync_push body;
    -- it says nothing about the close, because the two functions are decided separately.
    IF obj_description(to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)'), 'pg_proc')
       IS DISTINCT FROM '881: carried from 837' THEN
      RAISE EXCEPTION '881 rollback: the six-argument close does not carry 881''s marker, so 881 did not install it on this database - the body here is 837''s and undoing it is 837''s rollback, not this one';
    END IF;
  END IF;

  EXECUTE $ddl881$CREATE OR REPLACE FUNCTION public.cashier_sync_push(p_merchant_id uuid, p_ops jsonb, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text)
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
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING
        RETURNING id INTO v_shift_id;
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
              UPDATE public.products
                 SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;
              INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, created_by, created_offline_at)
              VALUES (p_merchant_id, v_prod, 'sale', -v_applied, v_uid, (v_op->>'created_offline_at')::timestamptz);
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
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, client_op_id, kind, qty, note, created_by, created_offline_at)
        VALUES (p_merchant_id, v_prod, v_op_id, 'count_adjustment',
                v_qty - COALESCE((SELECT stock_quantity FROM public.products WHERE id = v_prod AND merchant_id = p_merchant_id), 0),
                v_op->'payload'->>'note', v_uid, (v_op->>'created_offline_at')::timestamptz)
        ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
        UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;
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
$function$;$ddl881$;

  EXECUTE $ddl881$REVOKE ALL ON FUNCTION public.cashier_sync_push(uuid, jsonb, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_sync_push(uuid, jsonb, uuid, text) TO authenticated;$ddl881$;

  IF v_close_action = 'restore' THEN
    EXECUTE $ddl881$CREATE OR REPLACE FUNCTION public.cashier_daily_close(p_merchant_id uuid, p_shift_id uuid, p_closing_cash numeric, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_shift record;
  v_cash numeric; v_sales numeric; v_count integer;
  v_q integer; v_q_list jsonb;   -- 631: quarantined ops in this shift
  a public.cashier_actor_t;   -- 631
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 631: the owner path is untouched (419's hard license raise included).
  -- A staff actor closes the shift with can_close_shift, a live staff row,
  -- an entitled shop and a verified device; cashier_license_check refuses
  -- non-owners by design, so the entitlement rides on the actor instead.
  -- Quarantined (perm_violation) sales are ordinary completed sales here,
  -- so they count in the reconciliation and never block the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    -- 419: daily close is fully gated (not a recovery op).
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE id = p_shift_id AND merchant_id = p_merchant_id AND closed_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_OPEN'); END IF;
  SELECT COALESCE(sum(s.total_amount), 0), count(*) INTO v_sales, v_count
    FROM public.pos_sales s WHERE s.shift_id = p_shift_id AND s.status = 'completed';
  SELECT COALESCE(sum(p.amount), 0) INTO v_cash
    FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
   WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND p.method = 'cash';
  -- Sales synced from the web POS have no pos_sale_payments rows; count their
  -- cash through the single payment_method column.
  v_cash := v_cash + COALESCE((SELECT sum(s.total_amount) FROM public.pos_sales s
    WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND s.payment_method = 'cash'
      AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)), 0);
  -- 631: the quarantined line. A shift that accepted work the actor was not
  -- permitted to do must say so on the close, not only in the audit log.
  -- #1339: every quarantined op type that belongs to this shift counts, and the
  -- count is the TRUE total - the 20-row detail list is only a sample.
  WITH q AS (
    SELECT 'shift_open'::text AS kind, p_shift_id::text AS id, s.opened_at AS at, s.perm_violation AS flags
      FROM public.pos_shifts s
     WHERE s.id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'sale', s.id::text, s.created_at, s.perm_violation
      FROM public.pos_sales s
     WHERE s.shift_id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'debt_payment', d.id::text, d.created_at, d.perm_violation
      FROM public.pos_debt_ledger d
     WHERE d.merchant_id = p_merchant_id AND d.perm_violation IS NOT NULL
       AND d.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'insurance_sale', i.id::text, i.created_at, i.perm_violation
      FROM public.pos_insurance_sales i
     WHERE i.merchant_id = p_merchant_id AND i.perm_violation IS NOT NULL
       AND i.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'customer', l.entity_id, l.created_at, l.details->'perm_violation'
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id AND l.action = 'sync.customer_quarantined'
       AND l.created_at >= v_shift.opened_at
  )
  SELECT (SELECT count(*) FROM q),
         COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC)
                     FROM (SELECT * FROM q ORDER BY at DESC LIMIT 20) x), '[]'::jsonb)
    INTO v_q, v_q_list;
  UPDATE public.pos_shifts
     SET closed_at = now(), closing_cash = p_closing_cash,
         expected_cash = v_shift.opening_float + v_cash,
         totals = jsonb_build_object('sales_total', v_sales, 'sale_count', v_count,
                                     'cash_in', v_cash, 'opening_float', v_shift.opening_float,
                                     'quarantined_count', v_q, 'quarantined', v_q_list)
   WHERE id = p_shift_id;
  RETURN jsonb_build_object('ok', true, 'expected_cash', v_shift.opening_float + v_cash,
                            'sales_total', v_sales, 'sale_count', v_count,
                            'quarantined_count', v_q, 'quarantined', v_q_list);
END;
$function$;$ddl881$;
    EXECUTE $ddl881$REVOKE ALL ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text) TO authenticated;$ddl881$;
    -- Restores are done; the drop comes last.
    EXECUTE 'DROP FUNCTION IF EXISTS public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric)';
  ELSE
    RAISE NOTICE '881 rollback: the five-argument close is already back (984''s rollback drops the six-argument one where 837 never ran), so only the sync_push body is undone here';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  IF md5(v_src) IS DISTINCT FROM 'badfe8fa8e90dfea559463a0ea6e0e07' OR length(v_src) <> 31984 THEN
    RAISE EXCEPTION '881 rollback post: cashier_sync_push is not back at its pre-837 body (live md5 %, length %)', COALESCE(md5(v_src), 'none'), COALESCE(length(v_src), 0);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');
  IF md5(v_src) IS DISTINCT FROM 'cdf650311f7667ab2ec97fbe99ee38cf' OR length(v_src) <> 4504 THEN
    RAISE EXCEPTION '881 rollback post: the five-argument close is not back at its pre-837 body (live md5 %, length %)', COALESCE(md5(v_src), 'none'), COALESCE(length(v_src), 0);
  END IF;
  IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '881 rollback post: the six-argument close survived';
  END IF;

  -- The restore is done, so the marker that let it run comes off: a second rollback must refuse
  -- rather than restore the pre-837 bodies again over whatever has been applied since.
  EXECUTE 'COMMENT ON FUNCTION public.cashier_sync_push(uuid,jsonb,uuid,text) IS NULL';
END
$rb881$;
