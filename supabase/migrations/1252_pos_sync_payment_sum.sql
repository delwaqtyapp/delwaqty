-- 1252: cashier_sync_push compares the payments to the sale total, and refuses when they
-- disagree.
--
-- The defect this closes: the body 1115 installs inserts each payload payment into
-- public.pos_sale_payments (1115:557) and nothing compares their sum to v_total. A sale
-- totalling 200 with a single cash payment of 100 is accepted. Three things then disagree
-- about the same sale: pos_sales.total_amount is 200, platform_commissions is computed on
-- v_total (1115:591), and cashier_daily_close sums cash from pos_sale_payments - so the
-- drawer reconciles against 100 for a 200 sale, and the merchant is shown a commission on
-- money that was never taken.
--
-- The rule, as ruled: sum(payments) must equal v_total EXACTLY, with no tolerance, because
-- both sides round to 2dp and the payload carries no tender field, so there is no change
-- to give. Two names, not one, because a merchant disputing a refused sale needs to know
-- which way it went: PAYMENT_SUM_SHORT and PAYMENT_SUM_OVER.
--
-- WHY THE EQUALITY CAN BE EXACT, AND THE CASE THAT MAKES IT SO. "Both sides round to 2dp"
-- was an assumption in the first draft, and it was false on the server: the sale loop
-- accumulated v_unit * v_qty with no rounding and v_total was their unrounded sum. A shop
-- that sells by weight - a normal shop, not an edge, and the till's quick-line prompt asks
-- for kilos by name (MainWindow.xaml.cs:393) - rings 0.5 kg at 10.01: 5.005 here, 5.01 at
-- the till, and the guard answered PAYMENT_SUM_OVER on the till's own figure. No payment
-- could pass: 5.00 is SHORT, 5.01 is OVER, and 5.005 cannot be sent because the till rounds
-- every payment to 2dp (SaleBuilder.cs:83). So this file now rounds each line total to 2dp
-- before accumulating it, and rounds v_total, in the same direction as the till -
-- round(numeric) is half away from zero, which is MidpointRounding.AwayFromZero. Per line,
-- not once at the end: two 0.5 kg lines at 10.01 are 10.02 at the till and 10.010 before
-- rounding here, so a single rounding of the total would still refuse them. The test's
-- three W cases are that measurement, kept so the rounding cannot be "simplified" away.
--
-- The deferred portion is INSIDE the payments array (SaleBuilder.cs:83, auto-balance at
-- :168-182). So the comparison is sum(payments) against v_total and NEVER
-- sum(payments) + v_deferred. Writing the second one is the mistake this header exists to
-- prevent: it refuses every partly deferred sale, which is a refusal discovered on a
-- merchant's phone rather than in a test. v_deferred <= v_total is asserted separately,
-- after the payments loop, because the debt booked below is v_deferred and the equality
-- and the bound must not depend on each other to be true.
--
-- Where the guard sits: at v_total's assignment, before INSERT INTO public.pos_sales. A
-- refused sale is therefore never written, rather than written and rolled back. The op
-- rolls back and stays queued on the till, the same shape as 1080's qty refusal.
--
-- MEASURED, NOT ASSUMED (PR 1213, head e2936476, against the body this file replaces): a
-- payload with NO payments key is ACCEPTED today and writes no pos_sale_payments row (sale
-- d65490c2, total 200.00); a 100 payment against a 200 sale is ACCEPTED; a 300 payment
-- against a 200 sale is ACCEPTED; and an explicitly empty array on a 200 sale is ACCEPTED.
-- So absent and empty are both accepted today, and this file is what separates them:
-- absent stays accepted because it is the legacy shape, empty becomes PAYMENT_SUM_SHORT.
-- The same run showed the deferred shape refused as CUSTOMER_UNRESOLVED without a customer,
-- which is why the test seeds one rather than discovering it on the second run.

