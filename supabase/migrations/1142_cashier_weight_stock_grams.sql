-- 1142: a weight line moves grams, and every quantity names its unit.
--
-- THE DEFECT. `products.stock_quantity` is integer pieces. The sync push decremented it with
-- `GREATEST(0, stock_quantity - v_qty::int)`, and casting numeric to int ROUNDS, so a weight line
-- moved the wrong number of pieces: 0.4 kg moved 0, 0.5 kg moved 1, 1.4 kg moved 1, 2.5 kg moved 3.
-- The same sale recorded the line's weight in `pos_stock_moves.qty`, so for any fractional line the
-- move log and the column disagreed, in the same transaction, by construction. 704 added
-- `products.stock_grams` and `products.base_unit_kind`; nothing wrote the grams.
--
-- Worse than the sale: `cashier_return_sale` computes what to put back by truncating the line's
-- applied amount, and in the piece domain trunc(0.5) is 0. A returned half-kilo line put NOTHING
-- back - the goods came over the counter and the shelf never learned - and `cashier_return_undo`
-- mirrored the same arithmetic.
--
-- THE RULES THIS MIGRATION PUTS IN PLACE.
--   * grams is the unit of record for a weight product (ADR-206): the push moves `stock_grams`, a
--     product of any other kind keeps moving `stock_quantity`, and each column has one writer.
--     704's kinds are weight, piece, liter, carton and bundle; only 'weight' has a gram weight, so
--     only 'weight' takes the new branch.
--   * a sale line's stamp does NOT change meaning. `stock_applied` keeps the number it has always
--     carried, and `stock_applied_unit` ('kg' or 'piece') is stamped beside it. A field whose
--     meaning changes with its value is two columns for one quantity wearing one name, and the
--     reader who does not know is right for one kind and wrong for the other with nothing in the
--     payload to tell them apart.
--   * every quantity in the ledger is in the unit the product kind names: grams for a weight
--     product, pieces otherwise. `pos_stock_moves.qty` is in that unit, so the log and the column
--     agree. The move log gets no unit column: its rows carry `product_id`, so the product's
--     `base_unit_kind` is the single source, and a stored unit could disagree with the kind after a
--     product changes kind.
--   * `pos_return_lines.stock_restored_unit` names the domain of `stock_restored`, because the
--     return's trunc needs it: there is no single correct trunc for both kinds.
--
-- WHY IT IS FIVE BODIES IN ONE COMMIT. The stamp is what the void and the returns read. Moving the
-- push alone would leave a voided half-kilo sale putting 500 into an integer pieces column - worse
-- than the defect being fixed, and silent. So the push, its count arm, both void restore arms, the
-- return and the return undo change together, or none of them does.
--
-- THE TRUNC STAYS AND ITS JUSTIFICATION CHANGES. In grams the residue is under a gram, so trunc is
-- safe for a weight line because the unit is small - not because understating a shelf is an
-- acceptable trade, which is what that comment argued when it was written for pieces.
--
-- HISTORY IS NOT REWRITTEN. `stock_restored` rows written before this migration moved
-- `stock_quantity`, so they are pieces and default to 'piece'. A weight product's historical return
-- rows therefore stay in the piece domain they actually moved, which is what the old code did, and
-- the undo of such a row reverses pieces consistently. Converting them would rewrite the returns
-- ledger, which this migration does not do.
--
-- Each body is pinned to the one it replaces before it is replaced, and the rollback pins the bodies
-- this file installs.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).
-- Rollback: rollback/1142_cashier_weight_stock_grams_rollback.sql

-- 1. The returns ledger names its unit. Existing rows moved pieces, which is the default.
-- Guarded on the table's existence: the returns-gap chain builds a database where the returns
-- series is absent on purpose, and this migration has to apply there too. Where the ledger is
-- absent the column lands with it, because the bodies below are created with it in hand.
DO $c1142$
BEGIN
  IF to_regclass('public.pos_return_lines') IS NULL THEN
    RAISE NOTICE '1142: public.pos_return_lines is not on this database; the unit column lands where the ledger does';
    RETURN;
  END IF;
  EXECUTE 'ALTER TABLE public.pos_return_lines ADD COLUMN IF NOT EXISTS stock_restored_unit text NOT NULL DEFAULT ''piece''';
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'pos_return_lines_stock_restored_unit_check'
                    AND conrelid = 'public.pos_return_lines'::regclass) THEN
    EXECUTE 'ALTER TABLE public.pos_return_lines ADD CONSTRAINT pos_return_lines_stock_restored_unit_check CHECK (stock_restored_unit IN (''piece'', ''gram''))';
  END IF;
END;
$c1142$;

