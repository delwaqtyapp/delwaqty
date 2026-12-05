-- Migration 807: a record of notifications that were lost, so "did this customer
-- get told?" has an answer.
--
-- BACKGROUND
--   _notify_user, notify_order_events and (from 792) _trg_ride_arrival_notify catch
--   every exception on purpose: a notification failure must never block a money or
--   order action. The consequence was that a lost notification left no trace at all,
--   and two quiet early exits in _notify_user (no recipient, recipient has no users
--   row) left none either.
--
-- HOW IT WORKS
--   PL/pgSQL runs an EXCEPTION block in a subtransaction. When an error is caught,
--   the block's work is rolled back and the handler then runs in the caller's
--   transaction. A write made inside the handler therefore survives the swallow, and
--   commits or rolls back with the caller. The swallow stays: the caller never sees
--   the error.
--   public._log_notification_failure(...) does the write inside its own nested
--   BEGIN ... EXCEPTION WHEN OTHERS THEN NULL block, so the log write cannot fail the
--   caller whatever happens to the table.
--
-- COST ON THE MONEY PATH
--   Success path: nothing added. The handler bodies run only after an error was
--   caught. Failure and quiet-exit paths: one insert of about 200 bytes and one
--   nested subtransaction. No foreign keys, no triggers on the new table.
--
-- Pre-image md5 (pg_get_functiondef; prod and staging identical, except the third,
-- which is 792's function and was measured on staging with 792 applied):
--   _notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text)
--                                        ba6ba560c6812aa35c9dd9441cb5b0c1
--   notify_order_events()                9d806504835eed7fe9063195e70dbaa4
--   _trg_ride_arrival_notify()           58b0f6032cc4b0d5052c40456bd5e7d2  (needs 792)
-- Same signatures, same grants (CREATE OR REPLACE keeps ACLs and search_path).
--
-- READ PATH
--   admin_notification_failures(user, order, from, to, limit) and
--   notification_failures_daily(days). Owner only, the same gate the problem radar
--   uses (public._is_owner_uid). The radar signal is a later migration.

CREATE TABLE IF NOT EXISTS public.notification_failures (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at   timestamptz NOT NULL DEFAULT now(),
  source       text NOT NULL,
  kind         text NOT NULL CHECK (kind IN ('exception', 'user_not_found', 'no_recipient')),
  user_id      uuid,
  entity_type  text,
  entity_id    uuid,
  idempotency_key text,
  sqlstate     text,
  message      text
);

