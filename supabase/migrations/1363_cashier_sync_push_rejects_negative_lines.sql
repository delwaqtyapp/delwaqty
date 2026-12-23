-- 1363_cashier_sync_push_rejects_negative_lines.sql
-- A sale line cannot be zero or negative, and the offline push refuses one instead of
-- walking the shelf up.
--
-- THE BODY THIS FILE REPLACES IS THE CHAIN-COMPOSED ONE, NOT 1115'S. 1115 creates the
-- function, but 1242 rewrites two anchors of it and 1252 rewrites eight more, so the body a
-- normal chain installs is the composition, not any single file's text. Measured with
-- `python3 tool/sqlbody.py chain --function cashier_sync_push <the 30 migrations that name
-- it>` at master 58cef3b12: 27 stages, the last being 1252's 90-char anchor replaced by 552
-- characters, leaving 0073338caf026d143a9711a7512ef660 / 44956.
-- A pin taken from `sqlbody.py body 1115_...` gives 96bd192d / 39744, which is a measurement
-- of a file and not of the function: a guard built on it refuses on a correct install. That
-- is the defect this file was re-cut for, and it is why both numbers below come from `chain`.
--
-- The defect, at the composed body's own line numbers (counted in the composed text, which is
-- what runs):
--   :271   v_qty := (v_item->>'qty')::numeric;      the qty comes from the client payload
--   :391   the repricing call is gated by `v_qty BETWEEN 1 AND 50`, so a negative qty skips
--          repricing and the line is kept anyway
--   :430   IF v_qty < 0 THEN v_has_return := true;   the body still EXPECTS a negative line
--   :485   v_qty read again for the stock
--   :547   v_applied := LEAST(v_prev_stock, v_qty);
--   :549   SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int)
--   :551   INSERT INTO pos_stock_moves (..., 'sale', -v_applied, ...)
-- So a negative line subtracts a negative: the shelf goes UP. A cart of qty 2 then qty -1 on a
-- product seeded at 10 ends at 9 (10-2=8, then 8-(-1)=9), and the movement written is +1 of
-- kind 'sale', which a reconciliation that sums sale moves reads as goods sold.
--
-- The money side was measured and is neutralised: the per-line discount is bounded by
-- v_unit * v_qty, so a negative line cannot manufacture a credit. The defect is the shelf
-- count, not the till. A reader will assume the worse thing; it is this one.
--
-- The figure this replaces: the same defect was measured on 7 December as leaving 7 instead of
-- 8, the opposite direction, against a body the sign landed the other way under. The numbers
-- above are measured at 58cef3b12.
--
-- IDEMPOTENCY COMES FIRST. The duplicate decision is the ON CONFLICT (merchant_id,
-- idempotency_key) on the pos_sales insert, which answers a retry with ok/duplicate. The
-- refusal here therefore fires only for an op the server has NOT recorded, and it says so in
-- the SQL rather than relying on statement order. Without that condition, a till retrying an
-- op that was accepted before this file existed - one that carries a negative line, which was
-- legal then - would be told INVALID_QTY instead of "already done", and the op would sit in
-- the queue forever. That regression is the reason this condition exists.
--
-- MEASURED ON THE RE-CUT'S CI RUN (2026-12-14), correcting the first cut's
-- arithmetic: a negative line contributes 0 to the server total, not -100.
-- The discount clamp LEAST(GREATEST(discount,0), v_unit * v_qty) gives -100
-- for a -1 line at 100, so its line total is round(-100 - (-100)) = 0 and a
-- 2-and--1 cart totals 200 on the server. The first cut's test case E paid
-- 100 (the till's arithmetic) and was refused PAYMENT_SUM_SHORT before the
-- insert - the same refusal the pre-1363 body gives that payload, since the
-- clamp and the payment check are 1226's. Case E now pays the server total
-- so the retry reaches the ON CONFLICT, which is the only shape in which
-- the idempotency ordering can be observed.
--
-- ONE DOOR. A negative sale line enters here and nowhere else:
--   - pos_create_sale refuses qty <= 0 already: 1000:228-231 raises INVALID_QTY.
--   - pos_stock_apply's three helpers refuse p_qty <= 0 at 1239:302, 1239:364 and 1239:411.
--   - pos_void_sale takes a sale id, not lines, so the void path carries no qty.
--
-- THE REFUSAL IS SAFE IN A QUEUE. Each op runs inside its own block whose EXCEPTION WHEN
-- OTHERS (composed body :816-819 in the 1115 numbering, unchanged by 1242 and 1252) appends
-- {op_id, ok:false, reason: SQLERRM} and rolls that op back, so a refused op is reported and
-- the rest of the push proceeds with nothing written for it.
--
-- THE TOKEN IS INVALID_QTY because the till already has a branch for it: pos_create_sale
-- raises the same token, and the till decides what to tell the merchant by substring-matching
-- the reason, so a new token would land in a branch nobody has written.
--
-- THE BOUNDARY IS <= 0, matching pos_create_sale rather than a rule of this file's own. A
-- zero-quantity line is not a sale line either, and two doors that disagree by one boundary
-- value is the drift that costs an afternoon later.
--
-- THE BODY IS RE-EMITTED WHOLE, AND INSIDE THIS FILE'S OWN DO BLOCK. Both halves matter:
--   - whole, because the change is a new statement inside a loop and there is no anchor to
--     replace; the only difference from the composed body is the block below, and the
--     post-check asserts the lines it must not have lost.
--   - inside the DO block, executed with EXECUTE, because a RETURN in a DO block does not
--     stop a top-level statement that follows it. The first cut of this file had the guard in
--     a block and the CREATE at top level, so on an already-installed body the guard said
--     "nothing to do" and the CREATE ran anyway. Here a RETURN leaves the block before the
--     EXECUTE, which is the only form that makes the no-op a no-op. 881_carries_837 does the
--     same thing with EXECUTE $ddl881$.
--
-- WHAT THE EXECUTE FORM COSTS, so nobody is surprised by it: a body installed through EXECUTE
-- is not visible to `python3 tool/sqlbody.py body` or `chain`, which answer "no installed body"
-- and leave 1363 with no stage in the replay. That does not make the post-image unmeasurable: it
-- is the composed body with this file's one edit applied, computed in the same run that produced
-- the pre-image, and the literal below has to equal it byte for byte. That equality is what the
-- first cut got wrong. There the literal carried a second leading linefeed the composed body
-- does not have, so prosrc was 45758 characters against a pin of 45757, and the post-check
-- refused the body this file had just installed. A leading newline inside a dollar-quoted body
-- is invisible in the file and decisive in the comparison: the convention is characters from the
-- first character inside the delimiters, and both numbers come from the composed text, never
-- from the file as typed.
--
-- THE TWO PINS, both from `sqlbody.py chain` and both stated so a reader who finds one finds
-- the other:
--   pre-image, the chain-composed body this file replaces: 0690909db89173c0a0cc6e1964f94b93 / 46674 characters
--   post-image, the body this file installs:               d9bcff96d5517c57c89f75dea77eec7f / 48502 characters
--
-- RE-CUT ON MASTER 78b319ee (2026-12-14, Lane B G-batch). The first cut pinned the
-- composition measured at 58cef3b12 (0073338caf026d143a9711a7512ef660 / 44956 ->
-- 5195c6c5faa57ea42e2190f4318fc62f / 46487). Since then 1355_pharmacy_license_gate
-- merged below this number and anchor-patches cashier_sync_push twice: a v_med
-- declaration after v_foreign, and the medicine refusal after the FOREIGN_PRODUCT
-- block. At 1363's place in the chain the live body therefore carries 1355's two
-- inserts, and the old pin would refuse a correct install - or, worse, a re-emit
-- built on it would silently drop the medicine gate. The pins above are re-derived
-- on that body: the pre-image is the 58cef3b12 composition with 1355's two anchor
-- replacements applied (each anchor present exactly once in it), and the post-image
-- is that body with this file's one qty block inserted at the first
-- `v_qty := (v_item->>'qty')::numeric;` read, byte-for-byte the same edit as the
-- first cut. Cross-checked both ways: old post-image + 1355's replacements equals
-- new pre-image + the qty block. 1366, numbered above this file, anchor-patches
-- inside 1355's block (its three anchors are present exactly once in the
-- post-image above), so the chain 1355 -> 1363 -> 1366 composes. The defect
-- measurements earlier in this header were taken at 58cef3b12 and stand as the
-- record of the defect; 1355's declaration insert shifts the body's later line
-- numbers by one and its sale block sits after the foreign-product refusal.
-- The digest is md5 over the exact bytes between the dollar delimiters (what prosrc stores)
-- and the length is a character count, not bytes: the body carries Arabic in its messages.
--
-- A NOTE ON THE KEEPER'S LEDGER ROW: it records aea243b4e0e384710739697cff5da253 / 39981 for
-- this file, which was predicted from the qty < 0 version of the change, and 96bd192d / 39744
-- was the number the first cut carried before the composition was measured. The row records
-- what was expected; this file records what was written, and if they disagree the file is the
-- measurement.
--
-- ROLLBACK: supabase/rollback/1363_..._rollback.sql restores the composed body, pinned by the
-- same two numbers in the opposite order. Note what a rollback cannot do: the applier records
-- 1363 as applied, so after rolling back it will skip 1363 on the next chain run. Re-applying
-- means clearing that registry row first (or applying this file directly); the rollback's
-- header says the same thing, because a rollback that leaves a migration it cannot reapply is
-- a state somebody has to know about.
--
-- WHAT THIS MAKES UNREACHABLE RATHER THAN FIXES, deliberately, so each can have its own read:
--   - the v_has_return branch is now dead, since no new line can be negative;
--   - the negative stock_applied a later void of such a line would have read;
--   - the 'sale' movement of +1 that a reconciliation counts as goods sold.
--
-- Numbering: 1363, allocated by the keeper and recorded against a ledger row. The number
-- is below the production high-water (1378 at re-cut time); merging does not apply it -
-- application stays with the DB keeper channel, which also owns any renumbering.