-- THE SAME MEASUREMENT, SECOND PASS (PR 1218, head e6f3b43c), for the two refusals the
-- first pass could not cover - because a case the old body already refuses is not testing
-- this guard:
--   * cash 300 + cash -100 on a 200 sale -> the OLD body REFUSES it, through
--     pos_sale_payments_amount_check. PAYMENT_NEGATIVE_AMOUNT therefore prevents nothing;
--     it turns a constraint sentence into a named refusal, and this file claims no more.
--   * cash 100 + deferred 300 on a 200 sale, with a real customer -> the OLD body ACCEPTS
--     it and books debt 300.00 against a sale of 200.00. DEFERRED_ABOVE_TOTAL is a real new
--     refusal, proven by measurement rather than by reasoning.
--
-- What the proof stubs: nothing. The test (supabase/tests/1252_pos_sync_payment_sum_test.sql)
-- runs the real function against real pos_sales, pos_sale_payments and pos_debt_ledger rows.
--
-- Pre-image, pinned: cashier_sync_push 96bd192dcf027a7e07e33eb1ffd9032c / 39744, the body
-- 1115 installs. If that pin does not hold this file REFUSES to apply rather than
-- overwrite whatever is there.
--
-- Two edits made while reviving 1120 as 1252, recorded so the pins are not a mystery:
--   * the bulk_price_pct duplicate-marker insert counted its own row with
--     GET DIAGNOSTICS ... ROW_COUNT, which tool/check_money_rowcount.py bans on a money
--     path. It now counts the inserted marker through a data-modifying CTE
--     (RETURNING 1, then count(*)): the same row, under the same partial unique index,
--     with 0 still meaning "the marker was already there". The installed body moved from
--     1a907afd211346b29b2584f7e84f90d7 / 44315 to e005ae34db530234e6b46c6a065dffd5 / 44790,
--     so this file's own postcheck and the rollback's post-image pin are re-measured.
--   * the rollback as written for 1120 pinned a post-image of
--     688206252019cb1b16b0236d61ea1390 / 43138 - the body from before c54cb6f75 rounded
--     each line - so it would have refused to undo this migration on any database where
--     it had applied. That pin is now the body above.
--
-- No top-level BEGIN/COMMIT: the Management API splits statements, and DDL is top-level.

DO $guard$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts
  -- bytes, and this body carries 68 non-ASCII bytes (Arabic) in its error text. A pin
  -- checked on the wrong encoding is a pin that fails for the wrong reason.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1226: refusing to pin cashier_sync_push on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  -- Resolved by name and arity, never by '...'::regprocedure: the cast raises for a
  -- missing function before the IS NULL branch below can name it, so a guard written that
  -- way reports a bare "does not exist" and the intended message is dead code.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'cashier_sync_push'
     AND pg_get_function_identity_arguments(p.oid) =
         'p_merchant_id uuid, p_ops jsonb, p_device_id uuid, p_device_secret text';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1226: public.cashier_sync_push(uuid,jsonb,uuid,text) does not exist; there is nothing to install over';
  END IF;
  -- Already this file's body: a rerun is a no-op, not a drift. Without this the second
  -- apply of 1115 would see its own body and report that some other migration had
  -- re-emitted the function, which is true of the pin and false of the world.
  IF v_md5 = 'e005ae34db530234e6b46c6a065dffd5' THEN
    RETURN;
  END IF;
  IF v_md5 <> '96bd192dcf027a7e07e33eb1ffd9032c' OR v_len <> 39744 THEN
    RAISE EXCEPTION '1226: cashier_sync_push is % / %, expected 96bd192dcf027a7e07e33eb1ffd9032c / 39744. Another migration has re-emitted this body since 1115 was written; re-derive 1226 on the body that is now current instead of applying it blind', v_md5, v_len;
  END IF;
