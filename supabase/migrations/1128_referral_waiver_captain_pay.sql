-- 1128 (renumbered off 979 at merge time): a waived referral delivery pays the
-- captain as if the fee were collected
--
-- THE DEFECT. 941 zeroes the delivery fee inside create_order before the total is
-- computed, so a waived order stores delivery_fee = 0 and nothing on the row
-- remembers what the fee was. _record_order_settlement derives the captain's
-- earning from that column - gross = orders.delivery_fee, earning = gross minus
-- the driver-rate commission - so on a waived order the captain earned 0 and the
-- platform recorded 0 commission. The feature ships off (platform_settings
-- .referral_free_delivery_enabled DEFAULT false, plus the service-role-only
-- referral_waiver_arm), so nobody has been shorted. It stays off: this migration
-- does not touch either switch, and 941's default is left exactly as it is.
--
-- THE DECISION. The captain earns exactly what they would have earned on the same
-- order without the waiver. Not more, not less. So:
--   * the order records the waived amount at the moment of the waiver
--     (orders.delivery_fee_waived), written inside the same checkout;
--   * settlement computes the driver's gross from delivery_fee +
--     delivery_fee_waived, so the earning and the commission on it are identical
--     to a normal order of the same fee;
--   * the platform's cost of the promotion is one summable line
--     (platform_promotion_costs), equal to the whole waived fee, because nobody
--     collected it: a subsidy is not revenue.
-- So the same order with and without the waiver pays the captain the same, books
-- the same commission, and moves the platform's revenue by exactly the fee. The
-- test asserts that on two real checkouts of the same shop.
--
-- WHY FOUR PATCHES AND NOT TWO. The first two make the captain earn the fee. They
-- are not enough on their own, and the review on this PR is where that surfaced:
--
--   * _driver_withdrawable_balance subtracts every trip earning on a cash order,
--     on the assumption that the captain is holding that cash. On a waived order
--     he is holding nothing, so without a third patch he earns and cannot
--     withdraw a pound.
--   * the settlement's gross branch defers the commission to the remittance scan
--     for a cash order whose goods obligation is above zero. That scan computes
--     its debit from delivery_fee, which is 0 here, so the commission would never
--     be collected and the captain would earn 20 instead of the 18.80 the same
--     order pays without a waiver. A waived delivery therefore takes the
--     non-cash branch and the commission is taken in the earnings row.
--   * delivery_price_accept rewrites delivery_fee to the agreed price and leaves
--     the waiver standing, so a waived 20 plus an agreed 30 would settle 50 where
--     an unwaived order pays 30. The fourth patch makes the agreed price replace
--     the waived amount instead of joining it.
--
-- WHY A COLUMN AND NOT A DERIVED VALUE. Nothing else on the order remembers the
-- original fee. order_delivery_quotes is per quote, and 706 can rewrite
-- orders.delivery_fee when a captain's quote is accepted, so a later read cannot
-- reconstruct what was waived at checkout.
--
-- NUMBER. 1128, not 979. Production is at 1023 and tool/apply_migration.py refuses
-- any file at or below it, so every file in the late-landing queue moves above 1023.
-- It was cut as 1123 and moved again: 1123 belongs to the DB keeper's
-- pos_replay_before_eligibility, and the keeper's table is the authority on the
-- number space. A number assigned in conversation is a proposal; the table is the
-- record.
--
-- THE MARKERS IN THE BODY STAY '979' ON PURPOSE. The patch markers ('979: ...'), the
-- drift guards (position('979' in ...)) and the rollback's matching checks are one
-- string spread across three files, and a database where this file was applied under
-- its old name carries exactly the same markers. Renaming them here would make the
-- guard miss an applied database and re-apply every patch on top of itself, and would
-- leave the rollback unable to find what it is written to remove.
--
-- ROLLBACK. supabase/rollback/1128_referral_waiver_captain_pay_rollback.sql removes
-- both patches by exact inverse replacement, then drops the table and the column.
-- Its postcheck proves the pre-state text came back - the 979 markers absent, each
-- anchor present exactly once again - rather than that some desired end state is
-- present. It cannot restore data in the dropped column, and says so.

