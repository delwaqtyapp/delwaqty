-- Migration 754: scheduled orders — order now, delivered at your scheduled time.
--
-- Idea (Delwaqty ideas batch 3, 2026-12-05): the customer picks a delivery
-- time slot when ordering ('اطلب دلوقتي يوصلك في ميعادك'); dispatch happens
-- at the scheduled time; notifications remind the customer and the merchant.
--
-- What this migration does:
--   A. orders.scheduled_delivery_at timestamptz (NULL = ASAP, today's
--      behavior) + orders.scheduled_reminder_sent_at timestamptz (the
--      30-minute reminder fired once) + a partial index for the due scan.
--   B. orders_status_check gains 'scheduled' (DROP + re-ADD; the live
--      CHECK is the baseline 7 statuses — A0 verifies it before replacing).
--   C. create_order: 10-arg DROPPED, single 11-arg takes over (adds
--      p_scheduled_delivery_at timestamptz DEFAULT NULL, last parameter,
--      673 precedent). A scheduled order is created with status
--      'scheduled' and dispatch_status 'PENDING_DISPATCH'; an ASAP order
--      is byte-identical to today (status 'pending'). The scheduled time
--      is validated server-side: more than 30 minutes ahead (the merchant
--      needs time to prepare) and at most 7 days ahead. The returned JSON
--      carries 'status' (the real status) and 'scheduled_delivery_at'.
--   D. release_scheduled_orders(): SECURITY DEFINER. Releases every due
--      scheduled order (scheduled_delivery_at <= now()) to 'pending' and
--      notifies the merchant (now active, confirm it) and the customer
--      (your scheduled order is now being processed). Idempotent: a
--      second call finds nothing due. Runs as postgres/pg_cron, so the
--      orders guard trigger (BEFORE UPDATE, client roles only) never sees
--      it, and update_order_status's forward-only whitelist is not
--      involved (release is a system action, not a user step).
--   E. reschedule_order_delivery(p_order_id, p_new_time): SECURITY
--      DEFINER, authenticated. The order owner moves the scheduled time
--      while the order is still 'scheduled'; the same 30-min / 7-day
--      window is enforced; the reminder flag resets so the customer is
--      reminded for the new time. Non-owners get FORBIDDEN; a
--      non-scheduled order gets NOT_SCHEDULED.
--   F. scheduled_orders_tick(): SECURITY DEFINER. One tick for the cron:
--      releases due orders (§D) then reminds for orders due within 30
--      minutes (customer + merchant, once each, via the reminder flag).
--      A pg_cron job 'scheduled-orders-tick' runs it every minute.
--      The cron block is guarded: where pg_cron is absent (a local
--      pilot without the extension library) the migration still applies
--      and the functions remain callable by hand.
--   G. notify_order_events (503) INSERT branch: a scheduled order tells
--      the merchant it is SCHEDULED (title/body name the scheduled time)
--      so the kitchen does not start preparing early. Anchor-gated text
--      surgery; the rest of the trigger is untouched.
--
-- What it does NOT touch (by design):
--   * Dispatch (_dispatch_delivery_internal) and the ride matcher: a
--     'scheduled' order never reaches them — no ride is created for it
--     and no captain is offered it — because dispatch only ever sees
--     orders that left 'scheduled' via release (status 'pending', then
--     the merchant confirms through the normal forward steps). The
--     merchant cannot confirm a 'scheduled' order early:
--     update_order_status's whitelist has no 'scheduled' source, and
--     the guard trigger rejects a direct client 'scheduled' -> anything
--     transition (not a forward pair).
--   * cancel_order: a 'scheduled' order cancels exactly like a 'pending'
--     one (cancel_order only blocks 'delivered'/'cancelled'/'delivering'),
--     so no cancel surgery is needed.
--   * Money/settlement (749), offers (751), selling units (705), POS:
--     a scheduled order is a normal order once released; pricing,
--     discounts and commission are computed at creation, unchanged.
--
-- Interaction: 705 (selling units batch 2, open PR) and 751 (10%
-- discount fix, package ready) also do anchor-gated surgery on
-- create_order, on disjoint anchors (order_items insert / coupon block).
-- This package's anchors are chosen to survive both (prefix-form insert
-- anchors, a signature anchor 751/705 never touch, a return anchor that
-- still occurs once after 751's 'offer_id' insert). If 754 merges BEFORE
-- 751, 751's insert-columns anchor (which assumes pre-754 text) must be
-- re-pinned at its re-anchor — 751 is ahead in the queue and merges
-- first, so this is a note, not a blocker. 749 does not touch
-- create_order. The A0 gates below abort on any drift.
-- Rollback: supabase/rollback/754_scheduled_delivery_rollback.sql.
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

