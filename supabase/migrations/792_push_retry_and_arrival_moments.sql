-- Migration 792: push delivery that survives a bad minute, and the two missing
-- delivery moments (captain at the merchant, captain at the customer).
--
-- VERIFIED LIVE (prod bttnlkmwhorjamzemwda, read-only, 2026-12-05):
--   * "Push is broken" was mostly test traffic. 29 of 35 auth users are sim, seed
--     or test accounts. 12 users hold the 375 'no_active_tokens' failures and only
--     1 of them ever registered a token. The 6 real accounts all have an active
--     token and their pushes mostly arrive (said 26/27, mahmoud 21/23 sent).
--   * Real gaps this migration closes: a failed push was terminal (no retry), a
--     push that only fails because the token appeared later was never re-sent,
--     reconcile_pending_pushes waited 10 minutes and then gave up, and the send-push
--     bearer token sat in plaintext in notification_push_config.auth_token.
--   * 'arrived' means the captain arrived at PICKUP (driver_arrive: matched ->
--     arrived; the captain app button is "arriveAtPickup"). Nothing marked the
--     captain being at the CUSTOMER, and nobody told the merchant at pickup.
--
-- Pre-image md5 (pg_get_functiondef, prod and staging identical):
--   _enqueue_push(uuid)               510fb72e2f0e1fa00a3a19432720e232
--   reconcile_pending_pushes()        d47c1df97f684945b38608083a2f77d0
--   register_device_token(...)        08cd9da9b7d5662c34698e7fde2a13a4
--
-- WHAT THIS DOES
--   A. notifications.push_attempts / push_last_attempt_at (retry bookkeeping),
--      rides.driver_at_dropoff_at (captain is at the customer).
--   B. Vault: the send-push token is copied to supabase_vault (secret
--      'send_push_token'); _push_auth_token() reads vault first and falls back to
--      the old column, so a missing secret can never stop notifications.
--      The plaintext column is NOT cleared here. After one push is seen to arrive
--      on prod, the owner of the database runs
--        SELECT public.push_token_finish_vault_move();
--      which clears the column only when the vault copy matches it.
--   C. Retry with backoff: 1, 3, 10, 30 minutes, at most 5 attempts, only within
--      60 minutes of creation (a late "captain arrived" is worse than none).
--      Cron runs every 5 minutes. A user who has no active token but did once
--      have one is marked 'undelivered_no_active_device' (visible to the radar's
--      push_failed signal). A user who never registered a device is left alone:
--      the in-app row is their record, and registering a device re-sends the last
--      hour of failed pushes (flush on registration).
--   D. driver_arrive_at_dropoff(ride, driver) + a customer notification, and a
--      merchant notification when the captain arrives at pickup. Both bilingual,
--      idempotent per order, never blocking a ride update.
--
-- What a duplicate or late push can and cannot do: retries only re-send rows whose
-- status is 'failed'; the edge function marks 'sent' as soon as ONE device accepted
-- the push (see supabase/functions/send-push/index.ts in this PR).

-- ---------------------------------------------------------------- A. columns
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS push_attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS push_last_attempt_at timestamptz;

ALTER TABLE public.rides
  ADD COLUMN IF NOT EXISTS driver_at_dropoff_at timestamptz;

-- The app selects explicit rides columns (column-level grants); expose the new one.
GRANT SELECT (driver_at_dropoff_at) ON public.rides TO authenticated;

-- ------------------------------------------------------------------ B. vault
DO $vault$
DECLARE
  v_tok text;
  v_id  uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'supabase_vault') THEN
    RAISE NOTICE '792: supabase_vault is not installed here; the column stays the only copy';
    RETURN;
  END IF;
  SELECT auth_token INTO v_tok FROM public.notification_push_config WHERE id = 1;
  IF v_tok IS NULL OR btrim(v_tok) = '' THEN
    RAISE NOTICE '792: no token in notification_push_config, nothing to copy';
    RETURN;
  END IF;
  EXECUTE 'SELECT id FROM vault.secrets WHERE name = $1' INTO v_id USING 'send_push_token';
  IF v_id IS NULL THEN
    EXECUTE 'SELECT vault.create_secret($1, $2, $3)'
      USING v_tok, 'send_push_token', 'Bearer token the database sends to the send-push edge function';
  END IF;
END
$vault$;

CREATE OR REPLACE FUNCTION public._push_auth_token()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v text;
BEGIN
  BEGIN
    EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1 LIMIT 1'
      INTO v USING 'send_push_token';
  EXCEPTION WHEN OTHERS THEN
    v := NULL;
  END;
  IF v IS NULL OR btrim(v) = '' THEN
    SELECT auth_token INTO v FROM public.notification_push_config WHERE id = 1;
  END IF;
  RETURN v;
END;
$function$;