-- ─── 0. anchors, all checked before anything is written ──────────────────
-- A mismatch here must not leave a half-applied file: every anchor this migration
-- edits is counted in this one block, before the first ALTER, CREATE or EXECUTE.
DO $anchors979$
DECLARE
  v_co oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_st oid := 'public._record_order_settlement(uuid)'::regprocedure;
  v_co_def text := pg_get_functiondef(v_co);
  v_st_def text := pg_get_functiondef(v_st);
  v_decl  text := E'  v_referral_free boolean := false;\n';
  v_waive text := E'      v_delivery_fee := 0;\n      v_referral_free := true;\n';
  v_usage text := E'      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)\n      values (v_uid, v_order_id, date_trunc(''week'', now())::date);\n';
  v_gross text := E'  v_gross := COALESCE(o.delivery_fee, 0);\n';
  v_comm  text := E'  INSERT INTO public.platform_commissions\n    (member_id, reference_type, reference_id, gross_amount, commission_rate,\n     commission_amount, net_amount, currency, status)\n  VALUES (v_driver_uid, ''order_driver'', p_order_id, v_gross, v_rate, v_commission,\n          v_gross - v_commission, v_currency, ''computed'')\n  ON CONFLICT (reference_type, reference_id) DO NOTHING;\n';
  v_wd_def text := pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure);
  v_ap_def text := pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure);
  v_cashbr text := E'  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN\n';
  v_wd    text := E'                           THEN de.amount ELSE 0 END), 0)\n';
  v_ap    text := E'         delivery_fee = v_fee,\n         total_amount = v_total,\n';
  v_ap_au text := E'                                                ''delivery_fee'', v_fee,\n                                                ''total_amount'', v_total));\n';
  v_ap_rt text := E'                            ''delivery_fee'', v_fee, ''total_amount'', v_total);\n';
  v_n int;
  v_a record;
BEGIN
  IF position('979' in v_co_def) > 0 THEN
    RAISE NOTICE '979: already applied';
    RETURN;
  END IF;

  FOR v_a IN
    SELECT * FROM (VALUES
      ('create_order decl',       v_co_def, v_decl),
      ('create_order waiver',     v_co_def, v_waive),
      ('create_order usage',      v_co_def, v_usage),
      ('settlement gross',        v_st_def, v_gross),
      ('settlement commission',   v_st_def, v_comm),
      ('settlement cash branch',  v_st_def, v_cashbr),
      ('withdrawable exclusion',  v_wd_def, v_wd),
      ('accept price',            v_ap_def, v_ap),
      ('accept audit',            v_ap_def, v_ap_au),
      ('accept response',         v_ap_def, v_ap_rt)
    ) AS t(label, def, anchor)
  LOOP
    v_n := (length(v_a.def) - length(replace(v_a.def, v_a.anchor, ''))) / length(v_a.anchor);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '979: % anchor found % times, expected exactly once - body drifted, re-pin', v_a.label, v_n;
    END IF;
  END LOOP;

  -- A table or column that exists while create_order carries no 979 patch is a
  -- partial state someone else left behind; anything else is this file's own
  -- earlier run, which the IF NOT EXISTS clauses below make a no-op.
  IF to_regclass('public.platform_promotion_costs') IS NOT NULL THEN
    RAISE EXCEPTION '979: platform_promotion_costs exists but create_order is unpatched';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name = 'delivery_fee_waived') THEN
    RAISE EXCEPTION '979: orders.delivery_fee_waived exists but create_order is unpatched';
  END IF;
  RAISE NOTICE '979: anchors pinned';
END
$anchors979$;

-- ─── 1. the order remembers what was waived ──────────────────────────────
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_fee_waived numeric(10,2) NOT NULL DEFAULT 0;

