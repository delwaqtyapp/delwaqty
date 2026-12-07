-- 1119: the goods a refused delivery leaves with the captain come back to the
--      shop, or go to a second customer, and the money already moved does not.
--
-- WHY THIS EXISTS
--   912 closes a refused order at the door: refund issued, fee treatment applied,
--   captain paid, debt or merchant charge created. It deliberately does NOT
--   restock, because the goods left with the captain - and it closes the order
--   with stock_decremented = false, so nothing downstream will ever restock them
--   either. The goods are then in limbo: off the shelf, out of the shop's books,
--   with no record of where they went. This file gives them a lifecycle of their
--   own, so a closed order never has to be half-open again.
--
-- THE STATE MACHINE
--   refusal reported (912)      -> goods_returns row 'returning'
--   merchant_confirm_return(A)  -> restock A once, 'returned'
--   link_redelivery(A, B)       -> restock A once, 'redelivered', A.redelivery_of = B
--   window expires (12h)        -> restock A once, 'returned', auto_closed = true
--   A merchant who never confirms is not trusted to be honest about it and is not
--   punished for forgetting: the sweep closes it as returned on time and says so.
--
--   RESTOCK HAPPENS EXACTLY ONCE, AND THE RETURNS ROW IS WHAT GUARANTEES IT.
--   Not orders.stock_decremented: 912's finalize clears that flag in the same
--   UPDATE that closes the order, even with p_restock = false, so it already says
--   "not decremented" for goods that are physically out with a captain. The flag
--   is spent, not merely inconvenient. goods_returns.restocked_at is set in the
--   same statement that restocks, and every terminal outcome reads it first.
--
--   THE RESTOCK ITSELF BELONGS TO 967, NOT HERE. There is exactly one writer of
--   products.stock_quantity in the platform after 967 (pos_stock_apply), and this
--   file is a call site of it, never a second path: p_op='return',
--   p_place='shelf' (a sale consumes shelf first, so goods reappear where the till
--   will sell them again), p_batch_id NULL because this path does not know which
--   batch the order took and inventing one is worse than a rule - the function
--   puts the units back in the earliest unexpired batch, else the earliest, else
--   opens an undated one. ok=false with STOCK_NOT_TRACKED means "not a tracked
--   product" and is skipped, exactly as the old set-based UPDATE skipped rows
--   whose stock_quantity was NULL; ALREADY_APPLIED means a replay and is treated
--   as done. Anything else raises, so a return never closes with stock
--   unaccounted. p_client_op_id is derived from the order and the product, so a
--   replay is refused by the function rather than by a second guard here.
--
--   DEPENDENCY: 967 must be on master before this applies, and the precheck below
--   says so by name rather than letting a missing function fail at runtime.
--
--   The arithmetic that makes one restock correct for both outcomes: A took its
--   goods when A was placed, and B takes its own when B is placed. Goods back on
--   the shelf reverse A (net zero). Goods sold to customer 2 are already counted
--   by B, so A is reversed (net one, the one physical set). One restock per
--   physical set, either way.
--
-- NO MONEY MOVES IN THIS FILE, ON PURPOSE
--   The captain's fee was settled at the door (912) and is never reversed here.
--   The second trip is paid by B's own delivery settlement, which already exists.
--   Customer A's debt stands even when the goods are redelivered: that reverses an
--   earlier ruling on purpose, and the reason is that the earlier ruling was made
--   when the fee was a flat 10 nobody had paid. This fee IS paid - the captain
--   drove to the door and was paid for that trip - so there is no "compensation
--   nobody received" left to void. A's trip and B's trip are two events with two
--   fees; voiding A's would make the platform pay for a refusal the customer
--   caused. Nothing here voids it.
--
-- THE THIRD-TIME CHARGE IS NOT BUILT, and this file does not build it either.
--   There is no strike counter, no free-two window and no platform wallet bucket.
--   The rule that replaced them is one sentence: the captain is paid the fee on
--   every refusal, and the customer owes that same fee when the refusal was his
--   choice and the fee was never collected. A third-time charge would be a new
--   rule with a new number, not a switch on this one.
--
-- THE POS RETURNS LEDGER (856) IS A DIFFERENT WORLD
--   856's pos_returns is a till sale being brought back for cash. A delivery
--   order is not a pos_sale, its money moved through the wallet and the platform,
--   and mixing the two would make one ledger answer two questions. This file
--   touches neither pos_returns nor the wallet.
--
-- DEPENDS ON 912 (the incident, the fee, the debt) and on 970 for the debt path.
--   Nothing here rewrites a body 912 or 849 owns: the attach point is a trigger.
-- ROLLBACK: supabase/rollback/1119_refusal_goods_return_and_redelivery_rollback.sql.
-- RUN BEFORE CI, ON A STUB, NOT ON THE REAL SCHEMA: this migration and both
--   branches of its rollback were applied to a scratch PostgreSQL 16 whose tables
--   were built from 000_baseline's column definitions, with pos_stock_apply
--   stubbed to the interface 967 published and the pgTAP assertions shimmed. All
--   33 assertions in 1119_goods_return_and_redelivery_test.sql passed there. That
--   proves the bodies parse and the state machine holds; it proves nothing about
--   the real database's constraints, RLS or grants, which CI exercises first.

