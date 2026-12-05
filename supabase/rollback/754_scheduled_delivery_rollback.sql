-- Rollback for migration 754 (scheduled orders, ADR-180).
--
-- Restores, in order:
--   1. create_order: the 11-arg is DROPPED and the 10-arg is recreated
--      by reversing each of the migration's string replacements
--      (byte-identical to the pre-754 body, so the rollback is a true
--      inverse; the A0 gates abort on drift, and the postchecks verify
--      the 10-arg is back and the 11-arg is gone).
--   2. notify_order_events (503): the scheduled merchant copy is
--      removed (title + body back to the pre-754 text).
--   3. The three new functions are DROPPED.
--   4. The two new columns + the due index are DROPPED.
--   5. orders_status_check is restored to the baseline 7 statuses.
--   6. The pg_cron job is unscheduled (guarded: where pg_cron is
--      absent, nothing happens).
-- The rollback is idempotent: re-running it after a successful rollback
-- is a no-op (each block checks for the 754 state first).
-- No top-level BEGIN/COMMIT.

-- ─── 1. create_order: 11-arg -> 10-arg ───
DO $rollback$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  -- The 754 validation block, BYTE-IDENTICAL to the copy the migration
  -- inserted (v_repl_valid in 754_scheduled_delivery.sql). The rollback
  -- anchors on it, so any drift in the migration's text aborts here.
  v_block_754 text := '  -- 754: scheduled delivery (order now, delivered at your time).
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
  v_valid_old text := '  if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then';
  v_sig_754 text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_scheduled_delivery_at timestamp with time zone DEFAULT NULL::timestamptz)';
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_decl_754 text := '  v_coupon_id uuid;
  v_scheduled_at timestamptz;
  v_status text;';
  v_decl_old text := '  v_coupon_id uuid;';
  v_cols_754 text := 'stock_decremented, checkout_group_id, scheduled_delivery_at';
  v_cols_old text := 'stock_decremented, checkout_group_id';
  v_vals_754 text := 'v_stock_touched, p_checkout_group_id, v_scheduled_at';
  v_vals_old text := 'v_stock_touched, p_checkout_group_id';
  v_ins_754 text := 'v_merchant.name, v_status, ''pending'',';
  v_ins_old text := 'v_merchant.name, ''pending'', ''pending'',';
  v_ret_status_754 text := '''status'', v_status,';
  v_ret_status_old text := '''status'', ''pending'',';
  v_ret_754 text := '''platform_credit_applied'', v_credit,
    ''scheduled_delivery_at'', v_scheduled_at,';
  v_ret_old text := '''platform_credit_applied'', v_credit,';
