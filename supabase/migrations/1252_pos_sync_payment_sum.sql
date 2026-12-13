-- 1252: the sync push refuses a sale whose payments do not equal its total.
--
-- Renumbered from 1226 (PR #1216, branch cashier/1120-payment-sum), which was written when
-- master's top was 1225 and died the way every block in this repo dies: master took 1227,
-- 1228, 1230 and 1234 while it sat, so 1226 was at or below the ceiling and
-- tool/apply_migration.py would have refused it by name.
--
-- WHAT THIS FILE INSTALLS, AND WHY IT IS A DELTA RATHER THAN A WHOLE BODY
--
-- 1242_pos_stock_exact_kinds.sql rewrites public.cashier_sync_push too: it wraps the two
-- product stock updates in pos.stock_kind / pos.stock_ledger / pos.stock_replay markers, and
-- the stock ledger depends on those markers. 1242 runs before this file, because the chain
-- applies by filename.
--
-- So this file does not carry a whole body of its own. A whole-body install would have to
-- pin the body 1242 leaves - and if that pin were ever satisfied by the body 1115 installs
-- instead, the install would silently delete 1242's markers from a function the ledger
-- trusts. Instead this file applies the payment-sum guard to whatever body is live, by
-- anchored replaces, and then proves two things: the guard is in the installed body, and if
-- the body carried 1242's markers before, it still carries them after. That composes with
-- 1242 in either direction and it cannot drop 1242's work.
--
-- The replaces are the exact edits that separate 1115's body from the body this migration
-- used to install as a literal, so nothing but the guard is added, and every anchor is
-- asserted present exactly once before it is applied.
--
-- THE GUARD
--
-- sum(payments) must equal v_total exactly, both directions, named PAYMENT_SUM_SHORT and
-- PAYMENT_SUM_OVER, checked at v_total's assignment and before INSERT INTO public.pos_sales,
-- so a refused sale is never written. Each line total is rounded to 2dp first, because that
-- is what the till does (SaleBuilder.cs:23 and :100); rounding only the total still refuses
-- a till's own figure on a weight sale. The deferred portion is inside the payments array
-- (SaleBuilder.cs:83), so the comparison is against sum(payments) alone - never
-- sum(payments) + v_deferred. A payload with no payments key is the legacy web-POS sale and
-- is left alone on purpose: refusing it would refuse every historical sale on the first
-- flush after the update. A negative payment row is already refused by
-- pos_sale_payments_amount_check; PAYMENT_NEGATIVE_AMOUNT only gives that refusal a name and
-- a line. DEFERRED_ABOVE_TOTAL is a real new refusal, proven by measurement: cash 100 +
-- deferred 300 on a 200 sale is accepted by the body this replaces and books 300.00 of debt.
--
-- R11, and why this file does not convert the one site in this body: the bulk_price_pct
-- duplicate marker learns whether its own row landed with GET DIAGNOSTICS ... ROW_COUNT.
-- That read is 615's, 615 is baselined for it, and this file leaves it exactly as 615 wrote
-- it - converting it here would change a money path this revival is not about, and because
-- this file installs a delta rather than a body it never carries that text at all.
--
-- WHAT THE ROLLBACK DOES
--
-- supabase/rollback/1252_pos_sync_payment_sum_rollback.sql reverses these same seven edits,
-- anchored the same way, and proves the guard is gone and 1242's markers survived. It does
-- not restore a whole body either. (The rollback written for 1120 restored 1115's body
-- literally and pinned the body 1120 installed as 688206252019cb1b16b0236d61ea1390 / 43138 -
-- the body from before c54cb6f75 rounded each line - so it would have refused to undo this
-- migration on any database where it had applied. No checker compares a rollback's pin with
-- the body its migration installs, which is why that survived.)
--
-- RELEASE ORDER: #1256 (the till's 0.011 tolerance in SaleBuilder.Close) must be on master
-- before this is applied to a database a till talks to. Applying this guard first turns a
-- sale the till accepted into one the server refuses: money taken, a bill that cannot
-- upload. Landing in the repository is not applying it.
--
-- No top-level BEGIN/COMMIT: the Management API splits statements, and DDL is top-level.

DO $cashier_sync_push_payment_sum$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  v_src text;
  v_def text;
  v_had_markers boolean;
BEGIN
  ASSERT v_oid IS NOT NULL, '1252: public.cashier_sync_push(uuid,jsonb,uuid,text) is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%PAYMENT_SUM_OVER%' THEN
    RAISE NOTICE '1252: the payment-sum guard is already installed, skipped';
    RETURN;
  END IF;
  -- 1242's markers are the stock ledger's contract; record whether the live body has
  -- them so the postcheck can insist they survive.
  v_had_markers := v_src LIKE '%pos.stock_replay%';
  v_def := pg_get_functiondef(v_oid);
  ASSERT position($g$  v_pay jsonb;
  v_deferred numeric;
$g$ IN v_def) > 0, '1252: anchor 1 not found in cashier_sync_push';
  v_def := replace(v_def, $g$  v_pay jsonb;
  v_deferred numeric;
$g$, $g$  v_pay jsonb;
  -- 1226: the sum of the payload's payments, accumulated before the sale row exists.
  v_pay_sum numeric;
  v_deferred numeric;
$g$);
  ASSERT position($g$  v_pay jsonb;
  v_deferred numeric;
$g$ IN v_def) = 0, '1252: anchor 1 still present after replace';
  ASSERT position($g$  v_line_disc numeric;
  v_discount numeric;
$g$ IN v_def) > 0, '1252: anchor 2 not found in cashier_sync_push';
  v_def := replace(v_def, $g$  v_line_disc numeric;
  v_discount numeric;
$g$, $g$  v_line_disc numeric;
  -- 1226: this line's total after the same 2dp rounding the till applies.
  v_line_total numeric;
  v_discount numeric;
$g$);
  ASSERT position($g$  v_line_disc numeric;
  v_discount numeric;
$g$ IN v_def) = 0, '1252: anchor 2 still present after replace';
  ASSERT position($g$                               v_unit * v_qty);
          v_lines := v_lines || jsonb_build_object(
$g$ IN v_def) > 0, '1252: anchor 3 not found in cashier_sync_push';
  v_def := replace(v_def, $g$                               v_unit * v_qty);
          v_lines := v_lines || jsonb_build_object(
$g$, $g$                               v_unit * v_qty);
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
$g$);
  ASSERT position($g$                               v_unit * v_qty);
          v_lines := v_lines || jsonb_build_object(
$g$ IN v_def) = 0, '1252: anchor 3 still present after replace';
  ASSERT position($g$            'discount', v_line_disc,
            'line_total', v_unit * v_qty - v_line_disc,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
$g$ IN v_def) > 0, '1252: anchor 4 not found in cashier_sync_push';
  v_def := replace(v_def, $g$            'discount', v_line_disc,
            'line_total', v_unit * v_qty - v_line_disc,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
$g$, $g$            'discount', v_line_disc,
            'line_total', v_line_total,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
$g$);
  ASSERT position($g$            'discount', v_line_disc,
            'line_total', v_unit * v_qty - v_line_disc,
            'is_weight_based', COALESCE((v_item->>'is_weight_based')::boolean, false),
$g$ IN v_def) = 0, '1252: anchor 4 still present after replace';
  ASSERT position($g$            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + (v_unit * v_qty - v_line_disc);
          v_gross := v_gross + (v_unit * v_qty);
$g$ IN v_def) > 0, '1252: anchor 5 not found in cashier_sync_push';
  v_def := replace(v_def, $g$            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + (v_unit * v_qty - v_line_disc);
          v_gross := v_gross + (v_unit * v_qty);
$g$, $g$            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + v_line_total;
          v_gross := v_gross + (v_unit * v_qty);
$g$);
  ASSERT position($g$            'repriced', v_line_repriced);
          v_subtotal := v_subtotal + (v_unit * v_qty - v_line_disc);
          v_gross := v_gross + (v_unit * v_qty);
