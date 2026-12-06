-- 979: a waived referral delivery pays the captain as if the fee were collected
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
-- WHY A COLUMN AND NOT A DERIVED VALUE. Nothing else on the order remembers the
-- original fee. order_delivery_quotes is per quote, and 706 can rewrite
-- orders.delivery_fee when a captain's quote is accepted, so a later read cannot
-- reconstruct what was waived at checkout.
--
-- NUMBER. 979. 977 is reserved for the cancel lane, 972-976 and 978 are claimed by
-- open PRs, and the highest claimed number in the open set is 978, so 979 is the
-- first number that collides with nothing.
--
-- ROLLBACK. supabase/rollback/979_referral_waiver_captain_pay_rollback.sql removes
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
      ('settlement commission',   v_st_def, v_comm)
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
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_delivery_fee_waived_non_negative CHECK (delivery_fee_waived >= 0);
  END IF;
END
$constraint979$;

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
  v_new text;
BEGIN
  IF position('979' in v_def) > 0 THEN
    RAISE NOTICE '979: _record_order_settlement already patched';
    RETURN;
  END IF;
  v_new := replace(v_def, v_gross, v_gross_new);
  v_new := replace(v_new, v_comm, v_comm_new);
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