BEGIN
  -- Already rolled back: no 11-arg, the 10-arg is back.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)') IS NULL THEN
    RAISE NOTICE '754 rollback: the 11-arg create_order is already gone';
    RETURN;
  END IF;
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)'::regprocedure) INTO v_def;
  -- The 754 marker must be present, or the body drifted.
  IF position('754:' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 rollback A0: the 11-arg create_order has no 754 marker — body drifted, aborting';
  END IF;
  -- Every reverse anchor exactly once, still before any change.
  v_n := (length(v_def) - length(replace(v_def, v_block_754, ''))) / length(v_block_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 validation block occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_sig_754, ''))) / length(v_sig_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 11-arg signature occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_decl_754, ''))) / length(v_decl_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 declarations occur % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_cols_754, ''))) / length(v_cols_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 insert columns occur % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_vals_754, ''))) / length(v_vals_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 insert values occur % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_ins_754, ''))) / length(v_ins_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 insert status occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_ret_status_754, ''))) / length(v_ret_status_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 return status occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_ret_754, ''))) / length(v_ret_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 return anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;

  v_new := replace(v_def, v_block_754, v_valid_old);
  v_new := replace(v_new, v_sig_754, v_sig_old);
  v_new := replace(v_new, v_decl_754, v_decl_old);
  v_new := replace(v_new, v_cols_754, v_cols_old);
  v_new := replace(v_new, v_vals_754, v_vals_old);
  v_new := replace(v_new, v_ins_754, v_ins_old);
  v_new := replace(v_new, v_ret_status_754, v_ret_status_old);
  v_new := replace(v_new, v_ret_754, v_ret_old);

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)';
  EXECUTE v_new;

  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) TO authenticated;

  -- Postchecks on the restored body.
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)') IS NOT NULL THEN
    RAISE EXCEPTION '754 rollback postcheck: the 11-arg create_order survived the drop';
  END IF;
  IF position('754:' IN v_def) > 0
     OR position('p_scheduled_delivery_at' IN v_def) > 0
     OR position('SCHEDULED_TOO_SOON' IN v_def) > 0
     OR position('SCHEDULED_TOO_FAR' IN v_def) > 0 THEN
    RAISE EXCEPTION '754 rollback postcheck: the restored create_order still carries 754 text';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' IN v_def) = 0
     OR position('672: platform-wide fallback' IN v_def) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' IN v_def) = 0
     OR position('checkout_group:' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 rollback postcheck: the restored create_order lost a block';
  END IF;
END;
$rollback$;

-- ─── 2. notify_order_events: remove the scheduled merchant copy ───
DO $notify$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  v_title_754 text := 'CASE WHEN NEW.status = ''scheduled'' THEN (CASE WHEN v_lang = ''en'' THEN ''New scheduled order'' ELSE ''طلب مجدول جديد'' END) WHEN v_lang = ''en'' THEN U&''New order \+01F6CE\FE0F'' ELSE U&''\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F'' END,';
  v_title_old text := 'CASE WHEN v_lang = ''en'' THEN U&''New order \+01F6CE\FE0F'' ELSE U&''\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F'' END,';
  v_body_754 text := 'CASE WHEN NEW.status = ''scheduled'' THEN (CASE WHEN v_lang = ''en'' THEN ''You have a new scheduled order worth '' || COALESCE(NEW.total_amount::text, ''?'') || '' EGP for '' || to_char(NEW.scheduled_delivery_at AT TIME ZONE ''Africa/Cairo'', ''YYYY-MM-DD HH24:MI'') ELSE ''عندك طلب مجدول جديد بقيمة '' || COALESCE(NEW.total_amount::text, ''?'') || '' جنيه لميعاد '' || to_char(NEW.scheduled_delivery_at AT TIME ZONE ''Africa/Cairo'', ''YYYY-MM-DD HH24:MI'') END) WHEN v_lang = ''en'' THEN U&''You have a new order worth '' || COALESCE(NEW.total_amount::text, ''?'') || U&'' EGP''';
  v_body_old text := 'CASE WHEN v_lang = ''en'' THEN U&''You have a new order worth '' || COALESCE(NEW.total_amount::text, ''?'') || U&'' EGP''';
BEGIN
  SELECT pg_get_functiondef('public.notify_order_events()'::regprocedure) INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '754 rollback A0: notify_order_events is missing';
  END IF;
  IF position('New scheduled order' IN v_def) = 0 THEN
    RAISE NOTICE '754 rollback: notify_order_events already has no scheduled copy';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_title_754, ''))) / length(v_title_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 notify title occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_body_754, ''))) / length(v_body_754);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '754 rollback A0: the 754 notify body occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_new := replace(v_def, v_title_754, v_title_old);
  v_new := replace(v_new, v_body_754, v_body_old);
  EXECUTE v_new;
  SELECT pg_get_functiondef('public.notify_order_events()'::regprocedure) INTO v_def;
  IF position('New scheduled order' IN v_def) > 0
     OR position('طلب مجدول جديد' IN v_def) > 0 THEN
    RAISE EXCEPTION '754 rollback postcheck: notify_order_events still carries the scheduled copy';
  END IF;
  IF position('New order' IN v_def) = 0
     OR position('You have a new order worth' IN v_def) = 0 THEN
    RAISE EXCEPTION '754 rollback postcheck: notify_order_events lost the old copy';
  END IF;
END;
$notify$;

-- ─── 3. Drop the three new functions ───
DROP FUNCTION IF EXISTS public.release_scheduled_orders();
DROP FUNCTION IF EXISTS public.reschedule_order_delivery(uuid, timestamptz);
DROP FUNCTION IF EXISTS public.scheduled_orders_tick();

-- ─── 4. Drop the columns + the due index ───
DROP INDEX IF EXISTS public.idx_orders_scheduled_due;
ALTER TABLE public.orders DROP COLUMN IF EXISTS scheduled_reminder_sent_at;
ALTER TABLE public.orders DROP COLUMN IF EXISTS scheduled_delivery_at;

-- ─── 5. Restore the status CHECK (baseline 7 statuses) ───
DO $check$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint WHERE conname = 'orders_status_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '754 rollback A0: orders_status_check is missing';
  END IF;
  IF position('scheduled' IN v_def) = 0 THEN
    RAISE NOTICE '754 rollback: orders_status_check already has no scheduled status';
    RETURN;
  END IF;
  ALTER TABLE public.orders DROP CONSTRAINT orders_status_check;
  ALTER TABLE public.orders ADD CONSTRAINT orders_status_check
    CHECK (status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'preparing'::text, 'ready'::text, 'delivering'::text, 'delivered'::text, 'cancelled'::text]));
END;
$check$;

-- ─── 6. Unschedule the cron job (guarded) ───
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.unschedule('scheduled-orders-tick');
  END IF;
END;
$cron$;

-- ─── 7. Postchecks ───
DO $check$
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,timestamptz)') IS NOT NULL THEN
    RAISE EXCEPTION '754 rollback postcheck: the 11-arg create_order still exists';
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '754 rollback postcheck: the 10-arg create_order is missing';
  END IF;
  IF to_regprocedure('public.release_scheduled_orders()') IS NOT NULL
     OR to_regprocedure('public.reschedule_order_delivery(uuid,timestamptz)') IS NOT NULL
     OR to_regprocedure('public.scheduled_orders_tick()') IS NOT NULL THEN
    RAISE EXCEPTION '754 rollback postcheck: a 754 function still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('scheduled_delivery_at','scheduled_reminder_sent_at')) THEN
    RAISE EXCEPTION '754 rollback postcheck: a 754 column still exists';
  END IF;
END;
$check$;