DO $constraint979$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_delivery_fee_waived_non_negative') THEN
    -- NOT VALID first: adding a CHECK without it takes ACCESS EXCLUSIVE and
    -- scans every order row, which blocks checkout reads and writes for the
    -- length of the scan. NOT VALID takes the lock, enforces the constraint on
    -- every new and updated row, and skips the scan. VALIDATE below does the
    -- scan under SHARE UPDATE EXCLUSIVE, which does not block writes.
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_delivery_fee_waived_non_negative CHECK (delivery_fee_waived >= 0) NOT VALID;
  END IF;
END
$constraint979$;

DO $validate979$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'orders_delivery_fee_waived_non_negative' AND NOT convalidated) THEN
    ALTER TABLE public.orders VALIDATE CONSTRAINT orders_delivery_fee_waived_non_negative;
  END IF;
END
$validate979$;

COMMENT ON COLUMN public.orders.delivery_fee_waived IS
  'Delivery fee the platform gave up on this order (941 referral free week). orders.delivery_fee is 0 on such an order; settlement pays the captain from delivery_fee + delivery_fee_waived, and platform_promotion_costs records the platform''s cost. 0 on every other order.';

-- ─── 2. the platform's cost of a promotion, one row per order and kind ────
CREATE TABLE IF NOT EXISTS public.platform_promotion_costs (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id   uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  kind       text NOT NULL,
  amount     numeric(10,2) NOT NULL CHECK (amount > 0),
  currency   text NOT NULL DEFAULT 'EGP',
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT platform_promotion_costs_order_kind_uniq UNIQUE (order_id, kind)
);

COMMENT ON TABLE public.platform_promotion_costs IS
  'What the platform paid for a promotion, one row per order and kind. 979 writes referral_free_delivery rows equal to the waived delivery fee, because the captain is paid as if it had been collected and nobody collected it. Summable; not revenue.';

ALTER TABLE public.platform_promotion_costs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.platform_promotion_costs FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.platform_promotion_costs TO service_role;

-- ─── 3. create_order records the waived amount at the moment of the waiver ─
DO $patch979_co$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_decl  text := E'  v_referral_free boolean := false;\n';
  v_decl_new text := E'  v_referral_free boolean := false;\n  -- 979: the fee that was given up, recorded on the order so settlement can pay the\n  -- captain as if it had been collected.\n  v_delivery_fee_waived numeric := 0;\n';
  v_waive text := E'      v_delivery_fee := 0;\n      v_referral_free := true;\n';
  v_waive_new text := E'      v_delivery_fee_waived := v_delivery_fee;\n      v_delivery_fee := 0;\n      v_referral_free := true;\n';
  v_usage text := E'      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)\n      values (v_uid, v_order_id, date_trunc(''week'', now())::date);\n';
  v_usage_new text := E'      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)\n      values (v_uid, v_order_id, date_trunc(''week'', now())::date);\n      -- 979: same transaction as the insert, so no reader ever sees the order\n      -- without the amount it gave up.\n      update public.orders set delivery_fee_waived = v_delivery_fee_waived where id = v_order_id;\n';
  v_new text;
