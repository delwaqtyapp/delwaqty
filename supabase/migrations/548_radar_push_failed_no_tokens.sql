-- 548: problem radar. push_failed ignores notifications that failed only because the
-- user has no active push token (send-push marks them push_error = 'no_active_tokens';
-- nothing is wrong with the push provider), and the Arabic suggested action no longer
-- leaves the English word "tokens". Same functions, same signatures and grants
-- (CREATE OR REPLACE keeps ACLs and search_path). Pre-image md5 (pg_get_functiondef, prod):
--   _radar_values(timestamptz,timestamptz) 3a0a041a10649fb85f64b7579044d25d
--   radar_drilldown(text,integer,integer)  6cb1ed57d2b6848f03def30ce98086b5
-- Other radar functions (overview, set_threshold, set_rule, list_rules) are untouched.

CREATE OR REPLACE FUNCTION public._radar_values(p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS TABLE(signal_key text, value numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT 'order_pending_unconfirmed', count(*)::numeric FROM public.orders
   WHERE status = 'pending' AND created_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'order_ready_no_driver', count(*)::numeric FROM public.orders
   WHERE status = 'ready' AND driver_id IS NULL AND updated_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'order_dispatch_failed', count(*)::numeric FROM public.orders
   WHERE status IN ('confirmed', 'preparing', 'ready') AND driver_id IS NULL
     AND dispatch_status IN ('EXPIRED', 'DECLINED', 'RETURNED')
     AND updated_at < now() - interval '3 minutes'
  UNION ALL
  SELECT 'order_prep_late', count(*)::numeric
    FROM public.orders o
    LEFT JOIN public.restaurant_settings rs ON rs.merchant_id = o.merchant_id
   WHERE o.status IN ('confirmed', 'preparing')
     AND COALESCE(o.confirmed_at, o.updated_at)
         < now() - (COALESCE(rs.average_prep_time, 15) + 15) * interval '1 minute'
  UNION ALL
  SELECT 'order_delivery_late', count(*)::numeric
    FROM public.orders o
    LEFT JOIN public.merchants m ON m.id = o.merchant_id
   WHERE o.status = 'delivering'
     AND o.updated_at < now() - (COALESCE(m.delivery_time_min, 30) + 20) * interval '1 minute'
  UNION ALL
  SELECT 'merchant_unanswered', count(DISTINCT merchant_id)::numeric FROM public.orders
   WHERE status = 'pending' AND created_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'cash_not_collected', count(*)::numeric FROM public.orders
   WHERE status = 'delivered' AND payment_method = 'cash' AND cash_collected_at IS NULL
     AND updated_at < now() - interval '24 hours'
  UNION ALL
  SELECT 'topup_pending_long', count(*)::numeric FROM public.topup_requests
   WHERE status = 'pending' AND created_at < now() - interval '60 minutes'
  UNION ALL
  SELECT 'driver_delays', count(*)::numeric FROM public.driver_delay_events
   WHERE created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'push_failed', count(*)::numeric FROM public.notifications
   WHERE send_push IS TRUE AND created_at >= p_from AND created_at < p_to
     AND ((push_status = 'failed' AND COALESCE(push_error, '') <> 'no_active_tokens')
          OR (push_status = 'pending' AND created_at < now() - interval '10 minutes'))
  UNION ALL
  SELECT 'payment_failed', count(*)::numeric FROM public.orders
   WHERE payment_status = 'failed' AND created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'otp_lockouts', count(DISTINCT phone)::numeric FROM public.whatsapp_otp_verifications
   WHERE locked_until IS NOT NULL AND created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'otp_expired_unverified', count(*)::numeric FROM public.whatsapp_otp_verifications
   WHERE verified IS NOT TRUE AND consumed_at IS NULL AND expires_at < now()
     AND created_at >= p_from AND created_at < p_to;
$function$;

CREATE OR REPLACE FUNCTION public.radar_drilldown(p_signal text, p_limit integer DEFAULT 50, p_window_minutes integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_lim integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
  v_win integer := COALESCE(p_window_minutes, 60);
  v_from timestamptz;
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_win NOT IN (15, 60, 1440) THEN
    RAISE EXCEPTION 'INVALID_WINDOW';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.radar_thresholds WHERE signal_key = p_signal) THEN
    RAISE EXCEPTION 'UNKNOWN_SIGNAL';
  END IF;
  v_from := now() - make_interval(mins => v_win);

  IF p_signal IN ('order_pending_unconfirmed', 'order_ready_no_driver', 'order_dispatch_failed',
                  'order_prep_late', 'order_delivery_late', 'merchant_unanswered',
                  'cash_not_collected', 'payment_failed') THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int DESC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(o.id::text, 8),
               'order_id', o.id,
               'status', o.status,
               'dispatch_status', o.dispatch_status,
               'age_minutes', GREATEST(0, floor(extract(epoch FROM (now() - COALESCE(
                    CASE WHEN p_signal = 'order_pending_unconfirmed' OR p_signal = 'merchant_unanswered' OR p_signal = 'payment_failed' THEN o.created_at
                         WHEN p_signal = 'order_prep_late' THEN COALESCE(o.confirmed_at, o.updated_at)
                         ELSE o.updated_at END, o.created_at))) / 60))::int,
               'merchant_name', o.merchant_name,
               'customer_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'phone_tail', CASE WHEN u.phone IS NULL THEN NULL ELSE right(regexp_replace(u.phone, '\D', '', 'g'), 3) END,
               'payment_method', o.payment_method) AS x
        FROM public.orders o
        LEFT JOIN public.users u ON u.id = o.user_id
        LEFT JOIN public.merchants m ON m.id = o.merchant_id
        LEFT JOIN public.restaurant_settings rs ON rs.merchant_id = o.merchant_id
       WHERE CASE p_signal
         WHEN 'order_pending_unconfirmed' THEN o.status = 'pending' AND o.created_at < now() - interval '5 minutes'
         WHEN 'merchant_unanswered'       THEN o.status = 'pending' AND o.created_at < now() - interval '5 minutes'
         WHEN 'order_ready_no_driver'     THEN o.status = 'ready' AND o.driver_id IS NULL AND o.updated_at < now() - interval '5 minutes'
         WHEN 'order_dispatch_failed'     THEN o.status IN ('confirmed', 'preparing', 'ready') AND o.driver_id IS NULL
                                               AND o.dispatch_status IN ('EXPIRED', 'DECLINED', 'RETURNED')
                                               AND o.updated_at < now() - interval '3 minutes'
         WHEN 'order_prep_late'           THEN o.status IN ('confirmed', 'preparing')
                                               AND COALESCE(o.confirmed_at, o.updated_at)
                                                   < now() - (COALESCE(rs.average_prep_time, 15) + 15) * interval '1 minute'
         WHEN 'order_delivery_late'       THEN o.status = 'delivering'
                                               AND o.updated_at < now() - (COALESCE(m.delivery_time_min, 30) + 20) * interval '1 minute'
         WHEN 'cash_not_collected'        THEN o.status = 'delivered' AND o.payment_method = 'cash'
                                               AND o.cash_collected_at IS NULL AND o.updated_at < now() - interval '24 hours'
         WHEN 'payment_failed'            THEN o.payment_status = 'failed' AND o.created_at >= v_from
         ELSE false END
       ORDER BY o.created_at ASC
       LIMIT v_lim) s;
  ELSIF p_signal = 'topup_pending_long' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int DESC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(t.id::text, 8), 'status', t.status,
               'age_minutes', floor(extract(epoch FROM (now() - t.created_at)) / 60)::int,
               'amount', t.amount, 'payment_method', t.payment_method,
               'customer_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'phone_tail', CASE WHEN u.phone IS NULL THEN NULL ELSE right(regexp_replace(u.phone, '\D', '', 'g'), 3) END) AS x
        FROM public.topup_requests t
        LEFT JOIN public.users u ON u.id = t.account_id
       WHERE t.status = 'pending' AND t.created_at < now() - interval '60 minutes'
       ORDER BY t.created_at ASC LIMIT v_lim) s;
  ELSIF p_signal = 'driver_delays' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(e.id::text, 8), 'status', CASE WHEN e.within_allowance THEN 'within_allowance' ELSE 'over_allowance' END,
               'age_minutes', floor(extract(epoch FROM (now() - e.created_at)) / 60)::int,
               'driver_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'code', e.reason) AS x
        FROM public.driver_delay_events e
        LEFT JOIN public.users u ON u.id = e.driver_id
       WHERE e.created_at >= v_from
       ORDER BY e.created_at DESC LIMIT v_lim) s;
  ELSIF p_signal = 'push_failed' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(n.id::text, 8), 'status', n.push_status,
               'age_minutes', floor(extract(epoch FROM (now() - n.created_at)) / 60)::int,
               'code', left(COALESCE(n.push_error, ''), 60),
               'kind', n.type, 'audience', n.audience) AS x
        FROM public.notifications n
       WHERE n.send_push IS TRUE AND n.created_at >= v_from
         AND ((n.push_status = 'failed' AND COALESCE(n.push_error, '') <> 'no_active_tokens') OR (n.push_status = 'pending' AND n.created_at < now() - interval '10 minutes'))
       ORDER BY n.created_at DESC LIMIT v_lim) s;
  ELSE
    -- otp_lockouts, otp_expired_unverified: phone tail only
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(w.id::text, 8),
               'status', CASE WHEN w.locked_until IS NOT NULL THEN 'locked' ELSE 'expired' END,
               'age_minutes', floor(extract(epoch FROM (now() - w.created_at)) / 60)::int,
               'phone_tail', right(regexp_replace(w.phone, '\D', '', 'g'), 3),
               'code', w.purpose, 'attempts', w.attempts) AS x
        FROM public.whatsapp_otp_verifications w
       WHERE w.created_at >= v_from
         AND CASE p_signal
               WHEN 'otp_lockouts' THEN w.locked_until IS NOT NULL
               ELSE (w.verified IS NOT TRUE AND w.consumed_at IS NULL AND w.expires_at < now()) END
       ORDER BY w.created_at DESC LIMIT v_lim) s;
  END IF;

  RETURN jsonb_build_object('signal', p_signal, 'window_minutes', v_win, 'rows', v_rows);
END;
$function$;

UPDATE public.radar_rules
   SET suggested_action_ar = U&'\0641\0634\0644 \0625\0634\0639\0627\0631\0627\062A \0627\0644\062F\0641\0639: \0631\0627\062C\0639 \0625\0639\062F\0627\062F \0645\0632\0648\062F \0627\0644\0625\0634\0639\0627\0631\0627\062A \0648\0631\0645\0648\0632 \0627\0644\0625\0634\0639\0627\0631\0627\062A.',
       updated_at = now()
 WHERE signal_key = 'push_failed' AND class = 'code'
   AND suggested_action_ar LIKE '%tokens%';