DO $a0$
DECLARE v_fn text;
BEGIN
  IF to_regclass('public.delivery_incidents') IS NULL
     OR to_regclass('public.order_items') IS NULL
     OR to_regclass('public.products') IS NULL
     OR to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION '1119 A0: a table this migration needs is missing';
  END IF;
  IF to_regprocedure('public.is_merchant_owner(uuid)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '1119 A0: a helper this migration calls is missing';
  END IF;
  -- 967 is the only writer of products.stock_quantity after it lands, and this
  -- file restores through it. Absent, this migration would create a second path
  -- by accident, so it stops here and names the migration it needs.
  --
  -- The check is by NAME, not by a signature copied from memory: a wrong type
  -- list here would refuse to apply a correct migration, and the parameter names
  -- below are the ones 967's own interface names. What this guard must not do is
  -- let 1119 create a second stock writer, and a function called pos_stock_apply
  -- in public is what says that writer already exists.
  SELECT string_agg(p.oid::regprocedure::text, ' | ')
    INTO v_fn
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'pos_stock_apply';
  IF v_fn IS NULL THEN
    RAISE EXCEPTION '1119 A0: pos_stock_apply is missing; 967 (stock batches) must merge before 1119, because this file restores stock through it and must not write products.stock_quantity itself';
  END IF;
  -- These four are the arguments 967 published in its own interface: p_op,
  -- p_place, p_batch_id, p_client_op_id. The rest of the call (p_merchant_id,
  -- p_product_id, p_qty) follows the house p_ convention and is not asserted
  -- here; the NOTICE below prints the real signature so a mismatch is readable
  -- in the CI log instead of being guessed at.
  IF EXISTS (
    SELECT 1 FROM unnest(ARRAY['p_op','p_place','p_batch_id','p_client_op_id']) AS want(name)
     WHERE NOT EXISTS (
       SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'pos_stock_apply'
          AND want.name = ANY (coalesce(p.proargnames, ARRAY[]::text[]))))
  THEN
    RAISE EXCEPTION '1119 A0: pos_stock_apply exists but not with the argument names 967 published (p_op, p_place, p_batch_id, p_client_op_id). Found: %', v_fn;
  END IF;
  RAISE NOTICE '1119 A0: restoring stock through %', v_fn;
  IF to_regclass('public.goods_returns') IS NOT NULL THEN
    RAISE EXCEPTION '1119 A0: goods_returns already exists';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_reason_code') THEN
    RAISE EXCEPTION '1119 A0: delivery_incidents.refusal_reason_code is missing; 912 must land first';
  END IF;
END
$a0$;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS refusal_return_window_hours integer NOT NULL DEFAULT 12;
COMMENT ON COLUMN public.platform_settings.refusal_return_window_hours IS
  '1119: how long a merchant has to confirm that refused goods came back before the return closes itself. A window, not a fee.';

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS redelivery_of uuid REFERENCES public.orders(id);
CREATE UNIQUE INDEX IF NOT EXISTS orders_redelivery_of_uidx
  ON public.orders (redelivery_of) WHERE redelivery_of IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.goods_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE RESTRICT,
  incident_id uuid REFERENCES public.delivery_incidents(id),
  merchant_id uuid REFERENCES public.merchants(id),
  driver_id uuid REFERENCES public.drivers(id),
  customer_id uuid REFERENCES public.users(id),
  status text NOT NULL DEFAULT 'returning'
    CHECK (status = ANY (ARRAY['returning'::text, 'returned'::text, 'redelivered'::text])),
  opened_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz,
  closed_by uuid,
  auto_closed boolean NOT NULL DEFAULT false,
  redelivery_order_id uuid REFERENCES public.orders(id),
  restocked_at timestamptz,
  note text
);
ALTER TABLE public.goods_returns ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.goods_returns FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.goods_returns TO service_role;
COMMENT ON TABLE public.goods_returns IS
  '1119: the goods a refused delivery left with the captain. One row per order, one terminal outcome, one restock (restocked_at). No money lives here.';