-- ─── A. Columns + due index ───
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS scheduled_delivery_at timestamptz;
COMMENT ON COLUMN public.orders.scheduled_delivery_at IS
  '754: the customer-chosen delivery time (Africa/Cairo wall time stored as timestamptz). NULL = ASAP, today''s behavior. Set only by create_order; moved only by reschedule_order_delivery.';
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS scheduled_reminder_sent_at timestamptz;
COMMENT ON COLUMN public.orders.scheduled_reminder_sent_at IS
  '754: when the 30-minute reminder fired for this scheduled order (NULL = not yet reminded). Reset by reschedule_order_delivery.';
CREATE INDEX IF NOT EXISTS idx_orders_scheduled_due
  ON public.orders (scheduled_delivery_at) WHERE status = 'scheduled';

-- ─── B. Status CHECK gains 'scheduled' ───
DO $check$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint WHERE conname = 'orders_status_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '754 A0: orders_status_check is missing';
  END IF;
  -- Already applied (the 754 marker: 'scheduled' in the CHECK).
  IF position('scheduled' IN v_def) > 0 THEN
    RAISE NOTICE '754: orders_status_check already has scheduled';
    RETURN;
  END IF;
  -- Live-body check: the baseline 7 statuses, nothing else.
  IF position('pending' IN v_def) = 0 OR position('confirmed' IN v_def) = 0
     OR position('preparing' IN v_def) = 0 OR position('ready' IN v_def) = 0
     OR position('delivering' IN v_def) = 0 OR position('delivered' IN v_def) = 0
     OR position('cancelled' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: orders_status_check drifted: %', v_def;
  END IF;
  ALTER TABLE public.orders DROP CONSTRAINT orders_status_check;
  ALTER TABLE public.orders ADD CONSTRAINT orders_status_check
    CHECK (status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'preparing'::text, 'ready'::text, 'delivering'::text, 'delivered'::text, 'cancelled'::text, 'scheduled'::text]));
END;
$check$;

-- ─── C. create_order: 10-arg -> 11-arg (673 precedent) ───
-- The live 10-arg body is the 9-arg body (230/234/349/350/390/415, plus
-- 550 search_path, 623 wallet debit, 672 reach fallback) plus 673's
-- insertions. Anchors verified against the 415 body (each occurs exactly
-- once there) and the known post-415 surgeries (550/623/672/673 touch
-- none of these anchors; 751 appends after the same points without
-- removing them). Any drift aborts BEFORE any change.
DO $apply$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_sig_new text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_scheduled_delivery_at timestamp with time zone DEFAULT NULL::timestamptz)';
  v_anchor_decl text := '  v_coupon_id uuid;';
  v_repl_decl text := '  v_coupon_id uuid;
  v_scheduled_at timestamptz;
  v_status text;';
  v_anchor_valid text := 'if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then';
  -- The inserted block must stay BYTE-IDENTICAL to the copy in
  -- supabase/rollback/754_scheduled_delivery_rollback.sql (the rollback
  -- anchors on it), so it carries no comments beyond the 754 marker
  -- line itself.
  v_repl_valid text := '  -- 754: scheduled delivery (order now, delivered at your time).
  v_scheduled_at := p_scheduled_delivery_at;
  IF v_scheduled_at IS NOT NULL THEN
    IF v_scheduled_at <= now() + interval ''30 minutes'' THEN
      RAISE EXCEPTION ''SCHEDULED_TOO_SOON'';
    END IF;
    IF v_scheduled_at > now() + interval ''7 days'' THEN
      RAISE EXCEPTION ''SCHEDULED_TOO_FAR'';
    END IF;
    v_status := ''scheduled'';
  ELSE
    v_status := ''pending'';
  END IF;

  if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then';
  v_anchor_cols text := 'stock_decremented, checkout_group_id';
  v_repl_cols text := 'stock_decremented, checkout_group_id, scheduled_delivery_at';
  v_anchor_vals text := 'v_stock_touched, p_checkout_group_id';
  v_repl_vals text := 'v_stock_touched, p_checkout_group_id, v_scheduled_at';
  v_anchor_ins_status text := 'v_merchant.name, ''pending'', ''pending'',';
  v_repl_ins_status text := 'v_merchant.name, v_status, ''pending'',';
  v_anchor_ret_status text := '''status'', ''pending'',';
  v_repl_ret_status text := '''status'', v_status,';
  v_anchor_ret text := '''platform_credit_applied'', v_credit,';
  v_repl_ret text := '''platform_credit_applied'', v_credit,
    ''scheduled_delivery_at'', v_scheduled_at,';