END
$guard$;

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
  -- 1226: the sum of the payload's payments, accumulated before the sale row exists.
  v_pay_sum numeric;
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
  -- 1226: this line's total after the same 2dp rounding the till applies.
  v_line_total numeric;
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
          -- 1226: round THIS line to 2dp before anything is accumulated, because that is
          -- what the till does (SaleBuilder.cs:23, Math.Round(qty * unit - discount, 2,
          -- AwayFromZero)) and what the paper shows. Postgres round(numeric) is half away
          -- from zero, the same direction, so the two agree line for line.
          -- Per line, not once at the end: two 0.5 kg lines at 10.01 are 5.01 + 5.01 =
          -- 10.02 at the till and 10.010 here, so a single rounding of the total would
          -- still refuse the till's own 10.02. Do not move this rounding to v_total, and
          -- do not change it to round-half-even: either one reopens the refusal this file
          -- exists to prevent, on a weight sale, which is a normal shop.
          v_line_total := round(v_unit * v_qty - v_line_disc, 2);
          v_lines := v_lines || jsonb_build_object(
            'product_id', v_prod,
            'drug_catalog_id', NULLIF(v_item->>'drug_catalog_id','')::uuid,
            'name', v_item->>'name',
            'qty', v_qty,
            'unit_price', v_unit,
            'discount', v_line_disc,
            'line_total', v_line_total,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
            'client_priced', v_cp,
            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + v_line_total;
          v_gross := v_gross + (v_unit * v_qty);
          v_disc_total := v_disc_total + v_line_disc;
          IF v_qty < 0 THEN v_has_return := true; END IF;
        END LOOP;
        v_discount := LEAST(GREATEST(COALESCE((v_op->'payload'->>'discount_amount')::numeric, 0), 0),
                            v_subtotal);
        -- 1226: the discount is a 2dp figure and v_subtotal is now a sum of 2dp lines, so
        -- this subtraction is exact; the rounding is stated anyway, so that v_total is a
        -- money figure by construction and not by an accident of its inputs.
        v_total := round(v_subtotal - v_discount, 2);
        -- 1226: sum(payments) must equal v_total exactly, and it is checked HERE, where
        -- v_total becomes final and before the sale row is written, so a refused sale is
        -- never written rather than written and rolled back.
        --
        -- The deferred portion is INSIDE the payments array (SaleBuilder.cs:83, with the
        -- auto-balance at :168-182), so the comparison is against sum(payments) ALONE.
        -- Never sum(payments) + v_deferred: that is the mistake the next person makes, and
        -- it would refuse every partly deferred sale - a refusal found on a merchant's
        -- phone rather than in a test.
        --
        -- A payload with no payments key at all is the legacy web-POS sale, which carries
        -- payment_method and no payment rows. Measured against the body this file replaces:
        -- A payload with NO payments key is the legacy web-POS sale: measured ACCEPTED, with
        -- no payment rows written, against the body this file replaces (PR 1213, head
        -- e2936476). It is left alone on purpose - refusing it would refuse every historical
        -- sale on the first flush after the update.
        -- An explicitly empty array is a different thing and needs no special case: it sums
        -- to 0, so it is refused as SHORT whenever the sale is worth anything, and accepted
        -- when the sale is worth nothing, which is a fully discounted bill with nothing to
        -- pay.
        IF v_op->'payload' ? 'payments' THEN
          SELECT COALESCE(sum((p->>'amount')::numeric), 0) INTO v_pay_sum
            FROM jsonb_array_elements(v_op->'payload'->'payments') AS p;
          -- MEASURED, AND IT CORRECTS THE FIRST DRAFT OF THIS COMMENT: a negative row does
          -- NOT defeat the equality. pos_sale_payments_amount_check already refuses it -
          -- cash 300 and cash -100 against a 200 sale comes back with the constraint's own
          -- sentence on the body this file replaces (PR 1218, head e6f3b43c). So the money
          -- was never exposed, and this refusal is NOT a prevention.
          -- What it is worth is the shape of the refusal, the same call as 1080's
          -- MISSING_CLIENT_PRICE: the constraint names a column, this names the line, and a
          -- cashier can act on the second and not the first.
          IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_op->'payload'->'payments') AS p
                      WHERE (p->>'amount')::numeric < 0) THEN
            RAISE EXCEPTION 'PAYMENT_NEGATIVE_AMOUNT:%', v_pay_sum::text;
          END IF;
          IF v_pay_sum < v_total THEN
            RAISE EXCEPTION 'PAYMENT_SUM_SHORT:%', v_pay_sum::text;
          ELSIF v_pay_sum > v_total THEN
            RAISE EXCEPTION 'PAYMENT_SUM_OVER:%', v_pay_sum::text;
          END IF;
        END IF;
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
        -- 1226: the debt booked below is v_deferred, so a deferred portion above the sale
        -- would book a debt bigger than the bill. Equality on the sum already makes this
        -- unreachable for non-negative rows; it is asserted anyway, because the equality
        -- and this bound must not depend on each other to be true.
        IF v_deferred > v_total THEN
          RAISE EXCEPTION 'DEFERRED_ABOVE_TOTAL:%', v_deferred::text;
        END IF;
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
          -- R11: no GET DIAGNOSTICS on a money path. The count is the point here, so the
          -- insert reports its own row through a data-modifying CTE instead of ROW_COUNT:
          -- a conflicting marker returns no row, count(*) is 0, and the duplicate branch
          -- below is reached exactly as before. The marker row is the same row, under the
          -- same partial unique index.
          WITH marker AS (
            INSERT INTO public.pos_price_history (merchant_id, product_id, old_price, new_price, source, changed_by, client_op_id, perm_violation)
            VALUES (p_merchant_id, NULL, NULL, 0, 'bulk_pct', v_uid, v_op_id, NULLIF(v_perm, '[]'::jsonb))
            ON CONFLICT (merchant_id, client_op_id) WHERE client_op_id IS NOT NULL AND product_id IS NULL DO NOTHING
            RETURNING 1
          )
          SELECT count(*) INTO v_inserted FROM marker;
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