-- No foreign keys on purpose: a deleted user or order must never make the log write fail.
CREATE INDEX IF NOT EXISTS notification_failures_user_idx    ON public.notification_failures (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_failures_entity_idx  ON public.notification_failures (entity_id);
CREATE INDEX IF NOT EXISTS notification_failures_created_idx ON public.notification_failures (created_at);

ALTER TABLE public.notification_failures ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_failures FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.notification_failures TO service_role;

CREATE OR REPLACE FUNCTION public._log_notification_failure(
  p_source text, p_kind text, p_user uuid, p_entity_type text, p_entity_id uuid,
  p_key text, p_sqlstate text, p_message text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  BEGIN
    INSERT INTO public.notification_failures
      (source, kind, user_id, entity_type, entity_id, idempotency_key, sqlstate, message)
    VALUES
      (p_source, p_kind, p_user, p_entity_type, p_entity_id, p_key, p_sqlstate, left(p_message, 300));
  EXCEPTION WHEN OTHERS THEN
    NULL; -- the record can never be the reason a delivery fails
  END;
END;
$function$;

REVOKE ALL ON FUNCTION public._log_notification_failure(text, text, uuid, text, uuid, text, text, text)
  FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_notification_failures(
  p_user uuid DEFAULT NULL, p_entity uuid DEFAULT NULL,
  p_from timestamptz DEFAULT NULL, p_to timestamptz DEFAULT NULL, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_lim integer := LEAST(GREATEST(COALESCE(p_limit, 100), 1), 500);
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(f) ORDER BY f.created_at DESC), '[]'::jsonb) INTO v_rows
    FROM (
      SELECT id, created_at, source, kind, user_id, entity_type, entity_id,
             idempotency_key, sqlstate, message
        FROM public.notification_failures
       WHERE (p_user IS NULL OR user_id = p_user)
         AND (p_entity IS NULL OR entity_id = p_entity)
         AND created_at >= COALESCE(p_from, now() - interval '7 days')
         AND created_at <= COALESCE(p_to, now())
       ORDER BY created_at DESC
       LIMIT v_lim
    ) f;
  RETURN v_rows;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_notification_failures(uuid, uuid, timestamptz, timestamptz, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_notification_failures(uuid, uuid, timestamptz, timestamptz, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.notification_failures_daily(p_days integer DEFAULT 14)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_days integer := LEAST(GREATEST(COALESCE(p_days, 14), 1), 90);
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY d.day DESC, d.kind, d.source), '[]'::jsonb) INTO v_rows
    FROM (
      SELECT (created_at AT TIME ZONE 'Africa/Cairo')::date AS day, kind, source, count(*) AS failures
        FROM public.notification_failures
       WHERE created_at >= now() - make_interval(days => v_days)
       GROUP BY 1, 2, 3
    ) d;
  RETURN v_rows;
END;
$function$;

REVOKE ALL ON FUNCTION public.notification_failures_daily(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notification_failures_daily(integer) TO authenticated, service_role;

-- 60-day retention, one statement a day.
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'purge-notification-failures') THEN
      PERFORM cron.unschedule('purge-notification-failures');
    END IF;
    PERFORM cron.schedule('purge-notification-failures', '41 3 * * *',
      'DELETE FROM public.notification_failures WHERE created_at < now() - interval ''60 days''');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE '807: could not schedule the retention job: %', SQLERRM;
END
$cron$;

-- ------------------------------------------------ the three swallowing functions
CREATE OR REPLACE FUNCTION public._notify_user(p_user uuid, p_title_ar text, p_body_ar text, p_title_en text, p_body_en text, p_type text, p_entity_type text, p_entity_id uuid, p_action text, p_deep_link text, p_key text, p_audience text DEFAULT 'all'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_lang text;
BEGIN
  IF p_user IS NULL OR p_key IS NULL THEN
    PERFORM public._log_notification_failure('_notify_user', 'no_recipient', p_user, p_entity_type, p_entity_id, p_key, NULL,
      CASE WHEN p_user IS NULL THEN 'recipient user is null' ELSE 'idempotency key is null' END);
    RETURN;
  END IF;
  SELECT COALESCE(language, 'ar') INTO v_lang FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN
    PERFORM public._log_notification_failure('_notify_user', 'user_not_found', p_user, p_entity_type, p_entity_id, p_key, NULL,
      'recipient has no users row');
    RETURN;
  END IF;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push, audience)
  VALUES (p_user,
    CASE WHEN v_lang = 'en' THEN p_title_en ELSE p_title_ar END,
    CASE WHEN v_lang = 'en' THEN p_body_en ELSE p_body_ar END,
    p_type,
    jsonb_build_object('entity_type', p_entity_type, 'entity_id', p_entity_id, 'action', p_action),
    p_deep_link, p_key, 'normal', true, p_audience)
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  -- A notification failure must never block a money action. 807: it is recorded.
  PERFORM public._log_notification_failure('_notify_user', 'exception', p_user, p_entity_type, p_entity_id, p_key, SQLSTATE, SQLERRM);
  RETURN;
END $function$;

CREATE OR REPLACE FUNCTION public.notify_order_events()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
  v_driver_uid uuid;
  v_lang text;
  v_ta text; v_ba text; v_te text; v_be text;
  v_cancel_ar text; v_cancel_en text;
BEGIN
  BEGIN
    IF TG_OP = 'INSERT' THEN
      SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
      IF v_owner IS NOT NULL THEN
        SELECT COALESCE(language, 'ar') INTO v_lang FROM public.users WHERE id = v_owner;
        INSERT INTO public.notifications
          (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
        VALUES
          (v_owner,
           CASE WHEN v_lang = 'en' THEN U&'New order \+01F6CE\FE0F' ELSE U&'\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F' END,
           CASE WHEN v_lang = 'en' THEN U&'You have a new order worth ' || COALESCE(NEW.total_amount::text, '?') || U&' EGP'
                ELSE U&'\0639\0646\062F\0643 \0637\0644\0628 \062C\062F\064A\062F \0628\0642\064A\0645\0629 ' || COALESCE(NEW.total_amount::text, '?') || U&' \062C\0646\064A\0647' END,
           'order',
           jsonb_build_object('entity_type', 'order', 'entity_id', NEW.id::text, 'action', 'new'),
           '/merchant-dashboard/orders', 'order-new-' || NEW.id::text, NEW.user_id, 'high', true)
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
      END IF;
      RETURN NULL;
    END IF;

    IF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      IF NEW.status = 'cancelled' THEN
        v_ta := U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628 \274C';
        v_te := U&'Your order was cancelled \274C';
        -- 503: an admin cancel stores a system reason string; show the generic text instead of it.
        v_ba := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649') END;
        v_be := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'Sorry, the order was cancelled'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'Sorry, the order was cancelled') END;
      ELSE
        v_ta := CASE NEW.status
      WHEN 'confirmed' THEN U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705'
      WHEN 'preparing' THEN U&'\0637\0644\0628\0643 \0628\064A\062A\062D\0636\0631 \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \+01F4E6'
      WHEN 'delivering' THEN U&'\0637\0644\0628\0643 \0641\064A \0627\0644\0637\0631\064A\0642 \+01F6F5'
      WHEN 'delivered' THEN U&'\062A\0645 \062A\0648\0635\064A\0644 \0637\0644\0628\0643 \+01F389'
      ELSE NULL
    END;
        v_ba := CASE NEW.status
      WHEN 'confirmed' THEN U&'\0627\0644\0645\062A\062C\0631 \0623\0643\062F \0637\0644\0628\0643 \0648\0647\064A\0628\062F\0623 \064A\062C\0647\0632\0647'
      WHEN 'preparing' THEN U&'\0627\0644\0645\062A\062C\0631 \0628\064A\062D\0636\0631 \0637\0644\0628\0643 \062F\0644\0648\0642\062A\064A'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \0648\0645\0633\062A\0646\064A \0627\0644\062A\0648\0635\064A\0644'
      WHEN 'delivering' THEN U&'\0627\0644\0637\064A\0627\0631 \0641\064A \0627\0644\0637\0631\064A\0642 \0625\0644\064A\0643 \0628\0637\0644\0628\0643'
      WHEN 'delivered' THEN U&'\0637\0644\0628\0643 \0648\0635\0644\060C \0628\0627\0644\0647\0646\0627 \0648\0627\0644\0634\0641\0627 \+01F339'
      ELSE NULL
    END;
        v_te := CASE NEW.status
      WHEN 'confirmed' THEN U&'Your order is confirmed \2705'
      WHEN 'preparing' THEN U&'Your order is being prepared \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'Your order is ready \+01F4E6'
      WHEN 'delivering' THEN U&'Your order is on the way \+01F6F5'
      WHEN 'delivered' THEN U&'Your order was delivered \+01F389'
      ELSE NULL
    END;
        v_be := CASE NEW.status
      WHEN 'confirmed' THEN U&'The store confirmed your order and will start preparing it'
      WHEN 'preparing' THEN U&'The store is preparing your order now'
      WHEN 'ready' THEN U&'Your order is ready and waiting for delivery'
      WHEN 'delivering' THEN U&'The courier is on the way to you with your order'
      WHEN 'delivered' THEN U&'Your order has arrived. Enjoy!'
      ELSE NULL
    END;
      END IF;

      IF v_ta IS NOT NULL THEN
        PERFORM public._notify_user(NEW.user_id, v_ta, v_ba, v_te, v_be,
          'order', 'order', NEW.id, NEW.status, '/orders/' || NEW.id::text || '/tracking',
          'order-' || NEW.id::text || '-' || NEW.status);
      END IF;

      IF NEW.status = 'cancelled' THEN
        -- The merchant, unless the merchant cancelled it. No reason text (it can hold customer details).
        IF NEW.cancelled_by IS DISTINCT FROM 'merchant' THEN
          SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
          PERFORM public._notify_user(v_owner, U&'\062A\0645 \0625\0644\063A\0627\0621 \0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' ELSE U&'\062A\0645 \0625\0644\063A\0627\0621 \0623\062D\062F \0637\0644\0628\0627\062A\0643. \0631\0627\062C\0639 \0642\0627\0626\0645\0629 \0627\0644\0637\0644\0628\0627\062A.' END,
            'An order was cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled order ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN 'The platform cancelled order ' || right(NEW.id::text, 6) || '.' ELSE 'One of your orders was cancelled. Check your orders list.' END,
            'order', 'order', NEW.id, 'cancelled', '/merchant-dashboard/orders',
            'order-' || NEW.id::text || '-cancelled-m');
        END IF;
        -- The assigned driver, if any.
        IF OLD.driver_id IS NOT NULL AND NEW.cancelled_by IS DISTINCT FROM 'driver' THEN
          SELECT d.user_id INTO v_driver_uid FROM public.drivers d WHERE d.id = OLD.driver_id;
          PERFORM public._notify_user(v_driver_uid, U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' ELSE U&'\0627\0644\0637\0644\0628 \0627\0644\0644\064A \0643\0627\0646 \0645\0639\0627\0643 \0627\062A\0644\063A\0649. \0645\0641\064A\0634 \062D\0627\062C\0629 \0645\0637\0644\0648\0628\0629 \0645\0646\0643.' END,
            'Order cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled the order. Do not head to pickup.' WHEN 'admin' THEN 'The platform cancelled the order. Do not head to pickup.' ELSE 'The order assigned to you was cancelled. Nothing is needed from you.' END,
            'delivery', 'order', NEW.id, 'cancelled', '/driver/hub',
            'order-' || NEW.id::text || '-cancelled-d');
        END IF;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    -- A notification failure must never block an order update. 807: it is recorded.
    PERFORM public._log_notification_failure('notify_order_events', 'exception', NEW.user_id, 'order', NEW.id, NULL, SQLSTATE, SQLERRM);
  END;
  RETURN NULL;
END $function$;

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
      PERFORM public._log_notification_failure('_trg_ride_arrival_notify', 'no_recipient', NULL, 'order', NEW.order_id, NULL, NULL, 'ride points at an order that does not exist');
      RETURN NULL;
    END IF;

    -- Captain reached the merchant: tell the merchant.
    IF NEW.status = 'arrived' AND OLD.status IS DISTINCT FROM 'arrived' THEN
      SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_order.merchant_id;
      IF v_owner IS NULL THEN
        PERFORM public._log_notification_failure('_trg_ride_arrival_notify', 'no_recipient', NULL, 'order', NEW.order_id, 'order-' || NEW.order_id::text || '-captain-arrived-m', NULL, 'merchant has no owner user');
      ELSE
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
      IF v_cust IS NULL THEN
        PERFORM public._log_notification_failure('_trg_ride_arrival_notify', 'no_recipient', NULL, 'order', NEW.order_id, 'order-' || NEW.order_id::text || '-captain-at-gate', NULL, 'order has no customer');
      ELSE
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
    -- A notification fault must never block a ride update. 807: it is recorded.
    PERFORM public._log_notification_failure('_trg_ride_arrival_notify', 'exception', NULL, 'order', NEW.order_id, NULL, SQLSTATE, SQLERRM);
  END;
  RETURN NULL;
END;
$function$;

DO $post$
BEGIN
  IF position('_log_notification_failure' IN pg_get_functiondef(
       'public._notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text)'::regprocedure)) = 0
     OR position('_log_notification_failure' IN pg_get_functiondef('public.notify_order_events()'::regprocedure)) = 0
     OR position('_log_notification_failure' IN pg_get_functiondef('public._trg_ride_arrival_notify()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '807: a swallowing function does not record its failures';
  END IF;
  IF has_table_privilege('authenticated', 'public.notification_failures', 'SELECT')
     OR has_table_privilege('anon', 'public.notification_failures', 'SELECT')
     OR has_function_privilege('authenticated', 'public._log_notification_failure(text,text,uuid,text,uuid,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '807: the failure record is reachable by a client role';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