$g$ IN v_def) = 0, '1252: anchor 5 still present after replace';
  ASSERT position($g$                            v_subtotal);
        v_total := v_subtotal - v_discount;
        -- 631: the limits that live INSIDE a sale. A staff sale that already
$g$ IN v_def) > 0, '1252: anchor 6 not found in cashier_sync_push';
  v_def := replace(v_def, $g$                            v_subtotal);
        v_total := v_subtotal - v_discount;
        -- 631: the limits that live INSIDE a sale. A staff sale that already
$g$, $g$                            v_subtotal);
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
$g$);
  ASSERT position($g$                            v_subtotal);
        v_total := v_subtotal - v_discount;
        -- 631: the limits that live INSIDE a sale. A staff sale that already
$g$ IN v_def) = 0, '1252: anchor 6 still present after replace';
  ASSERT position($g$        END LOOP;
        -- 420 v2 (review #129): ANY deferred amount without a resolved
$g$ IN v_def) > 0, '1252: anchor 7 not found in cashier_sync_push';
  v_def := replace(v_def, $g$        END LOOP;
        -- 420 v2 (review #129): ANY deferred amount without a resolved
$g$, $g$        END LOOP;
        -- 1226: the debt booked below is v_deferred, so a deferred portion above the sale
        -- would book a debt bigger than the bill. Equality on the sum already makes this
        -- unreachable for non-negative rows; it is asserted anyway, because the equality
        -- and this bound must not depend on each other to be true.
        IF v_deferred > v_total THEN
          RAISE EXCEPTION 'DEFERRED_ABOVE_TOTAL:%', v_deferred::text;
        END IF;
        -- 420 v2 (review #129): ANY deferred amount without a resolved
$g$);
  ASSERT position($g$        END LOOP;
        -- 420 v2 (review #129): ANY deferred amount without a resolved
$g$ IN v_def) = 0, '1252: anchor 7 still present after replace';
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src NOT LIKE '%PAYMENT_SUM_OVER%' OR v_src NOT LIKE '%PAYMENT_SUM_SHORT%'
     OR v_src NOT LIKE '%DEFERRED_ABOVE_TOTAL%' THEN
    RAISE EXCEPTION '1252 post: the installed body does not carry the payment-sum guard';
  END IF;
  IF v_had_markers AND v_src NOT LIKE '%pos.stock_replay%' THEN
    RAISE EXCEPTION '1252 post: 1242''s stock markers are gone from the body this file installed';
  END IF;
END
$cashier_sync_push_payment_sum$;