-- ───────────────────── A0: preconditions ─────────────────────────────────
-- Every body this file replaces is pinned to the one it expects to find: a fragment it must
-- carry and one it must not. A body someone else has already moved means this file was written
-- against a tree that no longer exists, and emitting it anyway would silently undo their change.
-- A function that is not on this database yet is named in a NOTICE rather than pinned, because
-- the returns-gap chain builds a database where the returns series is absent on purpose.
DO $p1142$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  r record;
BEGIN
  -- Each body is pinned by a fragment it must carry and one it must not, rather than by a
  -- hash: the fragment says which body it is in words a reader can check against the file,
  -- and it survives the framing differences a hash would trip over.
  FOR r IN
    SELECT * FROM (VALUES
      ('cashier_sync_push',   'LEAST(v_prev_stock, v_qty)',  '''stock_applied_unit'''),
      ('_pos_void_core',      'SET stock_quantity = stock_quantity + v_move.restore_qty',  'IF v_move.base_unit_kind = ''weight'' THEN'),
      ('cashier_return_sale', '''restore'', GREATEST(v_restore, 0)',   '''restore_unit'''),
      ('cashier_return_undo', 'v_mirror := trunc(v_applied * v_q_live / v_q) - v_s_all;',  'v_unit := CASE WHEN COALESCE(v_line.stock_restored_unit')
    ) AS t(fn, must, mustnot)
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = r.fn) THEN
      -- The returns-gap chain builds a database where the returns series is absent by
      -- design, so a function that is not here yet cannot be pinned. Where it is here, it
      -- must be the body this file was written against.
      RAISE NOTICE '% is not on this database yet; its pin applies where it is', r.fn;
    ELSIF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = r.fn
                      AND position(r.must in p.prosrc) > 0) THEN
      v_bad := v_bad || (r.fn || ' (does not carry: ' || r.must || ')');
    ELSIF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = r.fn
                      AND position(r.mustnot in p.prosrc) > 0) THEN
      v_bad := v_bad || (r.fn || ' (already carries: ' || r.mustnot || ')');
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1142 A0: not the body this migration was written against: %', array_to_string(v_bad, '; ');
  END IF;
END;
$p1142$;

-- 3. The push: a weight line moves grams, the count arm branches, and the stamp names its unit.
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
  -- 1115: the shift this sale is resolved to, and the count that decides whether
  -- a resolution is a derivation or an ambiguity.
  v_sale_shift uuid;
  v_shift_open_count integer;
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
  -- 1142: the product's kind decides which column a sale moves and in which unit. It is
  -- read in the same locked row read as the quantity, so the two cannot disagree.
  v_kind text;
  v_prev_grams integer;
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

  -- 1115: every shift_open op in the batch is applied before any op that needs a shift.
  --
  -- The outbox is ordered by the till's created_offline_at, and a batch can carry a sale
  -- ahead of the shift_open it belongs to - a shift_open that was rejected once and
  -- re-queued behind sales already waiting. Without this, the sale is processed while its
  -- shift row does not exist yet and is refused for a reason the same batch was about to
  -- fix.
  --
  -- The limit, stated so nobody widens it by accident: this reorders EXACTLY ONE op type
  -- for EXACTLY ONE dependency. shift_close is not hoisted, because a close that jumps
  -- ahead of the sales it should follow would move them out of their own shift. Every
  -- other op keeps its outbox order, and a sale that still lands outside its shift after
  -- the hoist is a contradiction and is refused as one.
  --
  -- A hoisted shift_open that fails keeps its own result in this batch, so the sale it was
  -- hoisted for is refused beside the cause rather than on its own.
  FOR v_op IN
    SELECT t.value
      FROM jsonb_array_elements(p_ops) WITH ORDINALITY AS t(value, ord)
     ORDER BY (t.value->>'type' <> 'shift_open'), t.ord
  LOOP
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
        -- 1115: record both clocks, and refuse only the absurd.
        --
        -- A cheap till with no NTP drifts by hours routinely, and hours of skew must be
        -- tolerated rather than refused - that is the whole reason opened_at is the till's
        -- time. Seven days is not clock skew, it is a device whose date is wrong, and every
        -- sale in that shift would be dated into a meaningless window. So the guard is
        -- wide on purpose: narrow it and the refusals nobody can clear come back.
        IF (v_op->>'created_offline_at') IS NOT NULL
           AND abs(extract(epoch from ((v_op->>'created_offline_at')::timestamptz - now()))) > 604800 THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'SHIFT_TIME_INVALID:this till''s date is '
                      || to_char((v_op->>'created_offline_at')::timestamptz, 'YYYY-MM-DD HH24:MI')
                      || ' but the server''s is ' || to_char(now(), 'YYYY-MM-DD HH24:MI')
                      || ' - set the till''s date and time, then push the batch again');
          CONTINUE;
        END IF;
        INSERT INTO public.pos_shifts (merchant_id, client_op_id, opened_by, opened_at, opening_float, created_offline_at, perm_violation, pushed_at)
        VALUES (p_merchant_id, v_op_id, v_uid,
                -- 1115: the shift is dated on the TILL's clock, from the op's own
                -- created_offline_at, and only an online op with none falls back to now().
                -- The default was now(), the server's clock at the moment the op arrived,
                -- which made the sale-resolution window a comparison between two clocks:
                -- a till running behind, or a shift pushed after the sales it covers, put
                -- every sale of that flush outside its own shift. opened_at must mean what
                -- it says - when the till opened the shift - for the window below to be
                -- a fact rather than an accident of arrival order.
                COALESCE((v_op->>'created_offline_at')::timestamptz, now()),
                COALESCE((v_op->'payload'->>'opening_float')::numeric, 0),
                (v_op->>'created_offline_at')::timestamptz, NULLIF(v_perm, '[]'::jsonb),
                now())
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
        -- 1115: the shift is RESOLVED, not trusted. The refusal shape is 1080's:
        -- The rule every refusal in this branch answers to: a refusal has to be clearable at
        -- the till. If nobody standing at it can clear the refusal, the refusal is a defect
        -- however correct the validation is - so each one names the action that clears it.
        -- 'REASON:detail' in one string, so the till parses one thing.
        --
        -- The payload's shift_id is a claim by the till. It is used only if it names a
        -- shift of THIS merchant that exists and is still open. A claim naming a closed
        -- shift is a late sale and belongs on the repair path (SHIFT_CLOSED); a claim
        -- naming nothing is resolved from the sale's own cashier and created_offline_at,
        -- which are the only facts about the sale the payload does not get to choose.
        --
        -- It resolves by CASHIER and TIME because no table in the tree records which till
        -- opened a shift: pos_shifts has no device column, and neither does pos_sales.
        -- That is the limit of what is derivable today, not a design choice.
        --
        -- pos_shifts_one_open_per_staff_uq (442) does not prevent the ambiguity this
        -- guards: it is keyed on opened_by_staff, and a shift opened with opened_by alone
        -- has opened_by_staff NULL, which the partial index excludes. Two such shifts can
        -- be open for one cashier at one instant, so "more than one" is reachable and is
        -- refused with the count named rather than picked between.
        v_sale_shift := NULLIF(v_op->'payload'->>'shift_id','')::uuid;
        IF v_sale_shift IS NOT NULL THEN
          IF NOT EXISTS (SELECT 1 FROM public.pos_shifts s
                          WHERE s.id = v_sale_shift AND s.merchant_id = p_merchant_id) THEN
            -- A claim that names nothing this merchant owns is not a shift. Fall through
            -- to derivation rather than refusing on a stale local id.
            v_sale_shift := NULL;
          ELSIF EXISTS (SELECT 1 FROM public.pos_shifts s
                         WHERE s.id = v_sale_shift AND s.closed_at IS NOT NULL) THEN
            v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
              'reason', 'SHIFT_CLOSED:' || v_sale_shift::text);
            CONTINUE;
          END IF;
        END IF;
        IF v_sale_shift IS NULL THEN
          SELECT count(*) INTO v_shift_open_count
            FROM public.pos_shifts s
           WHERE s.merchant_id = p_merchant_id
             AND s.opened_by = v_uid
             AND s.opened_at <= (v_op->>'created_offline_at')::timestamptz
             AND (s.closed_at IS NULL OR s.closed_at > (v_op->>'created_offline_at')::timestamptz);
          IF v_shift_open_count = 0 THEN
            -- The sentence names the action, because a refusal nobody at the till can
            -- clear is a defect however correct the validation is.
            v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
              'reason', 'SHIFT_UNKNOWN:no shift covers this sale - open a shift on this till and push the batch again');
            CONTINUE;
          ELSIF v_shift_open_count > 1 THEN
            v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
              'reason', 'SHIFT_UNKNOWN:' || v_shift_open_count::text
                        || ' shifts cover this sale for this cashier - close all but the right one and push the batch again');
            CONTINUE;
          END IF;
          SELECT s.id INTO v_sale_shift
            FROM public.pos_shifts s
           WHERE s.merchant_id = p_merchant_id
             AND s.opened_by = v_uid
             AND s.opened_at <= (v_op->>'created_offline_at')::timestamptz
             AND (s.closed_at IS NULL OR s.closed_at > (v_op->>'created_offline_at')::timestamptz);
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
           v_sale_shift,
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
            -- 1142: a weight product has no pieces to move. It moves grams, and its move log
            -- is in grams too, so the log and the column agree for every line.
            SELECT p.stock_quantity, p.stock_grams, p.base_unit_kind
              INTO v_prev_stock, v_prev_grams, v_kind
              FROM public.products p
             WHERE p.id = v_prod AND p.merchant_id = p_merchant_id
             FOR UPDATE OF p;
            IF v_kind = 'weight' THEN
              -- v_applied keeps the meaning it has always had: the amount applied, in the
              -- line's own unit, which is kilos here. The line names that unit beside it, so
              -- no reader has to infer one from the number.
              v_applied := LEAST(COALESCE(v_prev_grams, 0) / 1000.0, v_qty);
              UPDATE public.products
                 SET stock_grams = GREATEST(0, COALESCE(stock_grams, 0) - round(v_qty * 1000)::int),
                     updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;
              INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, created_by, created_offline_at)
              VALUES (p_merchant_id, v_prod, 'sale', -round(v_applied * 1000), v_uid, (v_op->>'created_offline_at')::timestamptz);
              UPDATE public.pos_sales s
                 SET items = (SELECT jsonb_agg(CASE WHEN (t.ord - 1) = v_idx
                                                    THEN l || jsonb_build_object('stock_applied', v_applied,
                                                                                'stock_applied_unit', 'kg')
                                                    ELSE l END ORDER BY t.ord)
                                FROM jsonb_array_elements(s.items) WITH ORDINALITY AS t(l, ord))
               WHERE s.id = v_sale_id;
            ELSIF v_prev_stock IS NOT NULL THEN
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
                                                    THEN l || jsonb_build_object('stock_applied', v_applied,
                                                                                'stock_applied_unit', 'piece')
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
        -- 1142: the count arrives in the product's own unit, like every other quantity on the
        -- wire. For a weight product that unit is kilos and the column is grams, so 2.5 counts
        -- 2500 and the move records the difference in the same unit as the column.
        SELECT p.base_unit_kind, p.stock_quantity, p.stock_grams
          INTO v_kind, v_prev_stock, v_prev_grams
          FROM public.products p
         WHERE p.id = v_prod AND p.merchant_id = p_merchant_id;
        IF v_kind = 'weight' THEN
          INSERT INTO public.pos_stock_moves (merchant_id, product_id, client_op_id, kind, qty, note, created_by, created_offline_at)
          VALUES (p_merchant_id, v_prod, v_op_id, 'count_adjustment',
                  round(v_qty * 1000) - COALESCE(v_prev_grams, 0),
                  v_op->'payload'->>'note', v_uid, (v_op->>'created_offline_at')::timestamptz)
          ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
          UPDATE public.products SET stock_grams = round(v_qty * 1000)::int, updated_at = now()
           WHERE id = v_prod AND merchant_id = p_merchant_id;
        ELSE
          INSERT INTO public.pos_stock_moves (merchant_id, product_id, client_op_id, kind, qty, note, created_by, created_offline_at)
          VALUES (p_merchant_id, v_prod, v_op_id, 'count_adjustment',
                  v_qty - COALESCE(v_prev_stock, 0),
                  v_op->'payload'->>'note', v_uid, (v_op->>'created_offline_at')::timestamptz)
          ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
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
          ON CONFLICT (merchant_id, client_op_id) WHERE client_op_id IS NOT NULL AND product_id IS NULL DO NOTHING
          RETURNING 1 INTO v_inserted;
          -- R11: the count comes from the statement it belongs to. RETURNING 1 INTO leaves the
          -- target NULL when the conflict swallowed the row, so NULL is the duplicate and the
          -- read can no longer describe some later statement.
          IF v_inserted IS NULL THEN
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

-- 4. The void: both restore arms go back into the column the sale took the goods out of.
CREATE OR REPLACE FUNCTION public._pos_void_core(p_sale_id uuid, p_reason text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.pos_sales%ROWTYPE;
  v_move record;
  v_line jsonb;
  -- 1142: which column a restore goes back into.
  v_kind text;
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
      SELECT m.product_id, -sum(m.qty) AS restore_qty, p.base_unit_kind
        FROM public.pos_stock_moves m
        LEFT JOIN public.products p ON p.id = m.product_id
       WHERE m.sale_id = p_sale_id AND m.kind = 'sale' AND m.product_id IS NOT NULL
       GROUP BY m.product_id, p.base_unit_kind
    LOOP
      -- 1142: the move is already in the product's own unit - grams for a weight product,
      -- pieces otherwise - so it goes back into the column it came out of.
      IF v_move.base_unit_kind = 'weight' THEN
        UPDATE public.products
           SET stock_grams = COALESCE(stock_grams, 0) + v_move.restore_qty, updated_at = now()
         WHERE id = v_move.product_id;
      ELSE
        UPDATE public.products
           SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
         WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;
      END IF;
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, kind, qty, note, created_by, sale_id)
      VALUES
        (v_sale.merchant_id, v_move.product_id, 'void_restore',
         v_move.restore_qty, 'void ' || p_sale_id, p_actor, p_sale_id);
    END LOOP;
  ELSE
    -- Genuinely legacy sale (staff_id NULL, 365 semantics): restore the
    -- line's stamped stock_applied (clamped) decrement, merchant-scoped,
    -- tracked stock only.
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_sale.items) LOOP
      -- 1142: the stamp names its own unit now, and a weight line's amount is kilos while its
      -- column is grams. The conversion happens here, once, from the unit on the line.
      SELECT p.base_unit_kind INTO v_kind FROM public.products p
       WHERE p.id = NULLIF(v_line->>'product_id', '')::uuid
         AND p.merchant_id = v_sale.merchant_id;
      IF v_kind = 'weight' OR COALESCE(v_line->>'stock_applied_unit', '') = 'kg' THEN
        UPDATE public.products
           SET stock_grams = COALESCE(stock_grams, 0)
                             + round(COALESCE((v_line->>'stock_applied')::numeric,
                                              (v_line->>'qty')::numeric) * 1000)::int,
               updated_at = now()
         WHERE id = (v_line->>'product_id')::uuid
           AND merchant_id = v_sale.merchant_id;
      ELSE
        UPDATE public.products
           SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                          (v_line->>'qty')::numeric)::int,
               updated_at = now()
         WHERE id = (v_line->>'product_id')::uuid
           AND merchant_id = v_sale.merchant_id
           AND stock_quantity IS NOT NULL;
      END IF;
    END LOOP;
  END IF;
  -- 985: money that has arrived must not be undone by a void. A credit sale whose debt
  -- has been paid down is refunded through the return path, which knows what was
  -- collected; voiding it would reverse commission on money the platform received and
  -- leave the customer in credit.
  IF v_sale.pos_customer_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.pos_debt_ledger l
     WHERE l.sale_id = v_sale.id AND l.kind = 'payment'
  ) THEN
    RAISE EXCEPTION 'SALE_DEBT_PAID: this credit sale has payments against it; return it instead of voiding it';
  END IF;
  -- Reverse the still-open platform commission posting, if any.
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE reference_type = 'pos_sale'
     AND reference_id = v_sale.id
     -- 985: a credit sale's commission is written 'deferred' and only becomes
     -- 'computed' when the debt is collected. A void of an uncollected credit
     -- sale must reverse it too, or the platform keeps a commission on a sale
     -- that no longer exists.
     AND status IN ('computed', 'deferred');
  -- Reverse what is still OWED on this sale, not "one reversal per charge row".
  -- Keying on the charge row made the check "is there any reversal for this sale", so a
  -- partial return that had already reversed part of the charge suppressed the void's
  -- own reversal entirely and the remaining debt survived on a voided sale. The amount
  -- is the identity: one reversal for the outstanding balance, and the check asks
  -- whether that balance has already been reversed.
  INSERT INTO public.pos_debt_ledger
    (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
  SELECT v_sale.merchant_id, v_sale.pos_customer_id, p_sale_id,
         md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid,
         'reversal', b.open_amt, 'عكس مديونية لإلغاء العملية', p_actor
    FROM (SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount
                                         WHEN 'reversal' THEN -d.amount
                                         WHEN 'payment' THEN -d.amount ELSE 0 END), 0) AS open_amt
            FROM public.pos_debt_ledger d WHERE d.sale_id = p_sale_id) b
   WHERE v_sale.pos_customer_id IS NOT NULL
     AND b.open_amt > 0
     AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                      WHERE r.sale_id = p_sale_id AND r.kind = 'reversal'
                        AND r.client_op_id = md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid)
  ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  UPDATE public.pos_sales
     SET voided_at = now(), voided_by = p_actor,
         void_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
         status = 'voided', updated_at = now()
   WHERE id = v_sale.id;
  RETURN jsonb_build_object('id', p_sale_id, 'voided', true);
END;
$function$;

-- 5. The return: the target arithmetic is in grams for a weight line, and the ledger names the unit.
DO $gm1142a$
BEGIN
  IF to_regclass('public.pos_returns') IS NULL THEN
    RAISE NOTICE '1142: % is not on this database, so this body lands where the ledger does', 'public.pos_returns';
    RETURN;
  END IF;
  EXECUTE $m1142a$CREATE OR REPLACE FUNCTION public.cashier_return_sale(p_merchant_id uuid, p_sale_ref text, p_lines jsonb,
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
  v_applied numeric; v_restore numeric; v_target numeric; v_restored numeric; v_prod uuid;
  -- 1142: the unit the line's applied amount is in, and therefore the unit of the target
  -- arithmetic below.
  v_kind text; v_unit text;
  v_plan jsonb := '[]'::jsonb; v_row jsonb;
  v_total numeric := 0;
  v_t numeric; v_rprev numeric; v_rnew numeric;
  v_cash_pay numeric := 0; v_def_pay numeric := 0; v_has_pay boolean;
  v_cash numeric := 0; v_def numeric := 0; v_other numeric;
  v_open_debt numeric := 0;
  v_cstat text := 'none'; v_flag boolean := false; v_comm numeric; v_msg text; v_pc_rate numeric;
  v_remaining jsonb;
  v_zero boolean; v_has_zero boolean := false; v_note text;
  v_rows int;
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
    -- The replay must answer with the same shape as the first call, including which lines were
    -- goods-only. It CANNOT infer that from total_refund = 0: a return can total zero because every
    -- line priced to zero (the zero-value outcome) or because the amounts cancelled across lines,
    -- and the two are not the same answer. So it is read back from the stored lines, per line, on
    -- the same rule the forward path applies - amount zero and quantity non-zero.
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'sale_id', v_ex.sale_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash,
      'refund_debt', v_ex.refund_debt, 'refund_other', v_ex.refund_other,
      'lines', (SELECT COALESCE(jsonb_agg(jsonb_build_object('line_index', rl.line_index, 'qty', rl.qty,
                          'amount', rl.amount, 'zero_value', (rl.amount = 0 AND rl.qty > 0))
                          ORDER BY rl.line_index), '[]'::jsonb)
                  FROM public.pos_return_lines rl WHERE rl.return_id = v_ex.id),
      'zero_value', EXISTS (SELECT 1 FROM public.pos_return_lines rl
                             WHERE rl.return_id = v_ex.id AND rl.amount = 0 AND rl.qty > 0));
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
       OR COALESCE(v_el->>'qty', '') !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$'
       OR COALESCE(v_el->>'zero_value', 'false') !~ '^(true|false)$' THEN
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
    -- 1142: is this line sold by weight? Ask the product, exactly the way the restore below asks
    -- it, and fall back to the unit the sale recorded. The stored `is_weight_based` flag is what
    -- the till CLAIMED at sale time, and the till does not send it, so a weight line arrives
    -- stamped false; refusing 0.5 on the strength of that stamp made every half-kilo return
    -- impossible. Two copies of one rule that disagree are a defect whichever one is right, and
    -- the copy below is the one that also knows about a product whose kind changed after the sale.
    SELECT p.base_unit_kind INTO v_kind FROM public.products p
     WHERE p.id::text = COALESCE(v_item->>'product_id', '') AND p.merchant_id = p_merchant_id;
    IF v_qty <= 0 OR (COALESCE(v_kind, '') <> 'weight'
                      AND COALESCE(v_item->>'stock_applied_unit', '') <> 'kg'
                      AND NOT COALESCE((v_item->>'is_weight_based')::boolean, false)
                      AND v_qty <> trunc(v_qty)) THEN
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
    -- Half 1: a line whose share of the money is zero is named, with its refundable quantity, so the
    -- till can offer the whole remaining line - the only selection whose cumulative rounding can
    -- still produce the money left on that line. Nothing is written: this is a refusal.
    -- Half 2: a caller that marks the line 'zero_value' is asking for the goods back with no money.
    -- That is honoured only when the line really prices to zero; a line with money on it is refused
    -- rather than paid out as nothing.
    v_zero := COALESCE(v_el->>'zero_value', 'false') = 'true';
    IF v_zero AND v_amt <> 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE_NOT_ZERO', 'line_index', v_idx,
                                'amount', v_amt, 'refundable_qty', v_q - v_cprev);
    END IF;
    IF NOT v_zero AND v_amt = 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE_LINE', 'line_index', v_idx,
                                'name', v_item->>'name', 'net_total', v_n,
                                'refundable_qty', v_q - v_cprev);
    END IF;
    IF v_zero THEN v_has_zero := true; END IF;
    v_prod := NULLIF(v_item->>'product_id', '')::uuid;
    v_applied := COALESCE(NULLIF(v_item->>'stock_applied', '')::numeric, v_q);
    -- 1142: a weight line's applied amount is kilos and the ledger it feeds is grams. The whole
    -- target arithmetic moves into grams for that kind, which is also what makes the trunc below
    -- safe: it is truncating grams, where the residue is under a gram.
    SELECT p.base_unit_kind INTO v_kind FROM public.products p
     WHERE p.id = v_prod AND p.merchant_id = p_merchant_id;
    IF v_kind = 'weight' OR COALESCE(v_item->>'stock_applied_unit', '') = 'kg' THEN
      v_applied := round(v_applied * 1000);
      v_unit := 'gram';
    ELSE
      v_unit := 'piece';
    END IF;
    -- THE CUMULATIVE TARGET, TRUNCATED ONCE, MINUS WHAT WAS ACTUALLY RESTORED.
    -- trunc, not round, and for a weight line this now truncates GRAMS (1142). A gram is small
    -- enough that the residue is negligible, so trunc is safe here for that reason - not because
    -- understating a shelf is an acceptable trade. In the piece domain it was never safe: trunc(0.5)
    -- is 0, so a returned half-kilo line put nothing back at all, the goods came over the counter
    -- and the shelf never learned. round is wrong in both domains for the original reason - it
    -- makes the shelf OVERSTATE stock, the app offers goods that are not there, and a customer at
    -- the counter is told no. The target is computed from the running total returned, so no
    -- sequence of partial returns can push the shelf above what the sale took.
    -- The old form subtracted a restore it only ASSUMED had happened:
    --   round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0)
    -- so when a restore was clamped to 0 - the products row did not match, or the line has no
    -- product_id - it kept subtracting that amount on every later return and the shelf stayed
    -- short forever. Reading stock_restored back reconciles the arithmetic with the record.
    -- products.stock_quantity being integer is what forces the choice at all; 1009 makes it
    -- numeric(12,3) and the rounding question disappears with it.
    -- The sum is NET ACROSS RETURNS AND UNDOS, and it is net without a second term:
    -- cashier_return_undo writes a mirror line for the undone return with qty negated and with
    -- whatever stock_restored makes the line's net total equal the target for the quantity that is
    -- still returned, so an undone return stops counting as restored here by arithmetic rather
    -- than by a filter. pos_returns_one_undo still refuses a second undo of the same return; this
    -- read does not touch that guard. THE INVARIANT THIS FILE KEEPS: for any sale line, the net
    -- stock_restored over its return lines equals trunc(applied * net qty returned / qty), whatever
    -- sequence of returns and undos produced the current set. Both writers maintain it; this read
    -- depends on it.
    SELECT COALESCE(sum(rl.stock_restored), 0) INTO v_restored
      FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);
    -- Integral where it is MADE. v_restored is sum() over numeric(12,3), so it carries scale 3
    -- even when it is zero; numeric subtraction takes the larger scale, so the difference is
    -- 3.000 for a whole-unit restore, and that is what `->>` would hand the ::int below. The
    -- trunc is on the difference, not a second rounding: same direction as the target above - a
    -- fractional remainder understates the shelf rather than overstating it.
    v_restore := trunc(GREATEST(v_target - v_restored, 0));
    v_total := v_total + v_amt;
    v_plan := v_plan || jsonb_build_object('line_index', v_idx, 'name', v_item->>'name', 'qty', v_qty,
                                            'amount', v_amt, 'product_id', v_prod, 'restore', GREATEST(v_restore, 0),
                                            'restore_unit', v_unit, 'zero', v_zero);
  END LOOP;
  -- Last line of defence: with the per-line check above, v_total = 0 means every line was marked
  -- 'zero_value'. If a later edit relaxes that check, this still refuses to write a return with no
  -- money and no explicit flag.
  IF v_total <= 0 AND NOT v_has_zero THEN RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE'); END IF;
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
      -- 985: the debt still open is charges minus reversals MINUS PAYMENTS. Summing
      -- only charge and reversal made a payment invisible here: collect a 100 credit
      -- sale, return it in full, and the whole refund was booked as debt relief, so the
      -- ledger ended at -100 (the customer in credit) while no cash moved and the money
      -- they had actually paid was never given back. With payments in the sum, the
      -- refund is cash for what was collected and debt relief only for what was not.
      SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'reversal' THEN -d.amount
                                       WHEN 'payment' THEN -d.amount ELSE 0 END), 0)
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
  v_note := 'مرتجع رقم ' || v_num || CASE WHEN v_total = 0 THEN ' بدون مبلغ' ELSE '' END;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return', v_sale.id, v_shift.id, p_client_op_id,
          NULLIF(btrim(coalesce(p_reason, '')), ''), v_total, v_cash, v_def, v_other, v_uid);

  FOR v_row IN SELECT * FROM jsonb_array_elements(v_plan) LOOP
    v_restore := 0;
    IF NULLIF(v_row->>'product_id', '') IS NOT NULL AND (v_row->>'restore')::numeric > 0 THEN
      -- 1142: the restore goes back into the column the sale took it out of.
      IF COALESCE(v_row->>'restore_unit', 'piece') = 'gram' THEN
        UPDATE public.products SET stock_grams = COALESCE(stock_grams, 0) + (v_row->>'restore')::int, updated_at = now()
         WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id
        RETURNING 1 INTO v_rows;
      ELSE
        UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
         WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL
        RETURNING 1 INTO v_rows;
      END IF;
      -- R11: the row count comes from the UPDATE it belongs to, not from ROW_COUNT. RETURNING 1
      -- INTO leaves v_rows NULL when nothing matched, which is the same fact the count expressed.
      -- Zero rows is CORRECT when the product row is untracked or gone: the return still records the
      -- goods and the money, no movement row is written, and stock_restored records 0, so the ledger
      -- stays true. Refusing a return of goods the shop still has to take back because the shelf was
      -- never counted would be the worse bug. Zero is WRONG when the row exists, is in this merchant,
      -- and is tracked: then the update should have matched and did not, and saying nothing would
      -- report stock moved when it did not.
      IF v_rows IS NULL THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = (v_row->>'product_id')::uuid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but its stock did not move', (v_row->>'product_id');
        END IF;
      END IF;
      IF v_rows IS NOT NULL THEN
        v_restore := (v_row->>'restore')::numeric;
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, (v_row->>'product_id')::uuid, 'return', v_restore, v_note, v_uid, v_sale.id);
      END IF;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored, stock_restored_unit)
    VALUES (v_id, v_sale.id, (v_row->>'line_index')::int, v_row->>'name', (v_row->>'qty')::numeric,
            (v_row->>'amount')::numeric, v_restore, COALESCE(v_row->>'restore_unit', 'piece'));
  END LOOP;

  IF v_def > 0 THEN
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-debt:' || v_id::text)::uuid,
            'reversal', v_def, 'مرتجع رقم ' || v_num, v_uid);
  END IF;

  IF v_total > 0 THEN
    v_cstat := public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew);
  END IF;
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
                'qty', x->'qty', 'amount', x->'amount', 'zero_value', x->'zero')) FROM jsonb_array_elements(v_plan) x),
    'remaining', v_remaining, 'commission_flag', v_flag, 'zero_value', v_has_zero,
    'returned_total', v_rnew, 'sale_total', v_t);
END;
$function$;$m1142a$;
END;
$gm1142a$;


-- 6. The undo: the mirror is computed and applied in the domain the return recorded.
DO $gm1142b$
BEGIN
  IF to_regclass('public.pos_returns') IS NULL THEN
    RAISE NOTICE '1142: % is not on this database, so this body lands where the ledger does', 'public.pos_returns';
    RETURN;
  END IF;
  EXECUTE $m1142b$CREATE OR REPLACE FUNCTION public.cashier_return_undo(p_merchant_id uuid, p_return_id uuid, p_client_op_id uuid)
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
  v_item jsonb; v_pid uuid;
  v_q numeric; v_applied numeric;
  v_q_all numeric; v_s_all numeric; v_q_live numeric; v_mirror numeric; v_rows int;
  -- 1142: the unit this line's stock_restored is in, so the mirror is computed and applied in the
  -- domain the return wrote.
  v_kind text; v_unit text;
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

  -- THE SHELF ADJUSTMENT IS DERIVED FROM THE LIVE RETURNS, NOT MIRRORED FROM THE ONE BEING UNDONE.
  -- The old form copied the undone line's stock_restored, negated, into the mirror line and moved
  -- the shelf by exactly that. It is wrong whenever the per-return increments did not divide
  -- evenly, because each increment is a truncated cumulative difference and what one return
  -- recorded is not what the remaining set is owed. Sale of three units, a return of one, another
  -- return of one, then undo the FIRST: the second return still records 1, while the derived total
  -- for one unit returned is trunc(3*1/3) = 1 - consistent - but on a line whose stock_applied is 1
  -- the same sequence records 0, 0, 1, and undoing the first leaves the third's 1 standing while
  -- the derived total for the two units still returned is trunc(1*2/3) = 0. The shelf then holds a
  -- unit the shop does not have, and every later return reads v_restored above its target and
  -- restores nothing, so the error is permanent rather than transient.
  -- So the mirror carries whatever makes the line's NET total equal the target for the quantity
  -- still returned, and the shelf moves by that same number. It is normally negative - removing a
  -- return can only lower the derived total - and it is positive exactly when the records were
  -- already BELOW the derived total, which happens when a restore was clamped to 0 because the
  -- products row did not match. In that case the undo repairs the record instead of mirroring it.
  -- The net sums are taken over every line of the pair - the originals and any earlier mirrors -
  -- because that is what cashier_return_sale reads when it computes the next restore.
  FOR v_line IN SELECT * FROM public.pos_return_lines WHERE return_id = v_r.id ORDER BY id LOOP
    v_item := v_sale.items -> v_line.line_index;
    v_q := COALESCE(NULLIF(v_item ->> 'qty', '')::numeric, 0);
    -- 1142: the recorded unit wins, because that is the number being reversed; the product's kind
    -- is the fallback for a row written before the unit was recorded.
    SELECT p.base_unit_kind INTO v_kind FROM public.products p
     WHERE p.id = NULLIF(v_item ->> 'product_id', '')::uuid AND p.merchant_id = p_merchant_id;
    v_unit := CASE WHEN COALESCE(v_line.stock_restored_unit, 'piece') = 'gram'
                        OR v_kind = 'weight' THEN 'gram' ELSE 'piece' END;
    IF v_q > 0 THEN
      SELECT COALESCE(sum(rl.qty), 0), COALESCE(sum(rl.stock_restored), 0)
        INTO v_q_all, v_s_all
        FROM public.pos_return_lines rl
       WHERE rl.sale_id = v_line.sale_id AND rl.line_index = v_line.line_index;
      v_q_live := v_q_all - v_line.qty;
      v_applied := COALESCE(NULLIF(v_item ->> 'stock_applied', '')::numeric, v_q);
      IF v_unit = 'gram' THEN v_applied := round(v_applied * 1000); END IF;
      v_mirror := trunc(v_applied * v_q_live / v_q) - v_s_all;
    ELSE
      -- The sale no longer carries this line, so there is nothing to derive from: cancel exactly
      -- what the return recorded. This is the old behaviour, kept only for that case.
      v_mirror := -v_line.stock_restored;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored, stock_restored_unit)
    VALUES (v_id, v_line.sale_id, v_line.line_index, v_line.name, -v_line.qty, -v_line.amount, v_mirror, v_unit);
    v_pid := NULLIF(v_item ->> 'product_id', '')::uuid;
    IF v_mirror <> 0 AND v_pid IS NOT NULL THEN
      IF v_unit = 'gram' THEN
        UPDATE public.products p SET stock_grams = GREATEST(0, COALESCE(p.stock_grams, 0) + v_mirror::int), updated_at = now()
         WHERE p.merchant_id = p_merchant_id AND p.id = v_pid
        RETURNING 1 INTO v_rows;
      ELSE
        UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
         WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid
        RETURNING 1 INTO v_rows;
      END IF;
      -- R11: the row count comes from the UPDATE it belongs to. RETURNING 1 INTO leaves v_rows
      -- NULL when nothing matched.
      -- Same rule as the restore: zero is correct for an untracked or missing product, and wrong when
      -- the row is here, is tracked, and did not move.
      IF v_rows IS NULL THEN
        IF EXISTS (SELECT 1 FROM public.products p
                    WHERE p.id = v_pid
                      AND p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL) THEN
          RAISE EXCEPTION 'RETURN_STOCK_NOT_MOVED: product % is tracked and in this merchant but the undo did not move its stock', v_pid;
        END IF;
      END IF;
      IF v_rows IS NOT NULL THEN
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, v_pid, 'return_undo', v_mirror, 'إلغاء مرتجع رقم ' || v_r.number, v_uid, v_sale.id);
      END IF;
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
$function$;$m1142b$;
END;
$gm1142b$;

-- ───────────────────── A9: post-check ──────────────────────────────────────
-- The returns-gap chain cross-checks these two bodies by hash, and its rule is that the number it
-- checks against is the one the LAST file to install the body asserts in its own post-check. 1142
-- is now that file for both, so the assertion has to live here or the chain would be checking the
-- migrations against a number it wrote for itself. Both numbers below were measured on a database
-- that had run this file: md5(prosrc) and length(prosrc) of the body as installed, not of the text
-- between the outer dollar tags in this file, which is the enclosing statement, not the body.
-- Skipped when pos_returns is absent: the guard above decides that the bodies are not installed
-- there, and a post-check that demanded them would refuse a target this file is written to accept.
DO $pc1142$
DECLARE
  v_src text;
BEGIN
  IF to_regclass('public.pos_returns') IS NULL THEN
    RETURN;
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1142 post-check: cashier_return_sale is missing after this migration';
  END IF;
  IF md5(v_src) <> '892b49491808c2817b49091de5da1c8c' OR length(v_src) <> 20492 THEN
    RAISE EXCEPTION '1142 post-check: cashier_return_sale is not the body this file installs (md5 %, length %; expected 892b49491808c2817b49091de5da1c8c / 20262)', md5(v_src), length(v_src);
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1142 post-check: cashier_return_undo is missing after this migration';
  END IF;
  IF md5(v_src) <> '162a17adad9711aa7fb52a1140a9e4f4' OR length(v_src) <> 9288 THEN
    RAISE EXCEPTION '1142 post-check: cashier_return_undo is not the body this file installs (md5 %, length %; expected 162a17adad9711aa7fb52a1140a9e4f4 / 9122)', md5(v_src), length(v_src);
  END IF;
END
$pc1142$;