BEGIN
  IF position('979' in v_def) > 0 THEN
    RAISE NOTICE '979: create_order already patched';
    RETURN;
  END IF;
  v_new := replace(v_def, v_decl, v_decl_new);
  v_new := replace(v_new, v_waive, v_waive_new);
  v_new := replace(v_new, v_usage, v_usage_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '979: create_order patch changed nothing';
  END IF;
  EXECUTE v_new;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '979: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '979: authenticated lost create_order';
  END IF;
END
$patch979_co$;

-- ─── 4. settlement pays the captain from the fee that was given up ────────
DO $patch979_st$
DECLARE
  v_oid oid := 'public._record_order_settlement(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_gross text := E'  v_gross := COALESCE(o.delivery_fee, 0);\n';
  v_gross_new text := E'  -- 979: a waived delivery is settled as if the fee had been collected, so the\n  -- captain''s earning and the commission on it match a normal order of the same fee.\n  v_gross := COALESCE(o.delivery_fee, 0) + COALESCE(o.delivery_fee_waived, 0);\n';
  v_comm text := E'  INSERT INTO public.platform_commissions\n    (member_id, reference_type, reference_id, gross_amount, commission_rate,\n     commission_amount, net_amount, currency, status)\n  VALUES (v_driver_uid, ''order_driver'', p_order_id, v_gross, v_rate, v_commission,\n          v_gross - v_commission, v_currency, ''computed'')\n  ON CONFLICT (reference_type, reference_id) DO NOTHING;\n';
  v_comm_new text := E'  INSERT INTO public.platform_commissions\n    (member_id, reference_type, reference_id, gross_amount, commission_rate,\n     commission_amount, net_amount, currency, status)\n  VALUES (v_driver_uid, ''order_driver'', p_order_id, v_gross, v_rate, v_commission,\n          v_gross - v_commission, v_currency, ''computed'')\n  ON CONFLICT (reference_type, reference_id) DO NOTHING;\n\n  -- 979: the platform''s cost of the promotion, in one line that can be summed. The\n  -- captain was paid as if the fee had been collected; nobody collected it, so the\n  -- whole fee is the platform''s cost and it is not revenue.\n  IF COALESCE(o.delivery_fee_waived, 0) > 0 THEN\n    INSERT INTO public.platform_promotion_costs (order_id, kind, amount, currency)\n    VALUES (p_order_id, ''referral_free_delivery'', o.delivery_fee_waived, v_currency)\n    ON CONFLICT (order_id, kind) DO NOTHING;\n  END IF;\n';
  v_cashbr text := E'  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN\n';
  v_cashbr_new text := E'  -- 979: a waived delivery is not a collected-cash delivery. The captain took no\n  -- fee from the customer, so the commission cannot be deferred to a remittance\n  -- scan whose debit is computed from delivery_fee, which is 0 on this order. It\n  -- is taken in the earnings row instead, exactly as the non-cash branch does,\n  -- and the captain''s net is identical to a normal order of the same fee.\n  IF v_is_cash AND COALESCE(o.delivery_fee_waived, 0) = 0\n     AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN\n';
  v_new text;
BEGIN
  IF position('979' in v_def) > 0 THEN
    RAISE NOTICE '979: _record_order_settlement already patched';
    RETURN;
  END IF;
  v_new := replace(v_def, v_gross, v_gross_new);
  v_new := replace(v_new, v_comm, v_comm_new);
  v_new := replace(v_new, v_cashbr, v_cashbr_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '979: _record_order_settlement patch changed nothing';
  END IF;
  EXECUTE v_new;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '979: _record_order_settlement became client-callable';
  END IF;
END
$patch979_st$;

-- ─── 4b. only the cash the captain is holding leaves the withdrawable balance ─
-- _driver_withdrawable_balance subtracts every trip earning on a cash order,
-- because on a normal cash order that fee is already in the captain's hand. On a
-- referral-waived order the row still says payment_method = 'cash' but the fee
-- was 0 and he collected nothing, so the subtraction would take the whole earning
-- and leave him paid on paper with nothing to withdraw. The exclusion becomes the
-- cash he actually collected - the order's delivery_fee, capped at the earning -
-- which on a normal cash order is the whole earning, so nothing changes there. A
-- ride has no waiver and keeps the old behaviour.
DO $patch979_wd$
DECLARE
  v_oid oid := 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a text := E'                           THEN de.amount ELSE 0 END), 0)\n';
  v_r text := E'                           -- 979: the exclusion is the cash the captain is holding, not the\n                           -- payment method. A referral-waived delivery is a cash order whose\n                           -- fee was 0, so he collected nothing and the earning stays\n                           -- withdrawable.\n                           THEN CASE WHEN de.order_id IS NOT NULL\n                                     THEN LEAST(de.amount, COALESCE(o.delivery_fee, 0))\n                                     ELSE de.amount END\n                                ELSE 0 END), 0)\n';
  v_new text;
BEGIN
  IF position('979' in v_def) > 0 THEN
    RAISE NOTICE '979: withdrawable balance already patched';
    RETURN;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  IF v_new = v_def THEN
    RAISE EXCEPTION '979: withdrawable balance patch changed nothing';
  END IF;
  EXECUTE v_new;
  IF has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '979: _driver_withdrawable_balance became client-callable';
  END IF;
END
$patch979_wd$;

-- ─── 4c. an agreed price replaces the waived amount, it does not join it ──
-- delivery_price_accept rewrites orders.delivery_fee to the agreed price. On a
-- waived order that put the fee back on a bill the customer was promised was
-- free, and left delivery_fee_waived standing, so settlement would have added
-- both: a waived 20 plus an agreed 30 would pay the captain 50 where the same
-- order without the waiver pays 30, and the platform would book 20 of promotion
-- cost it never owed. Here the agreed price replaces the waived amount, the
-- customer still pays no delivery, the captain earns the agreed price, and the
-- promotion-cost row follows it because it is written from delivery_fee_waived.
DO $patch979_ap$
DECLARE
  v_oid oid := 'public.delivery_price_accept(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a text := E'         delivery_fee = v_fee,\n         total_amount = v_total,\n';
  v_r text := E'         -- 979: on a referral-waived delivery the customer was promised no\n         -- delivery charge, so the agreed price does not go back onto the bill.\n         -- It replaces the waived amount instead, and the total is recomputed\n         -- without it.\n         delivery_fee = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n         delivery_fee_waived = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                    THEN v_fee ELSE COALESCE(o.delivery_fee_waived, 0) END,\n         total_amount = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                             THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                             ELSE v_total END,\n';
  v_au text := E'                                                ''delivery_fee'', v_fee,\n                                                ''total_amount'', v_total));\n';
  v_au_new text := E'                                                -- 979: what the order row now stores, not the unwaived figures\n                                                ''delivery_fee'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n                                                ''total_amount'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                                                     THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                                                                     ELSE v_total END));\n';
  v_rt text := E'                            ''delivery_fee'', v_fee, ''total_amount'', v_total);\n';
  v_rt_new text := E'                            ''delivery_fee'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n                            ''total_amount'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                                 THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                                                 ELSE v_total END);\n';
  v_new text;
BEGIN
  IF position('979' in v_def) > 0 THEN
    RAISE NOTICE '979: delivery_price_accept already patched';
    RETURN;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  v_new := replace(v_new, v_au, v_au_new);
  v_new := replace(v_new, v_rt, v_rt_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '979: delivery_price_accept patch changed nothing';
  END IF;
  EXECUTE v_new;
END
$patch979_ap$;

-- ─── 5. verify ────────────────────────────────────────────────────────────
DO $verify979$
DECLARE
  v_co text := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  v_st text := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
BEGIN
  IF position('v_delivery_fee_waived := v_delivery_fee' in v_co) = 0
     OR position('set delivery_fee_waived = v_delivery_fee_waived' in v_co) = 0 THEN
    RAISE EXCEPTION '979 verify: create_order does not record the waived fee';
  END IF;
  IF position('COALESCE(o.delivery_fee_waived, 0)' in v_st) = 0
     OR position('platform_promotion_costs' in v_st) = 0 THEN
    RAISE EXCEPTION '979 verify: settlement does not pay from the waived fee';
  END IF;
  IF position('COALESCE(o.delivery_fee_waived, 0) = 0' in v_st) = 0 THEN
    RAISE EXCEPTION '979 verify: settlement still treats a waived delivery as a collected-cash delivery, so the commission would be deferred to a scan that cannot collect it';
  END IF;
  IF position('LEAST(de.amount, COALESCE(o.delivery_fee, 0))' in
              pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '979 verify: the withdrawable balance still excludes the whole cash trip earning, so a waived delivery is paid on paper and cannot be withdrawn';
  END IF;
  IF position('delivery_fee_waived = CASE WHEN' in
              pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '979 verify: an agreed price does not replace the waived amount, so settlement would add both';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='orders'
                    AND column_name='delivery_fee_waived' AND is_nullable='NO') THEN
    RAISE EXCEPTION '979 verify: orders.delivery_fee_waived missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname='platform_promotion_costs_order_kind_uniq') THEN
    RAISE EXCEPTION '979 verify: promotion cost uniqueness missing';
  END IF;
  RAISE NOTICE '979: applied';
END
$verify979$;
