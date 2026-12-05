-- 787: an order a shop never accepts must not wait forever.
--
-- FINDING (simulation lab, staging, 2026-12-05; owner decision same day)
--   public.orders has no deadline and nothing cancels or escalates an order a
--   merchant never accepts. A pending order sits approvable for ever: the
--   customer's money is held, a captain's time can be committed, and the
--   owner has no signal that a shop is ignoring the platform.
--
-- OWNER'S MODEL (2026-12-05, verbatim intent)
--   warn the merchant at 5 minutes, auto-cancel at 15 minutes, the customer
--   told plainly and the reason recorded, and both windows are
--   platform_settings values so the owner can change them himself.
--
-- WHAT THIS FILE DOES
--   §1 platform_settings.order_accept_warn_minutes (default 5) and
--      order_accept_cancel_minutes (default 15), with CHECKs that keep the
--      pair sane; admin_set_order_accept_windows() as the admin-panel setter
--      (SETTINGS_EDIT + platform scope + audit, the 672 pattern); and a
--      BEFORE UPDATE trigger so a direct PostgREST write of those two columns
--      needs the same permission the setter does.
--   §2 orders.accept_warn_at / accept_deadline_at / accept_warned_at and
--      orders.cancel_code. A BEFORE INSERT trigger stamps the two deadlines
--      from the settings in force when the order was placed, so changing a
--      window later never retro-cancels older orders. Existing pending
--      orders (stuck for ever until now) are stamped with the window
--      starting at apply time: they get the full warning window, not an
--      instant cancellation, and the merchant is told.
--   §3 order_accept_timeout_sweep(): warns once per order (one notification
--      with the deadline and a deep link to the merchant's order list), then
--      cancels through the shared finalizer (_finalize_order_cancel: restock,
--      coupon release, platform-credit restore, refund) and records
--      cancel_code = 'MERCHANT_ACCEPT_TIMEOUT'. The customer and the shop are
--      told by notify_order_events (495/503), which fires on the status change
--      and carries the reason, so the sweep sends no second copy of either.
--      Every order runs inside its own exception block: one order that fails
--      is counted in the reply and retried next minute, and the rest of the
--      run still completes. The reason text uses the window that order was
--      given, not whatever the owner has set since. Scheduled every minute by
--      pg_cron.
--   §4 postcheck.
--
-- NOT IN THIS FILE: any change to create_order. The deadline is stamped by a
-- BEFORE INSERT trigger instead, so this file cannot collide with the money
-- chain work that owns create_order.
--
-- ROLLBACK: supabase/rollback/787_order_accept_timer_rollback.sql removes the
-- cron job, the sweep, the setter, both triggers, the columns and the
-- settings.

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
DECLARE
  v_bad text;
BEGIN
  IF to_regclass('public.orders') IS NULL OR to_regclass('public.platform_settings') IS NULL
     OR to_regclass('public.notifications') IS NULL THEN
    RAISE EXCEPTION '787 A0: orders / platform_settings / notifications missing';
  END IF;
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '787 A0: _finalize_order_cancel is missing';
  END IF;
  IF to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '787 A0: write_audit is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION '787 A0: the platform_settings singleton row is missing';
  END IF;
  SELECT string_agg(c, ',') INTO v_bad
    FROM unnest(ARRAY['accept_warn_at','accept_deadline_at','accept_warned_at','cancel_code']) c
   WHERE EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders' AND column_name = c);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '787 A0: orders already has column(s) % — another change got here first', v_bad;
  END IF;
  IF to_regprocedure('public.order_accept_timeout_sweep()') IS NOT NULL THEN
    RAISE EXCEPTION '787 A0: order_accept_timeout_sweep already exists';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '787 A0: a 471 policy pin already drifts: %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
END $a0$;

-- ──────────────── §1: the two windows, and who may change them ───────────
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS order_accept_warn_minutes integer NOT NULL DEFAULT 5,
  ADD COLUMN IF NOT EXISTS order_accept_cancel_minutes integer NOT NULL DEFAULT 15;

ALTER TABLE public.platform_settings
  ADD CONSTRAINT platform_settings_order_accept_warn_range
    CHECK (order_accept_warn_minutes >= 1 AND order_accept_warn_minutes <= 60),
  ADD CONSTRAINT platform_settings_order_accept_cancel_range
    CHECK (order_accept_cancel_minutes > order_accept_warn_minutes
           AND order_accept_cancel_minutes <= 180);

COMMENT ON COLUMN public.platform_settings.order_accept_warn_minutes IS
  '787: minutes after an order is placed before the merchant is warned it is still unaccepted.';
COMMENT ON COLUMN public.platform_settings.order_accept_cancel_minutes IS
  '787: minutes after an order is placed before an unaccepted order is cancelled automatically. Must exceed the warning window.';

CREATE OR REPLACE FUNCTION public.admin_set_order_accept_windows(p_warn_minutes integer, p_cancel_minutes integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  IF NOT public.has_permission('SETTINGS_EDIT') THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT required';
  END IF;
  -- Platform-wide values, not regional ones: owner or a country-level admin.
  IF NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
    RAISE EXCEPTION 'insufficient_privilege: the order acceptance windows are platform-wide (owner or country scope)';
  END IF;
  IF p_warn_minutes IS NULL OR p_warn_minutes < 1 OR p_warn_minutes > 60 THEN
    RAISE EXCEPTION 'invalid_warn_minutes: must be between 1 and 60';
  END IF;
  IF p_cancel_minutes IS NULL OR p_cancel_minutes <= p_warn_minutes OR p_cancel_minutes > 180 THEN
    RAISE EXCEPTION 'invalid_cancel_minutes: must be greater than the warning window and at most 180';
  END IF;

  UPDATE public.platform_settings
     SET order_accept_warn_minutes = p_warn_minutes,
         order_accept_cancel_minutes = p_cancel_minutes,
         updated_at = now()
   WHERE id = 'default';

  PERFORM public.write_audit(
    'PLATFORM_ORDER_ACCEPT_WINDOWS_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('order_accept_warn_minutes', p_warn_minutes,
                       'order_accept_cancel_minutes', p_cancel_minutes,
                       'actor', auth.uid()::text));

  RETURN jsonb_build_object('order_accept_warn_minutes', p_warn_minutes,
                            'order_accept_cancel_minutes', p_cancel_minutes);
END
$fn$;
REVOKE ALL ON FUNCTION public.admin_set_order_accept_windows(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_order_accept_windows(integer, integer) TO authenticated, service_role;

-- The permission backstop on a direct table write (672 pattern): the row's
-- UPDATE policy admits any country-level admin, SETTINGS_EDIT does not.
CREATE OR REPLACE FUNCTION public.guard_order_accept_windows()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  IF NEW.order_accept_warn_minutes IS DISTINCT FROM OLD.order_accept_warn_minutes
     OR NEW.order_accept_cancel_minutes IS DISTINCT FROM OLD.order_accept_cancel_minutes THEN
    IF NOT public.has_permission('SETTINGS_EDIT')
       OR NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
      RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change the order acceptance windows';
    END IF;
  END IF;
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION public.guard_order_accept_windows() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS guard_order_accept_windows ON public.platform_settings;
CREATE TRIGGER guard_order_accept_windows BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_order_accept_windows();

-- ─────────────── §2: per-order deadlines, stamped at insert ──────────────
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS accept_warn_at timestamptz,
  ADD COLUMN IF NOT EXISTS accept_deadline_at timestamptz,
  ADD COLUMN IF NOT EXISTS accept_warned_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancel_code text;

COMMENT ON COLUMN public.orders.accept_deadline_at IS
  '787: when an unaccepted (pending) order is auto-cancelled. Stamped at insert from platform_settings so a later change never retro-cancels older orders.';
COMMENT ON COLUMN public.orders.cancel_code IS
  '787: machine-readable cancellation reason alongside the human cancelled_reason. First value: MERCHANT_ACCEPT_TIMEOUT.';

-- The sweep runs every minute; without this it would scan orders each time.
CREATE INDEX IF NOT EXISTS idx_orders_pending_accept_deadline
  ON public.orders (accept_deadline_at) WHERE status = 'pending';

CREATE OR REPLACE FUNCTION public.orders_set_accept_deadlines()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_warn integer;
  v_cancel integer;
  v_base timestamptz;
BEGIN
  IF NEW.status IS DISTINCT FROM 'pending' THEN
    RETURN NEW;
  END IF;
  IF NEW.accept_warn_at IS NOT NULL AND NEW.accept_deadline_at IS NOT NULL THEN
    RETURN NEW;
  END IF;
  SELECT order_accept_warn_minutes, order_accept_cancel_minutes
    INTO v_warn, v_cancel
    FROM public.platform_settings WHERE id = 'default';
  v_warn := COALESCE(v_warn, 5);
  v_cancel := COALESCE(v_cancel, 15);
  v_base := COALESCE(NEW.created_at, now());
  NEW.accept_warn_at := COALESCE(NEW.accept_warn_at, v_base + make_interval(mins => v_warn));
  NEW.accept_deadline_at := COALESCE(NEW.accept_deadline_at, v_base + make_interval(mins => v_cancel));
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION public.orders_set_accept_deadlines() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS orders_set_accept_deadlines ON public.orders;
CREATE TRIGGER orders_set_accept_deadlines BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.orders_set_accept_deadlines();

-- Existing pending orders have been approvable for ever. Give them the full
-- window starting now (not an instant mass cancellation) so each shop gets
-- the warning it never had, then the same deadline everyone else gets.
DO $backfill$
DECLARE
  v_warn integer;
  v_cancel integer;
  v_n integer;
BEGIN
  SELECT order_accept_warn_minutes, order_accept_cancel_minutes
    INTO v_warn, v_cancel
    FROM public.platform_settings WHERE id = 'default';
  UPDATE public.orders
     SET accept_warn_at = now() + make_interval(mins => COALESCE(v_warn, 5)),
         accept_deadline_at = now() + make_interval(mins => COALESCE(v_cancel, 15))
   WHERE status = 'pending'
     AND accept_deadline_at IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n > 0 THEN
    RAISE NOTICE '787: stamped the acceptance window on % pre-existing pending order(s)', v_n;
  END IF;
END $backfill$;

-- ─────────────── §3: the sweep that warns, then cancels ─────────────────
CREATE OR REPLACE FUNCTION public.order_accept_timeout_sweep()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  r record;
  v_warn integer;
  v_cancel integer;
  v_warned integer := 0;
  v_cancelled integer := 0;
  v_failed integer := 0;
  v_failed_ids jsonb := '[]'::jsonb;
  v_short text;
  v_mins integer;
BEGIN
  SELECT order_accept_warn_minutes, order_accept_cancel_minutes
    INTO v_warn, v_cancel
    FROM public.platform_settings WHERE id = 'default';
  v_warn := COALESCE(v_warn, 5);
  v_cancel := COALESCE(v_cancel, 15);

  -- (a) WARN, once per order. accept_warned_at is the marker, so a second
  -- run (or a second instance) sends nothing twice. FOR UPDATE SKIP LOCKED
  -- keeps two concurrent sweeps off the same row. Each order is its own
  -- exception boundary: one bad order must not stop the sweep for the rest.
  FOR r IN
    SELECT o.id, o.merchant_id, o.accept_deadline_at, m.owner_user_id
      FROM public.orders o
      JOIN public.merchants m ON m.id = o.merchant_id
     WHERE o.status = 'pending'
       AND o.accept_warned_at IS NULL
       AND COALESCE(o.accept_warn_at, o.created_at + make_interval(mins => v_warn)) <= now()
       AND COALESCE(o.accept_deadline_at, o.created_at + make_interval(mins => v_cancel)) > now()
     ORDER BY o.created_at
     FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      UPDATE public.orders SET accept_warned_at = now() WHERE id = r.id;
      v_short := right(r.id::text, 6);
      BEGIN
        IF r.owner_user_id IS NOT NULL THEN
          INSERT INTO public.notifications
            (user_id, title, body, type, data, deep_link, send_push)
          VALUES (r.owner_user_id,
                  'طلب مستني تأكيدك',
                  'الطلب رقم ' || v_short || ' لسه مستني تأكيدك. لو مجاوبتش قبل ' ||
                    to_char(COALESCE(r.accept_deadline_at, now()), 'HH24:MI') ||
                    ' هيتلغي تلقائي والعميل هيتعوض.',
                  'order',
                  jsonb_build_object('entity_type', 'order', 'entity_id', r.id::text,
                                     'order_id', r.id, 'status', 'pending',
                                     'event', 'accept_warning',
                                     'accept_deadline_at', r.accept_deadline_at),
                  '/merchant-dashboard/orders',
                  true);
        END IF;
      EXCEPTION WHEN OTHERS THEN
        -- The order is still marked as warned; a notification is not worth
        -- re-warning every minute over.
        RAISE WARNING '787: accept warning notice failed for order %: %', r.id, SQLERRM;
      END;
      v_warned := v_warned + 1;
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '787: could not warn on order %: %', r.id, SQLERRM;
      v_failed := v_failed + 1;
      v_failed_ids := v_failed_ids || to_jsonb(r.id::text);
    END;
  END LOOP;

  -- (b) CANCEL, through the shared finalizer so stock, coupon, platform
  -- credit and any refund follow the same path as every other cancellation.
  -- The customer and the shop are told by notify_order_events (495/503),
  -- which fires on the status change inside the finalizer and carries the
  -- reason; this function must not send a second copy of either notice.
  FOR r IN
    SELECT o.id, o.created_at, o.accept_deadline_at
      FROM public.orders o
     WHERE o.status = 'pending'
       AND COALESCE(o.accept_deadline_at, o.created_at + make_interval(mins => v_cancel)) <= now()
     ORDER BY o.created_at
     FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      -- The window this order was actually given, not whatever the owner has
      -- set since: a message must not tell an old order it had today's limit.
      v_mins := GREATEST(COALESCE(
        round(extract(epoch FROM (r.accept_deadline_at - r.created_at)) / 60)::int,
        v_cancel), 0);
      PERFORM public._finalize_order_cancel(
        r.id, 'system',
        'المتجر مردش على الطلب خلال ' || v_mins || ' دقيقة',
        true, true, true, 'system');
      -- The finalizer writes status/cancelled_*; the code and the terminal
      -- marker are ours. The status change already fired the trigger, so this
      -- second UPDATE must not touch status again.
      UPDATE public.orders
         SET cancel_code = 'MERCHANT_ACCEPT_TIMEOUT',
             accept_warned_at = COALESCE(accept_warned_at, now())
       WHERE id = r.id;
      v_cancelled := v_cancelled + 1;
    EXCEPTION WHEN OTHERS THEN
      -- Rolled back to the savepoint, so the order is still pending and the
      -- next run tries it again. Everything else in this run still happens.
      RAISE WARNING '787: cancellation failed for order %: %', r.id, SQLERRM;
      v_failed := v_failed + 1;
      v_failed_ids := v_failed_ids || to_jsonb(r.id::text);
    END;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'warned', v_warned, 'cancelled', v_cancelled,
                            'failed', v_failed, 'failed_order_ids', v_failed_ids,
                            'warn_minutes', v_warn, 'cancel_minutes', v_cancel);
END
$fn$;
REVOKE ALL ON FUNCTION public.order_accept_timeout_sweep() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'order-accept-timeout';
    PERFORM cron.schedule('order-accept-timeout', '* * * * *',
                          $cmd$SELECT public.order_accept_timeout_sweep()$cmd$);
  ELSE
    RAISE NOTICE '787: pg_cron is not installed here; the sweep is defined but not scheduled';
  END IF;
END $cron$;

-- ───────────────────────────── §4: postcheck ─────────────────────────────
DO $post$
DECLARE
  v_n integer;
  v_warn integer;
  v_cancel integer;
BEGIN
  SELECT order_accept_warn_minutes, order_accept_cancel_minutes INTO v_warn, v_cancel
    FROM public.platform_settings WHERE id = 'default';
  IF v_warn <> 5 OR v_cancel <> 15 THEN
    RAISE EXCEPTION '787 postcheck: expected the 5/15 defaults, found %/%', v_warn, v_cancel;
  END IF;
  SELECT count(*) INTO v_n FROM pg_constraint
   WHERE conrelid = 'public.platform_settings'::regclass
     AND conname IN ('platform_settings_order_accept_warn_range',
                     'platform_settings_order_accept_cancel_range');
  IF v_n <> 2 THEN
    RAISE EXCEPTION '787 postcheck: the window CHECK constraints are missing';
  END IF;
  SELECT count(*) INTO v_n FROM pg_trigger
   WHERE tgrelid = 'public.orders'::regclass AND tgname = 'orders_set_accept_deadlines' AND NOT tgisinternal;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '787 postcheck: the order deadline trigger is missing';
  END IF;
  SELECT count(*) INTO v_n FROM pg_trigger
   WHERE tgrelid = 'public.platform_settings'::regclass AND tgname = 'guard_order_accept_windows' AND NOT tgisinternal;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '787 postcheck: the settings permission trigger is missing';
  END IF;
  IF has_function_privilege('authenticated', 'public.order_accept_timeout_sweep()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.order_accept_timeout_sweep()', 'EXECUTE') THEN
    RAISE EXCEPTION '787 postcheck: the sweep is executable by a client role';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_set_order_accept_windows(integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '787 postcheck: authenticated cannot reach the setter';
  END IF;
  IF has_function_privilege('anon', 'public.admin_set_order_accept_windows(integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '787 postcheck: anon can reach the setter';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '787 postcheck: a 471 pin drifted: %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'order-accept-timeout' AND active
                   AND schedule = '* * * * *'
                   AND command = 'SELECT public.order_accept_timeout_sweep()') THEN
      RAISE EXCEPTION '787 postcheck: the order-accept-timeout cron job is missing or wrong';
    END IF;
  END IF;
  SELECT count(*) INTO v_n FROM public.orders WHERE status = 'pending' AND accept_deadline_at IS NULL;
  IF v_n > 0 THEN
    RAISE NOTICE '787 postcheck: % pending order(s) still have no deadline', v_n;
  END IF;
END $post$;