REVOKE ALL ON FUNCTION public._push_auth_token() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.push_token_finish_vault_move()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_col text;
  v_vault text;
BEGIN
  IF current_user NOT IN ('service_role', 'postgres') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT auth_token INTO v_col FROM public.notification_push_config WHERE id = 1;
  IF v_col IS NULL OR btrim(v_col) = '' THEN
    RETURN 'already_cleared';
  END IF;
  BEGIN
    EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1 LIMIT 1'
      INTO v_vault USING 'send_push_token';
  EXCEPTION WHEN OTHERS THEN
    v_vault := NULL;
  END;
  IF v_vault IS NULL OR v_vault IS DISTINCT FROM v_col THEN
    RAISE EXCEPTION 'vault copy missing or different; the column was left in place';
  END IF;
  UPDATE public.notification_push_config SET auth_token = NULL, updated_at = now() WHERE id = 1;
  RETURN 'cleared';
END;
$function$;

REVOKE ALL ON FUNCTION public.push_token_finish_vault_move() FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------- C. dispatch + retry
CREATE OR REPLACE FUNCTION public._enqueue_push(p_notification_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.notification_push_config%ROWTYPE;
  v_tok text;
BEGIN
  PERFORM set_config('app.notify_dispatch', 'true', true);

  v_tok := public._push_auth_token();
  SELECT * INTO v_cfg FROM public.notification_push_config WHERE id = 1;
  IF NOT FOUND OR NOT COALESCE(v_cfg.is_enabled, false)
     OR v_cfg.function_url IS NULL OR btrim(v_cfg.function_url) = ''
     OR v_tok IS NULL OR btrim(v_tok) = '' THEN
    UPDATE public.notifications
       SET push_status = 'unconfigured'
     WHERE id = p_notification_id AND push_status = 'pending';
    RETURN;
  END IF;

  UPDATE public.notifications
     SET push_attempts = push_attempts + 1,
         push_last_attempt_at = now()
   WHERE id = p_notification_id;

  BEGIN
    PERFORM net.http_post(
      url := v_cfg.function_url,
      body := jsonb_build_object('notification_id', p_notification_id),
      params := '{}'::jsonb,
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || v_tok,
        'Content-Type', 'application/json'
      ),
      timeout_milliseconds := 5000
    );
  EXCEPTION WHEN OTHERS THEN
    UPDATE public.notifications
       SET push_status = 'failed',
           push_error = 'pg_net_error'
     WHERE id = p_notification_id AND push_status = 'pending';
  END;
END;
$function$;

-- Backoff after attempt n: 1, 3, 10, then 30 minutes.
CREATE OR REPLACE FUNCTION public._push_retry_delay(p_attempts integer)
 RETURNS interval
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE
    WHEN p_attempts <= 1 THEN interval '1 minute'
    WHEN p_attempts = 2 THEN interval '3 minutes'
    WHEN p_attempts = 3 THEN interval '10 minutes'
    ELSE interval '30 minutes'
  END
$function$;

