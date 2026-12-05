-- Rollback for 792: push retry and the two arrival moments.
--
-- Restores the three pre-792 function bodies (md5 of pg_get_functiondef on prod):
--   _enqueue_push(uuid)          510fb72e2f0e1fa00a3a19432720e232
--   reconcile_pending_pushes()   d47c1df97f684945b38608083a2f77d0
--   register_device_token(...)   08cd9da9b7d5662c34698e7fde2a13a4
-- drops the trigger and every function 792 added, and puts the reconcile cron back
-- to every 10 minutes. The columns notifications.push_attempts,
-- notifications.push_last_attempt_at and rides.driver_at_dropoff_at are additive and
-- inert once nothing reads them, so they are kept (dropping would delete data for no
-- gain). If push_token_finish_vault_move() was already run, the plaintext token is
-- put back from the vault first, because the restored _enqueue_push reads the column.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $restore$
DECLARE
  v_col text;
  v_vault text;
BEGIN
  SELECT auth_token INTO v_col FROM public.notification_push_config WHERE id = 1;
  IF v_col IS NULL OR btrim(v_col) = '' THEN
    BEGIN
      EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1 LIMIT 1'
        INTO v_vault USING 'send_push_token';
    EXCEPTION WHEN OTHERS THEN
      v_vault := NULL;
    END;
    IF v_vault IS NULL OR btrim(v_vault) = '' THEN
      -- Nothing to restore (a database that never had a token, such as staging). The
      -- restored _enqueue_push then reports 'unconfigured', exactly as before 792.
      RAISE NOTICE '792 rollback: no token in the column and none in the vault';
    ELSE
      UPDATE public.notification_push_config SET auth_token = v_vault, updated_at = now() WHERE id = 1;
    END IF;
  END IF;
END
$restore$;

DROP TRIGGER IF EXISTS rides_arrival_notify ON public.rides;
DROP FUNCTION IF EXISTS public._trg_ride_arrival_notify();
DROP FUNCTION IF EXISTS public.driver_arrive_at_dropoff(uuid, uuid);
DROP FUNCTION IF EXISTS public.check_device_token(text);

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
    app_version = excluded.app_version,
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
end;
$function$;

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
     AND created_at < now() - interval '10 minutes';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$function$;

CREATE OR REPLACE FUNCTION public._enqueue_push(p_notification_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.notification_push_config%ROWTYPE;
BEGIN
  PERFORM set_config('app.notify_dispatch', 'true', true);

  SELECT * INTO v_cfg FROM public.notification_push_config WHERE id = 1;
  IF NOT FOUND OR NOT COALESCE(v_cfg.is_enabled, false)
     OR v_cfg.function_url IS NULL OR btrim(v_cfg.function_url) = ''
     OR v_cfg.auth_token IS NULL OR btrim(v_cfg.auth_token) = '' THEN
    UPDATE public.notifications
       SET push_status = 'unconfigured'
     WHERE id = p_notification_id AND push_status = 'pending';
    RETURN;
  END IF;

  BEGIN
    PERFORM net.http_post(
      url := v_cfg.function_url,
      body := jsonb_build_object('notification_id', p_notification_id),
      params := '{}'::jsonb,
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || v_cfg.auth_token,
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

DROP FUNCTION IF EXISTS public.retry_undelivered_pushes();
DROP FUNCTION IF EXISTS public._flush_recent_pushes(uuid);
DROP FUNCTION IF EXISTS public._push_error_retryable(text);
DROP FUNCTION IF EXISTS public._push_retry_delay(integer);
DROP FUNCTION IF EXISTS public.push_token_finish_vault_move();
DROP FUNCTION IF EXISTS public._push_auth_token();

DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'reconcile-pending-pushes') THEN
    PERFORM cron.alter_job(
      (SELECT jobid FROM cron.job WHERE jobname = 'reconcile-pending-pushes'),
      schedule := '*/10 * * * *');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE '792 rollback: could not restore the reconcile schedule: %', SQLERRM;
END
$cron$;

DO $post$
BEGIN
  IF md5(pg_get_functiondef('public._enqueue_push(uuid)'::regprocedure)) <> '510fb72e2f0e1fa00a3a19432720e232' THEN
    RAISE EXCEPTION '792 rollback: _enqueue_push is not the pre-792 body';
  END IF;
  IF md5(pg_get_functiondef('public.reconcile_pending_pushes()'::regprocedure)) <> 'd47c1df97f684945b38608083a2f77d0' THEN
    RAISE EXCEPTION '792 rollback: reconcile_pending_pushes is not the pre-792 body';
  END IF;
  IF md5(pg_get_functiondef('public.register_device_token(text,text,text,text,text)'::regprocedure)) <> '08cd9da9b7d5662c34698e7fde2a13a4' THEN
    RAISE EXCEPTION '792 rollback: register_device_token is not the pre-792 body';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
