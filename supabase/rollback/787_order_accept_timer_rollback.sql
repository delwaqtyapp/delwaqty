-- Rollback for 787 (order acceptance timer).
--
-- Removes everything 787 added, in dependency order: the cron job, both
-- triggers and their functions, the admin setter, the sweep, the four orders
-- columns and the two platform_settings columns.
--
-- What it cannot give back: orders already auto-cancelled under 787 stay
-- cancelled, and cancel_code values are dropped with the column. That is
-- inherent to rolling back a timer; the cancellations themselves are real
-- business events and are not undone here.
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

DO $cron$
BEGIN
  IF to_regprocedure('cron.unschedule(bigint)') IS NOT NULL THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'order-accept-timeout';
  END IF;
END $cron$;

DROP TRIGGER IF EXISTS guard_order_accept_windows ON public.platform_settings;
DROP FUNCTION IF EXISTS public.guard_order_accept_windows();
DROP TRIGGER IF EXISTS orders_set_accept_deadlines ON public.orders;
DROP FUNCTION IF EXISTS public.orders_set_accept_deadlines();

DROP FUNCTION IF EXISTS public.admin_set_order_accept_windows(integer, integer);
DROP FUNCTION IF EXISTS public.order_accept_timeout_sweep();

ALTER TABLE public.orders
  DROP COLUMN IF EXISTS accept_warn_at,
  DROP COLUMN IF EXISTS accept_deadline_at,
  DROP COLUMN IF EXISTS accept_warned_at,
  DROP COLUMN IF EXISTS cancel_code;

DROP INDEX IF EXISTS public.idx_orders_pending_accept_deadline;

ALTER TABLE public.platform_settings
  DROP CONSTRAINT IF EXISTS platform_settings_order_accept_warn_range,
  DROP CONSTRAINT IF EXISTS platform_settings_order_accept_cancel_range;

ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS order_accept_warn_minutes,
  DROP COLUMN IF EXISTS order_accept_cancel_minutes;

DO $post$
BEGIN
  IF to_regprocedure('public.order_accept_timeout_sweep()') IS NOT NULL THEN
    RAISE EXCEPTION '787 rollback: order_accept_timeout_sweep still exists';
  END IF;
  IF to_regprocedure('public.admin_set_order_accept_windows(integer,integer)') IS NOT NULL THEN
    RAISE EXCEPTION '787 rollback: admin_set_order_accept_windows still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('accept_warn_at','accept_deadline_at','accept_warned_at','cancel_code')) THEN
    RAISE EXCEPTION '787 rollback: an orders column survived';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_settings'
                AND column_name IN ('order_accept_warn_minutes','order_accept_cancel_minutes')) THEN
    RAISE EXCEPTION '787 rollback: a platform_settings column survived';
  END IF;
  -- Nested on purpose: PL/pgSQL prepares the whole IF condition, so naming
  -- cron.job in the same condition as the to_regprocedure() test raises
  -- 'relation "cron.job" does not exist' on a database without pg_cron, which
  -- is exactly the database a rollback has to be able to run on.
  IF to_regprocedure('cron.unschedule(bigint)') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'order-accept-timeout') THEN
      RAISE EXCEPTION '787 rollback: the cron job survived';
    END IF;
  END IF;
  RAISE NOTICE '787 rollback: timer removed (columns, triggers, functions and cron job)';
END $post$;