-- ─────────── the row opens itself, so 912 keeps owning the refusal ────────
CREATE OR REPLACE FUNCTION public._open_goods_return()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%rowtype;
BEGIN
  IF NEW.kind <> 'customer_refused' THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = NEW.order_id;
  IF v_order.id IS NULL THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.goods_returns (order_id, incident_id, merchant_id, driver_id, customer_id)
  VALUES (NEW.order_id, NEW.id, v_order.merchant_id, v_order.driver_id, v_order.user_id)
  ON CONFLICT (order_id) DO NOTHING;
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public._open_goods_return() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_open_goods_return ON public.delivery_incidents;
CREATE TRIGGER trg_open_goods_return
  AFTER INSERT ON public.delivery_incidents
  FOR EACH ROW WHEN (NEW.kind = 'customer_refused')
  EXECUTE FUNCTION public._open_goods_return();

-- ─────────── restock once, whoever closes the return ─────────────────────
CREATE OR REPLACE FUNCTION public._restock_goods_return(p_order_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.goods_returns%rowtype;
  r record;
  v_res jsonb;
BEGIN
  SELECT * INTO v_row FROM public.goods_returns WHERE order_id = p_order_id FOR UPDATE;
  IF v_row.id IS NULL OR v_row.restocked_at IS NOT NULL THEN
    RETURN false;
  END IF;

  -- One call site per product line, through 967's function. No direct write to
  -- products.stock_quantity anywhere in this file.
  FOR r IN SELECT oi.product_id, sum(oi.quantity) AS qty
             FROM public.order_items oi
            WHERE oi.order_id = p_order_id
            GROUP BY oi.product_id
  LOOP
    v_res := public.pos_stock_apply(
      p_merchant_id  => v_row.merchant_id,
      p_product_id   => r.product_id,
      p_op           => 'return',
      p_qty          => r.qty,
      p_place        => 'shelf',
      p_batch_id     => NULL,
      p_client_op_id => md5(p_order_id::text || ':' || r.product_id::text)::uuid);
    IF coalesce((v_res ->> 'ok')::boolean, false) IS FALSE THEN
      IF (v_res ->> 'code') = 'STOCK_NOT_TRACKED' THEN
        -- not a tracked product: nothing to restore, and never an error
        CONTINUE;
      ELSIF (v_res ->> 'code') = 'ALREADY_APPLIED' THEN
        -- a replay of this exact restore: the units are already back
        CONTINUE;
      END IF;
      RAISE EXCEPTION '1119 restock failed for product %: %', r.product_id, v_res;
    END IF;
  END LOOP;

  UPDATE public.goods_returns SET restocked_at = now() WHERE id = v_row.id;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._restock_goods_return(uuid) FROM PUBLIC, anon, authenticated;

-- ─────────── the merchant says the goods are back ────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_confirm_return(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.goods_returns%rowtype;
  v_restocked boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_row FROM public.goods_returns WHERE order_id = p_order_id FOR UPDATE;
  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_row.merchant_id IS NULL OR NOT public.is_merchant_owner(v_row.merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_row.status <> 'returning' THEN
    -- idempotent by answer, not by silence: a second tap is told what happened
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_CLOSED', 'status', v_row.status,
                              'redelivery_order_id', v_row.redelivery_order_id);
  END IF;

  v_restocked := public._restock_goods_return(p_order_id);

  UPDATE public.goods_returns
     SET status = 'returned', closed_at = now(), closed_by = v_uid
   WHERE id = v_row.id;

  PERFORM public.write_audit('GOODS_RETURNED', 'goods_returns', v_row.id::text,
    jsonb_build_object('order_id', p_order_id, 'merchant_id', v_row.merchant_id, 'restocked', v_restocked));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'returned', 'restocked', v_restocked);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_confirm_return(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_confirm_return(uuid) TO authenticated;

-- ─────────── the same goods go to a second customer ──────────────────────
CREATE OR REPLACE FUNCTION public.link_redelivery(p_order_a uuid, p_order_b uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.goods_returns%rowtype;
  v_b public.orders%rowtype;
  v_restocked boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_a = p_order_b THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SAME_ORDER');
  END IF;
  SELECT * INTO v_row FROM public.goods_returns WHERE order_id = p_order_a FOR UPDATE;
  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_row.merchant_id IS NULL OR NOT public.is_merchant_owner(v_row.merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_row.status <> 'returning' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_row.status);
  END IF;

  SELECT * INTO v_b FROM public.orders WHERE id = p_order_b FOR UPDATE;
  IF v_b.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SECOND_ORDER_NOT_FOUND');
  END IF;
  -- The second order is a real order for a real second customer of the same shop.
  -- Anything else is two records being joined by hand to move money or stock.
  IF v_b.merchant_id IS DISTINCT FROM v_row.merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OTHER_MERCHANT');
  END IF;
  IF v_b.user_id = v_row.customer_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SAME_CUSTOMER');
  END IF;
  IF v_b.redelivery_of IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_A_REDELIVERY', 'redelivery_of', v_b.redelivery_of);
  END IF;
  IF v_b.status IN ('cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SECOND_ORDER_CLOSED', 'status', v_b.status);
  END IF;

  v_restocked := public._restock_goods_return(p_order_a);

  UPDATE public.orders SET redelivery_of = p_order_a, updated_at = now() WHERE id = p_order_b;
  UPDATE public.goods_returns
     SET status = 'redelivered', closed_at = now(), closed_by = v_uid, redelivery_order_id = p_order_b
   WHERE id = v_row.id;

  PERFORM public.write_audit('GOODS_REDELIVERED', 'goods_returns', v_row.id::text,
    jsonb_build_object('order_a', p_order_a, 'order_b', p_order_b,
                       'merchant_id', v_row.merchant_id, 'restocked', v_restocked));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'redelivered',
                            'redelivery_order_id', p_order_b, 'restocked', v_restocked);
END;
$function$;
REVOKE ALL ON FUNCTION public.link_redelivery(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.link_redelivery(uuid,uuid) TO authenticated;

-- ─────────── a merchant who never confirms does not hold the record open ──
CREATE OR REPLACE FUNCTION public.refusal_return_autoclose_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_hours integer := 12;
  r record;
  v_n integer := 0;
BEGIN
  SELECT coalesce(s.refusal_return_window_hours, 12) INTO v_hours
    FROM public.platform_settings s WHERE s.id = 'default';
  v_hours := coalesce(v_hours, 12);
  FOR r IN SELECT g.id, g.order_id, g.merchant_id
             FROM public.goods_returns g
            WHERE g.status = 'returning'
              AND g.opened_at < now() - make_interval(hours => v_hours)
            FOR UPDATE SKIP LOCKED
  LOOP
    PERFORM public._restock_goods_return(r.order_id);
    UPDATE public.goods_returns
       SET status = 'returned', closed_at = now(), auto_closed = true
     WHERE id = r.id;
    IF r.merchant_id IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
      SELECT m.owner_user_id, 'قفلنا مرتجع الاستلام',
             format('الطلب رقم %s اترفض استلامه، والمرتجع اتقفل تلقائي بعد %s ساعة لأنك ما أكدتش استلام البضاعة. لو البضاعة ما وصلتش، كلّم الدعم.',
                    left(r.order_id::text, 8), v_hours),
             'merchant',
             jsonb_build_object('event', 'goods_return_autoclosed', 'order_id', r.order_id),
             true
        FROM public.merchants m
       WHERE m.id = r.merchant_id AND m.owner_user_id IS NOT NULL;
    END IF;
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public.refusal_return_autoclose_sweep() FROM PUBLIC, anon, authenticated;

-- ─────────── what each app reads ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.get_return_status(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.goods_returns%rowtype;
  v_order public.orders%rowtype;
  v_allowed boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_row FROM public.goods_returns WHERE order_id = p_order_id;
  IF v_row.id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'exists', false);
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  v_allowed := (v_order.user_id = v_uid)
            OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = v_row.driver_id AND d.user_id = v_uid)
            OR (v_row.merchant_id IS NOT NULL AND public.is_merchant_owner(v_row.merchant_id));
  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'exists', true, 'status', v_row.status,
                            'opened_at', v_row.opened_at, 'closed_at', v_row.closed_at,
                            'auto_closed', v_row.auto_closed,
                            'redelivery_order_id', v_row.redelivery_order_id,
                            'restocked', v_row.restocked_at IS NOT NULL);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_return_status(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_return_status(uuid) TO authenticated;

-- ─────────── the window is a setting, not a migration ────────────────────
CREATE OR REPLACE FUNCTION public.set_refusal_return_window(p_hours integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_hours IS NULL OR p_hours < 1 OR p_hours > 168 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'min', 1, 'max', 168);
  END IF;
  UPDATE public.platform_settings SET refusal_return_window_hours = p_hours WHERE id = 'default';
  PERFORM public.write_audit('REFUSAL_RETURN_WINDOW_SET', 'platform_settings', 'default',
    jsonb_build_object('hours', p_hours));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'hours', p_hours);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_refusal_return_window(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_refusal_return_window(integer) TO authenticated;

DO $post$
BEGIN
  IF to_regclass('public.goods_returns') IS NULL THEN
    RAISE EXCEPTION '1119 postcheck: goods_returns was not created';
  END IF;
  IF to_regprocedure('public.merchant_confirm_return(uuid)') IS NULL
     OR to_regprocedure('public.link_redelivery(uuid,uuid)') IS NULL
     OR to_regprocedure('public.get_return_status(uuid)') IS NULL
     OR to_regprocedure('public.refusal_return_autoclose_sweep()') IS NULL THEN
    RAISE EXCEPTION '1119 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_confirm_return(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.link_redelivery(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1119 postcheck: anon can close a return';
  END IF;
  IF has_table_privilege('authenticated', 'public.goods_returns', 'SELECT') THEN
    RAISE EXCEPTION '1119 postcheck: a client can read the returns table directly';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_open_goods_return') THEN
    RAISE EXCEPTION '1119 postcheck: the trigger that opens a return is missing';
  END IF;
  RAISE NOTICE '1119 postcheck: returns open themselves, close once, and restock once';
END
$post$;