-- Errors worth another try. Bad request (400), auth (401/403) and the like are
-- configuration or payload faults; sending the same thing again cannot fix them.
CREATE OR REPLACE FUNCTION public._push_error_retryable(p_error text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_error IS NULL
      OR p_error IN ('pg_net_error', 'no_response', 'no_active_tokens')
      OR p_error LIKE 'oauth_error%'
      OR p_error LIKE 'fcm_5%'
      OR p_error LIKE 'fcm_429%'
      OR p_error LIKE 'fcm_404%'
      OR p_error LIKE 'fcm_410%'
$function$;

-- Re-send the last hour of failed pushes of ONE user (used when a device registers).
CREATE OR REPLACE FUNCTION public._flush_recent_pushes(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r record;
  v_n integer := 0;
BEGIN
  IF p_user IS NULL THEN RETURN 0; END IF;
  PERFORM set_config('app.notify_dispatch', 'true', true);
  FOR r IN
    SELECT id FROM public.notifications
     WHERE user_id = p_user AND send_push IS TRUE AND push_status = 'failed'
       AND push_attempts < 5 AND created_at > now() - interval '60 minutes'
       AND public._push_error_retryable(push_error)
     ORDER BY created_at DESC
     LIMIT 5
  LOOP
    UPDATE public.notifications SET push_status = 'pending', push_error = NULL WHERE id = r.id;
    PERFORM public._enqueue_push(r.id);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;

REVOKE ALL ON FUNCTION public._flush_recent_pushes(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.retry_undelivered_pushes()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r record;
  v_active boolean;
  v_ever boolean;
  v_n integer := 0;
BEGIN
  PERFORM set_config('app.notify_dispatch', 'true', true);
  FOR r IN
    SELECT n.id, n.user_id, n.push_error
      FROM public.notifications n
     WHERE n.send_push IS TRUE
       AND n.push_status = 'failed'
       AND n.push_attempts < 5
       AND n.created_at > now() - interval '60 minutes'
       AND (n.push_last_attempt_at IS NULL
            OR n.push_last_attempt_at + public._push_retry_delay(n.push_attempts) <= now())
     ORDER BY n.created_at
     LIMIT 200
  LOOP
    IF NOT public._push_error_retryable(r.push_error) THEN
      CONTINUE;
    END IF;
    SELECT EXISTS (SELECT 1 FROM public.notification_tokens t
                    WHERE t.user_id = r.user_id AND t.is_active) INTO v_active;
    IF v_active THEN
      UPDATE public.notifications SET push_status = 'pending', push_error = NULL WHERE id = r.id;
      PERFORM public._enqueue_push(r.id);
      v_n := v_n + 1;
    ELSE
      SELECT EXISTS (SELECT 1 FROM public.notification_tokens t
                      WHERE t.user_id = r.user_id) INTO v_ever;
      IF v_ever THEN
        -- A device existed and is gone. Say so, and stop retrying.
        UPDATE public.notifications
           SET push_error = 'undelivered_no_active_device', push_attempts = 5
         WHERE id = r.id;
      END IF;
      -- Never registered a device: leave the row alone. The in-app row is the
      -- record, and registering a device flushes the last hour.
    END IF;
  END LOOP;
  RETURN v_n;
END;
$function$;

REVOKE ALL ON FUNCTION public.retry_undelivered_pushes() FROM PUBLIC, anon, authenticated;

-- Pending for 3 minutes (was 10) is a lost call; mark it failed so it retries.
CREATE OR REPLACE FUNCTION public.reconcile_pending_pushes()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  PERFORM set_config('app.notify_dispatch', 'true', true);
  UPDATE public.notifications
     SET push_status = 'failed', push_error = 'no_response'
   WHERE push_status = 'pending' AND send_push IS TRUE
     AND created_at < now() - interval '3 minutes'
     AND (push_last_attempt_at IS NULL OR push_last_attempt_at < now() - interval '3 minutes');
  GET DIAGNOSTICS v_n = ROW_COUNT;
  PERFORM public.retry_undelivered_pushes();
  RETURN v_n;
END;
$function$;

-- Same job, every 5 minutes instead of 10.
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'reconcile-pending-pushes') THEN
    PERFORM cron.alter_job(
      (SELECT jobid FROM cron.job WHERE jobname = 'reconcile-pending-pushes'),
      schedule := '*/5 * * * *');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE '792: could not change the reconcile-pending-pushes schedule: %', SQLERRM;
END
$cron$;

-- Flush on registration: a device that registers now gets the last hour of failed pushes.
CREATE OR REPLACE FUNCTION public.register_device_token(p_token text, p_platform text, p_device_id text, p_app_version text DEFAULT NULL::text, p_app text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;
  if p_token is null or btrim(p_token) = '' then
    raise exception 'token is required';
  end if;
  if p_platform is null or btrim(p_platform) = '' then
    raise exception 'platform is required';
  end if;

  insert into public.notification_tokens
    (user_id, token, platform, device_id, app_version, app, is_active, last_seen_at)
  values
    (v_uid, p_token, p_platform, p_device_id, p_app_version, p_app, true, now())
  on conflict (user_id, token)
  do update set
    platform = excluded.platform,
    device_id = excluded.device_id,
    app_version = coalesce(excluded.app_version, notification_tokens.app_version),
    app = coalesce(excluded.app, notification_tokens.app),
    is_active = true,
    last_seen_at = now(),
    updated_at = now();

  -- Token rotation: other ACTIVE tokens of this user on the same device AND
  -- SAME APP are superseded (re-install / refresh). Other flavors on the same
  -- device keep their own tokens. Legacy untagged calls (p_app null) rotate
  -- only untagged tokens.
  if p_device_id is not null and btrim(p_device_id) <> '' then
    update public.notification_tokens
       set is_active = false, updated_at = now()
     where user_id = v_uid
       and device_id = p_device_id
       and token <> p_token
       and is_active = true
       and app is not distinct from p_app;

    -- Cross-account leak fix (189): another account's token for the SAME app
    -- on the SAME device must not keep receiving pushes after an account switch.
    if p_app is not null and btrim(p_app) <> '' then
      update public.notification_tokens
         set is_active = false, updated_at = now()
       where device_id = p_device_id
         and app = p_app
         and user_id <> v_uid
         and is_active = true;
    end if;
  end if;

  -- 792: a device just came back, so re-send what failed in the last hour.
  begin
    perform public._flush_recent_pushes(v_uid);
  exception when others then
    null; -- never let a re-send fault block registration
  end;
end;
$function$;

-- Does the server consider this device token live? The app calls it from its
-- 5-minute heartbeat and registers again when the answer is not 'active'.
CREATE OR REPLACE FUNCTION public.check_device_token(p_token text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_active boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  SELECT is_active INTO v_active FROM public.notification_tokens
   WHERE user_id = v_uid AND token = p_token;
  IF NOT FOUND THEN RETURN 'missing'; END IF;
  RETURN CASE WHEN v_active THEN 'active' ELSE 'inactive' END;
END;
$function$;

REVOKE ALL ON FUNCTION public.check_device_token(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_device_token(text) TO authenticated;

-- ---------------------------------------------------- D. captain at customer
CREATE OR REPLACE FUNCTION public.driver_arrive_at_dropoff(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'inTrip' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  IF r.driver_at_dropoff_at IS NOT NULL THEN
    RETURN jsonb_build_object('success', true, 'status', 'inTrip', 'at_dropoff', true, 'already', true);
  END IF;
  UPDATE rides SET driver_at_dropoff_at = NOW() WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'driver_at_dropoff', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'inTrip', 'at_dropoff', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.driver_arrive_at_dropoff(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_arrive_at_dropoff(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public._trg_ride_arrival_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_owner uuid;
  v_cust uuid;
BEGIN
  BEGIN
    IF NEW.order_id IS NULL THEN
      RETURN NULL;
    END IF;
    SELECT * INTO v_order FROM public.orders WHERE id = NEW.order_id;
    IF NOT FOUND THEN
      RETURN NULL;
    END IF;

    -- Captain reached the merchant: tell the merchant.
    IF NEW.status = 'arrived' AND OLD.status IS DISTINCT FROM 'arrived' THEN
      SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_order.merchant_id;
      IF v_owner IS NOT NULL THEN
        PERFORM public._notify_user(v_owner,
          U&'\0627\0644\0643\0627\0628\062A\0646 \0648\0635\0644 \0644\0627\0633\062A\0644\0627\0645 \0627\0644\0637\0644\0628 \+01F6F5',
          U&'\0627\0644\0643\0627\0628\062A\0646 \0648\0635\0644 \0639\0646\062F\0643 \0644\0627\0633\062A\0644\0627\0645 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.order_id::text, 6) || U&'. \0633\0644\0651\0645\0647 \0627\0644\0637\0644\0628.',
          'Captain arrived for pickup ' || U&'\+01F6F5',
          'The captain is here to pick up order ' || right(NEW.order_id::text, 6) || '. Hand the order over.',
          'order', 'order', NEW.order_id, 'captain_arrived', '/merchant-dashboard/orders',
          'order-' || NEW.order_id::text || '-captain-arrived-m');
      END IF;
    END IF;

    -- Captain reached the customer: tell the customer.
    IF NEW.driver_at_dropoff_at IS NOT NULL AND OLD.driver_at_dropoff_at IS NULL THEN
      v_cust := COALESCE(v_order.user_id, NEW.rider_id);
      IF v_cust IS NOT NULL THEN
        PERFORM public._notify_user(v_cust,
          U&'\0627\0644\0643\0627\0628\062A\0646 \0648\0635\0644 \0639\0646\062F\0643 \+01F4CD',
          U&'\0627\0644\0643\0627\0628\062A\0646 \0642\062F\0627\0645 \0627\0644\0639\0646\0648\0627\0646 \062F\0644\0648\0642\062A\064A. \0627\0637\0644\0639 \0627\0633\062A\0644\0645 \0637\0644\0628\0643.',
          'Your captain is here ' || U&'\+01F4CD',
          'Your captain is at the address now. Come and get your order.',
          'order', 'order', NEW.order_id, 'captain_at_gate', '/orders/' || NEW.order_id::text || '/tracking',
          'order-' || NEW.order_id::text || '-captain-at-gate');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- a notification fault must never block a ride update
  END;
  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public._trg_ride_arrival_notify() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS rides_arrival_notify ON public.rides;
CREATE TRIGGER rides_arrival_notify
  AFTER UPDATE OF status, driver_at_dropoff_at ON public.rides
  FOR EACH ROW EXECUTE FUNCTION public._trg_ride_arrival_notify();

-- ------------------------------------------------------------------ postcheck
DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'notifications'
                    AND column_name = 'push_attempts') THEN
    RAISE EXCEPTION '792: push_attempts missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'rides_arrival_notify'
                  AND tgrelid = 'public.rides'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '792: rides_arrival_notify missing';
  END IF;
  IF has_function_privilege('anon', 'public.retry_undelivered_pushes()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.retry_undelivered_pushes()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._push_auth_token()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.push_token_finish_vault_move()', 'EXECUTE') THEN
    RAISE EXCEPTION '792: an internal push function is executable by a client role';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.driver_arrive_at_dropoff(uuid,uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.register_device_token(text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '792: a client RPC lost its grant';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