BEGIN
  -- Idempotency: the 11-arg already exists with the 754 marker.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)') IS NOT NULL THEN
    SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)'::regprocedure) INTO v_def;
    IF position('754:' IN v_def) > 0 THEN
      RAISE NOTICE '754: 11-arg create_order already applied';
      RETURN;
    END IF;
    RAISE EXCEPTION '754 A0: an 11-arg create_order exists without the 754 marker — body drifted, aborting';
  END IF;
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '754 A0: the 10-arg create_order is missing';
  END IF;
  -- Live-body markers (566/623/672/673): abort on drift, before any change.
  IF position('p_checkout_group_id' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: create_order body has no checkout_group_id — not the 10-arg body, aborting';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: create_order lost the 566 key mandate — body drifted, aborting';
  END IF;
  IF position('672: platform-wide fallback' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: create_order lost the 672 reach fallback — body drifted, aborting';
  END IF;
  IF position('INSUFFICIENT_WALLET_BALANCE' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: create_order lost the 623 wallet debit — body drifted, aborting';
  END IF;
  IF position('checkout_group:' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: create_order lost the 673 multi-store block — body drifted, aborting';
  END IF;
  -- Every edit anchor exactly once, still before any change.
  v_n := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order signature anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_decl, ''))) / length(v_anchor_decl);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order declare anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_valid, ''))) / length(v_anchor_valid);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order validation anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_cols, ''))) / length(v_anchor_cols);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order insert-columns anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_vals, ''))) / length(v_anchor_vals);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order insert-values anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_ins_status, ''))) / length(v_anchor_ins_status);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order insert-status anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_ret_status, ''))) / length(v_anchor_ret_status);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order return-status anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_ret, ''))) / length(v_anchor_ret);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: create_order return anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_anchor_decl, v_repl_decl);
  v_new := replace(v_new, v_anchor_valid, v_repl_valid);
  v_new := replace(v_new, v_anchor_cols, v_repl_cols);
  v_new := replace(v_new, v_anchor_vals, v_repl_vals);
  v_new := replace(v_new, v_anchor_ins_status, v_repl_ins_status);
  v_new := replace(v_new, v_anchor_ret_status, v_repl_ret_status);
  v_new := replace(v_new, v_anchor_ret, v_repl_ret);

  -- One function, one signature: the 10-arg goes away so PostgREST can
  -- never see two overloads; 10-param named-arg calls match the
  -- defaulted p_scheduled_delivery_at. Grants do not carry across the
  -- drop, so they are set explicitly right after (673 precedent).
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)';
  EXECUTE v_new;

  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz) TO authenticated;

  -- Postchecks on the installed body.
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)'::regprocedure) INTO v_def;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '754 postcheck: the 10-arg create_order survived the drop';
  END IF;
  IF position('754:' IN v_def) = 0
     OR position('p_scheduled_delivery_at' IN v_def) = 0
     OR position('scheduled_delivery_at' IN v_def) = 0
     OR position('SCHEDULED_TOO_SOON' IN v_def) = 0
     OR position('SCHEDULED_TOO_FAR' IN v_def) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' IN v_def) = 0
     OR position('672: platform-wide fallback' IN v_def) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' IN v_def) = 0
     OR position('checkout_group:' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 postcheck: the rebuilt create_order lost a block';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: anon can execute create_order';
  END IF;
END;
$apply$;

-- ─── D. Release due scheduled orders ───
CREATE OR REPLACE FUNCTION public.release_scheduled_orders()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_released int := 0;
  v_ids uuid[] := '{}';
  r record;
BEGIN
  -- SKIP LOCKED: concurrent ticks never block each other; each due order
  -- is released exactly once (the status flip is the claim).
  FOR r IN
    SELECT o.id, o.user_id, o.merchant_id, o.scheduled_delivery_at
      FROM public.orders o
     WHERE o.status = 'scheduled'
       AND o.scheduled_delivery_at IS NOT NULL
       AND o.scheduled_delivery_at <= now()
     ORDER BY o.scheduled_delivery_at ASC
       FOR UPDATE OF o SKIP LOCKED
  LOOP
    UPDATE public.orders
       SET status = 'pending', updated_at = now()
     WHERE id = r.id AND status = 'scheduled';
    IF NOT FOUND THEN
      CONTINUE;
    END IF;
    v_released := v_released + 1;
    v_ids := v_ids || r.id;
    -- The notify trigger sends nothing on a 'scheduled' -> 'pending'
    -- flip (its customer CASE has no 'pending' branch), so the release
    -- notifies both sides itself. A notification failure must never
    -- block the release (_notify_user already swallows its own errors).
    PERFORM public._notify_user(
      (SELECT owner_user_id FROM public.merchants WHERE id = r.merchant_id),
      'طلب مجدول بقى جاهز',
      'طلب مجدول لميعاد ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' بقى جاهز للتأكيد — ابدأ التجهيز.',
      'A scheduled order is now ready',
      'A scheduled order for ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' is now ready to confirm — start preparing.',
      'order', 'order', r.id, 'scheduled_released',
      '/merchant-dashboard/orders', 'order-' || r.id::text || '-scheduled-released-m');
    PERFORM public._notify_user(
      r.user_id,
      'طلبك المجدول بدأ يتنفذ',
      'طلبك المجدول لميعاد ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' بدأ يتنفذ دلوقتي.',
      'Your scheduled order is now being processed',
      'Your scheduled order for ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' is now being processed.',
      'order', 'order', r.id, 'scheduled_released',
      '/orders/' || r.id::text || '/tracking', 'order-' || r.id::text || '-scheduled-released-c');
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'released', v_released, 'order_ids', to_jsonb(v_ids));
END;
$function$;
-- System function: only postgres / service_role / pg_cron call it.
REVOKE EXECUTE ON FUNCTION public.release_scheduled_orders() FROM PUBLIC, anon, authenticated;