DO $guard$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
  v_src text;
  v_stripped text;
  v_bad text[] := ARRAY[]::text[];
  v_hits int;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts
  -- bytes. A pin checked on the wrong encoding is a pin that fails for the wrong reason.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1363: refusing to pin cashier_sync_push on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  -- Resolved by name and arity, never by '...'::regprocedure: the cast raises for a missing
  -- function before the IS NULL branch below can name it.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'cashier_sync_push'
     AND pg_get_function_identity_arguments(p.oid) =
         'p_merchant_id uuid, p_ops jsonb, p_device_id uuid, p_device_secret text';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1363: public.cashier_sync_push(uuid,jsonb,uuid,text) does not exist; there is nothing to install over';
  END IF;
  -- Already this file's body: leave the block before the EXECUTE, which is the only way a
  -- no-op stays a no-op. A top-level CREATE after this block would run regardless.
  IF v_md5 = 'd9bcff96d5517c57c89f75dea77eec7f' THEN
    RAISE NOTICE '1363: cashier_sync_push is already this body (% characters), nothing to do', v_len;
    RETURN;
  END IF;
  IF v_md5 <> '0690909db89173c0a0cc6e1964f94b93' OR v_len <> 46674 THEN
    RAISE EXCEPTION '1363: cashier_sync_push is % / %, expected 0690909db89173c0a0cc6e1964f94b93 / 46674 (the chain composition at this number, the 1355 medicine gate included). Another migration has re-emitted this body since 1363 was re-cut; re-derive 1363 on the body that is now current instead of applying it blind', v_md5, v_len;
  END IF;

  EXECUTE $ddl1363$CREATE OR REPLACE FUNCTION public.cashier_sync_push(p_merchant_id uuid, p_ops jsonb, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text)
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
  v_med boolean; /* 1355 */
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
        -- 1355: a medicine line needs an approved pharmacy license
        -- proof. The refusal is the whole op, final, in the same shape
        -- as FOREIGN_PRODUCT: totals and payments do not split safely.
        -- Return lines (qty <= 0) are not gated - correcting a sale
        -- made while approved stays possible after a revoke. /* 1355 */
        v_med := false;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'items') LOOP
          IF COALESCE((v_item->>'qty')::numeric, 0) > 0 THEN
            v_prod := NULLIF(v_item->>'product_id','')::uuid;
            IF NULLIF(v_item->>'drug_catalog_id','') IS NOT NULL
               OR COALESCE((v_item->>'declared_medicine')::boolean, false)
               OR public._medicine_name_match(v_item->>'name')
               OR (v_prod IS NOT NULL AND EXISTS (
                     SELECT 1 FROM public.products mp
                      WHERE mp.id = v_prod AND mp.merchant_id = p_merchant_id
                        AND (mp.is_medicine
                             OR public._medicine_name_match(mp.name)
                             OR public._medicine_name_match(mp.name_ar)))) THEN
              v_med := true;
              EXIT;
            END IF;
          END IF;
        END LOOP;
        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id) THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', CASE WHEN public._pharmacy_license_status(p_merchant_id) = 'revoked'
                           THEN 'PHARMACY_LICENSE_REVOKED'
                           ELSE 'PHARMACY_LICENSE_REQUIRED' END);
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
          -- 1363: a sale line must be positive, and a NULL qty is refused with it. NULL is the
          -- value that slips past every comparison: `NULL <= 0` is NULL, not true, so a guard
          -- written as `v_qty <= 0` alone refuses nothing when the client sends no qty at all.
          -- An op the server has already recorded is a duplicate first, and the ON CONFLICT on
          -- idempotency_key below answers a retry with ok/duplicate; refusing it here would
          -- turn a retry - including a retry of an op accepted before this file existed - into
          -- an error the till cannot clear. The payment check between here and the insert still
          -- runs on a retry, against the server's own total: a negative line contributes 0 to
          -- that total, because its discount clamps to v_unit * v_qty (LEAST(0, -100) = -100,
          -- so round(-100 - (-100)) = 0). A retry whose payments match the server total
          -- therefore reaches the insert and gets the duplicate answer (test case E pays the
          -- server total, 200, for a 2-and--1 cart); a retry whose payments do not match is
          -- refused PAYMENT_SUM_* there, exactly as the body before this file refused it -
          -- the clamp and the check order are 1226's, not this file's, so no retry that
          -- could clear before this file is stuck by it.
          IF (v_qty IS NULL OR v_qty <= 0)
             AND NOT EXISTS (SELECT 1 FROM public.pos_sales s
                              WHERE s.merchant_id = p_merchant_id
                                AND s.idempotency_key = v_op_id::text) THEN
            RAISE EXCEPTION 'INVALID_QTY: a sale line carries qty %, and a sale line must be positive. A return is its own op and records its own movement through the returns path', v_qty;
          END IF;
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
              PERFORM set_config('pos.stock_kind', 'sale', true);
              PERFORM set_config('pos.stock_ledger', 'caller', true);
              PERFORM set_config('pos.stock_replay', '1', true);
              UPDATE public.products
                 SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
               WHERE id = v_prod AND merchant_id = p_merchant_id;
              PERFORM set_config('pos.stock_kind', '', true);
              PERFORM set_config('pos.stock_ledger', '', true);
              PERFORM set_config('pos.stock_replay', '', true);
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
        PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
        PERFORM set_config('pos.stock_ledger', 'caller', true);
        UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()
         WHERE id = v_prod AND merchant_id = p_merchant_id;
        PERFORM set_config('pos.stock_kind', '', true);
        PERFORM set_config('pos.stock_ledger', '', true);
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
$function$$ddl1363$;

  -- Post-check: the body this file installed, read from the live function rather than
  -- assumed, and the lines it must not have lost. RAISE, never ASSERT, for the same reason the
  -- guard raises: an applier can switch plpgsql.check_asserts off.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'cashier_sync_push'
     AND pg_get_function_identity_arguments(p.oid) =
         'p_merchant_id uuid, p_ops jsonb, p_device_id uuid, p_device_secret text';
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'cashier_sync_push'
     AND pg_get_function_identity_arguments(p.oid) =
         'p_merchant_id uuid, p_ops jsonb, p_device_id uuid, p_device_secret text';
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1363 post-check: cashier_sync_push is missing after this file installed it';
  END IF;
  IF v_md5 <> 'd9bcff96d5517c57c89f75dea77eec7f' OR v_len <> 48502 THEN
    v_bad := v_bad || format('the installed body is %s / %s, not d9bcff96d5517c57c89f75dea77eec7f / 48502', v_md5, v_len);
  END IF;
  v_hits := (length(v_src) - length(replace(v_src, 'INVALID_QTY: a sale line carries qty', '')))
            / length('INVALID_QTY: a sale line carries qty');
  IF v_hits <> 1 THEN
    v_bad := v_bad || format('the refusal appears %s time(s) in the installed body, expected exactly 1', v_hits);
  END IF;
  -- The refusal as the body actually composes it. This check used to search for a bare
  -- `IF v_qty <= 0`, which is the PREVIOUS body's literal: it does not exist in the body
  -- this file installs, so the check failed a correct install and a reader would have read
  -- that as a broken migration. When a body changes, every literal that describes it is a
  -- pin and moves with it.
  --
  -- Asserted on the body with its comments stripped, because a literal that survives only
  -- in a comment is not a guard, and a check that greps raw text cannot tell the two apart.
  v_stripped := regexp_replace(regexp_replace(v_src, '--[^\n]*', '', 'g'), '/\*.*?\*/', '', 'gs');
  IF position($p$IF (v_qty IS NULL OR v_qty <= 0)$p$ IN v_stripped) = 0 THEN
    v_bad := v_bad || 'the composed refusal `IF (v_qty IS NULL OR v_qty <= 0)` is not in the installed body; a line that carries no qty would be accepted';
  END IF;
  -- And the check has to be able to fail. The same predicate on the same body with the NULL
  -- arm removed must find nothing: a control that cannot fail is not a control.
  IF position($p$IF (v_qty IS NULL OR v_qty <= 0)$p$
                IN replace(v_stripped, 'v_qty IS NULL OR ', '')) <> 0 THEN
    v_bad := v_bad || 'the composed-refusal check does not discriminate: it matched a body with the NULL arm removed';
  END IF;
  IF position($p$AND NOT EXISTS (SELECT 1 FROM public.pos_sales s$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the idempotency condition is gone; a retry of an accepted op would be refused instead of reported as a duplicate';
  END IF;
  -- The lines the composed body had and this file must not have dropped while re-emitting.
  IF position($p$IF v_qty < 0 THEN v_has_return := true; END IF;$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the v_has_return line is gone; the re-emit lost a line it did not mean to touch';
  END IF;
  IF position($p$SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the stock walk is gone; the re-emit lost a line it did not mean to touch';
  END IF;
  IF position($p$GET DIAGNOSTICS v_inserted = ROW_COUNT;$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the ROW_COUNT line 1252 installs is gone; the re-emit lost a line it did not mean to touch';
  END IF;
  IF position($p$EXCEPTION WHEN OTHERS THEN$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the per-op EXCEPTION handler is gone; a refusal would abort the whole push instead of one op';
  END IF;
  -- And the 1355 medicine gate this re-cut's pre-image carries: a re-emit that dropped
  -- it would reopen medicine sales for unlicensed shops while reporting a qty fix.
  IF position($p$PHARMACY_LICENSE_REVOKED$p$ IN v_src) = 0
     OR position($p$v_med boolean; /* 1355 */$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the 1355 medicine gate is gone; the re-emit dropped the pharmacy licence refusal it was re-derived on';
  END IF;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1363 post-check: % problem(s), all of them: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE '1363: installed cashier_sync_push % / %, the refusal is present once', v_md5, v_len;
END
$guard$;
