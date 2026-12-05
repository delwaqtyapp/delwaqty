-- Rollback for 784: a pending top-up stops expiring on its own, and a customer
-- stops being able to withdraw one.
--
-- What it removes is the behaviour: the daily pg_cron sweep, the sweep function
-- and the customer's cancel RPC. Their grants go with them.
--
-- What it deliberately keeps, and why:
--   * platform_settings.topup_request_expiry_days stays. Dropping it would
--     break list_all_topup_requests, which reads it on every call.
--   * topup_requests_status_check keeps accepting 'expired'. Requests already
--     swept carry that value, so narrowing the check would make them
--     unreadable and fail on a live database.
--   * list_all_topup_requests keeps the extra row fields (account_name,
--     account_phone, requester_kind, expires_at, expires_soon). They are
--     additive read-only output: an older client ignores keys it does not know,
--     and the Owner losing the holder's name and phone is a regression, not a
--     rollback.
--
-- So after this rollback nothing new expires, nothing new can be cancelled, and
-- every existing row and field stays readable. The expiry setting keeps its
-- default and simply stops being acted on.
-- No top-level BEGIN/COMMIT.

-- ─── 1. the schedule first, so nothing sweeps while the function is dropped ──
DO $rb_cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'topup-request-expiry') THEN
      PERFORM cron.unschedule('topup-request-expiry');
      RAISE NOTICE '784 rollback: unscheduled topup-request-expiry';
    ELSE
      RAISE NOTICE '784 rollback: topup-request-expiry was not scheduled';
    END IF;
  END IF;
END
$rb_cron$;

-- ─── 2. the two RPCs ───────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.expire_stale_topup_requests();
DROP FUNCTION IF EXISTS public.cancel_my_topup_request(uuid, text);

-- ─── 3. final state: the additive parts are still readable ─────────────────
DO $rb_final$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.expire_stale_topup_requests()') IS NOT NULL THEN
    RAISE EXCEPTION '784 rollback postcheck: expire_stale_topup_requests still exists';
  END IF;
  IF to_regprocedure('public.cancel_my_topup_request(uuid, text)') IS NOT NULL THEN
    RAISE EXCEPTION '784 rollback postcheck: cancel_my_topup_request still exists';
  END IF;
  -- Nested on purpose: PostgreSQL plans the whole statement, so a flat
  -- "extension AND cron.job" test still resolves cron.job on a database
  -- without pg_cron and fails the rollback there.
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'topup-request-expiry') THEN
      RAISE EXCEPTION '784 rollback postcheck: the expiry job is still scheduled';
    END IF;
  END IF;

  -- The queue is kept on purpose: prove it still reads the setting it needs,
  -- so a later drop of the column cannot leave a function that fails on call.
  v_def := pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure);
  IF position('topup_request_expiry_days' in v_def) = 0 THEN
    RAISE NOTICE '784 rollback: the queue no longer reads the expiry setting';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'topup_request_expiry_days') THEN
    RAISE EXCEPTION '784 rollback postcheck: the queue reads an expiry setting that does not exist';
  END IF;
END
$rb_final$;