-- ─── E. Customer moves the scheduled time ───
CREATE OR REPLACE FUNCTION public.reschedule_order_delivery(p_order_id uuid, p_new_time timestamptz)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_order.status IS DISTINCT FROM 'scheduled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_SCHEDULED', 'status', v_order.status);
  END IF;
  IF p_new_time IS NULL OR p_new_time <= now() + interval '30 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SCHEDULED_TOO_SOON');
  END IF;
  IF p_new_time > now() + interval '7 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SCHEDULED_TOO_FAR');
  END IF;
  UPDATE public.orders
     SET scheduled_delivery_at = p_new_time,
         scheduled_reminder_sent_at = NULL,
         updated_at = now()
   WHERE id = p_order_id;
  RETURN jsonb_build_object('ok', true, 'order_id', p_order_id, 'scheduled_delivery_at', p_new_time);
END;
$function$;
REVOKE ALL ON FUNCTION public.reschedule_order_delivery(uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reschedule_order_delivery(uuid, timestamptz) TO authenticated;

-- ─── F. One tick: release + 30-minute reminder ───
CREATE OR REPLACE FUNCTION public.scheduled_orders_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rel jsonb;
  v_reminded int := 0;
  r record;
BEGIN
  v_rel := public.release_scheduled_orders();
  -- Remind once, 30 minutes before the scheduled time, for orders that
  -- are still scheduled (not yet released) and were never reminded.
  FOR r IN
    SELECT o.id, o.user_id, o.merchant_id, o.scheduled_delivery_at
      FROM public.orders o
     WHERE o.status = 'scheduled'
       AND o.scheduled_delivery_at IS NOT NULL
       AND o.scheduled_delivery_at > now()
       AND o.scheduled_delivery_at <= now() + interval '30 minutes'
       AND o.scheduled_reminder_sent_at IS NULL
     ORDER BY o.scheduled_delivery_at ASC
       FOR UPDATE OF o SKIP LOCKED
  LOOP
    UPDATE public.orders
       SET scheduled_reminder_sent_at = now(), updated_at = now()
     WHERE id = r.id AND status = 'scheduled'
       AND scheduled_reminder_sent_at IS NULL;
    IF NOT FOUND THEN
      CONTINUE;
    END IF;
    v_reminded := v_reminded + 1;
    PERFORM public._notify_user(
      r.user_id,
      'طلبك هيوصلك كمان شوية',
      'طلبك المجدول هيوصلك في ميعاد ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' — جهز نفسك.',
      'Your delivery is coming up',
      'Your scheduled delivery is at ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' — get ready.',
      'order', 'order', r.id, 'scheduled_reminder',
      '/orders/' || r.id::text || '/tracking', 'order-' || r.id::text || '-scheduled-reminder-c');
    PERFORM public._notify_user(
      (SELECT owner_user_id FROM public.merchants WHERE id = r.merchant_id),
      'طلب مجدول قرب ميعاده',
      'طلب مجدول لميعاد ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' قرب — جهز الطلب.',
      'A scheduled order is coming up',
      'A scheduled order for ' || to_char(r.scheduled_delivery_at AT TIME ZONE 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || ' is coming up — get it ready.',
      'order', 'order', r.id, 'scheduled_reminder',
      '/merchant-dashboard/orders', 'order-' || r.id::text || '-scheduled-reminder-m');
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'released', (v_rel->>'released')::int, 'reminded', v_reminded);
END;
$function$;
-- System function: only postgres / service_role / pg_cron call it.
REVOKE EXECUTE ON FUNCTION public.scheduled_orders_tick() FROM PUBLIC, anon, authenticated;

-- ─── G. Merchant copy for a scheduled order (notify trigger, 503) ───
-- The trigger's INSERT branch tells the merchant "new order" for every
-- order. A scheduled order must say it is SCHEDULED (with its time) so
-- the kitchen does not start preparing early. Anchor-gated text surgery
-- on the 503 body; nothing else in the trigger changes.
DO $notify$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  v_anchor_title text := 'CASE WHEN v_lang = ''en'' THEN U&''New order \+01F6CE\FE0F'' ELSE U&''\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F'' END,';
  v_repl_title text := 'CASE WHEN NEW.status = ''scheduled'' THEN (CASE WHEN v_lang = ''en'' THEN ''New scheduled order'' ELSE ''طلب مجدول جديد'' END) WHEN v_lang = ''en'' THEN U&''New order \+01F6CE\FE0F'' ELSE U&''\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F'' END,';
  v_anchor_body text := 'CASE WHEN v_lang = ''en'' THEN U&''You have a new order worth '' || COALESCE(NEW.total_amount::text, ''?'') || U&'' EGP''';
  v_repl_body text := 'CASE WHEN NEW.status = ''scheduled'' THEN (CASE WHEN v_lang = ''en'' THEN ''You have a new scheduled order worth '' || COALESCE(NEW.total_amount::text, ''?'') || '' EGP for '' || to_char(NEW.scheduled_delivery_at AT TIME ZONE ''Africa/Cairo'', ''YYYY-MM-DD HH24:MI'') ELSE ''عندك طلب مجدول جديد بقيمة '' || COALESCE(NEW.total_amount::text, ''?'') || '' جنيه لميعاد '' || to_char(NEW.scheduled_delivery_at AT TIME ZONE ''Africa/Cairo'', ''YYYY-MM-DD HH24:MI'') END) WHEN v_lang = ''en'' THEN U&''You have a new order worth '' || COALESCE(NEW.total_amount::text, ''?'') || U&'' EGP''';
BEGIN
  SELECT pg_get_functiondef('public.notify_order_events()'::regprocedure) INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '754 A0: notify_order_events is missing';
  END IF;
  -- Idempotency: already applied (the scheduled copy is in the body;
  -- no '754:' marker is added to this trigger — the copy itself is
  -- the marker).
  IF position('New scheduled order' IN v_def) > 0 THEN
    RAISE NOTICE '754: notify_order_events already has the scheduled copy';
    RETURN;
  END IF;
  -- The 503 body must still carry its markers (abort on drift).
  IF position('New order' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: notify_order_events lost the new-order title — body drifted, aborting';
  END IF;
  IF position('You have a new order worth' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 A0: notify_order_events lost the new-order body — body drifted, aborting';
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_title, ''))) / length(v_anchor_title);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: notify title anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_body, ''))) / length(v_anchor_body);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 A0: notify body anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;

  v_new := replace(v_def, v_anchor_title, v_repl_title);
  v_new := replace(v_new, v_anchor_body, v_repl_body);
  EXECUTE v_new;

  -- Postcheck: the scheduled copy is in, the old copy is intact.
  SELECT pg_get_functiondef('public.notify_order_events()'::regprocedure) INTO v_def;
  IF position('New scheduled order' IN v_def) = 0
     OR position('طلب مجدول جديد' IN v_def) = 0
     OR position('New order' IN v_def) = 0
     OR position('You have a new order worth' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 postcheck: notify_order_events lost a block';
  END IF;
END;
$notify$;

-- ─── H. pg_cron job (guarded: where pg_cron is absent the migration ───
-- still applies and the tick stays callable by hand).
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.unschedule('scheduled-orders-tick');
    PERFORM cron.schedule('scheduled-orders-tick', '* * * * *', $cmd$SELECT public.scheduled_orders_tick()$cmd$);
  ELSE
    RAISE NOTICE '754: pg_cron absent — scheduled-orders-tick not scheduled; call scheduled_orders_tick() by hand';
  END IF;
END;
$cron$;

-- ─── I. Postchecks ───
DO $check$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'scheduled_delivery_at') THEN
    RAISE EXCEPTION '754 postcheck: orders.scheduled_delivery_at is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'scheduled_reminder_sent_at') THEN
    RAISE EXCEPTION '754 postcheck: orders.scheduled_reminder_sent_at is missing';
  END IF;
  IF to_regprocedure('public.release_scheduled_orders()') IS NULL THEN
    RAISE EXCEPTION '754 postcheck: release_scheduled_orders is missing';
  END IF;
  IF to_regprocedure('public.reschedule_order_delivery(uuid,timestamptz)') IS NULL THEN
    RAISE EXCEPTION '754 postcheck: reschedule_order_delivery is missing';
  END IF;
  IF to_regprocedure('public.scheduled_orders_tick()') IS NULL THEN
    RAISE EXCEPTION '754 postcheck: scheduled_orders_tick is missing';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.reschedule_order_delivery(uuid,timestamptz)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: authenticated lost EXECUTE on reschedule_order_delivery';
  END IF;
  IF has_function_privilege('anon', 'public.reschedule_order_delivery(uuid,timestamptz)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: anon can execute reschedule_order_delivery';
  END IF;
  IF has_function_privilege('authenticated', 'public.release_scheduled_orders()'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: authenticated can execute release_scheduled_orders';
  END IF;
  IF has_function_privilege('authenticated', 'public.scheduled_orders_tick()'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '754 postcheck: authenticated can execute scheduled_orders_tick';
  END IF;
END;
$check$;