DO $post$
DECLARE
  v_src text;
  v_md5 text;
  v_len int;
  v_sum_at int;
  v_pay_insert_at int;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc), p.prosrc INTO v_md5, v_len, v_src
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'cashier_sync_push'
     AND pg_get_function_identity_arguments(p.oid) =
         'p_merchant_id uuid, p_ops jsonb, p_device_id uuid, p_device_secret text';
  IF v_md5 IS NULL OR v_md5 <> 'e005ae34db530234e6b46c6a065dffd5' OR v_len <> 44790 THEN
    RAISE EXCEPTION '1226 post: the installed body is not the one this migration carries (md5 %, length %)', v_md5, v_len;
  END IF;
  -- The guard must sit BEFORE the sale row is written. A body that carries the names but
  -- checks after the insert is the same guard written as a compensating action.
  v_sum_at := position('PAYMENT_SUM_SHORT' in v_src);
  v_pay_insert_at := position('INSERT INTO public.pos_sale_payments' in v_src);
  IF v_sum_at = 0 OR v_pay_insert_at = 0 OR v_sum_at > v_pay_insert_at THEN
    RAISE EXCEPTION '1226 post: the payment-sum refusal is missing, or sits after the sale row is written';
  END IF;
  IF position('PAYMENT_SUM_OVER' in v_src) = 0 THEN
    RAISE EXCEPTION '1226 post: the overpay refusal is missing';
  END IF;
  IF position('PAYMENT_NEGATIVE_AMOUNT' in v_src) = 0 THEN
    RAISE EXCEPTION '1226 post: the negative-amount refusal is missing';
  END IF;
  IF position('DEFERRED_ABOVE_TOTAL' in v_src) = 0 THEN
    RAISE EXCEPTION '1226 post: the deferred-above-total refusal is missing';
  END IF;
  IF position('v_deferred' in v_src) = 0 THEN
    RAISE EXCEPTION '1226 post: the deferred accumulator is gone';
  END IF;
END
$post$;
